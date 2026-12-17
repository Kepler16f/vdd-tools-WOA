$ErrorActionPreference='Stop'
$live='C:\Program Files\Netease\GameViewer\bin\GameViewerServer.exe'
$patched='C:\dev\vd\uu-idd-arm64\patched\GameViewerServer.exe'
$bak='C:\dev\vd\uu-idd-arm64\repair-20261216\display301\GameViewerServer.exe.display301.bak'
function Hash($p){ (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
if(!(Test-Path $bak)){ Copy-Item -LiteralPath $live -Destination $bak -Force }
"live_before=" + (Hash $live)
"backup_display301=" + (Hash $bak)
"target_df8aea=" + (Hash $patched)
Stop-Service GameViewerService -Force
Get-Process GameViewer,GameViewerServer,GameViewerHealthd -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2
Copy-Item -LiteralPath $patched -Destination $live -Force
if((Hash $live) -ne (Hash $patched)){ throw 'deploy verify failed' }
Start-Service GameViewerService
Start-Sleep -Seconds 3
"live_after=" + (Hash $live)
Get-Service GameViewerService | Format-List Status,StartType
Get-Process GameViewerServer,GameViewerHealthd -ErrorAction SilentlyContinue | Select-Object Id,ProcessName,StartTime | Format-Table -AutoSize
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem
