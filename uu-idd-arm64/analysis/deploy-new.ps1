$ErrorActionPreference='Stop'
$root='C:\dev\vd\uu-idd-arm64'
$umdf='C:\Windows\System32\drivers\UMDF'
$inst='ROOT\DEVGEN\GAMEVIEWERIDDDRIVER'
$new=Join-Path $root 'superscreen\out-driver\GameViewerIddDriver.dll'
$bk=Join-Path $root 'repair-20261216\rootfix'
New-Item -ItemType Directory -Force $bk | Out-Null
Copy-Item "$umdf\spacedeskDisplayUmode1_4.dll" "$bk\spacedeskDisplayUmode1_4.dll.before" -Force
Copy-Item "$umdf\GameViewerIddDriver.dll" "$bk\GameViewerIddDriver.dll.before" -Force
"=== disable ==="
Disable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
Start-Sleep -Seconds 3
"=== copy new dll ==="
Copy-Item -LiteralPath $new -Destination "$umdf\spacedeskDisplayUmode1_4.dll" -Force
Copy-Item -LiteralPath $new -Destination "$umdf\GameViewerIddDriver.dll" -Force
"=== names ==="
$key="HKLM:\SYSTEM\CurrentControlSet\Enum\$($inst -replace '\','\')"
Set-ItemProperty -Path $key -Name DeviceDesc -Value 'GameViewer Virtual Display Adapter'
Set-ItemProperty -Path $key -Name FriendlyName -Value 'GameViewer Virtual Display Adapter'
"=== enable ==="
Enable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
Start-Sleep -Seconds 8
"=== state ==="
Get-PnpDevice -InstanceId $inst | Format-List Status,Present,Problem,ProblemDescription,Class,FriendlyName
Get-PnpDevice -Class Display | Select-Object Status,Present,InstanceId,FriendlyName | Format-Table -AutoSize
