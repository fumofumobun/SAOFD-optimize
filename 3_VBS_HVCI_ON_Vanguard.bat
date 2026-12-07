@echo off
setlocal
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

echo ==================================================
echo  [ON] Enable VBS + HVCI (Memory Integrity)
echo       for Riot Vanguard (VALORANT / LoL)
echo ==================================================
echo.

reg.exe add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard" /v EnableVirtualizationBasedSecurity /t REG_DWORD /d 1 /f
if %errorlevel% neq 0 goto :err

reg.exe add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" /v Enabled /t REG_DWORD /d 1 /f
if %errorlevel% neq 0 goto :err

echo.
echo [Current Registry Values]
reg.exe query "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard" /v EnableVirtualizationBasedSecurity
reg.exe query "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" /v Enabled
echo.
echo Done! A reboot is required for Vanguard to detect HVCI ON.
echo.
choice /C YN /M "Reboot Windows now"
if errorlevel 2 (
    echo Skipped reboot. Please reboot manually before launching Vanguard.
    pause
    exit /b 0
)
shutdown /r /t 3
exit /b 0

:err
echo.
echo [ERROR] Failed to update registry. Run as Administrator.
pause
exit /b 1
