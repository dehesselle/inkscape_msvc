<#
.SYNOPSIS
    Configure and optionally build Inkscape with one of the MSVC presets.

.DESCRIPTION
    Gives this process vcpkg's environment (scripts\lib\Vcpkg.ps1; on build
    machines the pinned Build Tools), enters the MSVC developer environment
    (scripts\lib\VisualStudio.ps1), writes
    CMakeUserPresets.json (scripts\write-presets.ps1), and runs
    "cmake --preset <Preset>", with -Build "cmake --build", and with
    -Install "cmake --install". The output goes to <LogDir>\configure.log,
    <LogDir>\build.log and <LogDir>\install.log.

    The Inkscape checkout must have the patch series (setup.ps1 or
    scripts\apply-patches.ps1).

.PARAMETER Preset
    msvc-debug, msvc-relwithdebinfo (Ninja) or msvc-vs (Visual Studio
    solution; build with -Configuration).

.PARAMETER KeepGoing
    Ninja presets: keep building after errors ("ninja -k 0"), to collect
    all compile errors in one run.

.PARAMETER Devlibs
    Use the dependencies of an unpacked devlibs archive (see
    scripts\write-presets.ps1). Without -Devlibs and -FromSource, the
    checkout keeps the dependencies recorded in its CMakeUserPresets.json
    (by setup.ps1 or an earlier run), or builds them from source.

.PARAMETER FromSource
    Build the dependencies from source with the vcpkg in C:\ink-vcpkg on the
    first configure.

.PARAMETER Features
    The optional features (scripts\lib\Features.ps1, scripts\write-presets.ps1):
    by default the recorded ones, else every feature from source and the
    devlibs' features with devlibs.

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
    [switch]$FromSource,
    [string[]]$Features,
    [string[]]$CMakeArguments = @()
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$InkscapeDir = (Resolve-Path $InkscapeDir).Path
if (-not $LogDir) { $LogDir = Join-Path $repo ('logs\inkscape-' + $Preset) }
New-Item -ItemType Directory -Force $LogDir | Out-Null

. (Join-Path $repo 'scripts\lib\Native.ps1')
. (Join-Path $repo 'scripts\lib\Vcpkg.ps1')
. (Join-Path $repo 'scripts\lib\VisualStudio.ps1')
Enter-InkscapeBuildEnvironment
Enter-InkscapeVsDevShell
$presetArgs = @{ InkscapeDir = $InkscapeDir }
if ($Devlibs) { $presetArgs.Devlibs = $Devlibs }
if ($FromSource) { $presetArgs.FromSource = $true }
if ($PSBoundParameters.ContainsKey('Features')) { $presetArgs.Features = $Features }
& (Join-Path $repo 'scripts\write-presets.ps1') @presetArgs

Push-Location $InkscapeDir
try {
    $configureArgs = @('--preset', $Preset)
    if ($Fresh) { $configureArgs += '--fresh' }
    # Build with the pinned Build Tools on build machines.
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
