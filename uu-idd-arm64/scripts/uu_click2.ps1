param([long]$Hwnd = 7279002, [int]$X = 900, [int]$Y = 800, [switch]$Dump, [string]$Filter = "")
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class RealClick {
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
    public static void InitDpi() { SetProcessDpiAwarenessContext(new IntPtr(-4)); }
    public static bool ClickIfForeground(IntPtr h, int x, int y) {
        ShowWindow(h, 9);
        SetForegroundWindow(h);
        System.Threading.Thread.Sleep(250);
        if (GetForegroundWindow() != h) { SetForegroundWindow(h); System.Threading.Thread.Sleep(250); }
        if (GetForegroundWindow() != h) return false;
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(150);
        mouse_event(2, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(80);
        mouse_event(4, 0, 0, 0, UIntPtr.Zero);
        return true;
    }
}
"@
[RealClick]::InitDpi() | Out-Null
$h = [IntPtr]$Hwnd
$ok = [RealClick]::ClickIfForeground($h, $X, $Y)
Write-Output ("CLICKED=" + $ok)
Start-Sleep -Milliseconds 1500
if ($Dump) {
    $win = [System.Windows.Automation.AutomationElement]::FromHandle($h)
    $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
    Write-Output ("TREE total=" + $all.Count)
    foreach ($e in $all) {
        $n = $e.Current.Name; $id = $e.Current.AutomationId; $rr = $e.Current.BoundingRectangle
        $text = $n + " | " + $id
        if ($Filter -ne "" -and $text -notmatch $Filter) { continue }
        if (($n -or $id) -and $rr.Width -gt 0) {
            Write-Output ("[" + $e.Current.ControlType.ProgrammaticName + "] " + $text + " | " + [int]$rr.X + "," + [int]$rr.Y + "," + [int]$rr.Width + "," + [int]$rr.Height)
        }
    }
}
