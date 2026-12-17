$ErrorActionPreference='SilentlyContinue'
"=== admin ==="
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
$p=New-Object Security.Principal.WindowsPrincipal($id)
"Elevated=" + $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
"=== spacedesk package in store ==="
Get-WindowsDriver -Online | Where-Object {$_.OriginalFileName -like '*spacedesk*'} | Select-Object Driver,OriginalFileName,ClassName,ProviderName,Version | Format-List
"=== oem inf ==="
Get-ChildItem C:\Windows\INF\oem*.inf | Where-Object {(Get-Content $_.FullName -TotalCount 5 | Out-String) -match 'spacedesk'} | Select-Object Name,Length | Format-List
"=== device problem ==="
Get-PnpDevice -InstanceId 'SWD\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Problem,ProblemDescription,Present
"=== IndirectKmd service ==="
sc.exe query IndirectKmd
"=== UMDF host errors (last 3 days) ==="
Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-User-Mode Driver Framework/Operational';StartTime=(Get-Date).AddDays(-3)} -MaxEvents 30 | Select-Object TimeCreated,Id,LevelDisplayName,Message | Format-List
