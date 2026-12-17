param([long]$Hwnd, [int]$X, [int]$Y)
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class FG {
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint dx,uint dy,uint d,UIntPtr e);
  public static void Init(){ SetProcessDpiAwarenessContext(new IntPtr(-4)); }
  public static bool Click(IntPtr h,int x,int y){
    keybd_event(0x12,0,0,UIntPtr.Zero); keybd_event(0x12,0,2,UIntPtr.Zero);
    SetForegroundWindow(h); System.Threading.Thread.Sleep(300);
    if(GetForegroundWindow()!=h){ SetForegroundWindow(h); System.Threading.Thread.Sleep(300); }
    bool ok = GetForegroundWindow()==h;
    if(ok){ SetCursorPos(x,y); System.Threading.Thread.Sleep(150); mouse_event(2,0,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(80); mouse_event(4,0,0,0,UIntPtr.Zero); }
    return ok;
  }
}
"@
[FG]::Init()
Write-Output ("CLICKED=" + [FG]::Click([IntPtr]$Hwnd,$X,$Y))
