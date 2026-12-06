#requires -Version 5.1
<#
  cordis-patch-restore - put the profile patch back to the known-good snapshot.

  This is the blunt counterpart of guard-cordis-patch.ps1: instead of merging,
  it copies the snapshot over the live file (after backing it up). Use it when
  you want the exact state captured in the snapshot and do not care about
  settings the shell changed since then.

  Usage
  -----
    -Check              report only; exit 0 = identical, 2 = drifted
    (no switch)         back up the current file, then copy the snapshot over it
    -Profile <name>     which profile under ~/.dsh/profiles to restore (default: desktop)

  The profile patch is hot-reloaded by long-lived DSH surfaces, so a restore
  normally takes effect without restarting the app.
#>
[CmdletBinding()]
param(
    [switch]$Check,
    [string]$Profile = "desktop",
    [string]$ProfileDir = ""
)

$ErrorActionPreference = "Stop"

if (-not $ProfileDir) {
    $ProfileDir = Join-Path $env:USERPROFILE ".dsh\profiles\$Profile"
}
$patchPath = Join-Path $ProfileDir "cordis.patch.yml"
$knownPath = Join-Path $PSScriptRoot "cordis.patch.yml.known-good"

if (-not (Test-Path -LiteralPath $knownPath)) {
    Write-Host "MISSING snapshot: $knownPath" -ForegroundColor Red
    Write-Host "Generate it once with:  .\guard-cordis-patch.ps1 -RefreshSnapshot" -ForegroundColor Yellow
    exit 3
}
if (-not (Test-Path -LiteralPath $ProfileDir)) {
    Write-Host "MISSING profile dir: $ProfileDir" -ForegroundColor Red
    exit 3
}

$knownHash = (Get-FileHash -LiteralPath $knownPath -Algorithm SHA256).Hash
$knownLen = (Get-Item -LiteralPath $knownPath).Length

if (-not (Test-Path -LiteralPath $patchPath)) {
    Write-Host "patch file absent - creating from snapshot" -ForegroundColor Yellow
    Copy-Item -LiteralPath $knownPath -Destination $patchPath -Force
    Write-Host "RESTORED ($knownLen bytes, $($knownHash.Substring(0,8)))" -ForegroundColor Green
    exit 1
}

$curHash = (Get-FileHash -LiteralPath $patchPath -Algorithm SHA256).Hash
$curLen = (Get-Item -LiteralPath $patchPath).Length

if ($curHash -eq $knownHash) {
    Write-Host "OK: patch matches snapshot ($curLen bytes, $($curHash.Substring(0,8)))"
    exit 0
}

Write-Host "DRIFT: current $curLen bytes / $($curHash.Substring(0,8))  vs  snapshot $knownLen bytes / $($knownHash.Substring(0,8))" -ForegroundColor Yellow
if ($Check) {
    Write-Host "run without -Check to back up the current file and restore the snapshot" -ForegroundColor Yellow
    exit 2
}

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$backup = Join-Path $ProfileDir ("cordis.patch.yml.bak-restore-" + $stamp)
Copy-Item -LiteralPath $patchPath -Destination $backup -Force
Copy-Item -LiteralPath $knownPath -Destination $patchPath -Force
Write-Host "backed up current -> $backup"
Write-Host "RESTORED ($knownLen bytes, $($knownHash.Substring(0,8)))" -ForegroundColor Green
exit 1
