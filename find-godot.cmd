@echo off
rem Sets GODOT to a Godot 4 executable. Set the GODOT variable yourself to override the search.
if defined GODOT if exist "%GODOT%" exit /b 0
set "GODOT="
for %%n in (godot.exe godot4.exe) do if not defined GODOT for /f "delims=" %%i in ('where %%n 2^>nul') do if not defined GODOT set "GODOT=%%i"
if not defined GODOT for /d %%d in ("%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_*") do for %%i in ("%%d\Godot_v4*_win64.exe") do set "GODOT=%%i"
if defined GODOT exit /b 0
echo Godot was not found. Install it with:  winget install GodotEngine.GodotEngine
echo or set the GODOT environment variable to the full path of the Godot executable.
exit /b 1
