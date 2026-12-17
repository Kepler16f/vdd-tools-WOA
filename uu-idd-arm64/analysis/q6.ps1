$ErrorActionPreference='SilentlyContinue'
Get-Process | Where-Object {$_.ProcessName -match 'GameViewer|UU'} | Select-Object Id,ProcessName,MainWindowTitle,StartTime | Format-Table -AutoSize
Get-Service GameViewerService | Select-Object Status,StartType | Format-List
