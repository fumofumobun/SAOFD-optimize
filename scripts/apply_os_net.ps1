#Requires -RunAsAdministrator
$ErrorActionPreference = 'Continue'

$root       = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$backupRoot = Join-Path $root 'backup'
$statePath  = Join-Path $backupRoot 'os_state.json'

New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null

Write-Host '======================================================' -ForegroundColor Cyan
Write-Host ' SAOFD Optimizer - Universal OS / CPU / Network Setup' -ForegroundColor Cyan
Write-Host '======================================================' -ForegroundColor Cyan
Write-Host ''

function Get-GuidFromText([string]$Text) {
    $m = [regex]::Match($Text, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
    if ($m.Success) { return $m.Value.ToLowerInvariant() }
    return $null
}

function Get-RegValueSafe([string]$Path, [string]$Name) {
    try {
        $item = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop
        return $item.$Name
    } catch {
        return $null
    }
}

function Find-SaofdInstallPath {
    $steamRoots = New-Object System.Collections.Generic.List[string]
    foreach ($reg in @(
        @{ Path = 'HKCU:\Software\Valve\Steam'; Name = 'SteamPath' },
        @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam'; Name = 'InstallPath' },
        @{ Path = 'HKLM:\SOFTWARE\Valve\Steam'; Name = 'InstallPath' }
    )) {
        $val = Get-RegValueSafe $reg.Path $reg.Name
        if ($val -and (Test-Path -LiteralPath $val)) {
            $norm = ($val -replace '/', '\').TrimEnd('\')
            if (-not $steamRoots.Contains($norm)) { $steamRoots.Add($norm) }
        }
    }

    $libraries = New-Object System.Collections.Generic.List[string]
    foreach ($sr in $steamRoots) {
        if (-not $libraries.Contains($sr)) { $libraries.Add($sr) }
        $vdf = Join-Path $sr 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($line in (Get-Content -LiteralPath $vdf -ErrorAction SilentlyContinue)) {
                if ($line -match '"path"\s+"([^"]+)"') {
                    $lib = ($matches[1] -replace '\\\\', '\').TrimEnd('\')
                    if ((Test-Path -LiteralPath $lib) -and (-not $libraries.Contains($lib))) {
                        $libraries.Add($lib)
                    }
                }
            }
        }
    }

    foreach ($lib in $libraries) {
        $candidate = Join-Path $lib 'steamapps\common\SWORD ART ONLINE Fractured Daydream'
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return $null
}

function Get-PrimaryWiredNic {
    $wired = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object {
        $_.Status -eq 'Up' -and
        $_.PhysicalMediaType -like '*802.3*' -and
        $_.InterfaceDescription -notmatch 'Virtual|Hyper-V|VMware|VirtualBox|VPN|TAP-|TUN|WireGuard|Tailscale|ZeroTier|Loopback|Bluetooth|Npcap'
    }
    if (-not $wired) { return $null }

    $defRoute = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
        Sort-Object RouteMetric, InterfaceMetric | Select-Object -First 1
    if ($defRoute) {
        $match = $wired | Where-Object { $_.ifIndex -eq $defRoute.ifIndex } | Select-Object -First 1
        if ($match) { return $match }
    }
    return ($wired | Select-Object -First 1)
}

# Build backup state ONLY if not already present (preserves true original system state)
$saveNewBackup = -not (Test-Path -LiteralPath $statePath)
$state = [ordered]@{
    timestamp          = (Get-Date -Format 'o')
    powerPlanGuid      = $null
    createdPowerPlan   = $null
    mmcss              = [ordered]@{}
    ifeoCpuPriority    = $null
    ifeoExisted        = $false
    nicName            = $null
    nicGuid            = $null
    nicProperties      = [ordered]@{}
    defenderExclusions = @()
}

if (-not $saveNewBackup) {
    Write-Host "[Backup] Preserving existing pre-optimization backup: $statePath" -ForegroundColor DarkCyan
}

# ------------------------------------------------------------------
# [1/5] Power Plan -> High Performance
# ------------------------------------------------------------------
Write-Host '[1/5] Configuring Windows Power Plan...' -ForegroundColor Yellow
$activeOut = (powercfg /getactivescheme 2>&1) -join "`n"
$origGuid  = Get-GuidFromText $activeOut
$state.powerPlanGuid = $origGuid

$highPerfGuid = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$listOut = (powercfg /list 2>&1) -join "`n"

if ($listOut -match $highPerfGuid) {
    powercfg /setactive $highPerfGuid | Out-Null
    Write-Host "  Switched to High Performance ($highPerfGuid)." -ForegroundColor Green
} else {
    $dupOut  = (powercfg /duplicatescheme $highPerfGuid 2>&1) -join "`n"
    $newGuid = Get-GuidFromText $dupOut
    if ($newGuid) {
        powercfg /setactive $newGuid | Out-Null
        $state.createdPowerPlan = $newGuid
        Write-Host "  Created and activated High Performance plan ($newGuid)." -ForegroundColor Green
    } else {
        Write-Host '  High Performance scheme unavailable (Modern Standby). Tuning boost on current AC plan...' -ForegroundColor DarkYellow
        powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR be337238-0d82-4146-a960-4f3749d470c7 2 2>$null | Out-Null
        powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR 45bcc044-d885-43e2-8605-ee0ec6e96b59 100 2>$null | Out-Null
        powercfg /setactive SCHEME_CURRENT 2>$null | Out-Null
    }
}

# ------------------------------------------------------------------
# [2/5] MMCSS (Disable network throttling during audio + Games scheduling)
# ------------------------------------------------------------------
Write-Host '[2/5] Optimizing MMCSS (NetworkThrottlingIndex, SystemResponsiveness, Games)...' -ForegroundColor Yellow
$mmProfile = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
$mmGames   = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'

$state.mmcss['NetworkThrottlingIndex'] = Get-RegValueSafe $mmProfile 'NetworkThrottlingIndex'
$state.mmcss['SystemResponsiveness']   = Get-RegValueSafe $mmProfile 'SystemResponsiveness'
$state.mmcss['Games_Priority']         = Get-RegValueSafe $mmGames 'Priority'
$state.mmcss['Games_GPUPriority']      = Get-RegValueSafe $mmGames 'GPU Priority'
$state.mmcss['Games_Scheduling']       = Get-RegValueSafe $mmGames 'Scheduling Category'
$state.mmcss['Games_SFIO']             = Get-RegValueSafe $mmGames 'SFIO Priority'

reg.exe add 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' /v NetworkThrottlingIndex /t REG_DWORD /d 0xffffffff /f | Out-Null
reg.exe add 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' /v SystemResponsiveness /t REG_DWORD /d 10 /f | Out-Null
reg.exe add 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games' /v Priority /t REG_DWORD /d 6 /f | Out-Null
reg.exe add 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games' /v 'GPU Priority' /t REG_DWORD /d 8 /f | Out-Null
reg.exe add 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games' /v 'Scheduling Category' /t REG_SZ /d High /f | Out-Null
reg.exe add 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games' /v 'SFIO Priority' /t REG_SZ /d High /f | Out-Null
Write-Host '  MMCSS updated.' -ForegroundColor Green

# ------------------------------------------------------------------
# [3/5] SAOFD.exe CPU Priority = High via IFEO (100% EAC-safe)
# ------------------------------------------------------------------
Write-Host '[3/5] Setting SAOFD.exe startup CPU priority to High (IFEO PerfOptions)...' -ForegroundColor Yellow
$ifeoPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SAOFD.exe\PerfOptions'
if (Test-Path -LiteralPath $ifeoPath) {
    $state.ifeoExisted     = $true
    $state.ifeoCpuPriority = Get-RegValueSafe $ifeoPath 'CpuPriorityClass'
}
reg.exe add 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SAOFD.exe\PerfOptions' /v CpuPriorityClass /t REG_DWORD /d 3 /f | Out-Null
Write-Host '  IFEO CpuPriorityClass=3 (High) set.' -ForegroundColor Green

# ------------------------------------------------------------------
# [4/5] Wired Ethernet NIC Low-Jitter / CPU-Offload Tuning + QoS DSCP 46
# ------------------------------------------------------------------
Write-Host '[4/5] Tuning active wired Ethernet NIC & QoS DSCP 46...' -ForegroundColor Yellow
$nic = Get-PrimaryWiredNic
if ($nic) {
    Write-Host "  Target NIC: $($nic.Name) ($($nic.InterfaceDescription))"
    $state.nicName = $nic.Name
    $state.nicGuid = $nic.InterfaceGuid

    $existingProps = @{}
    foreach ($p in (Get-NetAdapterAdvancedProperty -Name $nic.Name -ErrorAction SilentlyContinue)) {
        if ($p.RegistryKeyword) { $existingProps[$p.RegistryKeyword] = $p }
    }

    $desiredZero = @(
        '*EEE', 'AdvancedEEE', 'EEELinkAdvertisement', 'EnableGreenEthernet',
        'GigaLite', 'PowerSavingMode', 'UltraLowPowerMode',
        '*InterruptModeration', '*FlowControl',
        '*LsoV2IPv4', '*LsoV2IPv6', '*RscIPv4', '*RscIPv6'
    )
    $desiredOffload = @(
        '*IPChecksumOffloadIPv4',
        '*TCPChecksumOffloadIPv4', '*TCPChecksumOffloadIPv6',
        '*UDPChecksumOffloadIPv4', '*UDPChecksumOffloadIPv6'
    )

    $changedNic = $false
    foreach ($kw in $desiredZero) {
        if ($existingProps.ContainsKey($kw)) {
            $cur = $existingProps[$kw]
            $state.nicProperties[$kw] = ($cur.RegistryValue | Select-Object -First 1)
            try {
                Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword $kw -RegistryValue 0 -NoRestart -ErrorAction Stop
                $changedNic = $true
            } catch {}
        }
    }

    foreach ($kw in $desiredOffload) {
        if ($existingProps.ContainsKey($kw)) {
            $cur = $existingProps[$kw]
            $state.nicProperties[$kw] = ($cur.RegistryValue | Select-Object -First 1)
            if ($null -eq $cur.ValidRegistryValues -or ($cur.ValidRegistryValues -contains '3')) {
                try {
                    Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword $kw -RegistryValue 3 -NoRestart -ErrorAction Stop
                    $changedNic = $true
                } catch {}
            }
        }
    }

    # Buffers: try safe low-jitter target, falling back if hardware max is lower (e.g. Realtek NetAdapterCx Tx max=128)
    foreach ($buf in @(
        @{ Key = '*ReceiveBuffers';  Candidates = @(512, 256) },
        @{ Key = '*TransmitBuffers'; Candidates = @(256, 128) }
    )) {
        $kw = $buf.Key
        if ($existingProps.ContainsKey($kw)) {
            $cur = $existingProps[$kw]
            $state.nicProperties[$kw] = ($cur.RegistryValue | Select-Object -First 1)
            foreach ($val in $buf.Candidates) {
                try {
                    Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword $kw -RegistryValue $val -NoRestart -ErrorAction Stop
                    $changedNic = $true
                    break
                } catch {}
            }
        }
    }

    if ($changedNic) {
        Write-Host '  Restarting NIC to apply settings (network will pause for 1-2 seconds)...'
        Restart-NetAdapter -Name $nic.Name -ErrorAction SilentlyContinue
        Write-Host '  NIC settings applied.' -ForegroundColor Green
    }
} else {
    Write-Host '  No active wired Ethernet adapter detected (Wi-Fi only?). Skipping NIC tuning.' -ForegroundColor DarkYellow
}

try {
    Remove-NetQosPolicy -Name 'SAOFD_UDP_DSCP46' -Confirm:$false -ErrorAction SilentlyContinue
    New-NetQosPolicy -Name 'SAOFD_UDP_DSCP46' -AppPathNameMatchCondition 'SAOFD.exe' -IPProtocolMatchCondition UDP -DSCPAction 46 -NetworkProfile All -ErrorAction Stop | Out-Null
    Write-Host '  QoS policy SAOFD_UDP_DSCP46 created.' -ForegroundColor Green
} catch {
    Write-Host "  QoS policy skipped: $_" -ForegroundColor DarkYellow
}

# ------------------------------------------------------------------
# [5/5] Windows Defender Exclusions (auto-detected Steam path + LocalAppData)
# ------------------------------------------------------------------
Write-Host '[5/5] Adding Windows Defender exclusions for SAOFD...' -ForegroundColor Yellow
$pathsToExclude = New-Object System.Collections.Generic.List[string]
$installDir = Find-SaofdInstallPath
if ($installDir) {
    $pathsToExclude.Add($installDir)
} else {
    Write-Host '  SAOFD Steam install folder was not auto-detected; adding LocalAppData only.' -ForegroundColor DarkYellow
}
$localDir = Join-Path $env:LOCALAPPDATA 'SAOFD'
if (Test-Path -LiteralPath $localDir) {
    $pathsToExclude.Add($localDir)
}

$existingExcl = @()
try { $existingExcl = (Get-MpPreference -ErrorAction Stop).ExclusionPath } catch {}

$addedExcl = New-Object System.Collections.Generic.List[string]
foreach ($p in $pathsToExclude) {
    if ($existingExcl -and ($existingExcl -contains $p)) {
        Write-Host "  Already excluded: $p" -ForegroundColor DarkGray
        continue
    }
    try {
        Add-MpPreference -ExclusionPath $p -ErrorAction Stop
        $addedExcl.Add($p)
        Write-Host "  Excluded: $p" -ForegroundColor Green
    } catch {
        Write-Host "  Defender exclusion skipped for $p (3rd-party AV or policy)." -ForegroundColor DarkYellow
    }
}
$state.defenderExclusions = @($addedExcl)

if ($saveNewBackup) {
    $json = $state | ConvertTo-Json -Depth 5
    [IO.File]::WriteAllText($statePath, $json, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host ''
    Write-Host "[Backup] Saved original OS/NIC state to: $statePath" -ForegroundColor Cyan
}

Write-Host ''
Write-Host 'All OS / CPU / Network optimizations applied!' -ForegroundColor Green
Write-Host 'Please reboot Windows once so MMCSS settings take full effect.' -ForegroundColor Yellow
Write-Host 'To restore your exact previous settings, run 2_Restore_OS_Network_Opt.bat.' -ForegroundColor Cyan
