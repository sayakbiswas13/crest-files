# Opens the right-click menu on a folder and on a file in a scratch folder, right after the program starts, and
# captures the first menu and "More options" for each. Nothing is chosen. Keys go only to the app's own window.
#   menu-shots.ps1 -Exe <crest-files.exe> -Demo <folder with a folder first, then files> -Out <folder>
param([string]$Exe, [string]$Demo, [string]$Out, [string]$Only = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class W {
  public delegate bool Proc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(Proc p, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int w, int hh, uint f);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
  // Windows lets a program take the foreground right after it has itself received input: an unassigned key (0xE8) does.
  public static void Front(IntPtr h) { keybd_event(0xE8, 0, 0, UIntPtr.Zero); keybd_event(0xE8, 0, 2, UIntPtr.Zero); SetForegroundWindow(h); }
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int a, out RECT r, int n);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  public static IntPtr Find(uint pid) { IntPtr found = IntPtr.Zero;
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); var s = new StringBuilder(64); GetClassName(h, s, 64);
      if (p == pid && IsWindowVisible(h) && s.ToString() == "Zed::Window") { found = h; return false; } return true; }, IntPtr.Zero);
    return found; }
}
'@
[W]::SetProcessDPIAware() | Out-Null
New-Item -ItemType Directory -Force $Out | Out-Null
$script:proc = $null; $script:hwnd = [IntPtr]::Zero
function Start-App([string]$theme, [string]$view = 'list', [string]$folder = $Demo) {
    $config = Join-Path $env:TEMP ("crest-files-shots-" + $PID + "-" + $theme)
    if (Test-Path $config) { Remove-Item $config -Recurse -Force }
    New-Item -ItemType Directory -Force $config | Out-Null
    Set-Content (Join-Path $config 'settings.txt') "theme=$theme`nview=$view`nrestore_tabs=0"
    $env:CREST_FILES_CONFIG_DIR = $config; $env:CREST_FILES_INDEX_ROOTS = $Demo
    $script:proc = Start-Process -FilePath $Exe -ArgumentList ('"' + $folder + '"') -PassThru
    foreach ($i in 1..80) { Start-Sleep -Milliseconds 150; $script:hwnd = [W]::Find($script:proc.Id); if ($script:hwnd -ne [IntPtr]::Zero) { break } }
    if ($script:hwnd -eq [IntPtr]::Zero) { throw 'the window did not appear' }
    [W]::SetWindowPos($script:hwnd, [IntPtr]::Zero, 363, 150, 1194, 767, 0x0040) | Out-Null
    [W]::Front($script:hwnd)
    Start-Sleep -Milliseconds 1500
}
function Key([string]$keys, [int]$wait = 500) {
    if ([W]::GetForegroundWindow() -ne $script:hwnd) {
        [W]::Front($script:hwnd); Start-Sleep -Milliseconds 400
        if ([W]::GetForegroundWindow() -ne $script:hwnd) { throw "the app's window is not in front: no keys sent" }
    }
    [System.Windows.Forms.SendKeys]::SendWait($keys); Start-Sleep -Milliseconds $wait
}
function Shot([string]$name) {
    $r = New-Object W+RECT; [W]::DwmGetWindowAttribute($script:hwnd, 9, [ref]$r, 16) | Out-Null
    $bmp = New-Object System.Drawing.Bitmap ($r.R - $r.L), ($r.B - $r.T)
    $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size); $g.Dispose()
    $bmp.Save((Join-Path $Out "$name.png")); $bmp.Dispose(); Write-Host "$name $($r.R - $r.L)x$($r.B - $r.T)"
}
function Stop-App { if ($script:proc -and -not $script:proc.HasExited) { $script:proc | Stop-Process -Force }; Start-Sleep -Milliseconds 600 }
try {
    Start-App 'dark'
    Key '{HOME}' 300; Key '+{F10}' 900; Shot 'folder-first'
    Key '{UP}' 200; Key '{ENTER}' 500; Shot 'folder-more'
    Key '{ESC}' 400
    Key '{END}' 300; Key '+{F10}' 900; Shot 'file-first'
    Key '{UP}' 200; Key '{ENTER}' 500; Shot 'file-more'
    Key '{ESC}' 400
} finally { Stop-App }
