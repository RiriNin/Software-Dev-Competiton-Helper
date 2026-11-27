<#
.SYNOPSIS
  Saves a PNG of ONE app window (not the whole screen) using PrintWindow - works even when the window
  is behind other windows; never moves the mouse. Use only when layout must be checked; prefer
  Test-WinApp.ps1 'tree' (text) otherwise.
.EXAMPLE
  Snap-Window.ps1 -Process SgTest -Out C:\temp\form.png
  Snap-Window.ps1 -Process SgTest -Title "Login" -Scale 0.6
#>
param(
    [Parameter(Mandatory)] [string]$Process,
    [string]$Title,
    [string]$Out = (Join-Path $env:TEMP "$Process-window.png"),
    [double]$Scale = 1.0
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
if (-not ('Snap.Native' -as [type])) {
Add-Type -Namespace Snap -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdc, uint flags);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT r);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hwnd);
[DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
public delegate bool EnumProc(IntPtr h, IntPtr p);
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
'@
}
$pids = @(Get-Process $Process -ErrorAction Stop | ForEach-Object Id)
$found = New-Object System.Collections.ArrayList
$cb = [Snap.Native+EnumProc] {
    param($h, $p)
    $wp = 0; [void][Snap.Native]::GetWindowThreadProcessId($h, [ref]$wp)
    if ($pids -contains $wp -and [Snap.Native]::IsWindowVisible($h)) {
        $sb = New-Object Text.StringBuilder 256; [void][Snap.Native]::GetWindowText($h, $sb, 256)
        [void]$found.Add([pscustomobject]@{ H = $h; T = $sb.ToString() })
    }
    $true
}
[void][Snap.Native]::EnumWindows($cb, [IntPtr]::Zero)
$w = if ($Title) { $found | Where-Object { $_.T -like "*$Title*" } | Select-Object -First 1 } else { $found | Where-Object { $_.T } | Select-Object -First 1 }
if (-not $w) { throw "No visible window for $Process$(if ($Title) { " titled *$Title*" }). Windows: $(($found.T | Where-Object { $_ }) -join ', ')" }
if ([Snap.Native]::IsIconic($w.H)) { throw "Window '$($w.T)' is minimized - PrintWindow cannot capture it. Start the app without -Minimized." }

$r = New-Object Snap.Native+RECT
[void][Snap.Native]::GetWindowRect($w.H, [ref]$r)
$bmp = New-Object Drawing.Bitmap ($r.Right - $r.Left), ($r.Bottom - $r.Top)
$g = [Drawing.Graphics]::FromImage($bmp)
$hdc = $g.GetHdc()
[void][Snap.Native]::PrintWindow($w.H, $hdc, 2)   # PW_RENDERFULLCONTENT
$g.ReleaseHdc($hdc); $g.Dispose()
if ($Scale -ne 1.0) {
    $s = New-Object Drawing.Bitmap ([int]($bmp.Width * $Scale)), ([int]($bmp.Height * $Scale))
    $g2 = [Drawing.Graphics]::FromImage($s); $g2.InterpolationMode = 'HighQualityBicubic'
    $g2.DrawImage($bmp, 0, 0, $s.Width, $s.Height); $g2.Dispose(); $bmp.Dispose(); $bmp = $s
}
$bmp.Save($Out, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
"Saved '$($w.T)' ($([int](($r.Right - $r.Left) * $Scale))x$([int](($r.Bottom - $r.Top) * $Scale))) -> $Out"
