param([switch]$KeepUU)
$ErrorActionPreference='Continue'
$root = Split-Path -Parent $PSScriptRoot
$bundle='C:\Program Files\UU-VDD'
$inst='ROOT\DEVGEN\GAMEVIEWERIDDDRIVER'
$umdf=Join-Path $env:SystemRoot 'System32\drivers\UMDF'

function Stop-UU{
    Stop-Service GameViewerService -Force -ErrorAction SilentlyContinue | Out-Null
    Get-Process GameViewer,GameViewerServer,GameViewerHealthd -ErrorAction SilentlyContinue |
        Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
}
function Start-UU{
    Start-Service GameViewerService -ErrorAction SilentlyContinue | Out-Null
}
function Sha([string]$p){
    if(!(Test-Path -LiteralPath $p -PathType Leaf)){ return '' }
    return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToUpperInvariant()
}

Unregister-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot' -Confirm:$false -ErrorAction SilentlyContinue | Out-Null

$dev=Get-PnpDevice -InstanceId $inst -ErrorAction SilentlyContinue
if($dev){
    Disable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
    Start-Sleep -Seconds 1
    if(Test-Path -LiteralPath (Join-Path $bundle 'devcon.exe')){
        & (Join-Path $bundle 'devcon.exe') remove "@$inst" 2>&1 | Out-Null
    } elseif(Test-Path -LiteralPath (Join-Path $bundle 'devgen.exe')){
        & (Join-Path $bundle 'devgen.exe') /remove $inst 2>&1 | Out-Null
    }
    Start-Sleep -Seconds 2
}

# Restore the signed spacedesk user-mode DLL, not our replacement.
$orig=Join-Path $root 'vendor\spacedesk_pkg\arm64\spacedeskDisplayUmode1_4.dll'
$dst=Join-Path $umdf 'spacedeskDisplayUmode1_4.dll'
if(Test-Path -LiteralPath $orig -PathType Leaf){
    try {
        Copy-Item -LiteralPath $orig -Destination $dst -Force -ErrorAction Stop
    } catch {
        takeown /f $dst 2>&1 | Out-Null
        icacls $dst /grant '*S-1-5-32-544:(F)' 2>&1 | Out-Null
        Copy-Item -LiteralPath $orig -Destination $dst -Force -ErrorAction SilentlyContinue
    }
    $want=Sha $orig
    $got=Sha $dst
    Write-Output ("SPACEDESK_DLL_RESTORED=" + $(if($got -eq $want){'YES'}else{'NO'}))
}
Remove-Item -LiteralPath (Join-Path $umdf 'GameViewerIddDriver.dll') -Force -ErrorAction SilentlyContinue

# Only remove files this toolbox installed; never recursively delete the folder.
if(Test-Path -LiteralPath $bundle){
    foreach($name in @('devgen.exe','devcon.exe','GameViewerIddDriver.dll','ensure-vdd.ps1','ensure-vdd.log')){
        Remove-Item -LiteralPath (Join-Path $bundle $name) -Force -ErrorAction SilentlyContinue
    }
    $left=@(Get-ChildItem -LiteralPath $bundle -Force -ErrorAction SilentlyContinue)
    if($left.Count -eq 0){
        Remove-Item -LiteralPath $bundle -Force -ErrorAction SilentlyContinue
    } else {
        Write-Output ("BUNDLE_KEPT_UNKNOWN_FILES=" + $left.Count)
    }
}

if(!$KeepUU){
    $bin = ''
    try {
        $check = & (Join-Path $root 'scripts\patch-uu.ps1') -CheckOnly
        $pathLine = $check | Where-Object { $_ -like 'UU_PATH=*' } | Select-Object -First 1
        if($pathLine){ $bin = [string]$pathLine.Substring(8) }
    } catch {}
    if([string]::IsNullOrWhiteSpace($bin) -or !(Test-Path -LiteralPath $bin -PathType Container)){
        $fallbackBin = 'C:\Program Files\Netease\GameViewer\bin'
        if(Test-Path -LiteralPath $fallbackBin -PathType Container){ $bin = $fallbackBin }
    }
    if([string]::IsNullOrWhiteSpace($bin)){
        Write-Output 'UU_PATH=MISSING'
    } else {
        Write-Output "UU_PATH=$bin"
        Stop-UU
        $pairs=@(
            @((Join-Path $root 'backup\GameViewerServer.exe.orig'), (Join-Path $bin 'GameViewerServer.exe')),
            @((Join-Path $root 'backup\GameViewer.exe.orig'), (Join-Path $bin 'GameViewer.exe'))
        )
        foreach($pair in $pairs){
            $src=$pair[0]; $d=$pair[1]
            if(Test-Path -LiteralPath $src -PathType Leaf){
                Copy-Item -LiteralPath $src -Destination $d -Force -ErrorAction SilentlyContinue
                Write-Output ("RESTORED " + $d + " => " + (Sha $d))
            } else {
                Write-Output ("MISSING_BACKUP " + $src)
            }
        }
        Start-UU
        Write-Output 'UU_RESTARTED=YES'
    }
}

Get-PnpDevice -InstanceId $inst -ErrorAction SilentlyContinue | Format-List Status,Present,Problem
Write-Output 'rollback-root done (reboot recommended)'
