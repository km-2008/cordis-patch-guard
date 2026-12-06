#requires -Version 5.1
<#
  cordis-patch-watch - resident watcher for the DSH profile patch.

  Polls cordis.patch.yml (length + last-write time) once a second. When the
  desktop settings form rewrites it - dropping the custom entries - the watcher
  waits for the write to settle, then calls guard-cordis-patch.ps1 -Fix, which
  appends only the missing custom entries and keeps whatever the shell wrote.
  The profile patch is hot-reloaded, so a merge takes effect without restarting
  DSH.

  Start hidden:
    powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File watch-cordis-patch.ps1

  Stop: create an empty file watch-cordis-patch.stop next to this script.
#>
[CmdletBinding()]
param(
    [string]$Profile = "desktop",
    [string]$ProfileDir = "",
    [int]$DebounceSeconds = 4,
    [int]$PollMs = 1000
)

$ErrorActionPreference = "Continue"

if (-not $ProfileDir) {
    $ProfileDir = Join-Path $env:USERPROFILE ".dsh\profiles\$Profile"
}
$guard = Join-Path $PSScriptRoot "guard-cordis-patch.ps1"
$logPath = Join-Path $PSScriptRoot "guard.log"
$stopFile = Join-Path $PSScriptRoot "watch-cordis-patch.stop"
$patchPath = Join-Path $ProfileDir "cordis.patch.yml"

function Write-Log([string]$line) {
    Add-Content -LiteralPath $logPath -Value ((Get-Date).ToString("yyyy-MM-dd HH:mm:ss") + " [watch] " + $line) -Encoding UTF8
}

if (-not (Test-Path -LiteralPath $guard)) { exit 3 }
if (Test-Path -LiteralPath $stopFile) { Write-Log "stop marker present, not starting"; exit 0 }

function Get-Stamp {
    try {
        $f = Get-Item -LiteralPath $patchPath -ErrorAction Stop
        return "{0}|{1}" -f $f.Length, $f.LastWriteTimeUtc.Ticks
    }
    catch { return "missing" }
}

Write-Log "start pid=$PID profile=$ProfileDir"
$seen = Get-Stamp
$lastFix = [datetime]::MinValue

while (-not (Test-Path -LiteralPath $stopFile)) {
    Start-Sleep -Milliseconds $PollMs
    $now = Get-Stamp
    if ($now -eq $seen) { continue }
    $seen = $now
    Start-Sleep -Seconds $DebounceSeconds
    if ((Get-Stamp) -ne $now) { continue }
    if (((Get-Date) - $lastFix).TotalSeconds -lt 5) { continue }
    $lastFix = Get-Date
    try {
        $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $guard -Fix -ProfileDir $ProfileDir 2>&1
        $code = $LASTEXITCODE
        if ($code -eq 1) { Write-Log ("merged: " + (($out | Select-Object -First 1))) }
        elseif ($code -ne 0) { Write-Log ("guard exit=$code " + ($out -join " / ")) }
    }
    catch {
        Write-Log ("guard failed: " + $_.Exception.Message)
    }
    $seen = Get-Stamp
}

Write-Log "stop marker found, exiting"
