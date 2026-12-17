param(
    [int]$TargetPid = 19148,
    [int]$X = -1,
    [int]$Y = -1,
    [switch]$Dump
)
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class WinMsg {
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
    [DllImport("user32.dll")] public static extern bool ScreenToClient(IntPtr hWnd, ref POINT pt);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    public static void ClickScreen(IntPtr hwnd, int sx, int sy) {
        POINT p = new POINT(); p.X = sx; p.Y = sy;
        ScreenToClient(hwnd, ref p);
        IntPtr lp = (IntPtr)((p.Y << 16) | (p.X & 0xFFFF));
        PostMessage(hwnd, 0x0200, IntPtr.Zero, lp); // WM_MOUSEMOVE
        System.Threading.Thread.Sleep(60);
        PostMessage(hwnd, 0x0201, (IntPtr)1, lp);   // WM_LBUTTONDOWN
        System.Threading.Thread.Sleep(60);
        PostMessage(hwnd, 0x0202, IntPtr.Zero, lp); // WM_LBUTTONUP
    }
}
"@

$root = [System.Windows.Automation.AutomationElement]::RootElement
$cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $TargetPid)
$win = $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $cond)
if ($win -eq $null) { Write-Output "NO_WINDOW"; exit 1 }
$hwnd = [IntPtr]$win.Current.NativeWindowHandle
Write-Output ("HWND=" + $hwnd + " fg=" + [WinMsg]::GetForegroundWindow())
if ($X -ge 0 -and $Y -ge 0) {
    [WinMsg]::ClickScreen($hwnd, $X, $Y)
    Start-Sleep -Milliseconds 1200
}
if ($Dump) {
    $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
    Write-Output ("TREE total=" + $all.Count)
    foreach ($e in $all) {
        $n = $e.Current.Name; $id = $e.Current.AutomationId; $r = $e.Current.BoundingRectangle
        if (($n -or $id) -and $r.Width -gt 0) {
            Write-Output ("[" + $e.Current.ControlType.ProgrammaticName + "] name=" + $n + " | id=" + $id + " | rect=" + [int]$r.X + "," + [int]$r.Y + "," + [int]$r.Width + "," + [int]$r.Height)
        }
    }
}
