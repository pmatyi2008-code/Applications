@echo off
cd /d "%~dp0"
".calendar-venv\Scripts\python.exe" icloud_calendar.py --setup
pause
