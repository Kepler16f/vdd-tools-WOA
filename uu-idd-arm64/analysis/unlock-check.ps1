query session 2>&1
Get-Process LogonUI -ErrorAction SilentlyContinue | Select-Object Id,StartTime | Format-Table -AutoSize
