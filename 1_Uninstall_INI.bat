@echo off
setlocal
echo ==================================================
echo  SAOFD Optimizer - Restore Original INI Files
echo ==================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\uninstall_ini.ps1"
echo.
pause
