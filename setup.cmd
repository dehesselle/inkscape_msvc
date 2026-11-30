@echo off
rem Runs setup.ps1 (see there) with Windows PowerShell. The execution policy
rem bypass applies to this one run only.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" %*
exit /b %ERRORLEVEL%
