param(
    [long]$Hwnd = 7279002,
    [int]$X = -1,
    [int]$Y = -1,
    [switch]$Dump,
    [string]$Filter = ""
)
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class PostClick {
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
    [DllImport("user32.dll")] public static extern bool ScreenToClient(IntPtr hWnd, ref POINT pt);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT r);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    public static void InitDpi() { SetProcessDpiAwarenessContext(new IntPtr(-4)); }
    public static void Click(IntPtr hwnd, int sx, int sy) {
        POINT p = new POINT(); p.X = sx; p.Y = sy;
        ScreenToClient(hwnd, ref p);
        IntPtr lp = (IntPtr)(((p.Y & 0xFFFF) << 16) | (p.X & 0xFFFF));
        PostMessage(hwnd, 0x0200, IntPtr.Zero, lp);
        System.Threading.Thread.Sleep(80);
        PostMessage(hwnd, 0x0201, (IntPtr)1, lp);
        System.Threading.Thread.Sleep(80);
        PostMessage(hwnd, 0x0202, IntPtr.Zero, lp);
    }
}
"@
[PostClick]::InitDpi() | Out-Null
$h = [IntPtr]$Hwnd
[PostClick+RECT]$r = New-Object PostClick+RECT
[void][PostClick]::GetWindowRect($h, [ref]$r)
Write-Output ("RECT=" + $r.L + "," + $r.T + "," + $r.R + "," + $r.B + " fg=" + [PostClick]::GetForegroundWindow())
if ($X -ge 0 -and $Y -ge 0) {
    [PostClick]::Click($h, $X, $Y)
    Start-Sleep -Milliseconds 1500
}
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
