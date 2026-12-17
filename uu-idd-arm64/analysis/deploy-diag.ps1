$ErrorActionPreference='Stop'
$umdf='C:\Windows\System32\drivers\UMDF'
$new='C:\dev\vd\uu-idd-arm64\superscreen\out-driver\GameViewerIddDriver.dll'
$inst='ROOT\DEVGEN\GAMEVIEWERIDDDRIVER'
if(Test-Path 'C:\ProgramData\uu-vdd-flex.log'){Remove-Item 'C:\ProgramData\uu-vdd-flex.log' -Force}
Disable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
Start-Sleep -Seconds 3
Copy-Item -LiteralPath $new -Destination "$umdf\spacedeskDisplayUmode1_4.dll" -Force
Copy-Item -LiteralPath $new -Destination "$umdf\GameViewerIddDriver.dll" -Force
Enable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
Start-Sleep -Seconds 6
Get-PnpDevice -InstanceId $inst | Format-List Status,Present,Problem
Get-FileHash "$umdf\spacedeskDisplayUmode1_4.dll" | Select-Object Hash
