$ErrorActionPreference='Continue'
$umdf='C:\Windows\System32\drivers\UMDF'
foreach($n in 'spacedeskDisplayUmode1_4.dll','GameViewerIddDriver.dll'){
  $f=Join-Path $umdf $n
  "=== $n ==="
  Get-Item $f | Select-Object Attributes,Length,LinkType,@{n='Target';e={$_.Target -join ';'}} | Format-List
  (Get-Acl $f).Owner
  Get-FileHash $f | Select-Object Hash
}
"=== DriverStore arm64 dll ==="
$d='C:\Windows\System32\DriverStore\FileRepository\spacedeskdisplay.inf_arm64_2646e9eadb9a5429\arm64\spacedeskDisplayUmode1_4.dll'
Get-Item $d | Select-Object Length,LastWriteTime | Format-List
Get-FileHash $d | Select-Object Hash
(Get-Acl $d).Owner
