$ErrorActionPreference='Continue'
$dg='C:\Program Files\UU-VDD\devgen.exe'
"=== add ==="
& $dg /add /bus ROOT /instanceid QATEST /hardwareid 'TEST\QA' 2>&1 | Select-Object -First 4
Start-Sleep -Seconds 1
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\QATEST' -ErrorAction SilentlyContinue | Format-List Status,Present,Problem
"=== remove ==="
& $dg /remove 'ROOT\DEVGEN\QATEST' 2>&1 | Select-Object -First 4
Start-Sleep -Seconds 1
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\QATEST' -ErrorAction SilentlyContinue | Format-List Status,Present
