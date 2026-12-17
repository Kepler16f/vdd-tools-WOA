$ErrorActionPreference='Continue'
"=== device state ==="
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem,ProblemDescription,Class,FriendlyName,InstanceId
"=== devcon update ==="
& 'C:\dev\vd\uu-idd-arm64\wdkroot\wdk-arm64\c\tools\10.0.26100.0\ARM64\devcon.exe' update 'C:\Windows\INF\oem109.inf' 'VID_DATRONICSOFT_PID_SPACEDESK_VIRTUAL_DISPLAY_0003' 2>&1
Start-Sleep -Seconds 8
"=== after ==="
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem,ProblemDescription,Class,FriendlyName,InstanceId
Get-PnpDevice -Class Display | Select-Object Status,Present,InstanceId,FriendlyName | Format-Table -AutoSize
