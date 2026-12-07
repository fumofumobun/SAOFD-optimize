#Requires -RunAsAdministrator
$ErrorActionPreference = 'Continue'

$root      = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$statePath = Join-Path $root 'backup\os_state.json'

Write-Host '======================================================' -ForegroundColor Cyan
Write-Host ' SAOFD Optimizer - Restore OS / CPU / Network State' -ForegroundColor Cyan
Write-Host '======================================================' -ForegroundColor Cyan
Write-Host ''

if (-not (Test-Path -LiteralPath $statePath)) {
    Write-Host "[ERROR] Backup file not found: $statePath" -ForegroundColor Red
    Write-Host 'Nothing to restore (or backup was deleted).' -ForegroundColor Yellow
    exit 1
}

$state = Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json

# [1/5] Power Plan
Write-Host '[1/5] Restoring Power Plan...' -ForegroundColor Yellow
if ($state.powerPlanGuid) {
    powercfg /setactive $state.powerPlanGuid 2>$null | Out-Null
    Write-Host "  Restored power plan: $($state.powerPlanGuid)" -ForegroundColor Green
}
if ($state.createdPowerPlan) {
    powercfg /delete $state.createdPowerPlan 2>$null | Out-Null
}

# [2/5] MMCSS
Write-Host '[2/5] Restoring MMCSS registry values...' -ForegroundColor Yellow
function Restore-RegVal([string]$RegPath, [string]$Name, [string]$Type, $Val) {
    if ($null -eq $Val) {
        reg.exe delete $RegPath /v $Name /f 2>$null | Out-Null
    } else {
        reg.exe add $RegPath /v $Name /t $Type /d "$Val" /f | Out-Null
    }
}

$mmProfile = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
$mmGames   = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'

Restore-RegVal $mmProfile 'NetworkThrottlingIndex' 'REG_DWORD' $state.mmcss.NetworkThrottlingIndex
Restore-RegVal $mmProfile 'SystemResponsiveness'   'REG_DWORD' $state.mmcss.SystemResponsiveness
Restore-RegVal $mmGames   'Priority'               'REG_DWORD' $state.mmcss.Games_Priority
Restore-RegVal $mmGames   'GPU Priority'           'REG_DWORD' $state.mmcss.Games_GPUPriority
Restore-RegVal $mmGames   'Scheduling Category'    'REG_SZ'    $state.mmcss.Games_Scheduling
Restore-RegVal $mmGames   'SFIO Priority'          'REG_SZ'    $state.mmcss.Games_SFIO
Write-Host '  MMCSS restored.' -ForegroundColor Green

# [3/5] IFEO
Write-Host '[3/5] Restoring SAOFD.exe IFEO CPU priority...' -ForegroundColor Yellow
if ($state.ifeoExisted -and $null -ne $state.ifeoCpuPriority) {
    reg.exe add 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SAOFD.exe\PerfOptions' /v CpuPriorityClass /t REG_DWORD /d "$($state.ifeoCpuPriority)" /f | Out-Null
} else {
    reg.exe delete 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SAOFD.exe' /f 2>$null | Out-Null
}
Write-Host '  IFEO restored.' -ForegroundColor Green

# [4/5] NIC & QoS
Write-Host '[4/5] Restoring NIC settings & removing QoS policy...' -ForegroundColor Yellow
$nic = $null
if ($state.nicGuid) {
    $nic = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceGuid -eq $state.nicGuid } | Select-Object -First 1
}
if (-not $nic -and $state.nicName) {
    $nic = Get-NetAdapter -Name $state.nicName -ErrorAction SilentlyContinue
}
if ($nic -and $state.nicProperties) {
    $propsObj = $state.nicProperties.PSObject.Properties
    $restoredAny = $false
    foreach ($p in $propsObj) {
        try {
            Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword $p.Name -RegistryValue "$($p.Value)" -NoRestart -ErrorAction Stop
            $restoredAny = $true
        } catch {}
    }
    if ($restoredAny) {
        Restart-NetAdapter -Name $nic.Name -ErrorAction SilentlyContinue
        Write-Host "  Restored NIC properties on: $($nic.Name)" -ForegroundColor Green
    }
}
Remove-NetQosPolicy -Name 'SAOFD_UDP_DSCP46' -Confirm:$false -ErrorAction SilentlyContinue
Write-Host '  QoS policy removed.' -ForegroundColor Green

# [5/5] Defender Exclusions
Write-Host '[5/5] Removing Defender exclusions added by this tool...' -ForegroundColor Yellow
if ($state.defenderExclusions) {
    foreach ($p in $state.defenderExclusions) {
        try {
            Remove-MpPreference -ExclusionPath $p -ErrorAction Stop
            Write-Host "  Removed exclusion: $p" -ForegroundColor Green
        } catch {}
    }
}

Remove-Item -LiteralPath $statePath -Force -ErrorAction SilentlyContinue

Write-Host ''
Write-Host 'Restore complete! Please reboot Windows for full effect.' -ForegroundColor Green
