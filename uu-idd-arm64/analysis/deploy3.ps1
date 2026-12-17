$ErrorActionPreference='Continue'
$umdf='C:\Windows\System32\drivers\UMDF'
$new='C:\dev\vd\uu-idd-arm64\superscreen\out-driver\GameViewerIddDriver.dll'
$inst='ROOT\DEVGEN\GAMEVIEWERIDDDRIVER'
$dst="$umdf\spacedeskDisplayUmode1_4.dll"
Disable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
Start-Sleep -Seconds 2
takeown /f $dst 2>&1 | Out-Null
icacls $dst /grant '*S-1-5-32-544:(F)' 2>&1 | Out-Null
Copy-Item -LiteralPath $new -Destination $dst -Force -ErrorAction SilentlyContinue
Copy-Item -LiteralPath $new -Destination "$umdf\GameViewerIddDriver.dll" -Force -ErrorAction SilentlyContinue
Enable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
Start-Sleep -Seconds 6
Get-PnpDevice -InstanceId $inst | Format-List Status,Present,Problem
Get-FileHash $dst | Select-Object Hash
Get-FileHash "$umdf\GameViewerIddDriver.dll" | Select-Object Hash
