@echo off
setlocal DisableDelayedExpansion
set "PSModulePath="
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\start.ps1" uninstall %*
set "result=%errorlevel%"
if not defined MOD_NO_PAUSE pause
exit /b %result%
