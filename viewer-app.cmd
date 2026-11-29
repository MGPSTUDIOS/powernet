@echo off
REM POWERNET Agent Viewer — separate app window, human mouse untouched.
cd /d "%~dp0agent-browser"
start "" /min node viewer-server.js
timeout /t 2 /nobreak >nul
node launch-app.js
