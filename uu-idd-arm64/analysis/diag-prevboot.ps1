$ErrorActionPreference='SilentlyContinue'
"=== events 23:10-23:27 ==="
Get-WinEvent -FilterHashtable @{LogName='System';StartTime=(Get-Date '2026-12-16 23:10:00');EndTime=(Get-Date '2026-12-16 23:27:30');Level=1,2,3} -MaxEvents 40 |
  Select-Object TimeCreated,Id,ProviderName,Message | Format-List
"=== display 23:10-23:27 ==="
Get-WinEvent -FilterHashtable @{ProviderName='Display';StartTime=(Get-Date '2026-12-16 23:10:00');EndTime=(Get-Date '2026-12-16 23:27:30')} -MaxEvents 30 |
  Select-Object TimeCreated,Id,Message | Format-List
"=== app errors 23:10-23:27 ==="
Get-WinEvent -FilterHashtable @{LogName='Application';StartTime=(Get-Date '2026-12-16 23:10:00');EndTime=(Get-Date '2026-12-16 23:27:30');Level=1,2} -MaxEvents 30 |
  Select-Object TimeCreated,Id,ProviderName,Message | Format-List
"=== dumps ==="
Get-ChildItem C:\Windows\LiveKernelReports -Recurse -Include *.dmp -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 5 FullName,Length,LastWriteTime
Get-ChildItem C:\Windows\Minidump -Include *.dmp -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 5 FullName,Length,LastWriteTime
