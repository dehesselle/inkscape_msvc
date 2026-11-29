<#
.SYNOPSIS
    Run Inkscape's ctest suite in a build tree.

.DESCRIPTION
    Enters the MSVC developer environment (for ctest), points fontconfig at
    vcpkg's configuration (DESIGN principle 10: build trees have no
    ..\etc\fonts next to the fontconfig DLL) and runs ctest. The ctest output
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
    [string]$Triplet = 'x64-windows',
    [string]$ImageMagickDir = 'C:\Program Files\ImageMagick',
    [string]$PosixToolsDir,
    [string[]]$CtestArguments = @()
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$BuildDir = (Resolve-Path $BuildDir).Path
if (-not $LogDir) { $LogDir = Join-Path $repo ('logs\inkscape-ctest\' + (Split-Path -Leaf $BuildDir)) }
New-Item -ItemType Directory -Force $LogDir | Out-Null

. (Join-Path $repo 'scripts\VsDevShell.ps1')
Enter-InkscapeVsDevShell
$env:FONTCONFIG_PATH = Join-Path $repo "vcpkg_installed\$Triplet\etc\fonts"

# The CLI and rendering tests are bash scripts that use POSIX tools (bash,
# rm, sed, grep, file) and ImageMagick (compare, identify, convert, magick).
# Git for Windows brings the POSIX tools; bootstrap.ps1 installs ImageMagick.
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
