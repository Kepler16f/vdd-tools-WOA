$ErrorActionPreference='Continue'
$umdf='C:\Windows\System32\drivers\UMDF\spacedeskDisplayUmode1_4.dll'
$new='C:\dev\vd\uu-idd-arm64\superscreen\out-driver\GameViewerIddDriver.dll'
"=== takeown ==="
takeown /f $umdf 2>&1
"=== grant ==="
icacls $umdf /grant '*S-1-5-32-544:(F)' 2>&1
"=== copy ==="
try { Copy-Item -LiteralPath $new -Destination $umdf -Force -ErrorAction Stop; 'COPY OK' } catch { 'COPY FAIL: '+$_.Exception.Message }
"=== hashes ==="
Get-FileHash $umdf | Select-Object Hash
Get-FileHash 'C:\Windows\System32\DriverStore\FileRepository\spacedeskdisplay.inf_arm64_2646e9eadb9a5429\arm64\spacedeskDisplayUmode1_4.dll' | Select-Object Hash
Get-FileHash 'C:\Windows\System32\drivers\UMDF\GameViewerIddDriver.dll' | Select-Object Hash
"=== enable ==="
Enable-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
Start-Sleep -Seconds 8
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem,ProblemDescription,Class,FriendlyName
