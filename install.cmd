@echo off
chcp 65001 >nul
title POWERNET Setup

echo.
echo [96m  ____  ____  _   _ _____ _____ _____ ____  ____  _   _ _____ [0m
echo [96m ^|  _ \/ _  ^|\ \ ^| ^|_   _^| ____^|  ___^|  _ \/ ___^|^| ^| ^| ^|_   _^|[0m
echo [96m ^| ^|_)^| ^|_^| ^|\ \^| ^| ^| ^| ^|  _^| ^| ^|_  ^| ^|_) \___ \^| ^|_^| ^| ^| ^|  [0m
echo [96m ^|  __/\___ ^|^| ^|\  ^| ^| ^| ^| ^|___^|  _^| ^|  __/ ___) ^|  _  ^| ^| ^|  [0m
echo [96m ^|_^|       ^|_^| \_^| ^|_^| ^|_____^|_^|   ^|_^|   ^|____/^|_^| ^|_^| ^|_^|  [0m
echo.
echo [90m  Installer v3.0.0  [0m
echo.

set "SCRIPT_DIR=%~dp0"
set "TARGET=%SCRIPT_DIR:~0,-1%"

echo  [33m* Checking environment...[0m

where msedge.exe >nul 2>&1
if %errorlevel% neq 0 (
    echo  [31m! Microsoft Edge not found. Please install Edge first.[0m
    echo    https://www.microsoft.com/edge
    pause
    exit /b 1
) else (
    echo  [32m  Edge found ✓[0m
)

echo  Checking %TARGET%...
if not exist "%TARGET%\POWERNET.cmd" (
    echo  [31m! POWERNET.cmd not found in script directory.[0m
    pause
    exit /b 1
)
echo  [32m  Scripts found ✓[0m

echo.
echo  [33m* Adding to user PATH...[0m

for /f "skip=2 tokens=3*" %%a in ('reg query "HKCU\Environment" /v PATH 2^>nul') do set "OLD_PATH=%%b"
if "%OLD_PATH%"=="" set "OLD_PATH=%PATH%"

echo "%OLD_PATH%" | find /i "%TARGET%" >nul
if %errorlevel% equ 0 (
    echo  [32m  Already in PATH ✓[0m
) else (
    reg add "HKCU\Environment" /v PATH /t REG_EXPAND_SZ /d "%OLD_PATH%;%TARGET%" /f >nul
    if %errorlevel% equ 0 (
        echo  [32m  Added to PATH ✓[0m
    ) else (
        echo  [31m! Failed to add to PATH. Try running as Administrator.[0m
        pause
        exit /b 1
    )
)

echo.
echo  [33m* Creating APPDATA folder...[0m
if not exist "%APPDATA%\POWERNET" mkdir "%APPDATA%\POWERNET" >nul 2>&1
echo  [32m  %APPDATA%\POWERNET ✓[0m

echo.
echo  [32m============================================================[0m
echo  [32m  POWERNET v3.0.0 installed successfully!                    [0m
echo  [32m============================================================[0m
echo.
echo  To complete setup, restart your terminal or run:
echo.
echo     [97mfor /f %%i in ('echo %TARGET%') do set "PATH=%%PATH%%;%%i"[0m
echo.
echo  Then you can use:
echo.
echo     [97m  powernet google.com[0m
echo     [97m  powernet --help[0m
echo     [97m  powernet g[0m
echo     [97m  powernet --support[0m
echo.
echo  [90m  To uninstall later, run: uninstall.cmd[0m
echo.
pause
