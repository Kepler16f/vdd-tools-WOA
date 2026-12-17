$ErrorActionPreference='Continue'
& 'C:\Program Files\UU-VDD\devcon.exe' remove '@SWD\DEVGEN\GameViewerIddDriver' 2>&1 | Select-Object -First 4
Start-Sleep -Seconds 1
Get-PnpDevice -InstanceId 'SWD\DEVGEN\GAMEVIEWERIDDDRIVER' -ErrorAction SilentlyContinue | Format-List Status,Present,Problem
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,FriendlyName
