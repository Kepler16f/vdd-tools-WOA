$ErrorActionPreference='SilentlyContinue'
$providers='Display','Microsoft-Windows-WUDF','Microsoft-Windows-User-Mode Driver Framework','Microsoft-Windows-DxgKrnl','Microsoft-Windows-Kernel-Power','Application Error','Windows Error Reporting','Application Popup'
foreach($provider in $providers){
  "=== $provider ==="
  Get-WinEvent -FilterHashtable @{ProviderName=$provider;StartTime=(Get-Date).AddDays(-1)} -MaxEvents 20 |
    Select-Object TimeCreated,Id,LevelDisplayName,ProviderName,Message | Format-List
}
"=== Kernel-Power / shutdown IDs ==="
Get-WinEvent -FilterHashtable @{LogName='System';Id=41,6008,4101,1001,1000;StartTime=(Get-Date).AddDays(-1)} -MaxEvents 30 |
  Select-Object TimeCreated,Id,ProviderName,Message | Format-List
