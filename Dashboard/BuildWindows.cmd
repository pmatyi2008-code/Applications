@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0windows\Build-Exe.ps1"
if errorlevel 1 (
  echo A forditas nem sikerult.
  pause
  exit /b 1
)
pause
