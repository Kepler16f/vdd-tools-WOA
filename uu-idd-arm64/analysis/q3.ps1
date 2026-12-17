$ErrorActionPreference='SilentlyContinue'
"=== services ==="
Get-Service | Where-Object {$_.Name -match 'GameViewer|UU' -or $_.DisplayName -match 'GameViewer|UU'} | Select-Object Name,Status,StartType | Format-Table -AutoSize
"=== spacedesk package ==="
Get-WindowsDriver -Online | Where-Object {$_.OriginalFileName -like '*spacedesk*'} | Select-Object OriginalFileName,ClassName,ProviderName,Version | Format-List
"=== oem109 ==="
Get-Item C:\Windows\INF\oem109.inf | Select-Object Name,Length,LastWriteTime | Format-List
"=== devgen help ==="
& 'C:\dev\vd\uu-idd-arm64\wdkroot\wdk-arm64\c\tools\10.0.26100.0\ARM64\devgen.exe' /? 2>&1 | Select-Object -First 40
