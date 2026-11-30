<#
.SYNOPSIS
    Visual Studio lookup for the scripts; dot-source this file.

.DESCRIPTION
    Find-VisualStudio picks the Visual Studio 2022 or 2026 installation to
    build with: the one in VCPKG_VISUAL_STUDIO_PATH when it is set (on build
    machines bootstrap.ps1 points it at the pinned Build Tools, the toolset
    vcpkg builds with), otherwise the newest one with the MSVC x64 tools.
    Enter-InkscapeVsDevShell puts its toolchain (cl, link, dumpbin, and
    Visual Studio's cmake and ninja) on PATH of the current session, and
    Get-VsGenerator names its CMake generator.
#>

$InkVsVersionRange = '[17.0,19.0)'

# The components a developer's Visual Studio needs (the repository's
# .vsconfig has them too), and the one that only a build from source with
# the spelling feature needs.
$InkVsComponents = [ordered]@{
    'Microsoft.VisualStudio.Component.VC.Tools.x86.x64' = 'MSVC C++ x64 build tools'
    'Microsoft.VisualStudio.Component.VC.CMake.Project' = 'C++ CMake tools for Windows'
}
$InkVsClangComponent = 'Microsoft.VisualStudio.Component.VC.Llvm.Clang'

function Get-VsWherePath {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path $vswhere) { return $vswhere }
    return $null
}

# Every Visual Studio 2022 or 2026 installation (vswhere's JSON objects, with
# their installed packages), newest first.
function Get-VisualStudioInstances {
    $vswhere = Get-VsWherePath
    if (-not $vswhere) { return @() }
    # ConvertFrom-Json of Windows PowerShell 5.1 passes an array on as one object.
    $instances = @(& $vswhere -all -products '*' -version $InkVsVersionRange -include packages -format json |
        Out-String | ConvertFrom-Json | ForEach-Object { $_ })
    return @($instances | Sort-Object { [version]$_.installationVersion } -Descending)
}

function Test-VsComponent($Instance, [string]$Id) {
    return [bool](@($Instance.packages) | Where-Object { $_.id -eq $Id } | Select-Object -First 1)
}

# Any Windows 10 or 11 SDK component.
function Test-VsWindowsSdk($Instance) {
    return [bool](@($Instance.packages) |
        Where-Object { $_.id -match '^Microsoft\.VisualStudio\.Component\.Windows1[01]SDK(\.|$)' } | Select-Object -First 1)
}

# The installation to build with, or $null.
function Find-VisualStudio {
    $instances = Get-VisualStudioInstances
    if ($env:VCPKG_VISUAL_STUDIO_PATH) {
        return $instances | Where-Object { $_.installationPath -eq $env:VCPKG_VISUAL_STUDIO_PATH } | Select-Object -First 1
    }
    return $instances | Where-Object { Test-VsComponent $_ 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64' } |
        Select-Object -First 1
}

# The CMake generator of an installation (default: Find-VisualStudio's).
function Get-VsGenerator($Instance) {
    if (-not $Instance) { $Instance = Find-VisualStudio }
    if (-not $Instance) { throw 'No Visual Studio 2022 or 2026 with the MSVC x64 tools found.' }
    switch (([version]$Instance.installationVersion).Major) {
        17 { return 'Visual Studio 17 2022' }
        18 { return 'Visual Studio 18 2026' }
        default { throw "Visual Studio $($Instance.installationVersion) is not supported (2022 or 2026)." }
    }
}

function Enter-InkscapeVsDevShell {
    if ($env:VSCMD_VER) { return }   # already inside a developer environment
    $vs = Find-VisualStudio
    if (-not $vs) {
        if ($env:VCPKG_VISUAL_STUDIO_PATH) { throw "No Visual Studio at VCPKG_VISUAL_STUDIO_PATH ($env:VCPKG_VISUAL_STUDIO_PATH)." }
        throw 'No Visual Studio 2022 or 2026 with the MSVC x64 tools found.'
    }
    # The developer environment overrides VCPKG_ROOT with the copy of vcpkg
    # bundled with Visual Studio; keep ours.
    $keepVcpkgRoot = $env:VCPKG_ROOT
    Import-Module (Join-Path $vs.installationPath 'Common7\Tools\Microsoft.VisualStudio.DevShell.dll')
    Enter-VsDevShell -VsInstallPath $vs.installationPath -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64 -no_logo' | Out-Null
    if ($keepVcpkgRoot) { $env:VCPKG_ROOT = $keepVcpkgRoot }
}
