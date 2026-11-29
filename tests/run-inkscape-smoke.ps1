<#
.SYNOPSIS
    Run an installed Inkscape, or one in its build tree, from the command
    line: "--version" and a PNG export of each tests\inkscape-smoke\*.svg.

.DESCRIPTION
    Runs inkscape.com from <Prefix>\bin with the environment of the caller, so
    the prefix has to bring everything it needs (DLLs, fontconfig
    configuration, data). Each run's output goes to <OutDir>\<name>.log and
    the PNGs to <OutDir>\<name>.png. A PNG passes when it has the size of the
    SVG (96 dpi) and is not a single color.

.PARAMETER Prefix
    The install prefix, for example C:\work\inkscape\build\msvc-relwithdebinfo\inkscape
    (scripts\build-inkscape.ps1 -Install), or a build tree, which has the
    same layout, for example C:\work\inkscape\build\msvc-relwithdebinfo.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-inkscape-smoke.ps1 -Prefix C:\work\inkscape\build\msvc-relwithdebinfo\inkscape
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Prefix,
    [string]$OutDir,
    [int]$TimeoutSeconds = 120
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$Prefix = (Resolve-Path $Prefix).Path
if (-not $OutDir) {
    # Named after the path below build\: msvc-debug, msvc-debug-inkscape, msvc-vs-Debug, ...
    $label = if ($Prefix -match '\\build\\(.+)$') { $Matches[1] -replace '\\', '-' } else { Split-Path -Leaf $Prefix }
    $OutDir = Join-Path $repo ('logs\inkscape-smoke\' + $label)
}
New-Item -ItemType Directory -Force $OutDir | Out-Null
$inkscape = Join-Path $Prefix 'bin\inkscape.com'
if (-not (Test-Path $inkscape)) { throw "$inkscape not found" }
Add-Type -AssemblyName System.Drawing

# Runs a program, writes its stdout and stderr to $Log, returns the exit code.
function Invoke-Program([string]$Exe, [string[]]$Arguments, [string]$Log) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = ($Arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEndAsync()
    $err = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutSeconds * 1000)) {
        $p.Kill()
        $p.WaitForExit()
        $code = 'timeout'
    } else {
        $code = $p.ExitCode
    }
    $text = "> $Exe $($psi.Arguments)`r`nexit code: $code`r`n--- stdout`r`n$($out.Result)`r`n--- stderr`r`n$($err.Result)"
    Set-Content -Path $Log -Value $text -Encoding UTF8
    return $code
}

# Width, height and number of distinct colors (up to a limit) of a PNG.
function Get-PngInfo([string]$Path) {
    $bmp = New-Object System.Drawing.Bitmap($Path)
    try {
        $colors = @{}
        $stepX = [Math]::Max(1, [int]($bmp.Width / 50))
        $stepY = [Math]::Max(1, [int]($bmp.Height / 50))
        for ($y = 0; $y -lt $bmp.Height; $y += $stepY) {
            for ($x = 0; $x -lt $bmp.Width; $x += $stepX) {
                $colors[$bmp.GetPixel($x, $y).ToArgb()] = $true
            }
        }
        return @{ Width = $bmp.Width; Height = $bmp.Height; Colors = $colors.Count }
    } finally {
        $bmp.Dispose()
    }
}

$failed = @()

Write-Host '--> --version'
$log = Join-Path $OutDir 'version.log'
$code = Invoke-Program $inkscape @('--version') $log
$version = (Get-Content $log | Where-Object { $_ -match '^Inkscape \d' } | Select-Object -First 1)
if ($code -eq 0 -and $version) { Write-Host "ok: $version" }
else { Write-Host "FAILED: --version (exit code $code), see $log"; $failed += '--version' }

foreach ($svg in Get-ChildItem (Join-Path $repo 'tests\inkscape-smoke') -Filter '*.svg') {
    $name = $svg.BaseName
    Write-Host "--> $($svg.Name)"
    $png = Join-Path $OutDir "$name.png"
    $log = Join-Path $OutDir "$name.log"
    if (Test-Path $png) { Remove-Item $png }
    $start = Get-Date
    $code = Invoke-Program $inkscape @('--export-type=png', "--export-filename=$png", $svg.FullName) $log
    $seconds = [Math]::Round(((Get-Date) - $start).TotalSeconds, 1)
    if ($code -ne 0 -or -not (Test-Path $png)) {
        Write-Host "FAILED: $($svg.Name) (exit code $code, $seconds s), see $log"
        $failed += $svg.Name
        continue
    }
    [xml]$doc = Get-Content $svg.FullName
    $info = Get-PngInfo $png
    $sizeOk = ($info.Width -eq [int]$doc.svg.width) -and ($info.Height -eq [int]$doc.svg.height)
    if ($sizeOk -and $info.Colors -gt 1) {
        Write-Host "ok: $name.png $($info.Width)x$($info.Height), $($info.Colors) colors sampled, $seconds s"
    } else {
        Write-Host "FAILED: $name.png $($info.Width)x$($info.Height), $($info.Colors) colors sampled"
        $failed += $svg.Name
    }
}

if ($failed) {
    Write-Host "FAILED: $($failed -join ', '); output in $OutDir"
    exit 1
}
Write-Host "OK; output in $OutDir"
exit 0
