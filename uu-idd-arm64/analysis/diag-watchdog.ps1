$ErrorActionPreference='SilentlyContinue'
"=== events 23:26:30-23:27:25 (all providers, warn+) ==="
Get-WinEvent -FilterHashtable @{LogName='System';StartTime=(Get-Date '2026-12-16 23:26:30');EndTime=(Get-Date '2026-12-16 23:27:25')} -MaxEvents 60 |
  Select-Object TimeCreated,Id,ProviderName,LevelDisplayName,Message | Format-List
"=== Critical_DWM latest Report.wer ==="
$d=Get-ChildItem 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive' -Directory | Where-Object {$_.Name -like 'Critical_DWM*'} | Sort-Object LastWriteTime -Descending | Select-Object -First 2
foreach($x in $d){ "--- " + $x.FullName; Get-Content (Join-Path $x.FullName 'Report.wer') -TotalCount 60 }
"=== Critical_None latest ==="
$n=Get-ChildItem 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive' -Directory | Where-Object {$_.Name -like 'Critical_None*'} | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if($n){ "--- " + $n.FullName; Get-Content (Join-Path $n.FullName 'Report.wer') -TotalCount 50 }
"=== LiveKernelReports event log ==="
Get-WinEvent -FilterHashtable @{LogName='System';Id=1001;StartTime=(Get-Date '2026-12-16 23:20:00');EndTime=(Get-Date '2026-12-16 23:28:00')} -MaxEvents 10 |
  Select-Object TimeCreated,ProviderName,Message | Format-List
