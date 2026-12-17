$ErrorActionPreference='SilentlyContinue'
"=== now / boot ==="
"now=" + (Get-Date)
$os=Get-CimInstance Win32_OperatingSystem
"boot=" + $os.LastBootUpTime
"=== session / lock ==="
query session 2>&1
Get-Process LogonUI -ErrorAction SilentlyContinue | Select-Object Id,StartTime | Format-Table -AutoSize
"=== device / monitor ==="
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem
Get-PnpDevice -Class Monitor | Where-Object {$_.FriendlyName -match 'Default|spacedesk|GameViewer'} | Select-Object Status,Present,InstanceId,FriendlyName | Format-Table -AutoSize
"=== UU ==="
Get-Service GameViewerService | Format-List Status,StartType
Get-Process GameViewer,GameViewerServer,GameViewerHealthd -ErrorAction SilentlyContinue | Select-Object Id,ProcessName,StartTime | Format-Table -AutoSize
"=== recent critical events (last 2h) ==="
Get-WinEvent -FilterHashtable @{LogName='System';StartTime=(Get-Date).AddHours(-2);Level=1,2} -MaxEvents 25 |
  Select-Object TimeCreated,Id,ProviderName,LevelDisplayName,Message | Format-List
"=== display events last 2h ==="
Get-WinEvent -FilterHashtable @{ProviderName='Display';StartTime=(Get-Date).AddHours(-2)} -MaxEvents 25 |
  Select-Object TimeCreated,Id,LevelDisplayName,Message | Format-List
"=== WUDF/UMDF errors ==="
Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-User-Mode Driver Framework/Operational';StartTime=(Get-Date).AddHours(-2)} -MaxEvents 20 |
  Select-Object TimeCreated,Id,LevelDisplayName,Message | Format-List
