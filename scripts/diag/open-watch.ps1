# Read-only recorder for "the window opens late after sitting idle".
# Watches the running Crest Files: each time one of its windows comes onto the
# screen (restored, shown, or brought to the front) it records, for the next 8
# seconds, how long the window's thread did not answer, and what the process
# did meanwhile (processor time, page faults, bytes read from disk).
# It sends the window only WM_NULL (which does nothing). No pointer, no keys.
#   scripts\diag\open-watch.ps1 [-Hours 12] [-Log FILE]
# Read the result: Get-Content scripts\diag\open-watch.log
param([double]$Hours = 12, [string]$Log = "$PSScriptRoot\open-watch.log")
Add-Type @'
using System; using System.Text; using System.Collections.Generic; using System.Diagnostics; using System.Runtime.InteropServices;
public class OW {
  public delegate bool P(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(P p, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern IntPtr SendMessageTimeoutW(IntPtr h, uint m, IntPtr w, IntPtr l, uint flags, uint ms, out IntPtr r);
  [StructLayout(LayoutKind.Sequential)] struct IO { public ulong ro, wo, oo, rb, wb, ob; }
  [DllImport("kernel32.dll")] static extern bool GetProcessIoCounters(IntPtr h, out IO io);
  [StructLayout(LayoutKind.Sequential)] struct PMC { public uint cb, faults; public UIntPtr peak, ws, a, b, c, d, pagefile, e; }
  [DllImport("psapi.dll")] static extern bool GetProcessMemoryInfo(IntPtr h, out PMC c, uint cb);

  // The app's main windows (GPUI's class) in one process.
  public static List<IntPtr> Windows(uint pid) {
    var a = new List<IntPtr>();
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid) { var s = new StringBuilder(64); GetClassName(h, s, 64); if (s.ToString() == "Zed::Window") a.Add(h); }
      return true; }, IntPtr.Zero);
    return a;
  }
  // 0 away (hidden or minimised), 1 on screen, 2 on screen and in front.
  public static int State(IntPtr h) {
    if (!IsWindowVisible(h) || IsIconic(h)) return 0;
    return GetForegroundWindow() == h ? 2 : 1;
  }
  static bool Answers(IntPtr h, uint ms) {
    IntPtr r; return SendMessageTimeoutW(h, 0, IntPtr.Zero, IntPtr.Zero, 2 /* abort if hung */, ms, out r) != IntPtr.Zero;
  }
  // Follows the window for `seconds`: the longest stretch its thread did not
  // answer, the total of such stretches, and what the process used meanwhile.
  public static string Follow(Process p, IntPtr h, double seconds) {
    IO io0, io1; PMC m0 = new PMC(), m1 = new PMC();
    GetProcessIoCounters(p.Handle, out io0); GetProcessMemoryInfo(p.Handle, out m0, (uint)Marshal.SizeOf(typeof(PMC)));
    p.Refresh(); var cpu0 = p.TotalProcessorTime;
    var sw = Stopwatch.StartNew(); double longest = 0, total = 0, since = -1, firstAnswer = -1;
    while (sw.Elapsed.TotalSeconds < seconds) {
      double t = sw.Elapsed.TotalMilliseconds;
      bool ok = Answers(h, 40);
      double now = sw.Elapsed.TotalMilliseconds;
      if (ok) {
        if (firstAnswer < 0) firstAnswer = now;
        if (since >= 0) { double d = now - since; total += d; if (d > longest) longest = d; since = -1; }
        System.Threading.Thread.Sleep(10);
      } else if (since < 0) since = t;
    }
    if (since >= 0) { double d = sw.Elapsed.TotalMilliseconds - since; total += d; if (d > longest) longest = d; }
    GetProcessIoCounters(p.Handle, out io1); GetProcessMemoryInfo(p.Handle, out m1, (uint)Marshal.SizeOf(typeof(PMC)));
    p.Refresh();
    return string.Format("first answer {0:N0} ms; not answering: longest {1:N0} ms, total {2:N0} ms; processor {3:N0} ms; page faults {4}; read from disk {5:N1} MB in {6} reads; in use {7:N0} -> {8:N0} MB",
      firstAnswer, longest, total, (p.TotalProcessorTime - cpu0).TotalMilliseconds, m1.faults - m0.faults,
      (io1.rb - io0.rb) / 1048576.0, io1.ro - io0.ro, (double)m0.ws / 1048576.0, (double)m1.ws / 1048576.0);
  }
}
'@
function Note($text) { Add-Content $Log ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $text) }
Note "watch started for $Hours hours"
$end = (Get-Date).AddHours($Hours); $state = @{}; $away = @{}
while ((Get-Date) -lt $end) {
  $p = Get-Process crest-files -ErrorAction SilentlyContinue | Sort-Object StartTime | Select-Object -First 1
  if (-not $p) { Start-Sleep -Seconds 2; continue }
  foreach ($h in [OW]::Windows([uint32]$p.Id)) {
    $now = [OW]::State($h); $key = "$h"
    if (-not $state.ContainsKey($key)) { $state[$key] = $now; if ($now -eq 0) { $away[$key] = Get-Date }; continue }
    $was = $state[$key]; $state[$key] = $now
    if ($now -eq 0 -and $was -ne 0) { $away[$key] = Get-Date }
    # Came onto the screen, or came to the front after being behind.
    if ($now -ne 0 -and ($was -eq 0 -or ($now -eq 2 -and $was -eq 1))) {
      $rested = if ($was -eq 0 -and $away.ContainsKey($key)) { "{0:N0} s away" -f ((Get-Date) - $away[$key]).TotalSeconds } else { "was behind another window" }
      $what = [OW]::Follow($p, $h, 8)
      Note "window $h shown ($rested): $what"
      $state[$key] = [OW]::State($h)
    }
  }
  Start-Sleep -Milliseconds 100
}
Note "watch ended"
