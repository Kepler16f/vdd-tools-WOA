@echo off
chcp 65001 >nul
if exist "%~dp0uu-vdd-toolbox.exe" (
  start "" "%~dp0uu-vdd-toolbox.exe"
) else (
  start "" "%~dp0src-tauri\target\release\uu-vdd-toolbox.exe"
)
