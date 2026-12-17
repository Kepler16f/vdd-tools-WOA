$ErrorActionPreference='Stop'
Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,OSArchitecture | Format-List
"SecureBoot=" + (Confirm-SecureBootUEFI)
Get-PnpDevice -InstanceId 'SWD\DEVGEN\GAMEVIEWERIDDDRIVER' -ErrorAction SilentlyContinue | Format-List Status,Class,FriendlyName,Problem
Get-CimInstance Win32_VideoController | Select-Object Name,PNPDeviceID,Status | Format-Table -AutoSize
'InterfaceGUID=' + (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceClasses\{C5710012-F569-4079-8414-564AB6328347}')
Get-FileHash -LiteralPath 'C:\Program Files\Netease\GameViewer\bin\GameViewerServer.exe' -Algorithm SHA256 | Select-Object Hash
