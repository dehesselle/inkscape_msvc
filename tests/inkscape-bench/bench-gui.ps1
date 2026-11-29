<#
.SYNOPSIS
    GUI timings of one Inkscape build, for tests\run-inkscape-benchmark.ps1.
    Runs in the interactive desktop session (through scripts\gui-smoke.ps1).

.DESCRIPTION
    A step ends when Inkscape is idle: its CPU time (all threads, so the
    canvas's render threads too) grows by less than 3 % of one core over
    -IdleMs. Each step reports the wall time until it went idle and the CPU
    time it used.
    1. startup: start without a document until the start screen is idle.
    2. open: start with -Svg until the window shows it and is idle (parse,
       layout and the first render).
    3. zoom and pan: keyboard shortcuts on the open document: 5 (fit page),
       three times + (zoom in), five turns of the mouse wheel over the canvas
       (scroll down by three lines each), 1 (zoom 1:1),
       each timed on its own.
#>
param(
    [Parameter(Mandatory)][string]$Exe,
    [Parameter(Mandatory)][string]$Svg,
    [Parameter(Mandatory)][string]$OutFile,
    [int]$IdleMs = 800,
    [int]$TimeoutSeconds = 900
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class BenchWin32 {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int d, IntPtr e);
}
'@
$results = [ordered]@{}

# Waits until $Proc is idle; returns wall and CPU milliseconds since $Start.
function Wait-Idle($Proc, [Diagnostics.Stopwatch]$Clock, [double]$StartMs, [double]$StartCpuMs, [scriptblock]$Ready = { $true }) {
    $samples = New-Object System.Collections.Generic.List[object]
    $deadline = $StartMs + $TimeoutSeconds * 1000
    while ($Clock.Elapsed.TotalMilliseconds -lt $deadline) {
        Start-Sleep -Milliseconds 100
        $Proc.Refresh()
        if ($Proc.HasExited) { throw "Inkscape exited (code $($Proc.ExitCode))" }
        $now = $Clock.Elapsed.TotalMilliseconds
        $cpu = $Proc.TotalProcessorTime.TotalMilliseconds
        $samples.Add(@($now, $cpu))
        if (-not (& $Ready)) { continue }
        # The quiet window: the samples of the last $IdleMs.
        $first = $null
        foreach ($s in $samples) { if ($s[0] -ge $now - $IdleMs) { $first = $s; break } }
        if ($first -and $now - $samples[0][0] -ge $IdleMs -and ($cpu - $first[1]) -lt 0.03 * ($now - $first[0])) {
            return [ordered]@{ wall_ms = [int]($first[0] - $StartMs); cpu_ms = [int]($first[1] - $StartCpuMs) }
        }
    }
    throw "not idle within $TimeoutSeconds s"
}

function Start-Inkscape([string[]]$Arguments) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $start = @{ FilePath = $Exe; PassThru = $true }
    if ($Arguments) { $start.ArgumentList = $Arguments }
    $proc = Start-Process @start
    return $proc, $clock
}

# 1. Startup without a document.
$proc, $clock = Start-Inkscape @()
$results.startup = Wait-Idle $proc $clock 0 0 { $proc.MainWindowHandle -ne [IntPtr]::Zero }
$proc.Kill(); $proc.WaitForExit()
Start-Sleep -Seconds 2

# 2. Open the document.
$name = [IO.Path]::GetFileName($Svg)
$proc, $clock = Start-Inkscape @("`"$Svg`"")
$results.open = Wait-Idle $proc $clock 0 0 { $proc.MainWindowTitle -like "*$name*" }

# 3. Zoom and pan.
[void][BenchWin32]::SetForegroundWindow($proc.MainWindowHandle)
Start-Sleep -Milliseconds 500
$bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
[void][BenchWin32]::SetCursorPos([int]($bounds.Width / 2), [int]($bounds.Height / 2))
$steps = @(
    @('fit_page', '5'),
    @('zoom_in_1', '{+}'), @('zoom_in_2', '{+}'), @('zoom_in_3', '{+}'),
    @('scroll_1', 'wheel'), @('scroll_2', 'wheel'), @('scroll_3', 'wheel'), @('scroll_4', 'wheel'), @('scroll_5', 'wheel'),
    @('zoom_1_to_1', '1')
)
foreach ($step in $steps) {
    $proc.Refresh()
    $t = $clock.Elapsed.TotalMilliseconds
    $c = $proc.TotalProcessorTime.TotalMilliseconds
    if ($step[1] -eq 'wheel') { [BenchWin32]::mouse_event(0x0800, 0, 0, -360, [IntPtr]::Zero) }   # MOUSEEVENTF_WHEEL
    else { [System.Windows.Forms.SendKeys]::SendWait($step[1]) }
    $results[$step[0]] = Wait-Idle $proc $clock $t $c
}
$proc.Kill(); $proc.WaitForExit()

$results | ConvertTo-Json | Set-Content -Path $OutFile -Encoding Ascii
