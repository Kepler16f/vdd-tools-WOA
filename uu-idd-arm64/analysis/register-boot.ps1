$ErrorActionPreference='Stop'
Unregister-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot' -Confirm:$false -ErrorAction SilentlyContinue
Start-Sleep -Seconds 1
$action=New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\Program Files\UU-VDD\ensure-vdd.ps1"'
$trigger=New-ScheduledTaskTrigger -AtStartup
$principal=New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$settings=New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
Register-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot' -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
Get-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot' | Select-Object TaskName,State | Format-List
(Get-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot').Triggers | Format-List
(Get-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot').Principal | Format-List
