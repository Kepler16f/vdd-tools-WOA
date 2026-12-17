$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
function fail($s){throw $s}
function digest($p){if(Test-Path -LiteralPath $p -PathType Leaf){return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()};return ''}
function trusted($file){
 if(!(Test-Path -LiteralPath $file -PathType Leaf)){return $false}
 $sig=Get-AuthenticodeSignature -LiteralPath $file
 return ($sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match 'NetEase')
}
function checkPath($path){
 $file=Get-Item -LiteralPath $path -Force
 while($file){
  if($file.Attributes -band [IO.FileAttributes]::ReparsePoint){fail '路径包含链接，已停止。'}
  if($file -is [IO.FileInfo]){$file=$file.Directory}else{$file=$file.Parent}
 }
}
function adminRequired{if(!$admin){fail '请先退出工具箱，再右键以管理员身份运行。'}}
function checkRule($rule){
 if(!$rule -or $rule.Description -ne $tag -or $rule.Direction -ne 'Outbound' -or $rule.Action -ne 'Block'){return $false}
 $path=($rule|Get-NetFirewallApplicationFilter).Program
 return ($path -eq $up)
}
function showResult($msg){[pscustomobject]@{message=$msg}|ConvertTo-Json -Compress}
function applyDiff($from,$dest,$steps,$expected){
 $data=[IO.File]::ReadAllBytes($from)
 foreach($item in $steps){
  $off=[Convert]::ToInt32($item.offset,16)
  if($item.old.Length -ne $item.new.Length){fail '补丁长度不符'}
  for($i=0;$i -lt $item.old.Length;$i+=2){
   $at=$off+[int]($i/2)
   if($data[$at] -ne [Convert]::ToByte($item.old.Substring($i,2),16)){fail '原始字节不符'}
   $data[$at]=[Convert]::ToByte($item.new.Substring($i,2),16)
  }
 }
 $f=[IO.File]::Open($dest,'CreateNew','Write','None')
 try{$f.Write($data,0,$data.Length)}finally{$f.Dispose()}
 if((digest $dest) -ne $expected){fail '副本校验失败'}
}
function replaceOne($file,$before,$after,$steps,$undo){
 checkPath $file
 if((digest $file) -ne $before){fail '文件已变更，未写入'}
 $save="$file.deskguard-$before.bak"
 if(!(Test-Path -LiteralPath $save)){[IO.File]::Copy($file,$save,$false)}
 checkPath $save
 if((digest $save) -ne $before){fail '备份校验失败'}
 $temp="$file.$([guid]::NewGuid()).tmp"
 $prev="$file.$([guid]::NewGuid()).previous"
 try{
  if($undo){
   $pristine="$file.deskguard-$after.bak"
   checkPath $pristine
   if((digest $pristine) -ne $after -or !(trusted $pristine)){fail '找不到工具箱保存的官方原件，未回退'}
   [IO.File]::Copy($pristine,$temp,$false)
  }else{
   if(!(trusted $save)){fail '无法验证网易签名'}
   applyDiff $save $temp $steps $after
  }
  if((digest $temp) -ne $after -or (digest $file) -ne $before){fail '替换前校验失败'}
  [IO.File]::Replace($temp,$file,$prev)
  if((digest $prev) -ne $before -or (digest $file) -ne $after){
   [IO.File]::Replace($prev,$file,$temp)
   fail '文件在操作中有变化，已恢复'
  }
  [IO.File]::Delete($prev)
 }finally{if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}
try{
 $admin=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
 $name='DeskGuard.UU.UpgradeOnly.v1'
 $tag='DeskGuard: outbound Upgrade.exe only'
 $cfg=ConvertFrom-Json $profileData
 $cc=$cfg.client
 $ss=$cfg.server
 $pkg=Join-Path $env:DESKGUARD_HOME 'driver'
 $inf=Join-Path $pkg 'GameViewerIddDriver.inf'
 $dll=Join-Path $pkg 'GameViewerIddDriver.dll'
 $cat=Join-Path $pkg 'GameViewerIddDriver.cat'
 $package='缺少驱动包'
 if((Test-Path -LiteralPath $cat) -and (Test-Path -LiteralPath $inf) -and (Test-Path -LiteralPath $dll)){
  $signature=Get-AuthenticodeSignature -LiteralPath $cat
  if((digest $inf) -ne $cfg.inf -or (digest $dll) -ne $cfg.dll){$package='包版本不匹配'}
  elseif($signature.Status -eq 'Valid' -and $signature.SignerCertificate.Subject -match 'Microsoft Windows Hardware Compatibility Publisher'){$package='签名已验证'}
  else{$package="CAT: $($signature.Status)"}
 }
 $roots=@("$env:ProgramFiles\Netease\GameViewer","$([Environment]::GetFolderPath('ProgramFilesX86'))\Netease\GameViewer")
 $proc=Get-Process -Name GameViewer -ErrorAction SilentlyContinue|Select-Object -First 1
 if($proc -and $proc.Path){$roots=@((Split-Path (Split-Path $proc.Path)))+$roots}
 $root=$roots|Where-Object {Test-Path -LiteralPath "$_\bin\GameViewer.exe"}|Select-Object -First 1
 if($action -eq 'rehearse'){$root=Join-Path $env:DESKGUARD_HOME 'fixture'}
 $bin="$root\bin"
 $ui="$bin\GameViewer.exe"
 $server="$bin\GameViewerServer.exe"
 $up="$bin\Upgrade.exe"
 $u=digest $ui
 $v=digest $server
 if($action -eq 'rehearse'){
  if($u -ne $cc.before -or $v -ne $ss.before){fail 'fixture hash mismatch'}
  foreach($r in @(@($ui,$cc),@($server,$ss))){
   $file=$r[0];$pair=$r[1]
   replaceOne $file $pair.before $pair.after $pair.changes $false
   replaceOne $file $pair.after $pair.before @() $true
   if((digest $file) -ne $pair.before){fail 'restore mismatch'}
  }
  showResult 'PASS fixture: official -> modified -> verified official (client + 301)'
  exit 0
 }
 $devices=@(Get-PnpDevice -Class Display -PresentOnly -ErrorAction SilentlyContinue |Where-Object {$_.InstanceId -match 'GameViewerIddDriver' -or $_.FriendlyName -match 'DeskGuard Flex|GameViewer Virtual'})
 $active=@($devices|Where-Object Status -eq 'OK')
 $driver=digest "$env:windir\System32\drivers\UMDF\GameViewerIddDriver.dll"
 $kind=if(!$active.Count){'offline'}elseif($driver -eq $cfg.legacy){'legacy'}elseif($driver -eq $cfg.dll){'flex'}else{'unknown'}
 $rule=Get-NetFirewallRule -Name $name -ErrorAction SilentlyContinue
 $held=if($rule){if((checkRule $rule) -and $rule.Enabled -eq 'True'){'on'}else{'other'}}else{'off'}
 if($action -eq 'status'){
  $version=if($root){(Get-Item -LiteralPath $ui).VersionInfo.FileVersion}else{'未找到 UU'}
  $clientState=if(!$u){'缺失'}elseif($u -eq $cc.before){'原版'}elseif($u -eq $cc.after){'ARM64 适配版'}else{'待适配'}
  $serverState=if(!$v){'缺失'}elseif($v -eq $ss.before){'原版'}elseif($v -eq $ss.after){'301 适配版'}elseif($v -eq $cfg.local){'本机旧补丁'}else{'待适配'}
  [ordered]@{version=$version;root=$root;client=$clientState;server=$serverState;driver=$kind;package=$package;freeze=$held;admin=$admin;updater=(trusted $up);online=$active.Count;clientHash=$u;serverHash=$v;clientBackup=((digest "$ui.deskguard-$($cc.before).bak") -eq $cc.before);serverBackup=((digest "$server.deskguard-$($ss.before).bak") -eq $ss.before)} | ConvertTo-Json -Compress
  exit 0
 }
 adminRequired
 if($action -eq 'stage'){
  if($package -ne '签名已验证'){fail '需要受信任、与版本匹配的微软签名驱动包；没有写入系统。'}
  foreach($item in @($cat,$inf,$dll)){checkPath $item}
  $result=& "$env:windir\System32\pnputil.exe" /add-driver $inf /install 2>&1
  if($LASTEXITCODE -ne 0){fail "PnPUtil: $LASTEXITCODE。请检查设备管理器。"}
  showResult '驱动包已交给 Windows。入库不代表设备已连接，请重新检测。'
  exit 0
 }
 if(!$root){fail '没有找到 UU 安装目录'}
 checkPath $bin
 if($action -eq 'resume'){
  if(!(checkRule $rule)){fail '未找到匹配的工具箱规则'}
  Remove-NetFirewallRule -Name $name
  if(Get-NetFirewallRule -Name $name -ErrorAction SilentlyContinue){fail '规则仍存在'}
  showResult '已移除工具箱的升级器出站限制'
  exit 0
 }
 if(!(trusted "$bin\GameViewerLauncher.exe")){fail '启动器签名异常，未修改'}
 if($action -eq 'pause'){
  if($held -ne 'off' -or !(trusted $up) -or (Get-Item -LiteralPath $up).VersionInfo.OriginalFilename -ne 'Upgrade.exe'){fail '升级器身份或规则状态不符'}
  checkPath $up
  New-NetFirewallRule -Name $name -DisplayName 'DeskGuard | UU Upgrade only' -Description $tag -Program $up -Direction Outbound -Action Block -Profile Any -Enabled True |Out-Null
  $added=Get-NetFirewallRule -Name $name
  if(!(checkRule $added) -or $added.Enabled -ne 'True'){fail '未能核实新规则，请检查 Windows 防火墙'}
  showResult '已添加规则，仅限制 Upgrade.exe 出站。'
  exit 0
 }
 if($root -notin @("$env:ProgramFiles\Netease\GameViewer","$([Environment]::GetFolderPath('ProgramFilesX86'))\Netease\GameViewer")){fail '仅对标准 Program Files 安装写入'}
 if(Get-Process GameViewer,GameViewerServer,GameViewerHealthd,GameViewerService,Upgrade -ErrorAction SilentlyContinue){fail '请先在电脑旁退出 UU 并停止其服务，工具箱不会强制中断远控。'}
 switch($action){
  'client' {
   if($kind -notin @('flex','legacy')){fail '缺少在线兼容驱动'}
   replaceOne $ui $cc.before $cc.after $cc.changes $false
  }
  'server' {
   if($kind -ne 'legacy'){fail '仅用于旧版适配器，Flex 使用原生请求顺序'}
   replaceOne $server $ss.before $ss.after $ss.changes $false
  }
  'undo_client'{replaceOne $ui $cc.after $cc.before @() $true}
  'undo_server'{replaceOne $server $ss.after $ss.before @() $true}
  default {fail '未知操作'}
 }
 showResult '已完成替换和哈希校验，备份在原文件旁。请手动重新启动 UU。'
}catch{[Console]::Error.WriteLine($_.Exception.Message);exit 1}
