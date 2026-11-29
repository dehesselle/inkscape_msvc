<#
.SYNOPSIS
    Dot-source to get Enter-InkscapeVsDevShell, which puts the MSVC x64
    toolchain (cl, link, dumpbin, and Visual Studio's cmake and ninja) on PATH
    of the current PowerShell session.

.DESCRIPTION
    Uses the Visual Studio installation in VCPKG_VISUAL_STUDIO_PATH when set
    (bootstrap.ps1 points it at the pinned Build Tools, the same toolset vcpkg
    builds with), otherwise the newest Visual Studio 2022 or 2026 with the C++
    tools.
#>

function Enter-InkscapeVsDevShell {
    param([string]$VersionRange = '[17.0,19.0)')
    if ($env:VSCMD_VER) { return }   # already inside a developer environment
    $vs = $env:VCPKG_VISUAL_STUDIO_PATH
    if (-not $vs) {
        $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
        if (-not (Test-Path $vswhere)) { throw 'vswhere.exe not found; is Visual Studio installed?' }
        $vs = & $vswhere -version $VersionRange -products '*' -latest `
            -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath |
            Select-Object -First 1
    }
    if (-not $vs) { throw "No Visual Studio $VersionRange with the C++ x64 tools found." }
    # The developer environment overrides VCPKG_ROOT with the copy of vcpkg
    # bundled with Visual Studio; keep ours.
    $keepVcpkgRoot = $env:VCPKG_ROOT
    Import-Module (Join-Path $vs 'Common7\Tools\Microsoft.VisualStudio.DevShell.dll')
    Enter-VsDevShell -VsInstallPath $vs -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64 -no_logo' | Out-Null
    if ($keepVcpkgRoot) { $env:VCPKG_ROOT = $keepVcpkgRoot }
}
