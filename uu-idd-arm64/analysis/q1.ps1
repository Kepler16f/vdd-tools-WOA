$ErrorActionPreference='SilentlyContinue'
"=== PnP GAMEVIEWER/SPACEDESK/DEVGEN ==="
Get-PnpDevice | Where-Object { $_.InstanceId -match 'GAMEVIEWER|SPACEDESK|DEVGEN' } | Select-Object Status,Class,InstanceId,FriendlyName | Format-List
"=== ROOT ENUM GAMEVIEWER (registry) ==="
Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Enum\ROOT' | Select-Object -ExpandProperty PSChildName
"=== SWD ENUM ==="
Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Enum\SWD' | Select-Object -ExpandProperty PSChildName
"=== scheduled task ==="
Get-ScheduledTask -TaskName 'UU-ARM64-VDD*' | Select-Object TaskName,State | Format-List
Get-ScheduledTaskInfo -TaskName 'UU-ARM64-VDD-Boot' | Format-List
"=== UMDF files ==="
Get-ChildItem "$env:SystemRoot\System32\drivers\UMDF" -Filter '*spacedesk*' | Select-Object Name,Length,LastWriteTime | Format-List
Get-ChildItem "$env:SystemRoot\System32\drivers\UMDF" -Filter '*GameViewer*' | Select-Object Name,Length,LastWriteTime | Format-List
"=== oem inf ==="
pnputil /enum-drivers | Select-String -Pattern 'spacedesk|oem1' -Context 0,4
