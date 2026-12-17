param(
    [switch]$SkipPackageStage
)
$ErrorActionPreference='Stop'
$root = Split-Path -Parent $PSScriptRoot
$srcDll=Join-Path $root 'build-flex\GameViewerIddDriver.dll'
$devgenSrc=Join-Path $root 'wdkroot\wdk-arm64\c\tools\10.0.26100.0\ARM64\devgen.exe'
$devconSrc=Join-Path $root 'wdkroot\wdk-arm64\c\tools\10.0.26100.0\ARM64\devcon.exe'
$pkg=Join-Path $root 'vendor\spacedesk_pkg\spacedeskdisplay.inf'
$bundle='C:\Program Files\UU-VDD'
$umdf=Join-Path $env:SystemRoot 'System32\drivers\UMDF'
$inst='ROOT\DEVGEN\GAMEVIEWERIDDDRIVER'
$swd='SWD\DEVGEN\GameViewerIddDriver'

if(!(Test-Path $srcDll)){ throw "missing $srcDll" }
New-Item -ItemType Directory -Force $bundle | Out-Null

function Find-SpacedeskInf {
    $rows=@(Get-WindowsDriver -Online | Where-Object { $_.OriginalFileName -like '*spacedeskdisplay.inf' })
    if($rows.Count -eq 0){ return $null }
    foreach($f in Get-ChildItem (Join-Path $env:SystemRoot 'INF') -Filter 'oem*.inf'){
        if((Get-Content $f.FullName -TotalCount 3 | Out-String) -match 'spacedesk'){
            return $f.FullName
        }
    }
    return $null
}

$inf=Find-SpacedeskInf
if(!$inf -and !$SkipPackageStage){
    Write-Output 'staging spacedesk WHQL package...'
    & pnputil /add-driver $pkg /install | Out-Null
    $inf=Find-SpacedeskInf
}
if(!$inf){ throw 'spacedesk WHQL package is not in the driver store' }

Copy-Item $devgenSrc (Join-Path $bundle 'devgen.exe') -Force
Copy-Item $devconSrc (Join-Path $bundle 'devcon.exe') -Force
Copy-Item $srcDll (Join-Path $bundle 'GameViewerIddDriver.dll') -Force
Copy-Item (Join-Path $root 'scripts\ensure-vdd.ps1') (Join-Path $bundle 'ensure-vdd.ps1') -Force

# Migrate the old non-persistent SWD node out of the way.
$swdDev=Get-PnpDevice -InstanceId $swd -ErrorAction SilentlyContinue
if($swdDev){
    & (Join-Path $bundle 'devcon.exe') remove "@$swd" | Out-Null
    Start-Sleep -Seconds 1
}

$dev=Get-PnpDevice -InstanceId $inst -ErrorAction SilentlyContinue

# Writing the UMDF service binary must happen while the device is stopped.
if($dev -and $dev.Present){
    Disable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
    Start-Sleep -Seconds 2
}
try {
    Copy-Item -LiteralPath $srcDll -Destination (Join-Path $umdf 'spacedeskDisplayUmode1_4.dll') -Force
} catch {
    takeown /f (Join-Path $umdf 'spacedeskDisplayUmode1_4.dll') | Out-Null
    icacls (Join-Path $umdf 'spacedeskDisplayUmode1_4.dll') /grant '*S-1-5-32-544:(F)' | Out-Null
    Copy-Item -LiteralPath $srcDll -Destination (Join-Path $umdf 'spacedeskDisplayUmode1_4.dll') -Force
}
Copy-Item -LiteralPath $srcDll -Destination (Join-Path $umdf 'GameViewerIddDriver.dll') -Force

if(!$dev){
    & (Join-Path $bundle 'devgen.exe') /add /bus ROOT /instanceid GameViewerIddDriver `
        /hardwareid 'VID_DATRONICSOFT_PID_SPACEDESK_VIRTUAL_DISPLAY_0003' `
        /hardwareid 'Root\GameViewerIddDriver' `
        /hardwareid 'GameViewerIddDriver' | Out-Null
    Start-Sleep -Seconds 3
}

& (Join-Path $bundle 'devcon.exe') update $inf 'VID_DATRONICSOFT_PID_SPACEDESK_VIRTUAL_DISPLAY_0003' | Out-Null
Start-Sleep -Seconds 2

$key="HKLM:\SYSTEM\CurrentControlSet\Enum\$inst"
if(Test-Path $key){
    Set-ItemProperty -Path $key -Name DeviceDesc -Value 'GameViewer Virtual Display Adapter'
    Set-ItemProperty -Path $key -Name FriendlyName -Value 'GameViewer Virtual Display Adapter'
    Disable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
    Start-Sleep -Milliseconds 800
    Enable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
    Start-Sleep -Seconds 3
}

# devcon update can re-link the UMDF service binary from the DriverStore and
# reset its ACL. Verify content after binding and rewrite it if the package
# refresh put the old DLL back.
$dstDll=Join-Path $umdf 'spacedeskDisplayUmode1_4.dll'
$want=(Get-FileHash -LiteralPath $srcDll).Hash
if((Get-FileHash -LiteralPath $dstDll).Hash -ne $want){
    Disable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
    Start-Sleep -Seconds 2
    takeown /f $dstDll | Out-Null
    icacls $dstDll /grant '*S-1-5-32-544:(F)' | Out-Null
    Copy-Item -LiteralPath $srcDll -Destination $dstDll -Force
    Copy-Item -LiteralPath $srcDll -Destination (Join-Path $umdf 'GameViewerIddDriver.dll') -Force
    Enable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
    Start-Sleep -Seconds 3
    if((Get-FileHash -LiteralPath $dstDll).Hash -ne $want){ throw 'UMDF DLL restore failed' }
}

# Boot guard: the ROOT node normally survives by itself; repair it if an
# updater removes the device node or the UMDF DLL.
$action=New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\Program Files\UU-VDD\ensure-vdd.ps1"'
$trigger=New-ScheduledTaskTrigger -AtStartup
$principal=New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$settings=New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
Register-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot' -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null

$dev=Get-PnpDevice -InstanceId $inst -ErrorAction SilentlyContinue
$dev | Format-List Status,Present,Problem,Class,FriendlyName
Get-CimInstance Win32_VideoController | Where-Object { $_.Name -match 'GameViewer' } | Select-Object Name,Status | Format-Table -AutoSize
if(!$dev -or $dev.Status -ne 'OK'){ throw 'virtual display device did not start' }
