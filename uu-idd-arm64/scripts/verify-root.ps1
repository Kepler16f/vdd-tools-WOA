$ErrorActionPreference='SilentlyContinue'
$inst='ROOT\DEVGEN\GAMEVIEWERIDDDRIVER'
$umdf=Join-Path $env:SystemRoot 'System32\drivers\UMDF\spacedeskDisplayUmode1_4.dll'
'=== OS / SecureBoot ==='
(Get-CimInstance Win32_OperatingSystem).Caption
Confirm-SecureBootUEFI
'=== ROOT device ==='
Get-PnpDevice -InstanceId $inst | Format-List Status,Present,Problem,Class,FriendlyName
Get-PnpDeviceProperty -InstanceId $inst -KeyName 'DEVPKEY_Device_DriverInfPath' | Select-Object Data | Format-List
'=== registry persistence ==='
Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Enum\$inst" | Select-Object DeviceDesc,FriendlyName,Driver,ConfigFlags,Service | Format-List
'=== UMDF DLL ==='
Get-FileHash $umdf | Select-Object Hash
'=== interface GUID ==='
Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceClasses\{C5710012-F569-4079-8414-564AB6328347}'
'=== boot guard task ==='
Get-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot' | Select-Object TaskName,State | Format-List
Get-ScheduledTaskInfo -TaskName 'UU-ARM64-VDD-Boot' | Select-Object LastRunTime,LastTaskResult | Format-List
'=== display adapter ==='
Get-CimInstance Win32_VideoController | Select-Object Name,Status | Format-Table -AutoSize
