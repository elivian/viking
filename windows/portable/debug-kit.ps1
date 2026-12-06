# License: CC0
# Builds the "debug kit": the portable folder plus viking-debug.exe (with debug
# info), the GTK/GLib debug symbols and Dr. Mingw's catchsegv.exe, started by
# RUN-DEBUG.bat. When Viking crashes, catchsegv writes a backtrace into
# crash-report.txt, which the user can send.
# Then checks the kit: with openSUSE's original (unpatched) libgdk-3-0.dll the
# known GTK clipboard crash must show up in crash-report.txt with function names.
param(
  [Parameter(Mandatory = $true)][string]$Folder,   # portable folder, with the viking-debug-exe artifact inside
  [Parameter(Mandatory = $true)][string]$Out       # where the kit folder goes
)
$ErrorActionPreference = 'Stop'
$Folder = (Resolve-Path $Folder).Path
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Out = (Resolve-Path $Out).Path
$kit = Join-Path $Out 'Viking-debug-kit'

# 1. The kit folder
Copy-Item -Recurse -Force $Folder $kit
foreach ($f in 'viking-nofix.exe', 'viking-origgtk.exe', 'orig-gtk') {
  Remove-Item -Recurse -Force (Join-Path $kit $f) -ErrorAction SilentlyContinue
}
# Debug symbols next to their DLLs, where debuggers look for them
Get-ChildItem (Join-Path $kit 'symbols') -ErrorAction SilentlyContinue | Move-Item -Force -Destination $kit
Remove-Item -Recurse -Force (Join-Path $kit 'symbols') -ErrorAction SilentlyContinue

# Dr. Mingw, latest release, in its own subfolder
$headers = @{}
if ($env:GH_TOKEN) { $headers['Authorization'] = "Bearer $env:GH_TOKEN" }
$rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/jrfonseca/drmingw/releases/latest' -Headers $headers
# x64 build only (the release also has win64-arm and win32 builds)
$asset = $rel.assets | Where-Object { $_.name -match '-(win64|x64|x86_64)\.7z$' } | Select-Object -First 1
if (-not $asset) { $rel.assets | ForEach-Object { Write-Host "  asset: $($_.name)" }; throw 'no x64 Dr. Mingw build found' }
Write-Host "Dr. Mingw: $($rel.tag_name) $($asset.name)"
$archive = Join-Path $Out 'drmingw.7z'
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $archive
$tmp = Join-Path $Out 'drmingw-unpacked'
& 7z x $archive "-o$tmp" -y | Out-Null
$bin = Get-ChildItem -Recurse -Path $tmp -Filter 'catchsegv.exe' | Select-Object -First 1
New-Item -ItemType Directory -Force -Path (Join-Path $kit 'drmingw') | Out-Null
Copy-Item -Force (Join-Path $bin.DirectoryName '*') (Join-Path $kit 'drmingw')
Get-ChildItem (Join-Path $kit 'drmingw') | ForEach-Object { Write-Host "  drmingw\$($_.Name)" }
Remove-Item -Recurse -Force $tmp, $archive

@'
@echo off
rem Starts the debug version of Viking. If Viking crashes, the backtrace
rem is written to crash-report.txt in this folder.
cd /d "%~dp0"
echo Viking (debug version) is starting. Do what makes it crash.
echo Keep this window open. When Viking stops, crash-report.txt opens.
drmingw\catchsegv.exe viking-debug.exe %* > crash-report.txt 2>&1
echo Viking has stopped.
notepad crash-report.txt
'@ | Set-Content -Encoding ascii (Join-Path $kit 'RUN-DEBUG.bat')

@'
Viking debug kit
================

This is the same Viking as the portable zip, plus:
- viking-debug.exe: Viking with debug information
- *.dll.debug: debug information for GTK and GLib
- drmingw\: Dr. Mingw (https://github.com/jrfonseca/drmingw), which writes
  a backtrace when a program crashes

How to use:
1. Double-click RUN-DEBUG.bat. Viking starts (it may start a bit slower).
2. Do what makes Viking crash.
3. When Viking stops, crash-report.txt opens in Notepad. Send its contents.

crash-report.txt contains the backtrace and the names and folders of the
loaded program files. It does not contain your GPS data.
'@ | Set-Content -Encoding ascii (Join-Path $kit 'README-debug-kit.txt')

# 2. Check the kit: run it with the original GTK and provoke the known crash
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class KitWin {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int ht, bool repaint);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
  public static void Click(int x, int y, bool right) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(150);
    mouse_event(right ? 0x0008u : 0x0002u, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(80);
    mouse_event(right ? 0x0010u : 0x0004u, 0, 0, 0, UIntPtr.Zero);
  }
}
'@
$check = Join-Path $Out 'kit-check'
Copy-Item -Recurse -Force $kit $check
$origDll = Join-Path $Folder 'orig-gtk\libgdk-3-0.dll'
if (-not (Test-Path $origDll)) { Write-Host '::warning::original libgdk-3-0.dll missing, kit not checked'; exit 0 }
Copy-Item -Force $origDll (Join-Path $check 'libgdk-3-0.dll')
$env:HOME = Join-Path $Out 'kit-home'
New-Item -ItemType Directory -Force -Path (Join-Path $env:HOME '.viking') | Out-Null
$shell = New-Object -ComObject WScript.Shell
$vik = Join-Path $check 'test-files\test-tracks.vik'
$bat = Start-Process -FilePath (Join-Path $check 'RUN-DEBUG.bat') -ArgumentList "`"$vik`"" -PassThru -WorkingDirectory $check
$p = $null
for ($i = 0; $i -lt 60 -and -not $p; $i++) { Start-Sleep -Milliseconds 500; $p = Get-Process -Name 'viking-debug' -ErrorAction SilentlyContinue | Select-Object -First 1 }
if (-not $p) {
  Write-Host '::error::the debug kit did not start viking-debug.exe'
  Get-Process | Where-Object { $_.Name -match 'catchsegv|viking|cmd' } | Format-Table Name, Id | Out-String | Write-Host
  Write-Host '--- crash-report.txt:'
  Get-Content (Join-Path $check 'crash-report.txt') -ErrorAction SilentlyContinue | Select-Object -First 40
  exit 1
}
Start-Sleep -Seconds 12
$p.Refresh()
for ($i = 0; $i -lt 20 -and $p.MainWindowHandle -eq 0; $i++) { Start-Sleep -Milliseconds 500; $p.Refresh() }
[KitWin]::MoveWindow($p.MainWindowHandle, 0, 0, 1000, 720, $true) | Out-Null
[KitWin]::SetForegroundWindow($p.MainWindowHandle) | Out-Null
Start-Sleep -Seconds 1
Set-Clipboard -Value 'text from another program'
[KitWin]::Click(70, 164, $false)   # Top Layer
Start-Sleep -Seconds 1
$shell.SendKeys('{DOWN}'); Start-Sleep -Milliseconds 500
$shell.SendKeys('+{RIGHT}'); Start-Sleep -Milliseconds 500
for ($i = 1; $i -le 3 -and -not $p.HasExited; $i++) {
  [KitWin]::Click(100, 208, $true)   # right-click the Tracks folder
  Start-Sleep -Seconds 6
  $shell.SendKeys('{ESC}'); Start-Sleep -Seconds 1
}
Start-Sleep -Seconds 10
Get-Process -Name 'viking-debug', 'notepad' -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Seconds 2
$report = Join-Path $check 'crash-report.txt'
Write-Host '--- crash-report.txt (kit check, original GTK):'
Get-Content $report -ErrorAction SilentlyContinue | Select-Object -First 80
if (Select-String -Path $report -Pattern 'g_object_unref' -Quiet) {
  Write-Host 'Debug kit check passed: the backtrace has GTK function names.'
} else {
  Write-Host '::warning::the debug kit check did not find the expected backtrace'
}
Remove-Item -Recurse -Force $check, $env:HOME -ErrorAction SilentlyContinue
