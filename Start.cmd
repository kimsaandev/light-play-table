@echo off
call "%~dp0find-godot.cmd" || (pause & exit /b 1)
start "" "%GODOT%" --path "%~dp0."
