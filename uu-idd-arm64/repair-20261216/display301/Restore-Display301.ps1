[CmdletBinding()]
param([switch]$Rehearse,[switch]$Apply)
$ErrorActionPreference='Stop'
$dir='C:/dev/vd/uu-idd-arm64/repair-20261216/display301'
$bin='C:/Program Files/Netease/GameViewer/bin'
$dest="$bin/GameViewerServer.exe"
$before='DF8AEA6854285C5C31C986652D6009BE305C55B9A78D9548F922D7D5DD192554'
$after='29F6217AA3918943808AC8165C32740548AE6E8698056FE823B81BC658DE087C'
function Get-DisplayDigest($p){
 $sha=[Security.Cryptography.SHA256]::Create()
 $f=[IO.File]::OpenRead($p)
 try{[BitConverter]::ToString($sha.ComputeHash($f)).Replace('-','')}
 finally{$f.Dispose();$sha.Dispose()}
}
$old="$dir/GameViewerServer.exe.before"
$new="$dir/GameViewerServer.exe"
if((Get-DisplayDigest $old) -ne $before -or (Get-DisplayDigest $new) -ne $after){throw 'Backup or copy changed'}
if($Rehearse){$dest="$dir/rehearsal.exe"}
if(!$Apply){$before,$after=$after,$before;$old,$new=$new,$old}
if((Get-DisplayDigest $dest) -eq $after){'Already applied';return}
if((Get-DisplayDigest $dest) -ne $before){throw 'Unknown UU build'}
if(!$Rehearse){
 if($Apply -and ((Get-DisplayDigest 'C:/Windows/System32/drivers/UMDF/GameViewerIddDriver.dll') -ne 'DC1F96120A4D253F96649205D5034D792A3E5371D0A7F1AB987BD2A7CD7E9874')){throw 'Adapter changed'}
 $running=(Get-Service -Name GameViewerService).Status -eq 'Running'
 $expected=[IO.Path]::GetFullPath($bin)
 $known=@(Get-Process -Name GameViewer,GameViewerHealthd,GameViewerServer -ErrorAction SilentlyContinue)
 foreach($p in $known){if([IO.Path]::GetDirectoryName($p.Path) -ne $expected){throw 'Unexpected UI installation path'}}
}
try {
 if(!$Rehearse){
  if($running){Stop-Service -Name GameViewerService}
  Start-Sleep -Seconds 2
  foreach($p in $known){if(!$p.HasExited){Stop-Process -InputObject $p -Force -ErrorAction Stop}}
  Start-Sleep -Seconds 1
  if(Get-Process GameViewerServer -ErrorAction SilentlyContinue){throw 'Server still running'}
 }
 if((Get-DisplayDigest $dest) -ne $before){throw 'Client changed during operation'}
 try{
  Copy-Item -LiteralPath $new -Destination $dest -Force
  if((Get-DisplayDigest $dest) -ne $after){throw 'Deployment hash mismatch'}
 }catch{
  if((Get-DisplayDigest $dest) -ne $before){Copy-Item -LiteralPath $old -Destination $dest -Force}
  throw
 }
 "Verified $dest SHA256=$after"
} finally {
 if(!$Rehearse -and $running){Start-Service GameViewerService}
}
