@echo off
REM Network PC Manager - Full PC Bootstrap
REM Right-click > "Run as administrator"
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0bootstrap.ps1"
set "BOOTSTRAP_EXIT=%ERRORLEVEL%"
pause
exit /b %BOOTSTRAP_EXIT%
