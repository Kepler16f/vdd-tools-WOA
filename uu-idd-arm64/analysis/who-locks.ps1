$ErrorActionPreference='SilentlyContinue'
"=== device ==="
Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER' | Format-List Status,Present,Problem
"=== WUDFHost processes ==="
Get-Process WUDFHost | ForEach-Object {
  $p=$_
  $mods=@($p.Modules | Where-Object {$_.FileName -match 'spacedesk|GameViewer'})
  [pscustomobject]@{PID=$p.Id; Start=$p.StartTime; Mods=($mods.FileName -join ';')}
} | Format-Table -AutoSize -Wrap
"=== loaded module search ==="
Get-Process WUDFHost | ForEach-Object { $p=$_; $p.Modules | Where-Object {$_.FileName -match 'spacedesk|GameViewer'} | Select-Object @{n='PID';e={$p.Id}},FileName,ModuleName } | Format-Table -AutoSize
