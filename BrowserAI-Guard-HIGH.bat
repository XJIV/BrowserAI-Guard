@echo off
rem BrowserAI Guard HIGH - opens the window. Plain text: open this file and the .ps1 files in Notepad to read them.
rem BrowserAI-Guard.ps1 and the "high" folder must be next to this file.
rem No admin rights now. Windows asks for them only when you press FIX or UNDO.
rem Just looking? Run:  BrowserAI-Guard-HIGH.bat -Preview   (made-up PC, changes nothing)
setlocal
title BrowserAI Guard HIGH
for %%F in (BrowserAI-Guard-HIGH.ps1 BrowserAI-Guard.ps1 high\Picture.ps1 high\Look.ps1) do if not exist "%~dp0%%F" (
    echo %%F is missing. Extract the whole ZIP, then start this file again.
    pause
    exit /b 1
)
echo Opening BrowserAI Guard HIGH. This console closes with it.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0BrowserAI-Guard-HIGH.ps1" %*
if errorlevel 1 pause
exit /b
