@echo off
chcp 65001 >nul
if exist "%~dp0uu-vdd-toolbox.exe" (
  powershell -NoProfile -Command "Start-Process -FilePath '%~dp0uu-vdd-toolbox.exe' -Verb RunAs"
) else (
  powershell -NoProfile -Command "Start-Process -FilePath '%~dp0src-tauri\target\release\uu-vdd-toolbox.exe' -Verb RunAs"
)
