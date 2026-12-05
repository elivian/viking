# License: CC0
# Test of the portable folder on a real Windows machine, done the way a
# user would, with screenshots:
#   1. viking.exe --version must finish with exit code 0. A missing or
#      mismatched DLL makes Windows stop the program before it runs.
#   2. First start with a fresh settings folder: answer "Yes" to the
#      internet-features question, then count downloaded map tiles
#      (this tests HTTPS with certificate checks on).
#   3. Open Viking's waypoint-symbol sample.
#   4. Open test-999.vik, select its layer, pick the Create Waypoint tool
#      (Ctrl+Shift+W), click the map: the dialog should suggest "1000".
#   5. Open test-tracks.vik and right-click its Tracks folder with the mouse
#      (and once with Shift+F10), before and after copying the layer:
#      Viking must keep running.
# All screenshots are also printed into the log as base64 JPEG.
param(
  [Parameter(Mandatory = $true)][string]$Folder,
  [Parameter(Mandatory = $true)][string]$Out
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Out = (Resolve-Path $Out).Path
$exe = Join-Path (Resolve-Path $Folder) 'viking.exe'
$tests = Join-Path (Split-Path $exe) 'test-files'
$config = Join-Path $Out 'viking-config'
$maps = Join-Path $Out 'map-cache'
New-Item -ItemType Directory -Force -Path $maps | Out-Null
$env:VIKING_MAPS = $maps

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class Win {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int ht, bool repaint);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
  public static void Click(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(150);
    mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(80);
    mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
  }
  public static void RightClick(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(150);
    mouse_event(0x0008, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(80);
    mouse_event(0x0010, 0, 0, 0, UIntPtr.Zero);
  }
}
'@
$shell = New-Object -ComObject WScript.Shell
$failed = $false

function Save-Screenshot([string]$name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Left, $b.Top, 0, 0, $bmp.Size)
  $bmp.Save((Join-Path $Out $name), [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Write-Host "Screenshot: $name"
}

function Start-Viking([string]$tag, [string[]]$arguments) {
  $p = Start-Process -FilePath $exe -ArgumentList $arguments -PassThru `
         -WorkingDirectory (Split-Path $exe) `
         -RedirectStandardOutput (Join-Path $Out "$tag-stdout.txt") `
         -RedirectStandardError (Join-Path $Out "$tag-stderr.txt")
  $null = $p.Handle   # needed so ExitCode is available later
  return $p
}

# Bring Viking's main window to the front at a fixed place and size,
# so clicks can use fixed offsets. Returns the window rectangle.
function Place-Window($p) {
  for ($i = 0; $i -lt 20 -and $p.MainWindowHandle -eq 0; $i++) { Start-Sleep -Milliseconds 500; $p.Refresh() }
  $h = $p.MainWindowHandle
  [Win]::MoveWindow($h, 0, 0, 1000, 720, $true) | Out-Null
  [Win]::SetForegroundWindow($h) | Out-Null
  Start-Sleep -Seconds 1
  $r = New-Object Win+RECT
  [Win]::GetWindowRect($h, [ref]$r) | Out-Null
  return $r
}

function Stop-Viking($p, [string]$tag) {
  if ($p.HasExited) {
    Write-Host "::error::Viking stopped early ($tag, exit code $($p.ExitCode))"
    $script:failed = $true
  } else {
    Stop-Process -Id $p.Id -Force
    Start-Sleep -Seconds 2
  }
}

# 1. --version
$p = Start-Viking 'version' @('--version')
if (-not $p.WaitForExit(60000)) {
  Save-Screenshot 'version-hang.png'
  Stop-Process -Id $p.Id -Force
  throw 'viking.exe --version did not finish within 60 s (a missing DLL usually shows an error box)'
}
Write-Host "--version exit code: $($p.ExitCode)"
Get-Content (Join-Path $Out 'version-stdout.txt') -ErrorAction SilentlyContinue
if ($p.ExitCode -ne 0) { Write-Host "::error::viking.exe --version failed with exit code $($p.ExitCode)"; $failed = $true }

# 2. First start: answer Yes, then let it download map tiles
$p = Start-Viking 'first-run' @('-c', "`"$config`"", '--debug')
Start-Sleep -Seconds 8
Save-Screenshot 'first-run-question.png'
$shell.AppActivate($p.Id) | Out-Null
Start-Sleep -Milliseconds 500
$shell.SendKeys('{ENTER}')
Start-Sleep -Seconds 30
Save-Screenshot 'map.png'
Stop-Viking $p 'first run'
$tiles = @(Get-ChildItem -Path $maps -Recurse -File -ErrorAction SilentlyContinue)
Write-Host "Map tiles downloaded: $($tiles.Count)"
Write-Host '--- lines about downloads (first-run stderr):'
Get-Content (Join-Path $Out 'first-run-stderr.txt') -ErrorAction SilentlyContinue |
  Select-String -Pattern 'curl|download|http|ssl|certif' | Select-Object -First 30
if ($tiles.Count -eq 0) { Write-Host '::warning::No map tiles were downloaded' }

# From here on Viking must not see a first run, and files are opened
# without options: with options, Viking 1.11 on Windows takes the option
# words for file names (argv is replaced by g_win32_get_command_line()
# after option parsing). Viking uses %HOME%\.viking if it exists.
$env:HOME = Join-Path $Out 'home'
New-Item -ItemType Directory -Force -Path (Join-Path $env:HOME '.viking') | Out-Null

# 3. Waypoint symbol sample
$p = Start-Viking 'symbols' @("`"$(Join-Path $tests 'WaypointSymbols.vik')`"")
Start-Sleep -Seconds 12
Place-Window $p | Out-Null
Start-Sleep -Seconds 3
Save-Screenshot 'symbols.png'
Stop-Viking $p 'symbols'

# 4. test-999.vik: add a waypoint and look at the suggested name
$p = Start-Viking 'test-999' @("`"$(Join-Path $tests 'test-999.vik')`"")
Start-Sleep -Seconds 10
$r = Place-Window $p
Save-Screenshot 'test-999-opened.png'
# Click "Top Layer" in the layers panel, then Down arrow to "Test 999"
[Win]::Click($r.Left + 70, $r.Top + 164)
Start-Sleep -Seconds 1
$shell.SendKeys('{DOWN}')
Start-Sleep -Seconds 1
Save-Screenshot 'test-999-layer-selected.png'
$shell.SendKeys('^+w')            # Ctrl+Shift+W: Create Waypoint tool
Start-Sleep -Seconds 1
[Win]::Click($r.Left + 700, $r.Top + 300)   # click on the map
Start-Sleep -Seconds 4
Save-Screenshot 'new-waypoint-dialog.png'
$shell.SendKeys('{ESC}')
Stop-Viking $p 'test-999'

# 5. Folder menu: right-click the Tracks folder repeatedly, then copy the layer (Ctrl+C) and again.
# Runs under gdb, so a crash gives a backtrace. First viking-nofix.exe (upstream
# clipboard.c, for comparison), then viking-debug.exe (with the fix).
# Only a crash of the fixed version fails the test.
function Log([string]$m) { Write-Host ("[{0,5:N1}s] {1}" -f ((Get-Date) - $script:t0).TotalSeconds, $m) }
Get-ChildItem (Join-Path (Split-Path $exe) 'symbols') -ErrorAction SilentlyContinue | Copy-Item -Destination (Split-Path $exe)
function Test-FolderMenu([string]$name) {
$dbgexe = Join-Path (Split-Path $exe) "$name.exe"
Write-Host "=== Folder menu test: $name ==="
$gdb = 'C:\msys64\mingw64\bin\gdb.exe'
$script:t0 = Get-Date
if ((Test-Path $gdb) -and (Test-Path $dbgexe)) {
  $g = Start-Process -FilePath $gdb -PassThru -WorkingDirectory (Split-Path $exe) `
         -ArgumentList @('-batch', '-ex', '"set pagination off"', '-ex', 'run', '-ex', '"bt full 25"', '-ex', '"info registers rip"',
                         '-ex', '"info sharedlibrary"', '--args', "`"$dbgexe`"", "`"$(Join-Path $tests 'test-tracks.vik')`"") `
         -RedirectStandardOutput (Join-Path $Out "gdb-$name-stdout.txt") -RedirectStandardError (Join-Path $Out "gdb-$name-stderr.txt")
  $p = $null
  for ($i = 0; $i -lt 40 -and -not $p; $i++) { Start-Sleep -Milliseconds 500; $p = Get-Process -Name $name -ErrorAction SilentlyContinue | Select-Object -First 1 }
  Log "under gdb: $name pid $($p.Id)"
} else {
  Write-Host '::warning::gdb or viking-debug.exe missing, running viking.exe without gdb'
  $g = $null
  $p = Start-Viking 'folder-menu' @("`"$(Join-Path $tests 'test-tracks.vik')`"")
}
Start-Sleep -Seconds 10
$r = Place-Window $p
[Win]::Click($r.Left + 70, $r.Top + 164)   # "Top Layer"
Start-Sleep -Seconds 1
$shell.SendKeys('{DOWN}')         # "Test 999"
Start-Sleep -Milliseconds 500
$shell.SendKeys('+{RIGHT}')       # expand the layer
Start-Sleep -Milliseconds 500
$shell.SendKeys('{DOWN}')         # its first folder: Tracks
Start-Sleep -Seconds 1
Save-Screenshot "folder-menu-$name-selected.png"
# Something from another program on the clipboard, as on a normal PC
Set-Clipboard -Value "text from another program"
Start-Sleep -Milliseconds 500
Log "folder selected, exited=$($p.HasExited)"
for ($round = 1; $round -le 2 -and -not $p.HasExited; $round++) {
  if ($round -eq 2) {
    # Put Viking data on the clipboard: copy the layer, back to the folder
    $shell.SendKeys('{UP}'); Start-Sleep -Milliseconds 500
    $shell.SendKeys('^c');   Start-Sleep -Seconds 2
    Log "round 2: layer copied, exited=$($p.HasExited)"
    $shell.SendKeys('{DOWN}'); Start-Sleep -Seconds 1
  }
  for ($i = 1; $i -le 4 -and -not $p.HasExited; $i++) {
    # Open the folder's menu: right mouse button on the Tracks row (3rd row), last try Shift+F10
    if ($i -le 3) { [Win]::RightClick($r.Left + 100, $r.Top + 208) } else { $shell.SendKeys('+{F10}') }
    Start-Sleep -Seconds 1
    Log "round $round try ${i}: menu key sent, exited=$($p.HasExited)"
    Start-Sleep -Seconds 5
    if ($i -eq 1 -and -not $p.HasExited) { Save-Screenshot "folder-menu-$name-round$round.png" }
    Log "round $round try ${i}: after 6 s, exited=$($p.HasExited)"
    $shell.SendKeys('{ESC}')
    Start-Sleep -Seconds 1
  }
}
Start-Sleep -Seconds 5
if ($p.HasExited) {
  Write-Host "::error::$name stopped (folder menu test)"
  if ($name -eq 'viking-debug') { $script:failed = $true }
} else {
  Log 'Folder menu: Viking still running.'
  Stop-Process -Id $p.Id -Force
}
if ($g) {
  $g.WaitForExit(60000) | Out-Null
  Write-Host "--- gdb output ($name):"
  Get-Content (Join-Path $Out "gdb-$name-stdout.txt"), (Join-Path $Out "gdb-$name-stderr.txt") -ErrorAction SilentlyContinue |
    Where-Object { $_ -notmatch '^\[(New|Thread) Thread' -and $_ -notmatch '^0x[0-9a-f]+ +0x[0-9a-f]+ +Yes' } | Select-Object -First 150
}
}
# viking-origgtk: the fixed Viking with openSUSE's original (unpatched) libgdk-3-0.dll,
# in a copy of the folder, to show what the GTK patch changes
$origDll = Join-Path (Split-Path $exe) 'orig-gtk\libgdk-3-0.dll'
if (Test-Path $origDll) {
  $mainExe = $exe
  $origDir = (Split-Path $exe) + '-origgtk'
  Copy-Item -Recurse -Force (Split-Path $exe) $origDir
  Copy-Item -Force $origDll (Join-Path $origDir 'libgdk-3-0.dll')
  $exe = Join-Path $origDir 'viking.exe'
  Test-FolderMenu 'viking-origgtk'
  $exe = $mainExe
} else { Write-Host '::warning::original libgdk-3-0.dll not found, skipping the before/after test' }
Test-FolderMenu 'viking-nofix'
Test-FolderMenu 'viking-debug'

# 6. Print the screenshots into the log as base64 JPEG
$codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
$params = New-Object System.Drawing.Imaging.EncoderParameters 1
$params.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality, [long]85)
foreach ($png in Get-ChildItem -Path $Out -Filter *.png) {
  $img = [System.Drawing.Image]::FromFile($png.FullName)
  $jpg = [System.IO.Path]::ChangeExtension($png.FullName, '.jpg')
  $img.Save($jpg, $codec, $params); $img.Dispose()
  $b64 = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($jpg), 'InsertLineBreaks')
  Write-Host "===BEGIN $([System.IO.Path]::GetFileName($jpg))==="
  Write-Host $b64
  Write-Host '===END==='
}
foreach ($tag in 'symbols', 'test-999', 'folder-menu') {
  Get-Content (Join-Path $Out "$tag-stderr.txt") -ErrorAction SilentlyContinue |
    Select-String -Pattern 'could not|error|critical' | Select-Object -First 10
}
Remove-Item -Recurse -Force $maps, $config, $env:HOME -ErrorAction SilentlyContinue

if ($failed) { exit 1 }
Write-Host 'Smoke test passed.'
