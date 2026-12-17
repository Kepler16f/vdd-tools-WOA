$ErrorActionPreference='SilentlyContinue'
$d=Get-ChildItem 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive' -Directory | Where-Object {$_.Name -like 'Critical_DWM*'} | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if($d){ "=== " + $d.FullName; Get-ChildItem $d.FullName | Select-Object Name,Length,LastWriteTime | Format-Table -AutoSize; Get-Content (Join-Path $d.FullName 'Report.wer') | Select-String -Pattern 'EventType|Sig\[|DynamicSig|Response|AppName|Fault|Hang|Problem|OsInfo' | Select-Object -First 40 }
$k=Get-ChildItem 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive' -Directory | Where-Object {$_.Name -like 'Kernel_*'} | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if($k){ "=== " + $k.FullName; Get-ChildItem $k.FullName | Select-Object Name,Length,LastWriteTime | Format-Table -AutoSize; Get-Content (Join-Path $k.FullName 'Report.wer') | Select-Object -First 55 }
"=== WATCHDOG4401 dir ==="
Get-ChildItem 'C:\Windows\LiveKernelReports\WATCHDOG4401' | Select-Object Name,Length,LastWriteTime | Format-Table -AutoSize
"=== DWM app errors today ==="
Get-WinEvent -FilterHashtable @{LogName='Application';ProviderName='Application Error','Windows Error Reporting';StartTime=(Get-Date '2026-12-16 23:00:00');EndTime=(Get-Date '2026-12-16 23:28:00')} -MaxEvents 15 | Select-Object TimeCreated,Id,Message | Format-List
