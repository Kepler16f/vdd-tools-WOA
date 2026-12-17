param([switch]$KeepBackup)
$ErrorActionPreference='Stop'

$root = Split-Path -Parent $PSScriptRoot
$PAIRS=@(
    @{ Name='SERVER'; Backup=(Join-Path $root 'backup\GameViewerServer.exe.orig'); Target='GameViewerServer.exe'; Pin='176BF27FFF5EFA29A5710C5C9C765DD352B04F5C2FAC1FC444248ACFA47A843E' },
    @{ Name='CLIENT'; Backup=(Join-Path $root 'backup\GameViewer.exe.orig'); Target='GameViewer.exe'; Pin='C5A6F76BDDAB932B4C6EE69FE699CB74B3AC53F2564FCB8FFF12CECE0E27A093' }
)

function Get-Sha([string]$p){
    if(!(Test-Path -LiteralPath $p -PathType Leaf)){ return '' }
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

# Reuse the provider's install-path discovery (explicit env override, known dirs,
# uninstall registry, running processes and shortcuts).
$check = & (Join-Path $root 'scripts\patch-uu.ps1') -CheckOnly
$pathLine = $check | Where-Object { $_ -like 'UU_PATH=*' } | Select-Object -First 1
$bin = ''
if($pathLine){ $bin = [string]$pathLine.Substring(8) }
if([string]::IsNullOrWhiteSpace($bin) -or !(Test-Path -LiteralPath $bin -PathType Container)){
    Write-Output 'UU_PATH=MISSING'
    Write-Output 'RESULT=NOT_FOUND'
    return
}
Write-Output "UU_PATH=$bin"

foreach($p in $PAIRS){
    $sha=Get-Sha $p.Backup
    if($sha -ne $p.Pin){
        throw ("原版备份缺失或哈希不匹配: {0} ({1})" -f $p.Backup, $sha)
    }
}

Stop-UU
$allOk=$true
foreach($p in $PAIRS){
    $dst=Join-Path $bin $p.Target
    Copy-Item -LiteralPath $p.Backup -Destination $dst -Force -ErrorAction Stop
    $after=Get-Sha $dst
    if($after -eq $p.Pin){
        Write-Output ($p.Name + '_RESTORED=YES')
    } else {
        Write-Output ($p.Name + '_RESTORED=NO')
        $allOk=$false
    }
}
Start-UU
Write-Output ('UU_SERVICE=' + $(try { (Get-Service GameViewerService -ErrorAction Stop).Status } catch { 'MISSING' }))
Write-Output ('RESULT=' + $(if($allOk){'RESTORED'}else{'PARTIAL'}))
