# License: CC0
# Quick test of the portable folder on a real Windows machine:
#   1. viking.exe --version must finish with exit code 0. A missing or
#      mismatched DLL makes Windows stop the program before it runs.
#   2. Viking is started with each test file, kept open for a while,
#      and a screenshot is taken. It must still be running.
param(
  [Parameter(Mandatory = $true)][string]$Folder,
  [Parameter(Mandatory = $true)][string]$Out
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$exe = Join-Path (Resolve-Path $Folder) 'viking.exe'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

function Save-Screenshot([string]$name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Left, $b.Top, 0, 0, $bmp.Size)
  $bmp.Save((Join-Path $Out $name), [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Write-Host "Screenshot: $name ($($b.Width)x$($b.Height))"
}

function Start-Viking([string]$tag, [string[]]$arguments) {
  $p = Start-Process -FilePath $exe -ArgumentList $arguments -PassThru `
         -WorkingDirectory (Split-Path $exe) `
         -RedirectStandardOutput (Join-Path $Out "$tag-stdout.txt") `
         -RedirectStandardError (Join-Path $Out "$tag-stderr.txt")
  $null = $p.Handle   # needed so ExitCode is available later
  return $p
}

$failed = $false

# 1. --version
$p = Start-Viking 'version' @('--version')
if (-not $p.WaitForExit(60000)) {
  Save-Screenshot 'version-hang.png'
  Stop-Process -Id $p.Id -Force
  throw 'viking.exe --version did not finish within 60 s (a missing DLL usually shows an error box; see version-hang.png)'
}
Write-Host "--version exit code: $($p.ExitCode)"
Get-Content (Join-Path $Out 'version-stdout.txt'), (Join-Path $Out 'version-stderr.txt') -ErrorAction SilentlyContinue
if ($p.ExitCode -ne 0) { Write-Host "::error::viking.exe --version failed with exit code $($p.ExitCode)"; $failed = $true }

# 2. Start with each test file and take a screenshot
foreach ($t in @(@{tag = 'symbols'; file = 'WaypointSymbols.vik'; wait = 25},
                 @{tag = 'test-999'; file = 'test-999.vik'; wait = 15})) {
  $vik = Join-Path (Split-Path $exe) (Join-Path 'test-files' $t.file)
  $p = Start-Viking $t.tag @("`"$vik`"")
  Start-Sleep -Seconds $t.wait
  Save-Screenshot "$($t.tag).png"
  if ($p.HasExited) {
    Write-Host "::error::Viking stopped early with $($t.file) (exit code $($p.ExitCode))"
    $failed = $true
  } else {
    Write-Host "Viking is running with $($t.file)"
    Stop-Process -Id $p.Id -Force
    Start-Sleep -Seconds 2
  }
  Write-Host "--- stderr ($($t.tag)), first 40 lines:"
  Get-Content (Join-Path $Out "$($t.tag)-stderr.txt") -TotalCount 40 -ErrorAction SilentlyContinue
}

if ($failed) { exit 1 }
Write-Host 'Smoke test passed.'
