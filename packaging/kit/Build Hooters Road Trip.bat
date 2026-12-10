@echo off
rem Builds Hooters Road Trip from your own disc image. See START_HERE.txt.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install.ps1" %*
