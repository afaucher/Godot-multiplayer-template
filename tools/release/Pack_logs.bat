@echo off
rem Pack the game's logs into a zip on the Desktop for a bug report (see pack_logs.ps1).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0pack_logs.ps1" %*
pause
