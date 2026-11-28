<#
.SYNOPSIS
    Build and run the programs in tests\deps-smoke against the installed
    dependencies, once per configuration, and check that each configuration
    loads the matching (debug or release) DLLs.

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

$failed = @()

# Host tools that Inkscape's build and runtime need.
$tools = Join-Path $InstallRoot "$Triplet\tools"
$expectedTools = @(
    'pkgconf\pkgconf.exe',
    'glib\glib-compile-schemas.exe', 'glib\glib-compile-resources.exe', 'glib\gdbus.exe',
    'glib\gspawn-win64-helper.exe', 'glib\gspawn-win64-helper-console.exe'
)
$debugTools = Join-Path $InstallRoot "$Triplet\debug\tools"
$expectedDebugTools = @('glib\gspawn-win64-helper.exe', 'glib\gspawn-win64-helper-console.exe')
foreach ($t in $expectedTools) {
    if (Test-Path (Join-Path $tools $t)) { Write-Host "tool ok: $t" }
    else { Write-Host "MISSING TOOL: $t"; $failed += "tool $t" }
}
foreach ($t in $expectedDebugTools) {
    if (Test-Path (Join-Path $debugTools $t)) { Write-Host "debug tool ok: $t" }
    else { Write-Host "MISSING DEBUG TOOL: $t"; $failed += "debug tool $t" }
}

$pkgconf = Join-Path $tools 'pkgconf\pkgconf.exe'
$releaseBin = Join-Path $InstallRoot "$Triplet\bin"
$debugBin = Join-Path $InstallRoot "$Triplet\debug\bin"
foreach ($cfg in $Configurations) {
    Write-Host "==> $cfg"
    $build = Join-Path $BuildRoot $cfg
    Invoke-Checked cmake @('-S', (Join-Path $repo 'tests\deps-smoke'), '-B', $build, '-G', 'Ninja',
        "-DCMAKE_BUILD_TYPE=$cfg",
        "-DCMAKE_TOOLCHAIN_FILE=$VcpkgRoot\scripts\buildsystems\vcpkg.cmake",
        '-DVCPKG_MANIFEST_MODE=OFF', "-DVCPKG_INSTALLED_DIR=$InstallRoot", "-DVCPKG_TARGET_TRIPLET=$Triplet",
        "-DPKG_CONFIG_EXECUTABLE=$pkgconf", '--fresh')
    Invoke-Checked cmake @('--build', $build)

    foreach ($exe in Get-ChildItem $build -Filter 'smoke_*.exe') {
        Write-Host "--> $cfg $($exe.Name)"
        & $exe.FullName
        if ($LASTEXITCODE -ne 0) { $failed += "$cfg $($exe.Name)"; continue }

        # A DLL that exists only in the other variant's bin folder means the
        # wrong variant was linked. DLLs with the same name in both folders
        # can't be told apart.
        $deps = (& dumpbin /dependents $exe.FullName) | Where-Object { $_ -match '^\s+\S+\.dll$' } |
            ForEach-Object { $_.Trim() }
        $wrong = @()
        foreach ($dll in $deps) {
            $inRelease = Test-Path (Join-Path $releaseBin $dll)
            $inDebug = Test-Path (Join-Path $debugBin $dll)
            if ($cfg -eq 'Debug' -and $inRelease -and -not $inDebug) { $wrong += $dll }
            if ($cfg -ne 'Debug' -and $inDebug -and -not $inRelease) { $wrong += $dll }
        }
        Write-Host ("    direct DLL dependencies: {0}" -f ($deps -join ', '))
        if ($wrong) { Write-Host "    WRONG VARIANT: $($wrong -join ', ')"; $failed += "$cfg $($exe.Name) variant" }
    }
}

if ($failed) { Write-Host "FAILED: $($failed -join ', ')"; exit 1 }
Write-Host 'deps-smoke passed in all configurations'
