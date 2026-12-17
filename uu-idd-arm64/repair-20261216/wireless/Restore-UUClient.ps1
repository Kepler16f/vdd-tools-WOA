[CmdletBinding()]
param([switch]$Official,[switch]$Rehearse)
$ErrorActionPreference='Stop'
$dir='C:/dev/vd/uu-idd-arm64/repair-20261216/wireless'
$file='C:/Program Files/Netease/GameViewer/bin/GameViewer.exe'
if ($Rehearse) {$file="$dir/rehearsal.exe"}
$source="$dir/before.exe.bak"
$want='CC51DD4F5F544C6F3F3CC5C091E6276F0BEB05BB1F0CA49B40E3BEEB3EFDC5B5'
if($Official){
 $source="$dir/official.exe.bak"
 $want='C5A6F76BDDAB932B4C6EE69FE699CB74B3AC53F2564FCB8FFF12CECE0E27A093'
}
function Get-ClientDigest($p){
 $sha=[Security.Cryptography.SHA256]::Create()
 $f=[IO.File]::OpenRead($p)
 try{[BitConverter]::ToString($sha.ComputeHash($f)).Replace('-','')}
 finally{$f.Dispose();$sha.Dispose()}
}
if((Get-ClientDigest $source) -ne $want){throw 'Backup hash mismatch'}
$current=Get-ClientDigest $file
if($current -eq $want){'Already restored';return}
if($current -ne '28C5E0629A0EAADB7152330052071669FED2859BE18D21170091F249B805256C'){throw 'Client version changed. No overwrite.'}
if(!$Rehearse -and (Get-Process -Name GameViewer -ErrorAction SilentlyContinue)){throw 'Exit UU first.'}
Copy-Item -LiteralPath $source -Destination $file -Force
if((Get-ClientDigest $file) -ne $want){throw 'Restore failed'}
"Restored $file SHA256=$want"
