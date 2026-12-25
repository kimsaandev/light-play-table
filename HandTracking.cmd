@echo off
setlocal
chcp 65001 >nul
set PYTHONIOENCODING=utf-8
set "VENV=%LOCALAPPDATA%\light-play-table\venv"
if not exist "%VENV%\Scripts\python.exe" (
  echo Creating the Python 3.12 environment. This happens once and takes a few minutes.
  py -3.12 -m venv "%VENV%" || (echo Python 3.12 is required:  winget install Python.Python.3.12 & pause & exit /b 1)
)
"%VENV%\Scripts\python" -c "import mediapipe, cv2, pygrabber" 2>nul || "%VENV%\Scripts\python" -m pip install -r "%~dp0vision\requirements.txt" || (pause & exit /b 1)
"%VENV%\Scripts\python" "%~dp0vision\hand_touch.py" %*
if errorlevel 1 pause
