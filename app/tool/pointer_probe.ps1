param(
    [ValidateRange(5, 60)]
    [int]$Seconds = 15
)

Add-Type @'
using System;
using System.runtime.InteropServices;
public static class BesiroPointerProbe {
  [DllImport("user32.dll")]
  public static extern bool SetCursorPos(int x, int y);
}
'@

Add-Type -AssemblyName System.Windows.Forms
$bounds = [System.Windows.Forms.Screen]::PrimaryScreen.bounds
$deadline = [DateTime]::UtcNow.AddSeconds($Seconds)
$frame = 0
while ([DateTime]::UtcNow -lt $deadline) {
    $x = $bounds.Left + ($frame * 11) % [Math]::Max(1, $bounds.Width - 2)
    $y = $bounds.Top + [int]($bounds.Height / 2 + [Math]::Sin($frame / 8.0) * 200)
    [BesiroPointerProbe]::SetCursorPos($x, $y) | Out-Null
    $frame++
    Start-Sleep -Milliseconds 8
}
