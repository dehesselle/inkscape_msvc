<#
.SYNOPSIS
    Write CMakeUserPresets.json into an Inkscape checkout from
    presets\CMakeUserPresets.json.in.

.DESCRIPTION
    The template refers to this repository's vcpkg manifest and to a vcpkg
    clone by absolute path. These paths can't be expressed relative to the
    Inkscape checkout, and $env{VCPKG_ROOT} is unreliable because Visual
    Studio's developer environment points it at the copy of vcpkg bundled
    with Visual Studio. So the file is generated, and regenerated whenever the
    template changes. CMakeUserPresets.json is untracked
    (scripts\prepare-inkscape.ps1 adds it to .git\info\exclude).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\write-presets.ps1 -InkscapeDir C:\work\inkscape
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$InkscapeDir,
    [string]$VcpkgRoot = $(if ($env:VCPKG_ROOT) { $env:VCPKG_ROOT } else { 'C:\vcpkg' }),
    [string]$InstallRoot
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $InstallRoot) { $InstallRoot = Join-Path $repo 'vcpkg_installed' }
if (-not (Test-Path (Join-Path $VcpkgRoot 'scripts\buildsystems\vcpkg.cmake'))) {
    throw "No vcpkg at $VcpkgRoot (expected scripts\buildsystems\vcpkg.cmake)."
}

function ConvertTo-CMakePath([string]$Path) { return ([IO.Path]::GetFullPath($Path)).Replace('\', '/') }

$content = Get-Content -Raw (Join-Path $repo 'presets\CMakeUserPresets.json.in')
$content = $content.Replace('@VCPKG_ROOT@', (ConvertTo-CMakePath $VcpkgRoot))
$content = $content.Replace('@MANIFEST_DIR@', (ConvertTo-CMakePath $repo))
$content = $content.Replace('@INSTALLED_DIR@', (ConvertTo-CMakePath $InstallRoot))

$target = Join-Path $InkscapeDir 'CMakeUserPresets.json'
$old = if (Test-Path $target) { Get-Content -Raw $target } else { '' }
if ($old -ne $content) {
    [IO.File]::WriteAllText($target, $content, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "wrote $target"
} else {
    Write-Host "$target is up to date"
}
