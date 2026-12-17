$ErrorActionPreference='SilentlyContinue'
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem,ProblemDescription
"=== WUDFHost ==="
Get-Process WUDFHost | Select-Object Id,StartTime | Format-Table -AutoSize
"=== app errors last 20 min ==="
Get-WinEvent -FilterHashtable @{LogName='Application';StartTime=(Get-Date).AddMinutes(-20);Level=1,2,3} -MaxEvents 15 | Select-Object TimeCreated,Id,ProviderName,Message | Format-List
"=== UMDF operational ==="
Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-User-Mode Driver Framework/Operational';StartTime=(Get-Date).AddMinutes(-20)} -MaxEvents 15 | Select-Object TimeCreated,Id,LevelDisplayName,Message | Format-List
