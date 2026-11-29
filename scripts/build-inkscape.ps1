<#
.SYNOPSIS
    Configure and optionally build Inkscape with one of the MSVC presets.

.DESCRIPTION
    Enters the MSVC developer environment (scripts\VsDevShell.ps1), writes
    CMakeUserPresets.json (scripts\write-presets.ps1), and runs
    "cmake --preset <Preset>", with -Build "cmake --build", and with
    -Install "cmake --install". The output goes to <LogDir>\configure.log,
    <LogDir>\build.log and <LogDir>\install.log.

    The Inkscape checkout must be prepared with scripts\prepare-inkscape.ps1.

.PARAMETER Preset
    msvc-debug, msvc-relwithdebinfo (Ninja) or msvc-vs (Visual Studio
    solution; build with -Configuration).

.PARAMETER KeepGoing
    Ninja presets: keep building after errors ("ninja -k 0"), to collect
    all compile errors in one run.

.PARAMETER Devlibs
    Use the dependencies of an unpacked devlibs archive instead of building
    them from source (see scripts\write-presets.ps1).

.PARAMETER Features
    The optional features (scripts\Features.ps1, scripts\write-presets.ps1):
    by default every feature from source, and the devlibs' features with
    -Devlibs.

.PARAMETER CMakeArguments
    Extra arguments for "cmake --preset", e.g. cache variables
    ("-DCMAKE_CXX_COMPILER_LAUNCHER=ccache"). The CI uses them for ccache.

.PARAMETER Install
    Run "cmake --install" (after the build, with -Build) into Inkscape's
    default prefix, build\<Preset>\inkscape; msvc-vs installs into
    build\msvc-vs\inkscape-<Configuration>. The output goes to
    <LogDir>\install.log.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-inkscape.ps1 -InkscapeDir C:\work\inkscape -Preset msvc-relwithdebinfo -Build
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$InkscapeDir,
    [string]$Preset = 'msvc-relwithdebinfo',
    [string]$Configuration = 'RelWithDebInfo',
    [switch]$Build,
    [string[]]$Target = @(),
    [switch]$Fresh,
    [string]$LogDir,
    [int]$Jobs = 0,
    [switch]$KeepGoing,
    [switch]$Install,
    [string]$Devlibs,
    [string[]]$Features,
    [string[]]$CMakeArguments = @()
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$InkscapeDir = (Resolve-Path $InkscapeDir).Path
if (-not $LogDir) { $LogDir = Join-Path $repo ('logs\inkscape-' + $Preset) }
New-Item -ItemType Directory -Force $LogDir | Out-Null

. (Join-Path $repo 'scripts\VsDevShell.ps1')
Enter-InkscapeVsDevShell
$presetArgs = @{ InkscapeDir = $InkscapeDir }
if ($Devlibs) { $presetArgs.Devlibs = $Devlibs }
if ($PSBoundParameters.ContainsKey('Features')) { $presetArgs.Features = $Features }
& (Join-Path $repo 'scripts\write-presets.ps1') @presetArgs

# Runs a native command with its output (stdout and stderr) shown and logged.
function Invoke-Logged([string]$Log, [string]$Exe, [string[]]$Arguments) {
    Write-Host "$Exe $($Arguments -join ' ')"
    $writer = New-Object System.IO.StreamWriter($Log, $false, (New-Object System.Text.UTF8Encoding($false)))
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $Exe @Arguments 2>&1 | ForEach-Object { $line = "$_"; $writer.WriteLine($line); Write-Host $line }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
        $writer.Close()
    }
    return $code
}

Push-Location $InkscapeDir
try {
    $configureArgs = @('--preset', $Preset)
    if ($Fresh) { $configureArgs += '--fresh' }
    # Build with the pinned Build Tools when bootstrap.ps1 set them up.
    if ($Preset -eq 'msvc-vs' -and $env:VCPKG_VISUAL_STUDIO_PATH) {
        $configureArgs += "-DCMAKE_GENERATOR_INSTANCE=$($env:VCPKG_VISUAL_STUDIO_PATH.Replace('\', '/'))"
    }
    $configureArgs += $CMakeArguments
    $code = Invoke-Logged (Join-Path $LogDir 'configure.log') 'cmake' $configureArgs
    if ($code -ne 0) { Write-Host "CONFIGURE FAILED (exit code $code); log in $LogDir"; exit $code }

    if ($Build) {
        $buildArgs = @('--build', (Join-Path $InkscapeDir "build\$Preset"))
        if ($Preset -eq 'msvc-vs') { $buildArgs += @('--config', $Configuration) }
        if ($Target) { $buildArgs += @('--target') + $Target }
        if ($Jobs -gt 0) { $buildArgs += @('--parallel', "$Jobs") }
        if ($KeepGoing -and $Preset -ne 'msvc-vs') { $buildArgs += @('--', '-k', '0') }
        $code = Invoke-Logged (Join-Path $LogDir 'build.log') 'cmake' $buildArgs
        if ($code -ne 0) { Write-Host "BUILD FAILED (exit code $code); log in $LogDir"; exit $code }
    }

    if ($Install) {
        $buildDir = Join-Path $InkscapeDir "build\$Preset"
        $installArgs = @('--install', $buildDir)
        if ($Preset -eq 'msvc-vs') {
            # One prefix per configuration: debug and release DLLs share names.
            $installArgs += @('--config', $Configuration, '--prefix', (Join-Path $buildDir "inkscape-$Configuration"))
        }
        $code = Invoke-Logged (Join-Path $LogDir 'install.log') 'cmake' $installArgs
        if ($code -ne 0) { Write-Host "INSTALL FAILED (exit code $code); log in $LogDir"; exit $code }
    }
} finally {
    Pop-Location
}
Write-Host 'OK'
exit 0
