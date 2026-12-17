param([switch]$CheckOnly)
$ErrorActionPreference='Stop'

$root='C:\dev\vd\uu-idd-arm64'
$bin='C:\Program Files\Netease\GameViewer\bin'
$server=Join-Path $bin 'GameViewerServer.exe'
$client=Join-Path $bin 'GameViewer.exe'
$patchedServer=Join-Path $root 'patched\GameViewerServer.exe'
$patchedClient=Join-Path $root 'repair-20261216\wireless\GameViewer.exe'
$officialServer=Join-Path $root 'backup\GameViewerServer.exe.orig'
$officialClient=Join-Path $root 'repair-20261216\wireless\official.exe.bak'
$earlierClient=Join-Path $root 'repair-20261216\wireless\before.exe.bak'

function Get-Sha([string]$p){
    if(!(Test-Path -LiteralPath $p)){ return '' }
    return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToUpperInvariant()
}
function Stop-UU{
    Stop-Service GameViewerService -Force -ErrorAction SilentlyContinue | Out-Null
    Get-Process GameViewer,GameViewerServer,GameViewerHealthd -ErrorAction SilentlyContinue |
        Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
}
function Start-UU{
    Start-Service GameViewerService -ErrorAction SilentlyContinue | Out-Null
}

if(!(Test-Path -LiteralPath $bin)){ throw "UU 安装目录不存在: $bin" }

$wantServer=Get-Sha $patchedServer
$wantClient=Get-Sha $patchedClient
if(!$wantServer -or !$wantClient){ throw '补丁产物缺失' }

$curServer=Get-Sha $server
$curClient=Get-Sha $client
$officialServerSha=Get-Sha $officialServer
$officialClientSha=Get-Sha $officialClient
$earlierClientSha=Get-Sha $earlierClient

Write-Output "UU_PATH=$bin"
Write-Output "SERVER_EXPECTED=$wantServer"
Write-Output "SERVER_CURRENT=$curServer"
Write-Output "CLIENT_EXPECTED=$wantClient"
Write-Output "CLIENT_CURRENT=$curClient"

if($CheckOnly){
    Write-Output ("SERVER_STATE=" + $(if($curServer -eq $wantServer){'PATCHED'}else{'NOT_PATCHED'}))
    Write-Output ("CLIENT_STATE=" + $(if($curClient -eq $wantClient){'PATCHED'}else{'NOT_PATCHED'}))
    return
}

# ---- server ----
if($curServer -ne $wantServer){
    if($curServer -eq $officialServerSha){
        Stop-UU
        Copy-Item -LiteralPath $patchedServer -Destination $server -Force
        if((Get-Sha $server) -ne $wantServer){ throw '服务端补丁校验失败' }
        Start-UU
        Write-Output 'SERVER_PATCHED=YES'
    } else {
        Write-Output 'SERVER_PATCHED=NO (版本不匹配，未覆盖)'
    }
} else { Write-Output 'SERVER_PATCHED=ALREADY' }

# ---- client ----
if($curClient -ne $wantClient){
    if(($curClient -eq $officialClientSha) -or ($curClient -eq $earlierClientSha)){
        Get-Process GameViewer -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 800
        $backup=Join-Path $root 'backup\GameViewer.exe.orig'
        if(!(Test-Path -LiteralPath $backup)){ Copy-Item -LiteralPath $client -Destination $backup -Force }
        Copy-Item -LiteralPath $patchedClient -Destination $client -Force
        if((Get-Sha $client) -ne $wantClient){ throw '客户端补丁校验失败' }
        Write-Output 'CLIENT_PATCHED=YES'
    } else {
        Write-Output 'CLIENT_PATCHED=NO (版本不匹配，未覆盖)'
    }
} else { Write-Output 'CLIENT_PATCHED=ALREADY' }
