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
. (Join-Path $repo 'tests\InkscapeTest.ps1')

$failed = @()

Write-Host '--> --version'
$log = Join-Path $OutDir 'version.log'
$code = Invoke-Program $inkscape @('--version') $log $TimeoutSeconds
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
    $code = Invoke-Program $inkscape @('--export-type=png', "--export-filename=$png", $svg.FullName) $log $TimeoutSeconds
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
