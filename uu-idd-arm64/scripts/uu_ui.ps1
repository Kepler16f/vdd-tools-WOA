param(
    [int]$ClickX = -1,
    [int]$ClickY = -1,
    [string]$OutBefore = "C:\dev\vd\uu-idd-arm64\analysis\ui_before.png",
    [string]$OutAfter  = "C:\dev\vd\uu-idd-arm64\analysis\ui_after.png",
    [int]$TargetPid = 16136,
    [switch]$DumpTree
)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class NativeMouse {
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
    public static void Click(int x, int y) {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(120);
        mouse_event(2, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(80);
        mouse_event(4, 0, 0, 0, UIntPtr.Zero);
    }
}
"@

function Save-Screenshot([string]$path) {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $w = [Math]::Min(1280, $b.Width)
    $h = [int]($b.Height * ($w / $b.Width))
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.CopyFromScreen(0, 0, 0, 0, $b.Size)
    $g.Dispose()
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

$root = [System.Windows.Automation.AutomationElement]::RootElement
$cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $TargetPid)
$win = $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $cond)
if ($win -ne $null) {
    [NativeMouse]::ShowWindow([IntPtr]$win.Current.NativeWindowHandle, 9) | Out-Null
    [NativeMouse]::SetForegroundWindow([IntPtr]$win.Current.NativeWindowHandle) | Out-Null
    Start-Sleep -Milliseconds 300
}
Save-Screenshot $OutBefore
if ($ClickX -ge 0 -and $ClickY -ge 0) {
    [NativeMouse]::Click($ClickX, $ClickY)
    Start-Sleep -Seconds 2
    Save-Screenshot $OutAfter
}
if ($DumpTree) {
    if ($win -eq $null) { Write-Output "no window"; return }
    $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
    Write-Output ("TREE total=" + $all.Count)
    foreach ($e in $all) {
        $n = $e.Current.Name; $aid = $e.Current.AutomationId; $r = $e.Current.BoundingRectangle
        if ($n -or $aid -match "second|Virtual|Screen|Dialog|Popup") {
            Write-Output ("[" + $e.Current.ControlType.ProgrammaticName + "] name=" + $n + " | id=" + $aid + " | rect=" + [int]$r.X + "," + [int]$r.Y + "," + [int]$r.Width + "," + [int]$r.Height)
        }
    }
}
