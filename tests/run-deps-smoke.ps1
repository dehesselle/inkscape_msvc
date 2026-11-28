<#
.SYNOPSIS
    Build and run tests\deps-smoke against the installed dependencies, once
    per configuration, and check that each configuration loads the matching
    (debug or release) DLLs.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-deps-smoke.ps1
#>
[CmdletBinding()]
param(
    [string]$InstallRoot,
    [string]$BuildRoot,
    [string]$Triplet = 'x64-windows',
    [string[]]$Configurations = @('Debug', 'Release'),
    [string]$VcpkgRoot = $(if ($env:VCPKG_ROOT) { $env:VCPKG_ROOT } else { 'C:\vcpkg' })
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $InstallRoot) { $InstallRoot = Join-Path $repo 'vcpkg_installed' }
if (-not $BuildRoot) { $BuildRoot = Join-Path $repo 'build\deps-smoke' }
. (Join-Path $repo 'scripts\VsDevShell.ps1')
Enter-InkscapeVsDevShell

function Invoke-Checked([string]$Exe, [string[]]$Arguments) {
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Exe failed with exit code $LASTEXITCODE" }
}

$pkgconf = Join-Path $InstallRoot "$Triplet\tools\pkgconf\pkgconf.exe"
$failed = @()
foreach ($cfg in $Configurations) {
    Write-Host "==> $cfg"
    $build = Join-Path $BuildRoot $cfg
    Invoke-Checked cmake @('-S', (Join-Path $repo 'tests\deps-smoke'), '-B', $build, '-G', 'Ninja',
        "-DCMAKE_BUILD_TYPE=$cfg",
        "-DCMAKE_TOOLCHAIN_FILE=$VcpkgRoot\scripts\buildsystems\vcpkg.cmake",
        '-DVCPKG_MANIFEST_MODE=OFF', "-DVCPKG_INSTALLED_DIR=$InstallRoot", "-DVCPKG_TARGET_TRIPLET=$Triplet",
        "-DPKG_CONFIG_EXECUTABLE=$pkgconf", '--fresh')
    Invoke-Checked cmake @('--build', $build)

    $exe = Join-Path $build 'deps_smoke.exe'
    & $exe
    if ($LASTEXITCODE -ne 0) { $failed += "$cfg run"; continue }

    # Every vcpkg DLL the program loads must come from the matching variant.
    $releaseBin = (Join-Path $InstallRoot "$Triplet\bin").ToLower()
    $debugBin = (Join-Path $InstallRoot "$Triplet\debug\bin").ToLower()
    # A DLL that exists only in the other variant's bin folder means the wrong
    # variant was linked. DLLs with the same name in both folders can't be told apart.
    $deps = (& dumpbin /dependents $exe) | Where-Object { $_ -match '^\s+\S+\.dll$' } | ForEach-Object { $_.Trim() }
    $wrong = @()
    foreach ($dll in $deps) {
        $inRelease = Test-Path (Join-Path $releaseBin $dll)
        $inDebug = Test-Path (Join-Path $debugBin $dll)
        if ($cfg -eq 'Debug' -and $inRelease -and -not $inDebug) { $wrong += $dll }
        if ($cfg -ne 'Debug' -and $inDebug -and -not $inRelease) { $wrong += $dll }
    }
    Write-Host ("    direct DLL dependencies: {0}" -f ($deps -join ', '))
    if ($wrong) { Write-Host "    WRONG VARIANT: $($wrong -join ', ')"; $failed += "$cfg variant" }
}

if ($failed) { Write-Host "FAILED: $($failed -join ', ')"; exit 1 }
Write-Host 'deps-smoke passed in all configurations'
