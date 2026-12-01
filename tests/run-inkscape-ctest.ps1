<#
.SYNOPSIS
    Run Inkscape's ctest suite in a build tree.

.DESCRIPTION
    Enters the MSVC developer environment (for ctest) and runs ctest. The
    build tree needs no environment of its own: it has the layout of an
    install prefix (see DESIGN.md). Git for Windows' bash and POSIX tools,
    ImageMagick and, with the python feature, a python3 that runs the build
    tree's Python are on PATH for the run. The ctest output
    goes to <LogDir>\ctest.log, a JUnit report to <LogDir>\ctest.xml.
    Build the tests first: build-inkscape.ps1 -Build -Target tests.

.PARAMETER BuildDir
    The build tree, for example C:\work\inkscape\build\msvc-relwithdebinfo.

.PARAMETER PosixToolsDir
    bash and the POSIX tools for the test scripts; default: usr\bin of Git
    for Windows.

.PARAMETER Configuration
    For multi-configuration build trees (msvc-vs).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-inkscape-ctest.ps1 -BuildDir C:\work\inkscape\build\msvc-relwithdebinfo
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BuildDir,
    [string]$Configuration,
    [string]$LogDir,
    [int]$Jobs = [Environment]::ProcessorCount,
    [int]$TimeoutSeconds = 300,
    [string]$ImageMagickDir = 'C:\Program Files\ImageMagick',
    [string]$PosixToolsDir,
    [string[]]$CtestArguments = @()
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$BuildDir = (Resolve-Path $BuildDir).Path
if (-not $LogDir) { $LogDir = Join-Path $repo ('logs\inkscape-ctest\' + (Split-Path -Leaf $BuildDir)) }
New-Item -ItemType Directory -Force $LogDir | Out-Null

. (Join-Path $repo 'scripts\lib\VisualStudio.ps1')
Enter-InkscapeVsDevShell

# The CLI and rendering tests are bash scripts that use POSIX tools (bash,
# rm, sed, grep, file) and ImageMagick (compare, identify, convert, magick).
# Git for Windows brings the POSIX tools; provision-build-machine.ps1 installs ImageMagick.
# Only for this run: they shadow Windows tools of the same name.
if (-not $PosixToolsDir -and (Test-Path 'C:\Program Files\Git\usr\bin\bash.exe')) {
    $PosixToolsDir = 'C:\Program Files\Git\usr\bin'
}
if (-not $PosixToolsDir) {
    # Not Visual Studio's own Git, which has no bash.
    $git = Get-Command git -All -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path (Split-Path -Parent (Split-Path -Parent $_.Source)) 'usr\bin\bash.exe') } |
        Select-Object -First 1
    if ($git) { $PosixToolsDir = Join-Path (Split-Path -Parent (Split-Path -Parent $git.Source)) 'usr\bin' }
}
foreach ($dir in @($PosixToolsDir, $ImageMagickDir)) {
    if (-not $dir -or -not (Test-Path $dir)) { Write-Warning "not found: '$dir'; the CLI and rendering tests will not run" }
}
$env:PATH = "$ImageMagickDir;$PosixToolsDir;$env:PATH"

# Some checks run Python scripts with lxml as "python3" (check_output.sh).
# With the python feature, the build tree's Python has lxml: a python3 for
# bash that runs it, first on PATH (Windows' own python3 is a Store alias).
$treeBin = if ($Configuration) { Join-Path $BuildDir "$Configuration\bin" } else { Join-Path $BuildDir 'bin' }
$treePython = Join-Path $treeBin 'python.exe'
if (Test-Path $treePython) {
    $shimDir = Join-Path $LogDir 'python3'
    New-Item -ItemType Directory -Force $shimDir | Out-Null
    $shim = "#!/bin/sh`nexec '" + ($treePython -replace '\\', '/') + "' `"`$@`"`n"
    [IO.File]::WriteAllText((Join-Path $shimDir 'python3'), $shim, (New-Object Text.UTF8Encoding $false))
    $env:PATH = "$shimDir;$env:PATH"
} else {
    Write-Warning "no Python in $treeBin (feature python); the checks that run Python scripts will fail"
}

$ctestArgs = @('--test-dir', $BuildDir, '--output-on-failure', '--parallel', "$Jobs",
    '--timeout', "$TimeoutSeconds", '--output-junit', (Join-Path $LogDir 'ctest.xml'))
if ($Configuration) { $ctestArgs += @('-C', $Configuration) }
$ctestArgs += $CtestArguments

$log = Join-Path $LogDir 'ctest.log'
Write-Host "ctest $($ctestArgs -join ' ')"
$writer = New-Object System.IO.StreamWriter($log, $false, (New-Object System.Text.UTF8Encoding($false)))
$previous = $ErrorActionPreference
try {
    $ErrorActionPreference = 'Continue'
    & ctest @ctestArgs 2>&1 | ForEach-Object { $line = "$_"; $writer.WriteLine($line); Write-Host $line }
    $code = $LASTEXITCODE
} finally {
    $ErrorActionPreference = $previous
    $writer.Close()
}
Write-Host "ctest exit code $code; log in $log"
exit $code
