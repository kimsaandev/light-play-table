@echo off
setlocal
chcp 65001 >nul
set PYTHONIOENCODING=utf-8
set "VENV=%LOCALAPPDATA%\light-play-table\venv"
if not exist "%VENV%\Scripts\python.exe" (
  echo Creating the Python 3.12 environment. This happens once and takes a few minutes.
  py -3.12 -m venv "%VENV%" || (echo Python 3.12 is required:  winget install Python.Python.3.12 & pause & exit /b 1)
)
"%VENV%\Scripts\python" -c "import cv2, numpy" 2>nul || "%VENV%\Scripts\python" -m pip install -r "%~dp0vision\requirements.txt" || (pause & exit /b 1)
rem Usage: DepthSensor.cmd 192.168.0.23   (address shown by the phone app, remembered)   or   DepthSensor.cmd --sim
if /i "%~1"=="--sim" start "phone simulator" "%VENV%\Scripts\python" "%~dp0vision\phone_sim.py"
if /i "%~1"=="--sim" timeout /t 2 >nul
if "%~1"=="" ("%VENV%\Scripts\python" "%~dp0vision\depth_touch.py") else (
  if /i "%~1"=="--sim" ("%VENV%\Scripts\python" "%~dp0vision\depth_touch.py" %*) else ("%VENV%\Scripts\python" "%~dp0vision\depth_touch.py" --phone %*)
)
if errorlevel 1 pause
