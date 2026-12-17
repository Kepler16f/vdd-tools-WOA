$ErrorActionPreference='SilentlyContinue'
"now=" + (Get-Date)
"boot=" + (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem
Get-PnpDevice -Class Monitor | Where-Object {$_.FriendlyName -match 'Default|spacedesk|GameViewer'} | Select-Object Status,Present,InstanceId | Format-Table -AutoSize
Get-Process GameViewer,GameViewerServer,GameViewerHealthd -ErrorAction SilentlyContinue | Select-Object Id,ProcessName,StartTime | Format-Table -AutoSize
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Get-PnpDeviceProperty -KeyName 'DEVPKEY_Device_LastArrivalDate' | Select-Object Data | Format-List
