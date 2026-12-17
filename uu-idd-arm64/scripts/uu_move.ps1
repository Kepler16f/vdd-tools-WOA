param([long]$Hwnd = 7279002, [int]$L = 10, [int]$T = 10, [int]$W = 1260, [int]$H = 780)
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class MvWin {
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int he, bool repaint);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    public static bool Init(IntPtr h,int l,int t,int w,int he){ SetProcessDpiAwarenessContext(new IntPtr(-4)); bool r=MoveWindow(h,l,t,w,he,true); SetForegroundWindow(h); return r; }
}
"@
Write-Output ("MOVED=" + [MvWin]::Init([IntPtr]$Hwnd,$L,$T,$W,$H))
