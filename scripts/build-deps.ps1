<#
.SYNOPSIS
    Build and install Inkscape's dependencies from this repository's vcpkg manifest.

.DESCRIPTION
    Runs vcpkg in manifest mode for the given triplet and manifest features,
    with the vcpkg in C:\ink-vcpkg (scripts\bootstrap.ps1); the overlay
    triplet refuses to build anywhere else. The full vcpkg output goes to
    <LogDir>\vcpkg-install.log. If a port fails,
    its build logs are copied from vcpkg's buildtrees to <LogDir>\buildtrees.

.PARAMETER Features
    The optional features of the manifest to install in addition to the core
    dependencies (scripts\Features.ps1): feature names, "all" (the default)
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
. (Join-Path $repo 'scripts\VcpkgRoot.ps1')
$VcpkgRoot = $InkVcpkgRoot
if (-not $InstallRoot) { $InstallRoot = Join-Path $repo 'vcpkg_installed' }
if (-not $LogDir) { $LogDir = Join-Path $repo ('logs\deps-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) }
New-Item -ItemType Directory -Force $LogDir | Out-Null
. (Join-Path $repo 'scripts\Features.ps1')
$Features = Resolve-Features $repo $Features

$vcpkg = Join-Path $VcpkgRoot 'vcpkg.exe'
if (-not (Test-Path $vcpkg)) { throw "vcpkg not found at $vcpkg; run scripts\bootstrap.ps1 first." }

$vcpkgArgs = @('install', "--triplet=$Triplet", "--host-triplet=$Triplet",
               "--x-manifest-root=$repo", "--x-install-root=$InstallRoot", '--clean-after-build')
foreach ($f in $Features) { $vcpkgArgs += "--x-feature=$f" }

$log = Join-Path $LogDir 'vcpkg-install.log'
Write-Host "vcpkg $($vcpkgArgs -join ' ')"
Write-Host "log: $log"
$started = Get-Date
$writer = New-Object System.IO.StreamWriter($log, $false, (New-Object System.Text.UTF8Encoding($false)))
try {
    # Windows PowerShell turns native stderr into error records; do not stop on them.
    $ErrorActionPreference = 'Continue'
    & $vcpkg @vcpkgArgs 2>&1 | ForEach-Object { $line = "$_"; $writer.WriteLine($line); Write-Host $line }
    $exitCode = $LASTEXITCODE
} finally {
    $ErrorActionPreference = 'Stop'
    $writer.Close()
}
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
