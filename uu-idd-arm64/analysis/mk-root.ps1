$ErrorActionPreference='Continue'
$devgen='C:\dev\vd\uu-idd-arm64\wdkroot\wdk-arm64\c\tools\10.0.26100.0\ARM64\devgen.exe'
"=== before ==="
Get-PnpDevice -Class Display | Select-Object Status,Present,InstanceId,FriendlyName | Format-Table -AutoSize
"=== remove SWD phantom ==="
& $devgen /remove /bus SWD /instanceid GameViewerIddDriver 2>&1
Start-Sleep -Seconds 2
"=== add ROOT device ==="
& $devgen /add /bus ROOT /instanceid GameViewerIddDriver /hardwareid 'VID_DATRONICSOFT_PID_SPACEDESK_VIRTUAL_DISPLAY_0003' /hardwareid 'Root\GameViewerIddDriver' /hardwareid 'GameViewerIddDriver' 2>&1
Start-Sleep -Seconds 6
"=== after ==="
Get-PnpDevice -Class Display | Select-Object Status,Present,InstanceId,FriendlyName | Format-Table -AutoSize
