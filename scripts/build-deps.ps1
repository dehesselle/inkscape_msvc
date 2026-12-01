<#
.SYNOPSIS
    Build and install Inkscape's dependencies from this repository's vcpkg manifest.

.DESCRIPTION
    Runs vcpkg in manifest mode for the given triplet and manifest features,
    with the vcpkg in C:\ink-vcpkg (scripts\provision-build-machine.ps1); the
    overlay triplet refuses to build anywhere else. vcpkg gets its
    environment for this process (scripts\lib\Vcpkg.ps1,
    Enter-InkscapeBuildEnvironment): the binary cache C:\ink-vcpkg\archives
    and, on build machines, the pinned Build Tools. The full vcpkg output goes to
    <LogDir>\vcpkg-install.log. If a port fails,
    its build logs are copied from vcpkg's buildtrees to <LogDir>\buildtrees.

.PARAMETER Features
    The optional features of the manifest to install in addition to the core
    dependencies (scripts\lib\Features.ps1): feature names, "all" (the default)
    or "core" (none).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-deps.ps1
#>
[CmdletBinding()]
param(
    [string]$Triplet = 'x64-windows',
    [string[]]$Features = @('all'),
    [string]$InstallRoot,
    [string]$LogDir
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $repo 'scripts\lib\Native.ps1')
. (Join-Path $repo 'scripts\lib\Vcpkg.ps1')
. (Join-Path $repo 'scripts\lib\VisualStudio.ps1')
$VcpkgRoot = $InkVcpkgRoot
if (-not $InstallRoot) { $InstallRoot = Join-Path $repo 'vcpkg_installed' }
if (-not $LogDir) { $LogDir = Join-Path $repo ('logs\deps-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) }
New-Item -ItemType Directory -Force $LogDir | Out-Null
. (Join-Path $repo 'scripts\lib\Features.ps1')
$Features = Resolve-Features $repo $Features

$vcpkg = Join-Path $VcpkgRoot 'vcpkg.exe'
if (-not (Test-Path $vcpkg)) { throw "vcpkg not found at $vcpkg; run scripts\provision-build-machine.ps1 first." }
Enter-InkscapeBuildEnvironment
Write-Host "binary cache: $env:VCPKG_BINARY_SOURCES"
if ($env:VCPKG_VISUAL_STUDIO_PATH) { Write-Host "Visual Studio: $env:VCPKG_VISUAL_STUDIO_PATH" }

$vcpkgArgs = @('install', "--triplet=$Triplet", "--host-triplet=$Triplet",
               "--x-manifest-root=$repo", "--x-install-root=$InstallRoot", '--clean-after-build')
foreach ($f in $Features) { $vcpkgArgs += "--x-feature=$f" }

$log = Join-Path $LogDir 'vcpkg-install.log'
Write-Host "log: $log"
$started = Get-Date
$exitCode = Invoke-Logged $log $vcpkg $vcpkgArgs
$elapsed = (Get-Date) - $started

if ($exitCode -ne 0) {
    # --clean-after-build removes the buildtrees of ports that succeeded, so
    # logs written during this run belong to the failed port(s).
    $buildtrees = Join-Path $VcpkgRoot 'buildtrees'
    Get-ChildItem $buildtrees -Recurse -File -Filter '*.log' -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -ge $started } |
        ForEach-Object {
            $dest = Join-Path (Join-Path $LogDir 'buildtrees') $_.FullName.Substring($buildtrees.Length + 1)
            New-Item -ItemType Directory -Force (Split-Path -Parent $dest) | Out-Null
            Copy-Item $_.FullName $dest
        }
    Write-Host ('FAILED after {0:N0} s (exit code {1}); logs in {2}' -f $elapsed.TotalSeconds, $exitCode, $LogDir)
    exit $exitCode
}
Write-Host ('OK in {0:N0} s; installed to {1}' -f $elapsed.TotalSeconds, $InstallRoot)
