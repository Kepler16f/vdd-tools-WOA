param([switch]$KeepUU)
$ErrorActionPreference='Continue'
$root='C:\dev\vd\uu-idd-arm64'
$bundle='C:\Program Files\UU-VDD'
$inst='ROOT\DEVGEN\GAMEVIEWERIDDDRIVER'
$umdf=Join-Path $env:SystemRoot 'System32\drivers\UMDF'

Unregister-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot' -Confirm:$false -ErrorAction SilentlyContinue | Out-Null

if(Test-Path (Join-Path $bundle 'devcon.exe')){
    & (Join-Path $bundle 'devcon.exe') remove "@$inst" 2>&1 | Out-Null
}
Start-Sleep -Seconds 2

# Restore the signed spacedesk user-mode DLL, not our replacement.
$orig=Join-Path $root 'vendor\spacedesk_pkg\arm64\spacedeskDisplayUmode1_4.dll'
if(Test-Path $orig){
    Copy-Item $orig (Join-Path $umdf 'spacedeskDisplayUmode1_4.dll') -Force -ErrorAction SilentlyContinue
}
Remove-Item (Join-Path $umdf 'GameViewerIddDriver.dll') -Force -ErrorAction SilentlyContinue
if(Test-Path $bundle){ Remove-Item $bundle -Recurse -Force -ErrorAction SilentlyContinue }

if(!$KeepUU){
    Copy-Item (Join-Path $root 'backup\GameViewerServer.exe.orig') 'C:\Program Files\Netease\GameViewer\bin\GameViewerServer.exe' -Force -ErrorAction SilentlyContinue
    Copy-Item (Join-Path $root 'backup\GameViewer.exe.orig') 'C:\Program Files\Netease\GameViewer\bin\GameViewer.exe' -Force -ErrorAction SilentlyContinue
}

Get-PnpDevice -InstanceId $inst -ErrorAction SilentlyContinue | Format-List Status,Present,Problem
Write-Output 'rollback-root done (reboot recommended)'
