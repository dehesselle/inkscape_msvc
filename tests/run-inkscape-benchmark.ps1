<#
.SYNOPSIS
    Compare the speed of Inkscape builds (for example Debug against
    RelWithDebInfo) on a large, complex SVG.

.DESCRIPTION
    For each -Prefix (an install prefix or a build tree, which has the same
    layout) and each of -Runs runs:
    - command line (inkscape.com): --version, and the PNG export of the large
      SVG at 96 dpi (open plus render);
    - GUI (tests\inkscape-bench\bench-gui.ps1 in the interactive session,
      through scripts\gui-smoke.ps1): startup to the start screen, opening the
      SVG to the first complete render, and zoom and scroll steps.
    The large SVG comes from tests\inkscape-bench\make-large-svg.ps1 (3000
    paths of 6 to 15 Bezier segments with gradients, 30 blurred groups, 20
    clipped groups). Reports the median of the runs per build, and writes
    results.json and results.md to -LogDir.

    The GUI part needs the autologon desktop session (scripts\gui-smoke.ps1).
    Each GUI step ends when Inkscape goes idle (see bench-gui.ps1), measured
    in steps of 0.1 s.

.EXAMPLE
    tests\run-inkscape-benchmark.ps1 -Prefix C:\work\inkscape\build\msvc-debug,C:\work\inkscape\build\msvc-relwithdebinfo
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string[]]$Prefix,
    [int]$Runs = 3,
    [string]$LogDir,
    [switch]$NoGui
)

$ErrorActionPreference = 'Stop'
# "powershell -File" passes "a,b" as one string.
$Prefix = @($Prefix | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $LogDir) { $LogDir = Join-Path $repo 'logs\inkscape-benchmark' }
New-Item -ItemType Directory -Force $LogDir | Out-Null
$svg = Join-Path $LogDir 'large.svg'
& (Join-Path $repo 'tests\inkscape-bench\make-large-svg.ps1') -Path $svg
Write-Host ('large.svg: {0:N1} MB' -f ((Get-Item $svg).Length / 1MB))

function Measure-Ms([scriptblock]$Block) { return [int](Measure-Command $Block).TotalMilliseconds }
function Get-Median([double[]]$Values) {
    $s = @($Values | Sort-Object)
    if ($s.Count % 2) { return $s[[int][Math]::Floor($s.Count / 2)] }
    return ($s[$s.Count / 2 - 1] + $s[$s.Count / 2]) / 2
}

$all = [ordered]@{}
foreach ($p in $Prefix) {
    $label = Split-Path -Leaf $p
    $com = Join-Path $p 'bin\inkscape.com'
    $exe = Join-Path $p 'bin\inkscape.exe'
    if (-not (Test-Path $com)) { throw "$com not found" }
    $runsOut = @()
    for ($r = 1; $r -le $Runs; $r++) {
        Write-Host "==> $label run $r"
        $out = [ordered]@{}
        $out.cli_version = Measure-Ms { & $com --version | Out-Null }
        foreach ($dpi in 96) {
            $png = Join-Path $LogDir "$label-$dpi.png"
            $out["cli_export_$dpi"] = Measure-Ms { & $com $svg --export-type=png "--export-filename=$png" "--export-dpi=$dpi" 2>&1 | Out-Null }
            if (-not (Test-Path $png)) { throw "$label did not export $png" }
        }
        if (-not $NoGui) {
            $json = Join-Path $LogDir "$label-gui-$r.json"
            Remove-Item $json -ErrorAction SilentlyContinue
            $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            & (Join-Path $repo 'scripts\gui-smoke.ps1') -Exe $ps -WaitSeconds 2 -ExitSeconds 3600 `
                -Screenshot (Join-Path $LogDir "$label-gui-$r.png") `
                -Arguments @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $repo 'tests\inkscape-bench\bench-gui.ps1'),
                             '-Exe', $exe, '-Svg', $svg, '-OutFile', $json) | Out-Null
            if (-not (Test-Path $json)) { throw "the GUI run of $label wrote no results" }
            $gui = Get-Content -Raw $json | ConvertFrom-Json
            foreach ($prop in $gui.PSObject.Properties) {
                $out["gui_$($prop.Name)"] = $prop.Value.wall_ms
                $out["gui_$($prop.Name)_cpu"] = $prop.Value.cpu_ms
            }
        }
        $out.GetEnumerator() | ForEach-Object { Write-Host ("    {0,-24} {1,8} ms" -f $_.Key, $_.Value) }
        $runsOut += , $out
    }
    $median = [ordered]@{}
    foreach ($key in $runsOut[0].Keys) { $median[$key] = Get-Median @($runsOut | ForEach-Object { $_[$key] }) }
    $all[$label] = [ordered]@{ prefix = $p; median = $median; runs = $runsOut }
}

$all | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $LogDir 'results.json') -Encoding Ascii
$labels = @($all.Keys)
$md = New-Object System.Collections.Generic.List[string]
$md.Add("| Step (median of $Runs, ms) | " + ($labels -join ' | ') + ' |')
$md.Add('| --- |' + (' ---: |' * $labels.Count))
foreach ($key in $all[$labels[0]].median.Keys) {
    $md.Add("| $key | " + (($labels | ForEach-Object { $all[$_].median[$key] }) -join ' | ') + ' |')
}
$md | Set-Content -Path (Join-Path $LogDir 'results.md') -Encoding Ascii
$md | ForEach-Object { Write-Host $_ }
Write-Host "results in $LogDir"
exit 0
