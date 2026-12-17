@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0register-reconnect-task.ps1"
echo.
pause
