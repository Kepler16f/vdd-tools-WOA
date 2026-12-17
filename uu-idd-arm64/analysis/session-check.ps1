$ErrorActionPreference='SilentlyContinue'
"=== sessions ==="
query session 2>&1
"=== LogonUI ==="
Get-Process LogonUI -ErrorAction SilentlyContinue | Select-Object Id,StartTime
"=== foreground/session ==="
(Get-Process -Id $PID).SessionId
"=== device ==="
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem
"=== monitors ==="
Get-PnpDevice -Class Monitor | Where-Object {$_.FriendlyName -match 'Default|spacedesk|GameViewer'} | Select-Object Status,Present,InstanceId,FriendlyName | Format-Table -AutoSize
"=== UU ==="
Get-Process GameViewer,GameViewerServer,GameViewerHealthd -ErrorAction SilentlyContinue | Select-Object Id,ProcessName,StartTime | Format-Table -AutoSize
