$ErrorActionPreference='Stop'
$root='C:\dev\vd\uu-idd-arm64'
$devgen=Join-Path $root 'wdkroot\wdk-arm64\c\tools\10.0.26100.0\ARM64\devgen.exe'
$target='C:\Program Files\Netease\GameViewer\bin\GameViewerServer.exe'
$backup=Join-Path $root 'backup\GameViewerServer.exe.orig'
$origDll=Join-Path $root 'vendor\spacedesk_pkg\arm64\spacedeskDisplayUmode1_4.dll'
$umdf='C:\Windows\System32\drivers\UMDF'
Stop-Service GameViewerService -Force -ErrorAction SilentlyContinue
Get-Process GameViewer,GameViewerServer,GameViewerHealthd -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2
if(Test-Path $backup){ Copy-Item -LiteralPath $backup -Destination $target -Force; Write-Output 'server restored' }
& $devgen /remove 'SWD\DEVGEN\GameViewerIddDriver' 2>&1 | Out-Null
Remove-Item -LiteralPath "$umdf\GameViewerIddDriver.dll" -Force -ErrorAction SilentlyContinue
if(Test-Path $origDll){ Copy-Item -LiteralPath $origDll -Destination "$umdf\spacedeskDisplayUmode1_4.dll" -Force; Write-Output 'umdf restored' }
Unregister-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot' -Confirm:$false -ErrorAction SilentlyContinue
Start-Service GameViewerService -ErrorAction SilentlyContinue
Write-Output 'ROLLBACK_DONE'
