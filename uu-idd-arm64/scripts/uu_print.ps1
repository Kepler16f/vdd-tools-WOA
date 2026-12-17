param([long]$Hwnd = 7279002, [string]$Out = "C:\dev\vd\uu-idd-arm64\analysis\uuwin_full.png", [int]$CropX = -1, [int]$CropY = -1, [int]$CropW = 0, [int]$CropH = 0)
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class PW2 {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L,T,R,B; }
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  public static void Init(){ SetProcessDpiAwarenessContext(new IntPtr(-4)); }
}
"@
[PW2]::Init()
$h=[IntPtr]$Hwnd
[PW2+RECT]$r=New-Object PW2+RECT
[void][PW2]::GetWindowRect($h,[ref]$r)
$w=$r.R-$r.L; $ht=$r.B-$r.T
Write-Output ("rect=" + $r.L + "," + $r.T + "," + $w + "x" + $ht)
$bmp=New-Object System.Drawing.Bitmap $w,$ht
$g=[System.Drawing.Graphics]::FromImage($bmp)
$hdc=$g.GetHdc()
$ok=[PW2]::PrintWindow($h,$hdc,2)
$g.ReleaseHdc($hdc); $g.Dispose()
if ($CropW -gt 0 -and $CropH -gt 0) {
    $rect = New-Object System.Drawing.Rectangle $CropX, $CropY, $CropW, $CropH
    $crop = $bmp.Clone($rect, $bmp.PixelFormat)
    $crop.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
    $crop.Dispose()
} else {
    $bmp.Save($Out,[System.Drawing.Imaging.ImageFormat]::Png)
}
$bmp.Dispose()
Write-Output ("ok=" + $ok)
