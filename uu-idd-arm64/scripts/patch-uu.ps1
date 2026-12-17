param(
    [switch]$CheckOnly,
    [string]$UuPath
)
$ErrorActionPreference='Stop'
if([string]::IsNullOrWhiteSpace($UuPath)){ $UuPath=$env:UU_VDD_UU_PATH }

$root = Split-Path -Parent $PSScriptRoot
$patchedServer=Join-Path $root 'patched\GameViewerServer.exe'
$patchedClient=Join-Path $root 'repair-20261216\wireless\GameViewer.exe'
$officialServer=Join-Path $root 'backup\GameViewerServer.exe.orig'
$officialClient=Join-Path $root 'repair-20261216\wireless\official.exe.bak'
$earlierClient=Join-Path $root 'repair-20261216\wireless\before.exe.bak'

# Pinned known-good hashes. Nothing is written unless the live file and the
# patch artifact both match one of these pinned builds.
$PIN_SERVER_OFFICIAL='176BF27FFF5EFA29A5710C5C9C765DD352B04F5C2FAC1FC444248ACFA47A843E'
$PIN_SERVER_PATCH='DF8AEA6854285C5C31C986652D6009BE305C55B9A78D9548F922D7D5DD192554'
$PIN_CLIENT_OFFICIAL='C5A6F76BDDAB932B4C6EE69FE699CB74B3AC53F2564FCB8FFF12CECE0E27A093'
$PIN_CLIENT_EARLIER='CC51DD4F5F544C6F3F3CC5C091E6276F0BEB05BB1F0CA49B40E3BEEB3EFDC5B5'
$PIN_CLIENT_PATCH='28C5E0629A0EAADB7152330052071669FED2859BE18D21170091F249B805256C'

function Get-Sha([string]$p){
    if([string]::IsNullOrWhiteSpace($p) -or !(Test-Path -LiteralPath $p -PathType Leaf)){ return '' }
    return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToUpperInvariant()
}

function Add-UuCandidate([string]$p, $list, $seen){
    if([string]::IsNullOrWhiteSpace($p)){ return }
    $key=$p.Trim().Trim('"')
    if($key -and $seen.Add($key)){ $list.Add($key) | Out-Null }
}

function Test-UuBin([string]$dir){
    if([string]::IsNullOrWhiteSpace($dir)){ return $null }
    $d=$dir.Trim().Trim('"')
    if($d -match ',\d+$'){ $d=($d -replace ',\d+$','') }
    if(Test-Path -LiteralPath $d -PathType Leaf){ $d=Split-Path -Parent $d }
    foreach($cand in @($d, (Join-Path $d 'bin'))){
        if((Test-Path -LiteralPath (Join-Path $cand 'GameViewerServer.exe') -PathType Leaf) -and
           (Test-Path -LiteralPath (Join-Path $cand 'GameViewer.exe') -PathType Leaf)){
            return (Resolve-Path -LiteralPath $cand).Path
        }
    }
    return $null
}

function Find-UuBin([string]$explicit){
    $list=New-Object System.Collections.Generic.List[string]
    $seen=New-Object 'System.Collections.Generic.HashSet[string]'
    Add-UuCandidate $explicit $list $seen
    foreach($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:LOCALAPPDATA, $env:APPDATA)){
        if(![string]::IsNullOrWhiteSpace($base)){
            Add-UuCandidate (Join-Path $base 'Netease\GameViewer\bin') $list $seen
            Add-UuCandidate (Join-Path $base 'Programs\Netease\GameViewer\bin') $list $seen
            Add-UuCandidate (Join-Path $base 'Netease\GameViewer') $list $seen
        }
    }
    # Uninstall registry entries (HKLM 64/32-bit and HKCU).
    foreach($rk in @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )){
        try {
            Get-ItemProperty -Path $rk -ErrorAction SilentlyContinue |
                Where-Object { ([string]$_.DisplayName -match 'GameViewer|UU远程|UU 远程|网易UU远程') -or ([string]$_.InstallLocation -match 'GameViewer') -or ([string]$_.DisplayIcon -match 'GameViewer') } |
                ForEach-Object {
                    if($_.InstallLocation){ Add-UuCandidate ([string]$_.InstallLocation) $list $seen }
                    if($_.DisplayIcon){
                        $di=([string]$_.DisplayIcon) -replace ',\d+$',''
                        Add-UuCandidate (Split-Path -Parent $di) $list $seen
                    }
                }
        } catch {}
    }
    # Currently running UU components.
    foreach($pn in @('GameViewer','GameViewerServer','GameViewerLauncher','GameViewerService')){
        try {
            Get-Process -Name $pn -ErrorAction SilentlyContinue | ForEach-Object {
                if($_.Path){ Add-UuCandidate (Split-Path -Parent $_.Path) $list $seen }
            }
        } catch {}
    }
    # Desktop / Start Menu shortcuts pointing at UU.
    $dirs=@(
        (Join-Path $env:PUBLIC 'Desktop'),
        (Join-Path $env:USERPROFILE 'Desktop'),
        (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),
        (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs')
    )
    try {
        $wsh=New-Object -ComObject WScript.Shell
        foreach($d in $dirs){
            if(Test-Path -LiteralPath $d){
                Get-ChildItem -LiteralPath $d -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -match 'UU|GameViewer' } |
                    ForEach-Object {
                        try {
                            $sc=$wsh.CreateShortcut($_.FullName)
                            if($sc.TargetPath){ Add-UuCandidate (Split-Path -Parent $sc.TargetPath) $list $seen }
                        } catch {}
                    }
            }
        }
    } catch {}
    foreach($c in $list){
        $ok=Test-UuBin $c
        if($ok){ return $ok }
    }
    return ''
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
function Get-State([string]$cur, [string]$want, [string]$official, [string]$earlier){
    if(!$cur){ return 'MISSING' }
    if($cur -eq $want){ return 'PATCHED' }
    if($cur -eq $official){ return 'NOT_PATCHED' }
    if($earlier -and $cur -eq $earlier){ return 'NOT_PATCHED' }
    return 'UNKNOWN_VERSION'
}

$bin=Find-UuBin $UuPath
if(!$bin){
    Write-Output 'UU_PATH=MISSING'
    Write-Output 'UU_PATH_FOUND=NO'
    Write-Output 'SERVER_STATE=MISSING'
    Write-Output 'CLIENT_STATE=MISSING'
    Write-Output 'RESULT=NOT_FOUND'
    return
}
$server=Join-Path $bin 'GameViewerServer.exe'
$client=Join-Path $bin 'GameViewer.exe'

$wantServer=$PIN_SERVER_PATCH
$wantClient=$PIN_CLIENT_PATCH
$artServer=Get-Sha $patchedServer
$artClient=Get-Sha $patchedClient
$artifactsOk=(($artServer -eq $wantServer) -and ($artClient -eq $wantClient))

$curServer=Get-Sha $server
$curClient=Get-Sha $client
$stateServer=Get-State $curServer $wantServer $PIN_SERVER_OFFICIAL ''
$stateClient=Get-State $curClient $wantClient $PIN_CLIENT_OFFICIAL $PIN_CLIENT_EARLIER

Write-Output "UU_PATH=$bin"
Write-Output 'UU_PATH_FOUND=YES'
Write-Output ("ARTIFACTS_OK=" + $(if($artifactsOk){'YES'}else{'NO'}))
Write-Output "SERVER_EXPECTED=$wantServer"
Write-Output "SERVER_CURRENT=$curServer"
Write-Output "SERVER_STATE=$stateServer"
Write-Output "CLIENT_EXPECTED=$wantClient"
Write-Output "CLIENT_CURRENT=$curClient"
Write-Output "CLIENT_STATE=$stateClient"

if($CheckOnly){ return }

if(!$artifactsOk){
    throw "补丁产物缺失或哈希与固定值不匹配 (server=$artServer client=$artClient)"
}

$result='PATCHED'

# ---- server patch (in-place, service always restarted) ----
if($curServer -ne $wantServer){
    if($curServer -eq $PIN_SERVER_OFFICIAL){
        Stop-UU
        try {
            Copy-Item -LiteralPath $patchedServer -Destination $server -Force -ErrorAction Stop
            $after=Get-Sha $server
            if($after -ne $wantServer){ throw "服务端补丁校验失败: $after" }
            Write-Output 'SERVER_PATCHED=YES'
        } finally {
            Start-UU
            Write-Output 'SERVICE_RESTARTED=YES'
        }
    } else {
        Write-Output 'SERVER_PATCHED=NO_UNSUPPORTED'
        $result='PARTIAL'
    }
} else {
    Write-Output 'SERVER_PATCHED=ALREADY'
}

# ---- client patch ----
if($curClient -ne $wantClient){
    if(($curClient -eq $PIN_CLIENT_OFFICIAL) -or ($curClient -eq $PIN_CLIENT_EARLIER)){
        Get-Process GameViewer -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 800
        $backup=Join-Path $root 'backup\GameViewer.exe.orig'
        if(!(Test-Path -LiteralPath $backup -PathType Leaf)){
            if($curClient -eq $PIN_CLIENT_OFFICIAL){
                Copy-Item -LiteralPath $client -Destination $backup -Force -ErrorAction Stop
            } elseif((Get-Sha $officialClient) -eq $PIN_CLIENT_OFFICIAL){
                Copy-Item -LiteralPath $officialClient -Destination $backup -Force -ErrorAction Stop
            }
        }
        Copy-Item -LiteralPath $patchedClient -Destination $client -Force -ErrorAction Stop
        $afterClient=Get-Sha $client
        if($afterClient -ne $wantClient){ throw "客户端补丁校验失败: $afterClient" }
        Write-Output 'CLIENT_PATCHED=YES'
    } else {
        Write-Output 'CLIENT_PATCHED=NO_UNSUPPORTED'
        $result='PARTIAL'
    }
} else {
    Write-Output 'CLIENT_PATCHED=ALREADY'
}
Write-Output "RESULT=$result"
