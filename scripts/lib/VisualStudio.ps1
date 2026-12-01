<#
.SYNOPSIS
    Visual Studio lookup for the scripts; dot-source this file.

.DESCRIPTION
    Find-VisualStudio picks the Visual Studio 2022 or 2026 installation to
    build with: the one in VCPKG_VISUAL_STUDIO_PATH when it is set; else on
    build machines the pinned Build Tools ($InkBuildTools, the compiler of
    the dependencies, which scripts\provision-build-machine.ps1 installs),
    as vcpkg sees them; else the newest one with the MSVC x64 tools.
    Enter-InkscapeVsDevShell puts its toolchain (cl, link, dumpbin, and
    Visual Studio's cmake and ninja) on PATH of the current session, and
    Get-VsGenerator names its CMake generator.

    The components Visual Studio needs are those of the repository's
    .vsconfig (Get-InkVsComponents): setup.ps1 checks them, and the
    provisioning installs them. Its workload, "Desktop development with
    C++", is what the IDE needs: with only the components, Visual Studio
    doesn't load a CMake folder. The Build Tools (a compiler without the
    IDE) can't have it and are checked for the components only; the
    installer skips the workload when it applies .vsconfig to them.
#>

$InkVsVersionRange = '[17.0,19.0)'

# The compiler of the dependencies, pinned through Microsoft's fixed-version
# Build Tools bootstrapper (docs/DESIGN.md, principle 8): vcpkg's binary
# cache keys include a hash of the compiler, and the devlibs must always be
# built with the same toolset. Microsoft publishes fixed-version
# bootstrappers for Build Tools, Professional and Enterprise, not Community.
# Source: https://learn.microsoft.com/en-us/visualstudio/releases/2022/release-history
$InkBuildTools = [pscustomobject]@{
    Version      = '17.14.45'
    VersionRange = '[17.14.37906.3,17.14.37906.4)'
    Url          = 'https://download.visualstudio.microsoft.com/download/pr/95995f57-8355-4ff5-8d90-a7e1669fb3b3/310c13b8238876afb4e823a91112230ee2d2c5a45c431d4062af7aadedff9c4c/vs_BuildTools.exe'
    Sha256       = '310c13b8238876afb4e823a91112230ee2d2c5a45c431d4062af7aadedff9c4c'
}

# The component that only the libspelling port needs (clang-cl; only for
# building the dependencies from source with the spelling feature), and the
# names of the components in messages.
$InkVsClangComponent = 'Microsoft.VisualStudio.Component.VC.Llvm.Clang'
$InkVsComponentNames = @{
    'Microsoft.VisualStudio.Workload.NativeDesktop'     = 'Desktop development with C++'
    'Microsoft.VisualStudio.Component.VC.Tools.x86.x64' = 'MSVC C++ x64 build tools'
    'Microsoft.VisualStudio.Component.VC.CMake.Project' = 'C++ CMake tools for Windows'
    'Microsoft.VisualStudio.Component.VC.Llvm.Clang'    = 'C++ Clang Compiler for Windows'
}
$InkVsSdkPattern = '^Microsoft\.VisualStudio\.Component\.Windows1[01]SDK(\.|$)'

# The components of the repository's .vsconfig.
function Get-InkVsComponents([string]$Repo) {
    $config = Get-Content -Raw (Join-Path $Repo '.vsconfig') | ConvertFrom-Json
    return @($config.components | ForEach-Object { $_ })
}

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
    return [bool](@($Instance.packages) | Where-Object { $_.id -match $InkVsSdkPattern } | Select-Object -First 1)
}

# Whether an installation is the Build Tools, which have no IDE.
function Test-VsBuildTools($Instance) {
    return $Instance.productId -eq 'Microsoft.VisualStudio.Product.BuildTools'
}

# The names of the components of $Components that an installation lacks.
# Any Windows SDK stands for the one that .vsconfig names: developers may
# have another. The IDE's workloads don't count for the Build Tools.
function Get-VsMissingComponents($Instance, [string[]]$Components) {
    $missing = @()
    foreach ($id in $Components) {
        if ($id -like 'Microsoft.VisualStudio.Workload.*' -and (Test-VsBuildTools $Instance)) { continue }
        if ($id -match $InkVsSdkPattern) {
            if (-not (Test-VsWindowsSdk $Instance)) { $missing += 'Windows SDK' }
        } elseif (-not (Test-VsComponent $Instance $id)) {
            $missing += $(if ($InkVsComponentNames.Contains($id)) { $InkVsComponentNames[$id] } else { $id })
        }
    }
    return $missing
}

# Returns the cl.exe of the default MSVC toolset of a Visual Studio installation.
function Get-VsCompiler([string]$VsPath) {
    $versionFile = Join-Path $VsPath 'VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt'
    if (-not (Test-Path $versionFile)) { return $null }
    $msvc = (Get-Content -Raw $versionFile).Trim()
    return (Join-Path $VsPath "VC\Tools\MSVC\$msvc\bin\Hostx64\x64\cl.exe")
}

# The installation through which vcpkg builds with the pinned Build Tools,
# or $null when they aren't installed (developer machines, the CI's Inkscape
# jobs). vcpkg drops every Visual Studio instance whose version equals that
# of an instance it saw before, whatever its path, and vswhere lists
# Community before the Build Tools. When both have the same version, their
# compilers are the same binaries (checked here), so naming the instance
# vcpkg keeps gives the same compiler and the same binary cache keys.
function Get-BuildToolsVsPath {
    $vswhere = Get-VsWherePath
    if (-not $vswhere) { return $null }
    $buildToolsPath = & $vswhere -version $InkBuildTools.VersionRange -products 'Microsoft.VisualStudio.Product.BuildTools' `
        -requires 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64' -property installationPath | Select-Object -First 1
    if (-not $buildToolsPath) { return $null }
    # In vswhere's order, which is vcpkg's.
    $instances = @(& $vswhere -all -products '*' -format json | Out-String | ConvertFrom-Json | ForEach-Object { $_ })
    $buildTools = $instances | Where-Object { $_.installationPath -eq $buildToolsPath } | Select-Object -First 1
    $kept = $instances | Where-Object { $_.installationVersion -eq $buildTools.installationVersion } | Select-Object -First 1
    if ($kept.installationPath -eq $buildToolsPath) { return $buildToolsPath }
    $ours = Get-VsCompiler $buildToolsPath
    $theirs = Get-VsCompiler $kept.installationPath
    if (-not $theirs -or -not (Test-Path $theirs) -or
        (Get-FileHash $ours).Hash -ne (Get-FileHash $theirs).Hash) {
        throw "$($kept.installationPath) has the same version as the Build Tools ($($buildTools.installationVersion)) but a different compiler; vcpkg can't tell them apart."
    }
    return $kept.installationPath
}

# The installation to build with, or $null.
function Find-VisualStudio {
    $instances = Get-VisualStudioInstances
    $path = $env:VCPKG_VISUAL_STUDIO_PATH
    if (-not $path) { $path = Get-BuildToolsVsPath }
    if ($path) {
        return $instances | Where-Object { $_.installationPath -eq $path } | Select-Object -First 1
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
