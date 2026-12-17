$ErrorActionPreference='SilentlyContinue'
"=== LiveKernelReports ==="
Get-ChildItem C:\Windows\LiveKernelReports -Recurse -Include *.dmp -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 8 FullName,Length,LastWriteTime | Format-List
"=== Minidump ==="
Get-ChildItem C:\Windows\Minidump -Include *.dmp -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 8 FullName,Length,LastWriteTime | Format-List
"=== WER report dirs modified 23:10-23:27 ==="
Get-ChildItem 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive','C:\ProgramData\Microsoft\Windows\WER\ReportQueue' -Directory -ErrorAction SilentlyContinue |
  Where-Object {$_.LastWriteTime -gt (Get-Date '2026-12-16 23:05:00') -and $_.LastWriteTime -lt (Get-Date '2026-12-16 23:28:00')} |
  Select-Object FullName,LastWriteTime | Format-List
"=== App errors 23:15-23:27 ==="
Get-WinEvent -FilterHashtable @{LogName='Application';StartTime=(Get-Date '2026-12-16 23:15:00');EndTime=(Get-Date '2026-12-16 23:27:30');Level=1,2} -MaxEvents 20 |
  Select-Object TimeCreated,Id,ProviderName,Message | Format-List
