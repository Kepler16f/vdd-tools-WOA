$ErrorActionPreference='SilentlyContinue'
"=== device ==="
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem,FriendlyName
Get-PnpDeviceProperty -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' -KeyName 'DEVPKEY_Device_DriverInfPath' | Select-Object Data | Format-List
"=== DLL ==="
Get-FileHash 'C:\Windows\System32\drivers\UMDF\spacedeskDisplayUmode1_4.dll' | Select-Object Hash
"=== UU ==="
Get-Service GameViewerService | Format-List Status,StartType
Get-Process GameViewerServer,GameViewerHealthd -ErrorAction SilentlyContinue | Select-Object Id,ProcessName,StartTime | Format-Table -AutoSize
Get-FileHash 'C:\Program Files\Netease\GameViewer\bin\GameViewerServer.exe' | Select-Object Hash
"=== task ==="
Get-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot' | Select-Object TaskName,State | Format-List
Get-ScheduledTaskInfo -TaskName 'UU-ARM64-VDD-Boot' | Select-Object LastRunTime,LastTaskResult | Format-List
"=== recent setupapi removal/uninstall records ==="
Select-String -Path 'C:\Windows\INF\setupapi.dev.log' -Pattern 'GameViewerIddDriver|spacedesk|oem109' | Select-Object -Last 12 | ForEach-Object { $_.Line }
