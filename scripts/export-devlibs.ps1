<#
.SYNOPSIS
    Export the installed dependencies as a devlibs archive: a self-contained
    vcpkg tree that Inkscape builds against without building anything.

.DESCRIPTION
    Runs "vcpkg export --x-all-installed --raw" on this repository's installed
    tree (scripts\build-deps.ps1), which gives the installed tree of the
    x64-windows triplet (debug and release variants, with their PDBs and the
    host tools such as pkgconf and glib-compile-schemas) and vcpkg's CMake
    toolchain file. Adds devlibs.json (what the archive was built from) and
    packs <Name>.7z with a <Name>.7z.sha256 next to it into -OutputDir.

    devlibs.json records the optional features (-Features, default every
    feature of the manifest; scripts\lib\Features.ps1); scripts\write-presets.ps1
    switches on their Inkscape options for builds against the devlibs. The
    script checks that the dependencies of each feature are installed. The
    default name says "core" when there are no features.

    Each package carries the sources that its PDBs name, in
    share\<port>\pdb-sources.tar.xz (triplets\pdb-sources.cmake); the script
    reports their size and the packages with PDBs but no sources.
    setup.ps1 unpacks them into C:\ink-vcpkg\buildtrees.

    Devlibs must be built with the oldest supported toolset, Visual Studio
    2022 (v143): the toolset that links must be at least as new as the one
    that compiled the libraries. The script refuses other compilers.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\export-devlibs.ps1
#>
[CmdletBinding()]
param(
    [string]$Name,
    [string[]]$Features = @('all'),
    [string]$OutputDir,
    [string]$InstallRoot,
    [string]$SevenZip = 'C:\Program Files\7-Zip\7z.exe'
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $repo 'scripts\lib\Vcpkg.ps1')
$VcpkgRoot = $InkVcpkgRoot
if (-not $OutputDir) { $OutputDir = Join-Path $repo 'out' }
if (-not $InstallRoot) { $InstallRoot = Join-Path $repo 'vcpkg_installed' }
$vcpkg = Join-Path $VcpkgRoot 'vcpkg.exe'
foreach ($tool in $vcpkg, $SevenZip) { if (-not (Test-Path $tool)) { throw "$tool not found." } }
if (-not (Test-Path (Join-Path $InstallRoot 'x64-windows'))) { throw "No installed tree at $InstallRoot; run scripts\build-deps.ps1 first." }

. (Join-Path $repo 'scripts\lib\Features.ps1')
$Features = Resolve-Features $repo $Features
$installedFeatures = Get-InstalledFeatures $repo $InstallRoot
$missing = @($Features | Where-Object { $installedFeatures -notcontains $_ })
if ($missing.Count -gt 0) { throw "Feature(s) $($missing -join ', ') not installed; run scripts\build-deps.ps1 with them." }
if (-not $Name) {
    $Name = 'inkscape-devlibs-msvc-x64-' + $(if ($Features.Count -eq 0) { 'core-' } else { '' }) + (Get-Date -Format 'yyyy.MM.dd')
}

# The compiler vcpkg builds with: on build machines the pinned Build Tools
# (lib\VisualStudio.ps1 picks the same installation as vcpkg).
. (Join-Path $repo 'scripts\lib\VisualStudio.ps1')
Enter-InkscapeBuildEnvironment
Enter-InkscapeVsDevShell
$compilerVersion = $env:VCToolsVersion
if (-not $compilerVersion -or -not $compilerVersion.StartsWith('14.4')) {
    throw "Devlibs must be built with Visual Studio 2022 (v143, MSVC 14.4x); the developer environment has MSVC '$compilerVersion'."
}
$vsVersion = $env:VSCMD_VER

New-Item -ItemType Directory -Force $OutputDir | Out-Null
# Absolute, because 7-Zip stores a folder given by a relative path with that
# path (out\<name>\...), and the archive must hold <name>\ at its top.
$OutputDir = (Resolve-Path $OutputDir).Path
$staging = Join-Path $OutputDir $Name
$archive = Join-Path $OutputDir "$Name.7z"
foreach ($old in $staging, $archive, "$archive.sha256") {
    if (Test-Path $old) { Remove-Item -Recurse -Force $old }
}

Write-Host "==> vcpkg export into $staging"
Push-Location $repo
try {
    & $vcpkg export --x-all-installed --raw "--output-dir=$OutputDir" "--output=$Name" "--x-install-root=$InstallRoot"
    if ($LASTEXITCODE -ne 0) { throw "vcpkg export failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
# The export's vcpkg.exe stays: the toolchain runs "vcpkg z-applocal" after
# linking each executable and DLL to copy the DLLs it loads next to it.
# Without vcpkg.disable-metrics next to it, every such run sends telemetry
# and writes %LOCALAPPDATA%\vcpkg and %TEMP%\vcpkg on the developer's machine.
Set-Content -Path (Join-Path $staging 'vcpkg.disable-metrics') -Value '' -Encoding Ascii

# What the archive was built from.
$lists = @(Get-ChildItem (Join-Path $staging 'installed\vcpkg\info') -Filter '*.list' | Sort-Object Name)
$packages = $lists | ForEach-Object { $_.BaseName }

# The sources of the packages' PDBs (triplets\pdb-sources.cmake), which
# setup.ps1 unpacks into C:\ink-vcpkg\buildtrees.
$withSources = @()
$withoutSources = @()
foreach ($list in $lists) {
    $files = Get-Content $list.FullName
    if (-not ($files | Where-Object { $_ -like '*.pdb' })) { continue }
    $port = $list.BaseName.Split('_')[0]
    if ($files -contains "x64-windows/share/$port/pdb-sources.tar.xz") { $withSources += $port } else { $withoutSources += $port }
}
$sourcesSize = (Get-ChildItem (Join-Path $staging 'installed\x64-windows\share\*\pdb-sources.tar.xz') | Measure-Object Length -Sum).Sum
Write-Host ('    sources of {0} packages with PDBs: {1:N1} MB' -f $withSources.Count, ($sourcesSize / 1MB))
if ($withoutSources.Count -gt 0) { Write-Host "    PDBs without sources: $($withoutSources -join ', ')" }
$config = Get-Content -Raw (Join-Path $repo 'vcpkg-configuration.json') | ConvertFrom-Json
$commit = & git -C $repo rev-parse HEAD 2>$null
$info = [ordered]@{
    name           = $Name
    created        = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    inkscape_msvc  = $(if ($LASTEXITCODE -eq 0) { "$commit" } else { $null })
    vcpkg_baseline = $config.'default-registry'.baseline
    triplet        = 'x64-windows'
    visual_studio  = $vsVersion
    msvc           = $compilerVersion
    features       = @($Features)
    vcpkg_root     = $VcpkgRoot
    packages       = @($packages)
}
$info | ConvertTo-Json | Set-Content -Path (Join-Path $staging 'devlibs.json') -Encoding Ascii

Write-Host "==> packing $archive"
& $SevenZip a -t7z -mx=5 -bso0 -bsp0 $archive $staging
if ($LASTEXITCODE -ne 0) { throw "7-Zip failed with exit code $LASTEXITCODE" }
$hash = (Get-FileHash -Algorithm SHA256 $archive).Hash
Set-Content -Path "$archive.sha256" -Value "$hash  $Name.7z" -Encoding Ascii
Remove-Item -Recurse -Force $staging

$size = (Get-Item $archive).Length / 1MB
Write-Host ("{0} ({1:N0} MB, {2} packages, MSVC {3})" -f $archive, $size, $packages.Count, $compilerVersion)
Write-Host "sha256 $hash"
exit 0
