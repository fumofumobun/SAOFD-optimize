param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('cpu', 'full')]
    [string]$Variant,
    [switch]$IncludeNet30Hz
)

$ErrorActionPreference = 'Stop'

$root      = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$snipDir   = Join-Path $root "snippets\$Variant"
$netDir    = Join-Path $root 'snippets\net_30hz'
$cfgDir    = Join-Path $env:LOCALAPPDATA 'SAOFD\Saved\Config\Windows'
$marker    = Join-Path $root 'backup\ini_installed.txt'

function Stop-WithError([string]$Message) {
    Write-Host ''
    Write-Host "[ERROR] $Message" -ForegroundColor Red
    exit 1
}

if (Get-Process -Name 'SAOFD*' -ErrorAction SilentlyContinue) {
    Stop-WithError 'SAOFD is currently running. Please close the game completely and try again.'
}

if (-not (Test-Path -LiteralPath $cfgDir)) {
    Stop-WithError "Config directory not found: $cfgDir`nLaunch SAOFD once, exit the game, then re-run this script."
}

$enginePath = Join-Path $cfgDir 'Engine.ini'
if (-not (Test-Path -LiteralPath $enginePath)) {
    Stop-WithError "Engine.ini not found in $cfgDir`nLaunch SAOFD once, exit the game, then re-run this script."
}

$targets = @('Engine.ini', 'Game.ini', 'Input.ini')
foreach ($t in $targets) {
    $tp = Join-Path $cfgDir $t
    if (-not (Test-Path -LiteralPath $tp)) {
        [IO.File]::WriteAllText($tp, "`r`n", (New-Object System.Text.UTF8Encoding($false)))
    }
}

# Create true original backup (only if not already backed up) + timestamped snapshot
$backupRoot = Join-Path $root 'backup'
$origDir    = Join-Path $backupRoot 'ini_original'
$stamp      = Get-Date -Format 'yyyyMMdd-HHmmss'
$snapDir    = Join-Path $backupRoot "ini_$stamp"

New-Item -ItemType Directory -Force -Path $snapDir | Out-Null
foreach ($t in $targets) {
    Copy-Item -LiteralPath (Join-Path $cfgDir $t) -Destination (Join-Path $snapDir $t) -Force
}

if (-not (Test-Path -LiteralPath $origDir)) {
    New-Item -ItemType Directory -Force -Path $origDir | Out-Null
    foreach ($t in $targets) {
        Copy-Item -LiteralPath (Join-Path $cfgDir $t) -Destination (Join-Path $origDir $t) -Force
    }
    Write-Host "[Backup] Saved original INI files to: $origDir" -ForegroundColor Cyan
} else {
    Write-Host "[Backup] Original backup preserved. Snapshot saved to: $snapDir" -ForegroundColor Cyan
}

function Read-IniFile([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $enc  = New-Object System.Text.UTF8Encoding($true)
        $text = [Text.Encoding]::UTF8.GetString($bytes, 3, $bytes.Length - 3)
    } elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
        $enc  = New-Object System.Text.UnicodeEncoding($false, $true)
        $text = [Text.Encoding]::Unicode.GetString($bytes, 2, $bytes.Length - 2)
    } else {
        $enc  = New-Object System.Text.UTF8Encoding($false)
        $text = [Text.Encoding]::UTF8.GetString($bytes)
    }
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($l in ($text -split "`r?`n")) { $lines.Add($l) }
    return @{ Lines = $lines; Encoding = $enc; NewLine = $nl }
}

function Get-IniKey([string]$Line) {
    $trimmed = $Line.Trim()
    if ($trimmed.StartsWith(';') -or $trimmed.StartsWith('#')) { return $null }
    $idx = $Line.IndexOf('=')
    if ($idx -lt 0) { return $null }
    return $Line.Substring(0, $idx).Trim()
}

function Read-SnippetFile([string]$Path) {
    $sections = New-Object System.Collections.Generic.List[object]
    $cur = $null
    foreach ($raw in [IO.File]::ReadAllLines($Path)) {
        $l = $raw.Trim()
        if ($l -eq '' -or $l.StartsWith(';') -or $l.StartsWith('#')) { continue }
        if ($l.StartsWith('[') -and $l.EndsWith(']')) {
            $cur = @{ Header = $l; Items = New-Object System.Collections.Generic.List[object] }
            $sections.Add($cur)
            continue
        }
        if ($null -eq $cur -or -not $l.Contains('=')) { continue }
        $key = Get-IniKey $l
        if ($null -ne $key) {
            $cur.Items.Add(@{ Key = $key; Line = $l })
        }
    }
    return $sections
}

function Merge-Snippet([string]$TargetFile, [string[]]$SnippetPaths) {
    $ini   = Read-IniFile $TargetFile
    $lines = $ini.Lines
    $log   = New-Object System.Collections.Generic.List[string]

    foreach ($sp in $SnippetPaths) {
        if (-not (Test-Path -LiteralPath $sp)) { continue }
        foreach ($sec in (Read-SnippetFile $sp)) {
            $start = -1
            for ($i = 0; $i -lt $lines.Count; $i++) {
                if ($lines[$i].Trim() -ieq $sec.Header) { $start = $i; break }
            }
            if ($start -lt 0) {
                if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -ne '') { $lines.Add('') }
                $lines.Add($sec.Header)
                foreach ($it in $sec.Items) {
                    $lines.Add($it.Line)
                    $log.Add("  + $($it.Line)")
                }
                $lines.Add('')
                continue
            }

            foreach ($it in $sec.Items) {
                $end = $lines.Count
                for ($i = $start + 1; $i -lt $lines.Count; $i++) {
                    if ($lines[$i].TrimStart().StartsWith('[')) { $end = $i; break }
                }
                $found = -1
                for ($i = $start + 1; $i -lt $end; $i++) {
                    if ((Get-IniKey $lines[$i]) -ieq $it.Key) { $found = $i; break }
                }
                if ($found -ge 0) {
                    if ($lines[$found].Trim() -ne $it.Line) {
                        $log.Add("  ~ $($lines[$found].Trim())  ->  $($it.Line)")
                        $lines[$found] = $it.Line
                    }
                } else {
                    $ins = $start + 1
                    for ($i = $start + 1; $i -lt $end; $i++) {
                        if ($lines[$i].Trim() -ne '') { $ins = $i + 1 }
                    }
                    $lines.Insert($ins, $it.Line)
                    $log.Add("  + $($it.Line)")
                }
            }
        }
    }

    $name = Split-Path -Leaf $TargetFile
    if ($log.Count -gt 0) {
        [IO.File]::WriteAllText($TargetFile, ($lines -join $ini.NewLine), $ini.Encoding)
        Write-Host "${name}: $($log.Count) line(s) updated" -ForegroundColor Green
        $log | ForEach-Object { Write-Host $_ }
    } else {
        Write-Host "${name}: already up to date" -ForegroundColor DarkGray
    }
    return $log.Count
}

Write-Host ''
Write-Host "Applying INI preset: [$Variant] (Net30Hz: $IncludeNet30Hz)" -ForegroundColor Yellow

$engineSnips = @((Join-Path $snipDir 'Engine.ini.snippet'))
$gameSnips   = @()
$inputSnips  = @((Join-Path $snipDir 'Input.ini.snippet'))

if ($IncludeNet30Hz) {
    $engineSnips += (Join-Path $netDir 'Engine.ini.snippet')
    $gameSnips   += (Join-Path $netDir 'Game.ini.snippet')
}

$total = 0
$total += Merge-Snippet (Join-Path $cfgDir 'Engine.ini') $engineSnips
if ($gameSnips.Count -gt 0) {
    $total += Merge-Snippet (Join-Path $cfgDir 'Game.ini') $gameSnips
}
$total += Merge-Snippet (Join-Path $cfgDir 'Input.ini') $inputSnips

$stateText = "variant=$Variant`r`nnet30hz=$IncludeNet30Hz`r`ntimestamp=$stamp"
[IO.File]::WriteAllText($marker, $stateText, (New-Object System.Text.UTF8Encoding($false)))

Write-Host ''
Write-Host "Done! Applied [$Variant] preset ($total line(s) changed)." -ForegroundColor Green
Write-Host 'To restore your original INI files, run 1_Uninstall_INI.bat.' -ForegroundColor Cyan
