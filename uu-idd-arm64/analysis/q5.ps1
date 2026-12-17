$ErrorActionPreference='SilentlyContinue'
$k='HKLM:\SYSTEM\CurrentControlSet\Enum\ROOT\DEVGEN\GAMEVIEWERIDDDRIVER'
Get-Item $k | Select-Object Name,@{n='SubKeys';e={($_ | Get-ChildItem).PSChildName -join ','}} | Format-List
Get-ItemProperty $k | Select-Object DeviceDesc,FriendlyName,Driver,ConfigFlags,Service,ClassGUID,HardwareID | Format-List
"=== monitor child ==="
Get-ChildItem $k | ForEach-Object { $_.PSChildName; Get-ItemProperty $_.PSPath | Select-Object DeviceDesc,FriendlyName,Driver,ConfigFlags | Format-List }
"=== SWD phantom ==="
Get-PnpDevice -InstanceId 'SWD\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem
"=== task ==="
Get-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot' | Select-Object TaskName,State | Format-List
