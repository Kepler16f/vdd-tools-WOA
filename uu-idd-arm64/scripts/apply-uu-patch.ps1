$ErrorActionPreference='Stop'
$root='C:\dev\vd\uu-idd-arm64'
$target='C:\Program Files\Netease\GameViewer\bin\GameViewerServer.exe'
$backup=Join-Path $root 'backup\GameViewerServer.exe.orig'
$patched=Join-Path $root 'patched\GameViewerServer.exe'
$expectedOriginal='176BF27FFF5EFA29A5710C5C9C765DD352B04F5C2FAC1FC444248ACFA47A843E'
$expectedPatched='DF8AEA6854285C5C31C986652D6009BE305C55B9A78D9548F922D7D5DD192554'
function Hash($p){ (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
if(!(Test-Path $backup)){ Copy-Item -LiteralPath $target -Destination $backup -Force }
if((Hash $backup) -ne $expectedOriginal){ throw 'Backup hash mismatch; refusing to patch' }
if((Hash $patched) -ne $expectedPatched){ throw 'Patched binary hash mismatch' }
Stop-Service GameViewerService -Force -ErrorAction SilentlyContinue
Get-Process GameViewer,GameViewerServer,GameViewerHealthd -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2
Copy-Item -LiteralPath $patched -Destination $target -Force
if((Hash $target) -ne $expectedPatched){ throw 'Deploy verification failed' }
Write-Output 'PATCHED_OK'
Start-Service GameViewerService -ErrorAction SilentlyContinue
