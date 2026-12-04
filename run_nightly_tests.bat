@echo off
rem Nightly random-gameplay QA: 3 sandboxed Archer bots play the game in parallel
rem (8 hours by default, see qa\config.json) and write qa\output\<run>\QA_REPORT.md.
rem Examples:
rem   run_nightly_tests.bat                 8 hours, 3 bots
rem   run_nightly_tests.bat --hours 2       2 hours
rem   run_nightly_tests.bat --minutes 20    a short check
rem   run_nightly_tests.bat --render off    no game windows (no screenshots)
rem Needs: Python 3.9+ and Godot 4.3 (put Godot_v4.3-stable_win64.exe in qa\tools\,
rem or set GODOT_BIN, or pass --godot C:\path\to\Godot.exe).
setlocal
cd /d "%~dp0"
set PY=
where py >nul 2>nul && set PY=py -3
if not defined PY where python >nul 2>nul && set PY=python
if not defined PY (
  echo Python 3.9 or newer is needed: https://www.python.org/downloads/
  pause
  exit /b 1
)
%PY% qa\orchestrator.py %*
set CODE=%ERRORLEVEL%
echo.
echo Reports: the newest folder in qa\output\ ^(QA_REPORT.md, bugs.json, bot_N\BOT_REPORT.md^)
endlocal & exit /b %CODE%
