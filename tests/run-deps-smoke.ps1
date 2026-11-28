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
    [string[]]$Configurations = @('Debug', 'RelWithDebInfo'),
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

# fontconfig looks for its configuration relative to its DLL (..\etc\fonts),
# which a build tree with app-local DLLs does not have. Without it, fontconfig
# still lists fonts but has no aliases ("sans-serif" resolves to an arbitrary
# font). Build trees therefore set FONTCONFIG_PATH to vcpkg's etc\fonts.
# FONTCONFIG_FILE is not enough: fonts.conf includes conf.d by a relative
# path, which fontconfig resolves against FONTCONFIG_PATH, not the file.
$env:FONTCONFIG_PATH = Join-Path $InstallRoot "$Triplet\etc\fonts"

# Programs that open windows; they run through scripts\gui-smoke.ps1.
$guiPrograms = @('smoke_gtkmm.exe')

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
        if ($guiPrograms -contains $exe.Name) {
            # GTK needs a desktop: in session 0 (e.g. over SSH) it crashes at
            # startup. Run it in the interactive session and take a screenshot.
            # Called in-process: arrays don't survive powershell -File.
            $gui = @{
                Exe = $exe.FullName; Arguments = @($build); WaitSeconds = 6
                Environment = @('GTK_SMOKE_SECONDS=12', "FONTCONFIG_PATH=$env:FONTCONFIG_PATH")
                Screenshot = (Join-Path $build "$($exe.BaseName)-screenshot.png")
            }
            & (Join-Path $repo 'scripts\gui-smoke.ps1') @gui
            $code = $LASTEXITCODE
        } else {
            # Run through cmd with redirection to a file: piped through
            # PowerShell (e.g. over SSH), the debug runtime's buffered stdout
            # can get lost. Programs that write files put them in $build.
            $out = Join-Path $build "$($exe.BaseName).log"
            & cmd.exe /c "`"$($exe.FullName)`" `"$build`" > `"$out`" 2>&1"
            $code = $LASTEXITCODE
            Get-Content $out | ForEach-Object { Write-Host $_ }
        }
        if ($code -ne 0) { $failed += "$cfg $($exe.Name)"; continue }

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
