<#
.SYNOPSIS
    Write CMakeUserPresets.json into an Inkscape checkout from
    presets\CMakeUserPresets.json.in.

.DESCRIPTION
    The template refers to the dependencies and to this repository by
    absolute path. These paths can't be expressed relative to the Inkscape
    checkout, and $env{VCPKG_ROOT} is unreliable because Visual Studio's
    developer environment points it at the copy of vcpkg bundled with Visual
    Studio. So the file is generated, and regenerated whenever the template
    changes. CMakeUserPresets.json is untracked (scripts\prepare-inkscape.ps1
    adds it to .git\info\exclude).

    The dependencies come from one of two places:
    - from source (default): the toolchain of the vcpkg clone in -VcpkgRoot
      installs this repository's manifest into -InstallRoot on the first
      configure (vcpkg manifest mode);
    - devlibs (-Devlibs): an unpacked devlibs archive
      (scripts\export-devlibs.ps1), which carries its own toolchain file and
      installed tree; nothing is built.

    -Features selects the optional features (vcpkg.json, scripts\Features.ps1):
    the preset installs their dependencies (VCPKG_MANIFEST_FEATURES) and
    switches their Inkscape options on, the options of the other features
    off. The default is every feature when building from source, and the
    features recorded in devlibs.json with -Devlibs.

    The msvc-vs preset uses the Visual Studio generator of the installation in
    VCPKG_VISUAL_STUDIO_PATH, or else of the newest Visual Studio with the C++
    tools (-VsGenerator overrides it).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\write-presets.ps1 -InkscapeDir C:\work\inkscape

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\write-presets.ps1 -InkscapeDir C:\work\inkscape -Devlibs C:\work\inkscape-devlibs
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$InkscapeDir,
    [string]$VcpkgRoot = $(if ($env:VCPKG_ROOT) { $env:VCPKG_ROOT } else { 'C:\vcpkg' }),
    [string]$InstallRoot,
    [string]$Devlibs,
    [string[]]$Features,
    [string]$VsGenerator
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $repo 'scripts\Features.ps1')

function ConvertTo-CMakePath([string]$Path) { return ([IO.Path]::GetFullPath($Path)).Replace('\', '/') }

# The Visual Studio generator for a Visual Studio installation folder.
function Get-VsGenerator {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path $vswhere)) { throw 'vswhere.exe not found; is Visual Studio installed?' }
    $instances = @(& $vswhere -all -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -format json |
        Out-String | ConvertFrom-Json | ForEach-Object { $_ })
    $instance = $null
    if ($env:VCPKG_VISUAL_STUDIO_PATH) {
        $instance = $instances | Where-Object { $_.installationPath -eq $env:VCPKG_VISUAL_STUDIO_PATH } | Select-Object -First 1
    }
    if (-not $instance) {
        $instance = $instances | Sort-Object { [version]$_.installationVersion } -Descending | Select-Object -First 1
    }
    if (-not $instance) { throw 'No Visual Studio with the C++ x64 tools found.' }
    switch (([version]$instance.installationVersion).Major) {
        17 { return 'Visual Studio 17 2022' }
        18 { return 'Visual Studio 18 2026' }
        default { throw "Visual Studio $($instance.installationVersion) is not supported (2022 or 2026)." }
    }
}

if ($Devlibs) {
    $toolchain = Join-Path $Devlibs 'scripts\buildsystems\vcpkg.cmake'
    if (-not (Test-Path $toolchain)) { throw "No devlibs at $Devlibs (expected scripts\buildsystems\vcpkg.cmake)." }
    $values = @{
        '@DEPENDENCIES@'  = 'devlibs ' + (Split-Path -Leaf ([IO.Path]::GetFullPath($Devlibs)))
        '@TOOLCHAIN_FILE@' = ConvertTo-CMakePath $toolchain
        '@MANIFEST_MODE@' = 'OFF'
        '@MANIFEST_DIR@'  = ''
        '@INSTALLED_DIR@' = ConvertTo-CMakePath (Join-Path $Devlibs 'installed')
    }
    # The devlibs have what they were exported with; older ones record no
    # features (core only).
    $available = @()
    $infoFile = Join-Path $Devlibs 'devlibs.json'
    if (Test-Path $infoFile) {
        $info = Get-Content -Raw $infoFile | ConvertFrom-Json
        if ($info.features) { $available = @($info.features | ForEach-Object { $_ }) }
    }
    if ($PSBoundParameters.ContainsKey('Features')) {
        $Features = Resolve-Features $repo $Features
        $missing = @($Features | Where-Object { $available -notcontains $_ })
        if ($missing.Count -gt 0) { throw "The devlibs lack the feature(s) $($missing -join ', ') (they have: $(if ($available) { $available -join ', ' } else { 'none' }))." }
    } else {
        $Features = @((Get-ManifestFeatures $repo) | ForEach-Object { $_.Name } | Where-Object { $available -contains $_ })
    }
} else {
    if (-not $InstallRoot) { $InstallRoot = Join-Path $repo 'vcpkg_installed' }
    $toolchain = Join-Path $VcpkgRoot 'scripts\buildsystems\vcpkg.cmake'
    if (-not (Test-Path $toolchain)) { throw "No vcpkg at $VcpkgRoot (expected scripts\buildsystems\vcpkg.cmake)." }
    $values = @{
        '@DEPENDENCIES@'  = 'built from the inkscape_msvc manifest'
        '@TOOLCHAIN_FILE@' = ConvertTo-CMakePath $toolchain
        '@MANIFEST_MODE@' = 'ON'
        '@MANIFEST_DIR@'  = ConvertTo-CMakePath $repo
        '@INSTALLED_DIR@' = ConvertTo-CMakePath $InstallRoot
    }
    $Features = Resolve-Features $repo $Features
}
if (-not $VsGenerator) { $VsGenerator = Get-VsGenerator }
$values['@VS_GENERATOR@'] = $VsGenerator
$values['@REPO_DIR@'] = ConvertTo-CMakePath $repo
$values['@DEPENDENCIES@'] += '; features: ' + $(if ($Features.Count) { $Features -join ', ' } else { 'none' })
$values['@MANIFEST_FEATURES@'] = $Features -join ';'
$options = Get-FeatureOptions $repo $Features
$values['@FEATURE_OPTIONS@'] = (@($options.Keys | ForEach-Object { '        "{0}": "{1}",' -f $_, $options[$_] }) -join "`n")

$content = Get-Content -Raw (Join-Path $repo 'presets\CMakeUserPresets.json.in')
foreach ($o in $options.Keys) {
    if ($content.Contains("""$o""")) { throw "Option $o is set by a feature and in the presets template; remove it from the template." }
}
foreach ($key in $values.Keys) { $content = $content.Replace($key, $values[$key]) }
if ($content -match '@[A-Z_]+@') { throw "Unreplaced placeholder $($Matches[0]) in the presets template." }

$target = Join-Path $InkscapeDir 'CMakeUserPresets.json'
$old = if (Test-Path $target) { Get-Content -Raw $target } else { '' }
if ($old -ne $content) {
    [IO.File]::WriteAllText($target, $content, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "wrote $target"
} else {
    Write-Host "$target is up to date"
}
