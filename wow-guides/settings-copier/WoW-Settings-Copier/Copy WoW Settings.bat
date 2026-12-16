@echo off
rem WoW Settings Copier - double-click this file to start.
title WoW Settings Copier
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Copy-WowSettings.ps1" %*
echo.
pause
