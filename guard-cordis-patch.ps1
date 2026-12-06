#requires -Version 5.1
<#
  cordis-patch-guard - keep hand-written entries in the DSH desktop profile patch.

  Problem
  -------
  The DSH desktop shell rewrites the whole profile patch file when it persists
  one of its own UI settings:

      %USERPROFILE%\.dsh\profiles\<profile>\cordis.patch.yml

  That rewrite only keeps the entries the shell has forms for. Hand-written
  entries - extra MCP inserts, custom agent presets, extra ui-settings rows and
  anything else you added by hand - are dropped without warning.

  This script MERGES instead of overwriting: it keeps whatever the shell wrote
  (an intentional settings change survives) and appends only the custom entries
  that went missing, copied verbatim from the snapshot.

  How "custom" is decided
  -----------------------
  A top-level entry is treated as shell-managed when its key (id: or insert:) is
  one of the five the shell owns. Every other entry that exists in the snapshot
  is treated as custom and will be restored if it disappears. Nothing is ever
  added that is not already in the snapshot.

  Usage
  -----
    -Check              report only; exit 0 = all custom entries present, 2 = missing
    -Fix                append the missing entries (default when no switch given)
    -RefreshSnapshot    save the current live file as the new snapshot (refuses
                        when custom entries are missing - run -Fix first)
    -Profile <name>     which profile under ~/.dsh/profiles to guard (default: desktop)
    -CustomKeys <str[]> override the shell-managed list with explicit keys

  Log: guard.log next to this script.
#>
[CmdletBinding()]
param(
    [switch]$Check,
    [switch]$Fix,
    [switch]$RefreshSnapshot,
    [string]$Profile = "desktop",
    [string]$ProfileDir = "",
    [string[]]$CustomKeys = @()
)

$ErrorActionPreference = "Stop"

if (-not $ProfileDir) {
    $ProfileDir = Join-Path $env:USERPROFILE ".dsh\profiles\$Profile"
}
$patchPath = Join-Path $ProfileDir "cordis.patch.yml"
$snapPath = Join-Path $PSScriptRoot "cordis.patch.yml.known-good"
$logPath = Join-Path $PSScriptRoot "guard.log"

# Top-level entry keys the desktop shell rewrites from its own settings model.
# Anything else found in the snapshot is treated as a user entry worth keeping.
$shellManagedKeys = @(
    "ui-settings-account"
    "ui-chat"
    "ui-settings"
    "agent-preset-registry"
    "agent-default-model"
)

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-Log([string]$line) {
    $stamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    Add-Content -LiteralPath $logPath -Value ("$stamp $line") -Encoding UTF8
}

function Read-Text([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    return [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
}

# Split a top-level YAML sequence into one string per entry plus the comment header.
function Split-Patch([string]$text) {
    $result = @{
        Header = New-Object System.Collections.ArrayList
        Blocks = New-Object System.Collections.ArrayList
    }
    $current = $null
    foreach ($line in ($text -split "`r?`n")) {
        if ($line -match '^- ') {
            if ($null -ne $current) { [void]$result.Blocks.Add(($current -join "`n")) }
            $current = New-Object System.Collections.ArrayList
            [void]$current.Add($line)
        }
        elseif ($null -ne $current) {
            [void]$current.Add($line)
        }
        else {
            [void]$result.Header.Add($line)
        }
    }
    if ($null -ne $current) { [void]$result.Blocks.Add(($current -join "`n")) }
    return $result
}

# Entry keys of a block: both "id: x" and "insert: x" forms.
function Get-BlockKeys([string]$block) {
    $keys = @()
    foreach ($m in [regex]::Matches($block, '(?m)^\s*-?\s*(?:id|insert):\s*(\S+)')) {
        $keys += $m.Groups[1].Value.Trim('"', "'")
    }
    return $keys
}

# A block is custom when it has at least one key and none of its keys is shell-managed.
function Test-Custom([string]$block) {
    $keys = Get-BlockKeys $block
    if ($CustomKeys.Count -gt 0) {
        foreach ($k in $keys) {
            if ($CustomKeys -contains $k) { return $true }
        }
        return $false
    }
    if ($keys.Count -eq 0) { return $false }
    foreach ($k in $keys) {
        if ($shellManagedKeys -contains $k) { return $false }
    }
    return $true
}

if (-not (Test-Path -LiteralPath $snapPath)) {
    Write-Host "MISSING snapshot: $snapPath" -ForegroundColor Red
    Write-Host "Generate it once with:  .\guard-cordis-patch.ps1 -RefreshSnapshot" -ForegroundColor Yellow
    exit 3
}

if (-not (Test-Path -LiteralPath $patchPath)) {
    if ($Check) { Write-Host "DRIFT: patch file absent" -ForegroundColor Yellow; exit 2 }
    Copy-Item -LiteralPath $snapPath -Destination $patchPath -Force
    Write-Host "patch file was absent - copied snapshot" -ForegroundColor Green
    Write-Log "patch absent; copied snapshot"
    exit 1
}

$snap = Split-Patch (Read-Text $snapPath)
$live = Split-Patch (Read-Text $patchPath)

$presentKeys = @()
foreach ($block in $live.Blocks) { $presentKeys += (Get-BlockKeys $block) }

$missing = @()
foreach ($block in $snap.Blocks) {
    if (-not (Test-Custom $block)) { continue }
    $keys = Get-BlockKeys $block
    $found = $false
    foreach ($k in $keys) { if ($presentKeys -contains $k) { $found = $true } }
    if (-not $found) { $missing += $block }
}

$liveHash = (Get-FileHash -LiteralPath $patchPath -Algorithm SHA256).Hash
$snapHash = (Get-FileHash -LiteralPath $snapPath -Algorithm SHA256).Hash

if ($RefreshSnapshot) {
    if ($missing.Count -gt 0) {
        $missNames = @()
        foreach ($block in $missing) { $missNames += ((Get-BlockKeys $block) -join ",") }
        Write-Host ("REFUSE: live patch is missing " + ($missNames -join ' | ') + " - run -Fix first, then refresh") -ForegroundColor Red
        exit 4
    }
    if ($liveHash -eq $snapHash) {
        Write-Host "snapshot already current ($($live.Blocks.Count) entries, $($liveHash.Substring(0,8)))"
        exit 0
    }
    Copy-Item -LiteralPath $patchPath -Destination $snapPath -Force
    $newLen = (Get-Item -LiteralPath $snapPath).Length
    Write-Host "SNAPSHOT updated: $($live.Blocks.Count) entries, $newLen bytes, $($liveHash.Substring(0,8))" -ForegroundColor Green
    Write-Log ("snapshot refreshed " + $snapHash.Substring(0,8) + " -> " + $liveHash.Substring(0,8))
    exit 0
}

if ($missing.Count -eq 0) {
    Write-Host "OK: all custom entries present ($($live.Blocks.Count) top-level entries)"
    exit 0
}

$names = @()
foreach ($block in $missing) { $names += ((Get-BlockKeys $block) -join ",") }
Write-Host "DRIFT: missing custom entries -> $($names -join ' | ')" -ForegroundColor Yellow

if ($Check -or -not $Fix) {
    if (-not $Fix) { Write-Host "run with -Fix to append them" -ForegroundColor Yellow }
    exit 2
}

$out = New-Object System.Collections.ArrayList
foreach ($line in $live.Header) { [void]$out.Add($line) }
foreach ($block in $live.Blocks) { [void]$out.Add($block.TrimEnd()) }
foreach ($block in $missing) { [void]$out.Add($block.TrimEnd()) }
$newText = ($out -join "`n") + "`n"

$stamp = (Get-Date).ToString("yyyyMMdd-HHmmss")
$backup = Join-Path $ProfileDir ("cordis.patch.yml.bak-guard-" + $stamp)
Copy-Item -LiteralPath $patchPath -Destination $backup -Force

$tmp = Join-Path $ProfileDir "cordis.patch.yml.tmp-guard"
[System.IO.File]::WriteAllText($tmp, $newText, $utf8NoBom)
Move-Item -LiteralPath $tmp -Destination $patchPath -Force

Write-Host "MERGED: appended $($missing.Count) entr(y/ies); settings the shell wrote were kept" -ForegroundColor Green
Write-Host "backup: $backup"
Write-Log ("merged missing [" + ($names -join "; ") + "] backup=" + (Split-Path -Leaf $backup))
exit 1
