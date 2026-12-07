@echo off
rem Double-click to set up Deckhand. No admin rights needed.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Deckhand.ps1" %*
pause
