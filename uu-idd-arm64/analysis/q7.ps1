$ErrorActionPreference='SilentlyContinue'
$paths=@("$env:LOCALAPPDATA\Netease","$env:APPDATA\Netease","C:\ProgramData\Netease","C:\Program Files\Netease\GameViewer")
foreach($p in $paths){
  if(Test-Path $p){
    Get-ChildItem $p -Recurse -Include *.log,*.txt -ErrorAction SilentlyContinue |
      Where-Object {$_.LastWriteTime -gt (Get-Date).AddHours(-2)} |
      Select-Object FullName,Length,LastWriteTime
  }
}
