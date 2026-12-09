@echo off
chcp 65001 >nul
title CuotaAGY Panel v4
node "%~dp0panel.js" %*
echo.
echo El panel se cerro. (Alt+Q o Ctrl+C para salir)
pause
