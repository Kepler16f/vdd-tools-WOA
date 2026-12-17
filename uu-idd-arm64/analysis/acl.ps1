$ErrorActionPreference='Continue'
$f='C:\Windows\System32\drivers\UMDF\spacedeskDisplayUmode1_4.dll'
Get-Item $f | Select-Object FullName,Attributes,Length,LinkType,Target | Format-List
"=== ACL ==="
(Get-Acl $f).Access | Select-Object IdentityReference,FileSystemRights,AccessControlType,IsInherited | Format-Table -AutoSize
"=== try open write ==="
try { $s=[IO.File]::Open($f,'Open','Write','None'); "OPEN WRITE OK"; $s.Close() } catch { "OPEN WRITE FAIL: $($_.Exception.Message)" }
"=== sibling write test ==="
try { Set-Content 'C:\Windows\System32\drivers\UMDF\__wtest.tmp' 'x'; "SIBLING WRITE OK"; Remove-Item 'C:\Windows\System32\drivers\UMDF\__wtest.tmp' -Force } catch { "SIBLING WRITE FAIL: $($_.Exception.Message)" }
"=== hardlinks ==="
fsutil hardlink list $f 2>&1
