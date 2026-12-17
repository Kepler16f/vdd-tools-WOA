# GameViewer ARM64 virtual display - boot guard.
# The display device is ROOT-enumerated (devgen /bus ROOT), so it survives a
# reboot by itself. This task only repairs the two things that can be undone
# by an update: a missing device node and a replaced UMDF DLL.
$ErrorActionPreference = 'Continue'
$base = Split-Path -Parent $MyInvocation.MyCommand.Path
$log  = Join-Path $base 'ensure-vdd.log'
$inst = 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER'
$dll  = Join-Path $base 'GameViewerIddDriver.dll'
$umdfDir = Join-Path $env:SystemRoot 'System32\drivers\UMDF'
$umdf = Join-Path $umdfDir 'spacedeskDisplayUmode1_4.dll'
$umdf2 = Join-Path $umdfDir 'GameViewerIddDriver.dll'
$devgen = Join-Path $base 'devgen.exe'
$devcon = Join-Path $base 'devcon.exe'

function Log([string]$m) {
    Add-Content -LiteralPath $log -Value ("{0} {1}" -f (Get-Date -Format s), $m) -Encoding UTF8
}

function Same-Hash($a, $b) {
    if (!(Test-Path -LiteralPath $a) -or !(Test-Path -LiteralPath $b)) { return $false }
    return (Get-FileHash -LiteralPath $a).Hash -eq (Get-FileHash -LiteralPath $b).Hash
}

function Copy-DriverDll {
    if (!(Test-Path -LiteralPath $dll)) { Log "missing source dll $dll"; return $false }
    $want = (Get-FileHash -LiteralPath $dll).Hash
    if ((Test-Path -LiteralPath $umdf) -and (Get-FileHash -LiteralPath $umdf).Hash -eq $want) { return $true }
    $dev = Get-PnpDevice -InstanceId $inst -ErrorAction SilentlyContinue
    if ($dev -and $dev.Present) {
        Disable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
        Start-Sleep -Seconds 2
    }
    try {
        Copy-Item -LiteralPath $dll -Destination $umdf -Force -ErrorAction Stop
    } catch {
        Log "copy failed: $($_.Exception.Message)"
        # DriverStore hardlinks are owned by TrustedInstaller after a package
        # refresh; take the link back before writing through it.
        takeown /f $umdf | Out-Null
        icacls $umdf /grant '*S-1-5-32-544:(F)' | Out-Null
        try { Copy-Item -LiteralPath $dll -Destination $umdf -Force -ErrorAction Stop }
        catch { Log "copy retry failed: $($_.Exception.Message)"; return $false }
    }
    Copy-Item -LiteralPath $dll -Destination $umdf2 -Force -ErrorAction SilentlyContinue
    if ($dev -and $dev.Present) {
        Enable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
        Start-Sleep -Seconds 3
    }
    Log "dll updated to $want"
    return $true
}

$ok = Copy-DriverDll

$dev = Get-PnpDevice -InstanceId $inst -ErrorAction SilentlyContinue
if ($dev -and $dev.Present -and $dev.Status -eq 'OK') {
    Log "device present and OK"
    exit 0
}

if ($dev) {
    Log "removing stale device node"
    & $devgen /remove $inst 2>&1 | Out-Null
    Start-Sleep -Seconds 1
}

Log "creating ROOT device"
& $devgen /add /bus ROOT /instanceid GameViewerIddDriver /hardwareid 'VID_DATRONICSOFT_PID_SPACEDESK_VIRTUAL_DISPLAY_0003' /hardwareid 'Root\GameViewerIddDriver' /hardwareid 'GameViewerIddDriver' 2>&1 | Out-Null
Start-Sleep -Seconds 3

$inf = Join-Path $env:SystemRoot 'INF\oem109.inf'
if (!(Test-Path -LiteralPath $inf)) {
    $found = Get-ChildItem (Join-Path $env:SystemRoot 'INF') -Filter 'oem*.inf' -ErrorAction SilentlyContinue |
        Where-Object { (Get-Content $_.FullName -TotalCount 3 -ErrorAction SilentlyContinue | Out-String) -match 'spacedesk' } |
        Select-Object -First 1
    if ($found) { $inf = $found.FullName }
}
if (Test-Path -LiteralPath $inf) {
    & $devcon update $inf 'VID_DATRONICSOFT_PID_SPACEDESK_VIRTUAL_DISPLAY_0003' 2>&1 | Out-Null
    Start-Sleep -Seconds 3
} else {
    Log "spacedesk INF missing; device needs the WHQL package staged again"
}

$key = "HKLM:\SYSTEM\CurrentControlSet\Enum\$inst"
if (Test-Path -LiteralPath $key) {
    Set-ItemProperty -LiteralPath $key -Name DeviceDesc -Value 'GameViewer Virtual Display Adapter' -ErrorAction SilentlyContinue
    Set-ItemProperty -LiteralPath $key -Name FriendlyName -Value 'GameViewer Virtual Display Adapter' -ErrorAction SilentlyContinue
    Disable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
    Start-Sleep -Milliseconds 800
    Enable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
    Start-Sleep -Seconds 3
}

# devcon update can re-link the original UMDF DLL from the DriverStore and
# reset its ACL. Re-verify the hash after binding and rewrite if needed.
$ok = Copy-DriverDll
if (!$ok) { Log "post-update UMDF DLL verification failed" }

$dev = Get-PnpDevice -InstanceId $inst -ErrorAction SilentlyContinue
Log ("final status={0} present={1} dll_ok={2}" -f $dev.Status, $dev.Present, $ok)
if ($ok -and $dev -and $dev.Present -and $dev.Status -eq 'OK') { exit 0 } else { exit 1 }
