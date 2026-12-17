$ErrorActionPreference='Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$pidTarget=16816
$root=[System.Windows.Automation.AutomationElement]::RootElement
$cond=New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty,$pidTarget)
$win=$root.FindFirst([System.Windows.Automation.TreeScope]::Children,$cond)
if(!$win){ Write-Output 'NO_WINDOW'; exit 1 }
Write-Output ("WINDOW=" + $win.Current.Name + " hwnd=" + $win.Current.NativeWindowHandle)
$all=$win.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
Write-Output ("TOTAL=" + $all.Count)
$hits=@()
foreach($e in $all){
  $n=$e.Current.Name
  if($n -match '副屏|虚拟|超级|second|Second|屏幕'){
    $r=$e.Current.BoundingRectangle
    Write-Output ("[" + $e.Current.ControlType.ProgrammaticName + "] name=" + $n + " id=" + $e.Current.AutomationId + " rect=" + [int]$r.X + "," + [int]$r.Y + "," + [int]$r.Width + "," + [int]$r.Height)
    $hits += $e
  }
}
Write-Output ("HITS=" + $hits.Count)
