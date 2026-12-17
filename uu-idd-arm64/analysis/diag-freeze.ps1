$ErrorActionPreference='SilentlyContinue'
"=== boot time / uptime ==="
$os=Get-CimInstance Win32_OperatingSystem
"LastBootUpTime=" + $os.LastBootUpTime
"Now=" + (Get-Date)
"=== device now ==="
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem,Class,FriendlyName
Get-PnpDeviceProperty -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' -KeyName 'DEVPKEY_Device_DriverInfPath' | Select-Object Data | Format-List
"=== video controllers ==="
Get-CimInstance Win32_VideoController | Select-Object Name,Status,CurrentHorizontalResolution,CurrentVerticalResolution,CurrentRefreshRate | Format-Table -AutoSize
"=== driver log tail ==="
Get-Content 'C:\ProgramData\uu-vdd-flex.log' -Tail 40
"=== System events (last 3h, errors/warnings) ==="
Get-WinEvent -FilterHashtable @{LogName='System';StartTime=(Get-Date).AddHours(-3);Level=1,2,3} -MaxEvents 40 |
  Select-Object TimeCreated,Id,ProviderName,LevelDisplayName,Message | Format-List
