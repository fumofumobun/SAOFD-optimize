@echo off
setlocal
echo ==================================================
echo  SAOFD Optimizer - INI Preset: CPU Focus
echo  (Reduces CPU bottleneck, preserves core visuals)
echo ==================================================
echo.
echo [Optional] Also apply 30Hz network send-rate tuning?
echo   - Default game send gate is 15Hz (66.7ms).
echo   - 30Hz matches the 30Hz server tick (2x packets vs default).
echo   - Safe ReceiveThread + Bandwidth tuning is ALWAYS included.
echo.
choice /C YN /M "Include 30Hz send-rate tuning"
if errorlevel 2 (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install_ini.ps1" -Variant cpu
) else (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install_ini.ps1" -Variant cpu -IncludeNet30Hz
)
echo.
pause
