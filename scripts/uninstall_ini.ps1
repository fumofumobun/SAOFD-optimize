$ErrorActionPreference = 'Stop'

$root       = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$cfgDir     = Join-Path $env:LOCALAPPDATA 'SAOFD\Saved\Config\Windows'
$backupRoot = Join-Path $root 'backup'
$origDir    = Join-Path $backupRoot 'ini_original'
$marker     = Join-Path $backupRoot 'ini_installed.txt'

if (Get-Process -Name 'SAOFD*' -ErrorAction SilentlyContinue) {
    Write-Host '[ERROR] SAOFD is currently running. Please close the game completely and try again.' -ForegroundColor Red
    exit 1
}

$restoreDir = $null
if (Test-Path -LiteralPath $origDir) {
    $restoreDir = $origDir
} else {
    $latest = Get-ChildItem -LiteralPath $backupRoot -Directory -Filter 'ini_*' -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1
    if ($null -ne $latest) { $restoreDir = $latest.FullName }
}

if ($null -eq $restoreDir) {
    Write-Host "[ERROR] No INI backup found under: $backupRoot" -ForegroundColor Red
    exit 1
}

foreach ($f in (Get-ChildItem -LiteralPath $restoreDir -File)) {
    Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $cfgDir $f.Name) -Force
    Write-Host "Restored: $($f.Name)" -ForegroundColor Green
}

Remove-Item -LiteralPath $marker -ErrorAction SilentlyContinue

Write-Host ''
Write-Host "Restored original INI files from: $restoreDir" -ForegroundColor Cyan
