@echo off
rem PcGameTool launcher - starts the GUI with Windows PowerShell (console hides itself)
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0PcGameTool.ps1"
