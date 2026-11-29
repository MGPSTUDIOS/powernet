@echo off
chcp 65001 >nul
title POWERNET Uninstall

echo.
echo.
echo  [33m* Removing POWERNET from PATH...[0m

set "SCRIPT_DIR=%~dp0"
set "TARGET=%SCRIPT_DIR:~0,-1%"

for /f "skip=2 tokens=3*" %%a in ('reg query "HKCU\Environment" /v PATH 2^>nul') do set "OLD_PATH=%%b"

if "%OLD_PATH%"=="" (
    echo  [32m  PATH is empty, nothing to remove.[0m
) else (
    call set "NEW_PATH=%%OLD_PATH:;%TARGET%=%%"
    if "%NEW_PATH%"=="%OLD_PATH%" (
        echo  [33m  Not found in PATH. Already removed.[0m
    ) else (
        reg add "HKCU\Environment" /v PATH /t REG_EXPAND_SZ /d "%NEW_PATH%" /f >nul
        echo  [32m  Removed from PATH ✓[0m
    )
)

echo.
echo  [33m* Cleaning APPDATA...[0m
if exist "%APPDATA%\POWERNET" (
    rmdir /s /q "%APPDATA%\POWERNET" >nul 2>&1
    echo  [32m  %APPDATA%\POWERNET removed ✓[0m
) else (
    echo  [32m  Nothing to clean ✓[0m
)

echo.
echo  [33m* Killing Edge instances (if any)...[0m
taskkill /f /im msedge.exe >nul 2>&1
echo  [32m  Done ✓[0m

echo.
echo  [32m============================================================[0m
echo  [32m  POWERNET has been uninstalled.                             [0m
echo  [32m============================================================[0m
echo.
echo  [90m  The script files in %TARGET% are still there.[0m
echo  [90m  Delete them manually if you want a full cleanup.[0m
echo.
pause
