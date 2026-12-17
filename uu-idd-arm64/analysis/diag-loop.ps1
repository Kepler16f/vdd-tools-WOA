$ErrorActionPreference='SilentlyContinue'
"now=" + (Get-Date)
"boot=" + (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem
Get-PnpDevice -Class Monitor | Where-Object {$_.FriendlyName -match 'Default|spacedesk|GameViewer'} | Select-Object Status,Present,InstanceId | Format-Table -AutoSize
Get-Service GameViewerService | Format-List Status
Get-Process GameViewer,GameViewerServer,GameViewerHealthd -ErrorAction SilentlyContinue | Select-Object Id,ProcessName,StartTime | Format-Table -AutoSize
Get-FileHash 'C:\Program Files\Netease\GameViewer\bin\GameViewerServer.exe' | Select-Object Hash | Format-List
"=== last System errors (30m) ==="
Get-WinEvent -FilterHashtable @{LogName='System';StartTime=(Get-Date).AddMinutes(-30);Level=1,2,3} -MaxEvents 15 | Select-Object TimeCreated,Id,ProviderName,Message | Format-List
"=== last Display events (30m) ==="
Get-WinEvent -FilterHashtable @{ProviderName='Display';StartTime=(Get-Date).AddMinutes(-30)} -MaxEvents 10 | Select-Object TimeCreated,Id,Message | Format-List
