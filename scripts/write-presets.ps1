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
    - devlibs (-Devlibs): an unpacked devlibs archive
      (scripts\export-devlibs.ps1), which carries its own toolchain file and
      installed tree; nothing is built.
    - from source (-FromSource): the toolchain of the vcpkg clone in
      C:\ink-vcpkg installs this repository's manifest into -InstallRoot on
      the first configure (vcpkg manifest mode). The presets' environment
      makes C:\ink-vcpkg\archives vcpkg's only binary cache, whatever the
      developer's VCPKG_BINARY_SOURCES says (scripts\lib\Vcpkg.ps1).

    With the python feature, the build runs its Python scripts with the
    dependencies' Python (tools\inkscape-python), so it needs no other.

    The file records the choice of dependencies and features in its vendor
    section ("inkscape_msvc"). Without -Devlibs or -FromSource, and without
    -Features, the script takes them from there, so regenerating keeps what
    setup.ps1 chose; without a recorded choice it builds from source. A
    CMakeUserPresets.json that this script didn't write is never
    overwritten.

    -Features selects the optional features (vcpkg.json,
    scripts\lib\Features.ps1): the preset installs their dependencies
    (VCPKG_MANIFEST_FEATURES) and switches their Inkscape options on, the
    options of the other features off. The default is every feature when
    building from source, and the features recorded in devlibs.json with
    devlibs.

    The msvc-vs preset uses the Visual Studio generator of the installation
    that scripts\lib\VisualStudio.ps1 finds (-VsGenerator overrides it).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\write-presets.ps1 -InkscapeDir C:\work\inkscape -FromSource

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\write-presets.ps1 -InkscapeDir C:\work\inkscape -Devlibs C:\work\inkscape-devlibs
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$InkscapeDir,
    [string]$Devlibs,
    [switch]$FromSource,
    [string[]]$Features,
    [string]$InstallRoot,
    [string]$VsGenerator
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $repo 'scripts\lib\Features.ps1')
. (Join-Path $repo 'scripts\lib\Vcpkg.ps1')
. (Join-Path $repo 'scripts\lib\VisualStudio.ps1')
. (Join-Path $repo 'scripts\lib\Presets.ps1')
$VcpkgRoot = $InkVcpkgRoot
if ($Devlibs -and $FromSource) { throw 'Pass only one of -Devlibs and -FromSource.' }

function ConvertTo-CMakePath([string]$Path) { return ([IO.Path]::GetFullPath($Path)).Replace('\', '/') }

$target = Join-Path $InkscapeDir 'CMakeUserPresets.json'
$state = Get-PresetsChoice $InkscapeDir
if ($state -and -not $state.Ours) {
    throw "$target was not written by inkscape_msvc, so it is left alone. Rename it and run this again."
}
$featuresGiven = $PSBoundParameters.ContainsKey('Features')
if ($state -and $state.Recorded) {
    if (-not $Devlibs -and -not $FromSource -and $state.Devlibs) {
        $Devlibs = $state.Devlibs
        if (-not (Test-Path $Devlibs)) { throw "The recorded devlibs $Devlibs are gone; run setup.ps1 again." }
    }
    if (-not $featuresGiven -and $null -ne $state.Features) {
        $Features = @($state.Features)
        $featuresGiven = $true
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
        '@ENVIRONMENT@'   = ''
    }
    # The devlibs have what they were exported with; older ones record no
    # features (core only).
    $available = @()
    $infoFile = Join-Path $Devlibs 'devlibs.json'
    if (Test-Path $infoFile) {
        $info = Get-Content -Raw $infoFile | ConvertFrom-Json
        if ($info.features) { $available = @($info.features | ForEach-Object { $_ }) }
    }
    if ($featuresGiven) {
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
        '@ENVIRONMENT@'   = '        "VCPKG_BINARY_SOURCES": ' + (ConvertTo-Json -Compress -InputObject "clear;files,$InkVcpkgBinaryCache,readwrite")
    }
    $Features = Resolve-Features $repo $Features
}
if (-not $VsGenerator) { $VsGenerator = Get-VsGenerator }
$values['@VS_GENERATOR@'] = $VsGenerator
$values['@REPO_DIR@'] = ConvertTo-CMakePath $repo
$values['@DEPENDENCIES@'] += '; features: ' + $(if ($Features.Count) { $Features -join ', ' } else { 'none' })
$values['@MANIFEST_FEATURES@'] = $Features -join ';'
$options = Get-FeatureOptions $repo $Features
if ($Features -contains 'python') {
    # The installed tree has it before FindPython3 runs: the toolchain
    # installs the manifest at the first project().
    $options['Python3_EXECUTABLE'] = $values['@INSTALLED_DIR@'] + '/x64-windows/tools/inkscape-python/python.exe'
}
$values['@FEATURE_OPTIONS@'] = (@($options.Keys | ForEach-Object { '        "{0}": "{1}",' -f $_, $options[$_] }) -join "`n")

# The recorded choice: the devlibs (null: from source) and the features
# (null: the default, which follows the devlibs or the manifest).
$recordedFeatures = 'null'
if ($featuresGiven) {
    $list = if ($Features.Count) { @($Features) } else { @('core') }
    $recordedFeatures = ConvertTo-Json -Compress -InputObject $list
}
$recordedDevlibs = if ($Devlibs) { ConvertTo-Json -Compress -InputObject (ConvertTo-CMakePath $Devlibs) } else { 'null' }
$values['@VENDOR@'] = @(
    '    "inkscape_msvc": {',
    '      "about": "Written by inkscape_msvc (setup.ps1, scripts/write-presets.ps1), which rewrites it on every run.",',
    "      ""devlibs"": $recordedDevlibs,",
    "      ""features"": $recordedFeatures",
    '    }'
) -join "`n"

$content = Get-Content -Raw (Join-Path $repo 'presets\CMakeUserPresets.json.in')
foreach ($o in $options.Keys) {
    if ($content.Contains("""$o""")) { throw "Option $o is set by a feature and in the presets template; remove it from the template." }
}
foreach ($key in $values.Keys) { $content = $content.Replace($key, $values[$key]) }
if ($content -match '@[A-Z_]+@') { throw "Unreplaced placeholder $($Matches[0]) in the presets template." }

$old = if (Test-Path $target) { Get-Content -Raw $target } else { '' }
if ($old -ne $content) {
    [IO.File]::WriteAllText($target, $content, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "wrote $target"
} else {
    Write-Host "$target is up to date"
}
