@echo off
rem Opens the game on this computer from the project folder. The QA bots start
rem with it in the background (no windows, low priority) and stop when the game
rem closes; their bugs go to qa\bugs\BUGS.md. Turn them off in the game:
rem MENU > SETTINGS > "QA bots (PC)".
rem Needs Godot 4.3 (qa\tools\Godot_v4.3-stable_win64.exe, or GODOT_BIN) and Python 3.9+.
setlocal
cd /d "%~dp0"
set GODOT=%GODOT_BIN%
if not defined GODOT for %%F in ("qa\tools\Godot_v4.3*win64.exe") do set GODOT=%%~fF
if not defined GODOT (
  echo Godot 4.3 not found. Put Godot_v4.3-stable_win64.exe in qa\tools\ ^(free: https://godotengine.org/download/archive/4.3-stable/^)
  pause
  exit /b 1
)
start "" "%GODOT%" --path "%~dp0client"
endlocal
