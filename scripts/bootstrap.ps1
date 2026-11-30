<#
.SYNOPSIS
    Provision a throwaway Windows build machine to build Inkscape and its
    dependencies with MSVC. Not for a developer's workstation: use setup.ps1
    there.

.DESCRIPTION
    It installs software and changes machine-wide settings: environment
    variables (VCPKG_*), PATH, long paths, Defender exclusions and Git's
    system configuration.

    Installs Visual Studio 2022 Build Tools at a pinned version (the compiler
    used by vcpkg and our builds), Visual Studio 2022 Community as IDE (unless
    -NoIde), Git, Python, 7-Zip, the Debugging Tools for Windows (srctool
    for the dependencies' sources, cdb for crash traces), ImageMagick (for
    Inkscape's tests; -NoTestTools skips it), clones vcpkg at the baseline
    from vcpkg-configuration.json into the fixed root C:\ink-vcpkg, and sets
    up the vcpkg binary cache. vcpkg keeps its downloads in its default
    folder, C:\ink-vcpkg\downloads. Optionally configures autologon so GUI
    programs can run in an interactive desktop session.

    The script is idempotent: every step checks the current state first, and a
    second run reports "Changes: none".

    Must run elevated (as Administrator). Windows PowerShell 5.1 or later.

.PARAMETER ConfigFile
    vcpkg-configuration.json to read the vcpkg baseline from.

.PARAMETER AutologonPasswordFile
    File containing the current user's password. When given, autologon is
    configured for the current user (password stored in the registry in plain
    text, so only use this on throwaway build machines).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\bootstrap.ps1
#>
[CmdletBinding()]
param(
    [string]$ConfigFile,
    [string]$BinaryCache = 'C:\vcpkg-cache',
    [string]$WorkRoot = 'C:\work',
    [string]$AutologonPasswordFile,
    [switch]$NoIde,
    [switch]$NoTestTools,
    [switch]$SkipDefenderExclusions
)

$ErrorActionPreference = 'Stop'
# The fixed vcpkg root (docs/DESIGN.md): the dependencies' PDBs record their
# source paths below it, and developers get the sources at those paths.
$VcpkgRoot = 'C:\ink-vcpkg'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is very slow with a progress bar in PS 5.1
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# Pinned tool versions. Bump deliberately.
$GitVersion       = '2.56.1'
$GitUrl           = 'https://github.com/git-for-windows/git/releases/download/v2.56.1.windows.1/Git-2.56.1-64-bit.exe'
$PythonVersion    = '3.14.10'
$PythonUrl        = 'https://www.python.org/ftp/python/3.14.10/python-3.14.10-amd64.exe'
$PythonDir        = 'C:\Program Files\Python314'
$SevenZipVersion  = '26.06'
$SevenZipUrl      = 'https://github.com/ip7z/7zip/releases/download/26.06/7z2606-x64.exe'
$SevenZipDir      = 'C:\Program Files\7-Zip'
# ImageMagick for the CLI and rendering tests of Inkscape (compare, identify,
# convert). Not on PATH: Windows has a convert.exe of its own;
# tests\run-inkscape-ctest.ps1 adds it for the tests.
$ImageMagickVersion = '7.1.2-36'
$ImageMagickUrl     = 'https://github.com/ImageMagick/ImageMagick/releases/download/7.1.2-36/ImageMagick-7.1.2-36-portable-Q16-x64.7z'
$ImageMagickSha256  = '1D8F948F7ED789A74F69BF3DEDC60C3935BBEF69F283406CEE01D35868C6D971'
$ImageMagickDir     = 'C:\Program Files\ImageMagick'
# The compiler is pinned through a fixed-version Build Tools bootstrapper:
# vcpkg's binary cache keys include a hash of the compiler, and the devlibs
# must always be built with the same toolset. Microsoft publishes fixed-version
# bootstrappers for Build Tools, Professional and Enterprise, not Community, so
# the Community IDE follows its release channel and is not used for builds.
# Source: https://learn.microsoft.com/en-us/visualstudio/releases/2022/release-history
$BuildToolsVersion      = '17.14.45'
$BuildToolsVersionRange = '[17.14.37906.3,17.14.37906.4)'
$BuildToolsUrl          = 'https://download.visualstudio.microsoft.com/download/pr/95995f57-8355-4ff5-8d90-a7e1669fb3b3/310c13b8238876afb4e823a91112230ee2d2c5a45c431d4062af7aadedff9c4c/vs_BuildTools.exe'
$BuildToolsSha256       = '310c13b8238876afb4e823a91112230ee2d2c5a45c431d4062af7aadedff9c4c'
# The C++ Clang Compiler (clang-cl) builds the libspelling port, which needs
# GCC or Clang; all other ports and Inkscape build with MSVC.
$BuildToolsComponents   = @(
    'Microsoft.VisualStudio.Workload.VCTools',
    'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
    'Microsoft.VisualStudio.Component.VC.CMake.Project',
    'Microsoft.VisualStudio.Component.Windows11SDK.26100',
    'Microsoft.VisualStudio.Component.VC.Llvm.Clang'
)
# Debugging Tools for Windows from the Windows SDK installer: srctool.exe lists
# the source files that the dependencies' PDBs name (triplets\pdb-sources.cmake),
# cdb.exe gives stack traces of crashes over SSH. Source: https://learn.microsoft.com/windows/apps/windows-sdk/downloads
$DebuggersVersion       = '10.0.26100.9457'
$DebuggersUrl           = 'https://go.microsoft.com/fwlink/?linkid=2382321'
$DebuggersSha256        = 'B0BDBAD38AE74C40CCAE8CDBCF229807627FBA2BC3100BE28301C4BA884F755E'
$CdbExe                 = 'C:\Program Files (x86)\Windows Kits\10\Debuggers\x64\cdb.exe'
$CommunityUrl           = 'https://aka.ms/vs/17/release/vs_community.exe'
$CommunityComponents    = @(
    'Microsoft.VisualStudio.Workload.NativeDesktop',
    'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
    'Microsoft.VisualStudio.Component.VC.CMake.Project',
    'Microsoft.VisualStudio.Component.Windows11SDK.26100',
    'Microsoft.VisualStudio.Component.VC.Llvm.Clang'
)

$script:Changes = New-Object System.Collections.Generic.List[string]
$script:RebootRequired = $false
$DownloadDir = Join-Path $env:TEMP 'inkscape-msvc-bootstrap'

function Write-Step([string]$Message) { Write-Host "==> $Message" }
function Write-Ok([string]$Message)   { Write-Host "    ok: $Message" }
function Add-Change([string]$Message) { Write-Host "    changed: $Message"; $script:Changes.Add($Message) }

function Invoke-Native {
    param([Parameter(Mandatory)][string]$FilePath, [string[]]$ArgumentList = @())
    & $FilePath @ArgumentList
    if ($LASTEXITCODE -ne 0) { throw "'$FilePath $($ArgumentList -join ' ')' failed with exit code $LASTEXITCODE" }
}

function Get-Download([string]$Url, [string]$Sha256, [string]$FileName) {
    New-Item -ItemType Directory -Force $DownloadDir | Out-Null
    if (-not $FileName) { $FileName = [IO.Path]::GetFileName(([Uri]$Url).AbsolutePath) }
    $file = Join-Path $DownloadDir $FileName
    if ($Sha256 -and (Test-Path $file) -and (Get-FileHash -Algorithm SHA256 $file).Hash -ne $Sha256) {
        Remove-Item $file   # e.g. a file of the same name from another version
    }
    if (-not (Test-Path $file)) {
        Write-Host "    downloading $Url"
        Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile "$file.part"
        if ($Sha256 -and (Get-FileHash -Algorithm SHA256 "$file.part").Hash -ne $Sha256) {
            Remove-Item "$file.part"
            throw "SHA256 mismatch for $Url"
        }
        Move-Item "$file.part" $file
    }
    return $file
}

function Start-Installer([string]$File, [string[]]$Arguments, [int[]]$OkCodes = @(0)) {
    # Start-Process joins arguments with spaces without quoting them.
    $quoted = foreach ($a in $Arguments) {
        if ($a -match '\s' -and $a -notmatch '"') {
            if ($a -match '^([^=\s]+=)(.*)$') { $Matches[1] + '"' + $Matches[2] + '"' } else { '"' + $a + '"' }
        } else { $a }
    }
    $p = Start-Process -FilePath $File -ArgumentList $quoted -Wait -PassThru -NoNewWindow
    if ($OkCodes -notcontains $p.ExitCode) { throw "$File exited with code $($p.ExitCode)" }
    return $p.ExitCode
}

function Update-SessionPath {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path', 'User')
}

function Set-MachineEnv([string]$Name, [string]$Value) {
    if ([Environment]::GetEnvironmentVariable($Name, 'Machine') -ne $Value) {
        [Environment]::SetEnvironmentVariable($Name, $Value, 'Machine')
        Add-Change "machine environment $Name=$Value"
    } else { Write-Ok "$Name=$Value" }
    Set-Item -Path "env:$Name" -Value $Value
}

function Add-MachinePath([string]$Dir) {
    $parts = [Environment]::GetEnvironmentVariable('Path', 'Machine') -split ';' | Where-Object { $_ }
    if ($parts -notcontains $Dir) {
        [Environment]::SetEnvironmentVariable('Path', (($parts + $Dir) -join ';'), 'Machine')
        Add-Change "added $Dir to machine PATH"
    } else { Write-Ok "$Dir on machine PATH" }
    Update-SessionPath
}

function Set-RegistryValue([string]$Path, [string]$Name, $Value, [string]$Type = 'String') {
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    $current = (Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue).$Name
    if ("$current" -ne "$Value") {
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
        $shown = if ($Name -eq 'DefaultPassword') { '********' } else { $Value }
        Add-Change "registry $Path\$Name=$shown"
        return $true
    }
    Write-Ok "$Path\$Name"
    return $false
}

# --------------------------------------------------------------------------

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'bootstrap.ps1 must run elevated (as Administrator).'
}

if (-not $ConfigFile) {
    # $PSScriptRoot is not reliable in param() defaults under Windows PowerShell 5.1.
    $ConfigFile = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) '..\vcpkg-configuration.json'
}
$ConfigFile = (Resolve-Path $ConfigFile).Path
$VcpkgBaseline = (Get-Content -Raw $ConfigFile | ConvertFrom-Json).'default-registry'.baseline
if (-not $VcpkgBaseline) { throw "No default-registry.baseline in $ConfigFile" }

Write-Step 'Long path support'
[void](Set-RegistryValue 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled' 1 'DWord')

Write-Step 'Folders'
foreach ($dir in @($WorkRoot, (Join-Path $WorkRoot 'logs'), $BinaryCache)) {
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null; Add-Change "created $dir" }
    else { Write-Ok $dir }
}

if (-not $SkipDefenderExclusions -and (Get-Command Add-MpPreference -ErrorAction SilentlyContinue)) {
    Write-Step 'Defender exclusions for build folders (large speedup for compilers)'
    $existing = @((Get-MpPreference).ExclusionPath)
    foreach ($dir in @($WorkRoot, $VcpkgRoot, $BinaryCache)) {
        if ($existing -notcontains $dir) { Add-MpPreference -ExclusionPath $dir; Add-Change "Defender exclusion $dir" }
        else { Write-Ok "Defender excludes $dir" }
    }
}

Write-Step "Git $GitVersion"
$gitExe = 'C:\Program Files\Git\cmd\git.exe'
$gitHave = if (Test-Path $gitExe) { (& $gitExe --version) } else { '' }
if ($gitHave -notmatch [regex]::Escape("version $GitVersion")) {
    $installer = Get-Download $GitUrl
    [void](Start-Installer $installer @('/VERYSILENT', '/NORESTART', '/NOCANCEL', '/SP-', '/SUPPRESSMSGBOXES', '/o:PathOption=Cmd'))
    Add-Change "installed Git $GitVersion"
} else { Write-Ok $gitHave }
Update-SessionPath
if ((& $gitExe config --system --get core.longpaths) -ne 'true') {
    Invoke-Native $gitExe @('config', '--system', 'core.longpaths', 'true')
    Add-Change 'git core.longpaths=true'
} else { Write-Ok 'git core.longpaths=true' }

Write-Step "Python $PythonVersion"
$pythonExe = Join-Path $PythonDir 'python.exe'
$pythonHave = if (Test-Path $pythonExe) { (& $pythonExe --version) } else { '' }
if ($pythonHave -ne "Python $PythonVersion") {
    $installer = Get-Download $PythonUrl
    # All-users default target is $PythonDir.
    [void](Start-Installer $installer @('/quiet', 'InstallAllUsers=1', 'PrependPath=1', 'Include_test=0'))
    Add-Change "installed Python $PythonVersion"
} else { Write-Ok $pythonHave }
Update-SessionPath

Write-Step "7-Zip $SevenZipVersion"
$sevenZipExe = Join-Path $SevenZipDir '7z.exe'
$sevenZipHave = if (Test-Path $sevenZipExe) { (Get-Item $sevenZipExe).VersionInfo.ProductVersion } else { '' }
if ($sevenZipHave -notlike "$SevenZipVersion*") {
    $installer = Get-Download $SevenZipUrl
    # Installs to C:\Program Files\7-Zip ($SevenZipDir); /D= fails when Start-Process passes it.
    [void](Start-Installer $installer @('/S'))
    Add-Change "installed 7-Zip $SevenZipVersion"
} else { Write-Ok "7-Zip $sevenZipHave" }
Add-MachinePath $SevenZipDir

if (-not $NoTestTools) {
    Write-Step "ImageMagick $ImageMagickVersion (test tool)"
    $magickExe = Join-Path $ImageMagickDir 'magick.exe'
    $magickHave = if (Test-Path $magickExe) { (& $magickExe -version | Select-Object -First 1) } else { '' }
    if ($magickHave -notmatch [regex]::Escape("ImageMagick $ImageMagickVersion ")) {
        $archive = Get-Download $ImageMagickUrl $ImageMagickSha256
        if (Test-Path $ImageMagickDir) { Remove-Item -Recurse -Force $ImageMagickDir }
        Invoke-Native (Join-Path $SevenZipDir '7z.exe') @('x', '-y', "-o$ImageMagickDir", $archive) | Out-Null
        # The portable build has no convert.exe. Like the other legacy tools it is
        # magick.exe under another name (the installer's "legacy utilities").
        Copy-Item $magickExe (Join-Path $ImageMagickDir 'convert.exe')
        Add-Change "installed ImageMagick $ImageMagickVersion to $ImageMagickDir"
    } else { Write-Ok $magickHave }
}

function Install-VsProduct([string]$Product, [string]$VersionRange, [string]$Url, [string]$Sha256, [string[]]$Components) {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    $vsArgs = @('-version', $VersionRange, '-products', "Microsoft.VisualStudio.Product.$Product", '-requires') +
              $Components + @('-property', 'installationPath')
    $vsPath = if (Test-Path $vswhere) { & $vswhere @vsArgs | Select-Object -First 1 } else { $null }
    if ($vsPath) { Write-Ok $vsPath; return $vsPath }
    $componentArgs = @()
    foreach ($c in $Components) { $componentArgs += @('--add', $c) }
    # An installation in the version range that lacks a component (one added
    # to the lists above later) gets it with "modify", which keeps the version.
    $existing = if (Test-Path $vswhere) {
        & $vswhere -version $VersionRange -products "Microsoft.VisualStudio.Product.$Product" -property installationPath |
            Select-Object -First 1
    } else { $null }
    if ($existing) {
        $installer = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\setup.exe'
        $installArgs = @('modify', '--installPath', $existing, '--quiet', '--norestart', '--includeRecommended') + $componentArgs
        Write-Host "    adding components to $existing"
    } else {
        $installer = Get-Download $Url $Sha256
        $installArgs = @('--quiet', '--wait', '--norestart', '--nocache', '--includeRecommended', '--addProductLang', 'en-US') + $componentArgs
        Write-Host '    installing (takes 10-30 minutes)'
    }
    $code = Start-Installer $installer $installArgs @(0, 3010)
    if ($code -eq 3010) { $script:RebootRequired = $true }
    $vsPath = & $vswhere @vsArgs | Select-Object -First 1
    if (-not $vsPath) { throw "Visual Studio $Product set up, but vswhere does not find it in $VersionRange with the required components." }
    if ($existing) { Add-Change "added components to Visual Studio $Product at $vsPath" }
    else { Add-Change "installed Visual Studio $Product at $vsPath" }
    return $vsPath
}

# Returns the cl.exe of the default MSVC toolset of a Visual Studio installation.
function Get-VsCompiler([string]$VsPath) {
    $versionFile = Join-Path $VsPath 'VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt'
    if (-not (Test-Path $versionFile)) { return $null }
    $msvc = (Get-Content -Raw $versionFile).Trim()
    return (Join-Path $VsPath "VC\Tools\MSVC\$msvc\bin\Hostx64\x64\cl.exe")
}

# The installation VCPKG_VISUAL_STUDIO_PATH has to name for vcpkg to build
# with the Build Tools' compiler. vcpkg drops every Visual Studio instance
# whose version equals that of an instance it saw before, whatever its path,
# and vswhere lists Community before the Build Tools. When both have the same
# version, their compilers are the same binaries (checked here), so naming
# the instance vcpkg keeps gives the same compiler and the same binary cache
# keys.
function Get-VcpkgVisualStudioPath([string]$BuildToolsPath) {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    # ConvertFrom-Json of Windows PowerShell 5.1 passes an array on as one object.
    $instances = @(& $vswhere -all -products '*' -format json | Out-String | ConvertFrom-Json | ForEach-Object { $_ })
    $buildTools = $instances | Where-Object { $_.installationPath -eq $BuildToolsPath } | Select-Object -First 1
    $kept = $instances | Where-Object { $_.installationVersion -eq $buildTools.installationVersion } | Select-Object -First 1
    if ($kept.installationPath -eq $BuildToolsPath) { return $BuildToolsPath }
    $ours = Get-VsCompiler $BuildToolsPath
    $theirs = Get-VsCompiler $kept.installationPath
    if (-not $theirs -or -not (Test-Path $theirs) -or
        (Get-FileHash $ours).Hash -ne (Get-FileHash $theirs).Hash) {
        throw "$($kept.installationPath) has the same version as the Build Tools ($($buildTools.installationVersion)) but a different compiler; vcpkg can't tell them apart."
    }
    Write-Host "    $($kept.installationPath) has the Build Tools' version $($buildTools.installationVersion) and the same compiler; vcpkg sees only that one, so it builds with it"
    return $kept.installationPath
}

Write-Step "Visual Studio Build Tools $BuildToolsVersion (pinned compiler for vcpkg and builds)"
$buildToolsPath = Install-VsProduct 'BuildTools' $BuildToolsVersionRange $BuildToolsUrl $BuildToolsSha256 $BuildToolsComponents

Write-Step "Debugging Tools for Windows $DebuggersVersion (srctool, cdb)"
$cdbHave = if (Test-Path $CdbExe) { (Get-Item $CdbExe).VersionInfo.ProductVersion } else { '' }
if ($cdbHave -ne $DebuggersVersion) {
    $installer = Get-Download $DebuggersUrl $DebuggersSha256 'winsdksetup.exe'
    [void](Start-Installer $installer @('/features', 'OptionId.WindowsDesktopDebuggers', '/quiet', '/norestart'))
    foreach ($tool in 'cdb.exe', 'srcsrv\srctool.exe') {
        if (-not (Test-Path (Join-Path (Split-Path -Parent $CdbExe) $tool))) { throw "Windows SDK debuggers installed, but $tool is missing." }
    }
    Add-Change "installed Debugging Tools for Windows $DebuggersVersion"
} else { Write-Ok "cdb $cdbHave" }

if (-not $NoIde) {
    Write-Step 'Visual Studio 2022 Community (IDE)'
    [void](Install-VsProduct 'Community' '[17.0,18.0)' $CommunityUrl '' $CommunityComponents)
}

Write-Step "vcpkg at baseline $VcpkgBaseline"
if (-not (Test-Path (Join-Path $VcpkgRoot '.git'))) {
    Invoke-Native $gitExe @('clone', 'https://github.com/microsoft/vcpkg.git', $VcpkgRoot)
    Add-Change "cloned vcpkg to $VcpkgRoot"
}
$head = (& $gitExe -C $VcpkgRoot rev-parse HEAD)
if ($head -ne $VcpkgBaseline) {
    $known = & $gitExe -C $VcpkgRoot rev-parse --verify --quiet "$VcpkgBaseline^{commit}"
    if (-not $known) { Invoke-Native $gitExe @('-C', $VcpkgRoot, 'fetch', 'origin') }
    Invoke-Native $gitExe @('-C', $VcpkgRoot, '-c', 'advice.detachedHead=false', 'checkout', '--detach', $VcpkgBaseline)
    Add-Change "vcpkg checked out at $VcpkgBaseline"
} else { Write-Ok "vcpkg at $head" }

# bootstrap-vcpkg downloads the vcpkg tool version that the checkout pins.
$toolStamp = Join-Path $VcpkgRoot '.bootstrapped-at'
$vcpkgExe = Join-Path $VcpkgRoot 'vcpkg.exe'
if (-not (Test-Path $vcpkgExe) -or -not (Test-Path $toolStamp) -or (Get-Content -Raw $toolStamp).Trim() -ne $VcpkgBaseline) {
    Invoke-Native (Join-Path $VcpkgRoot 'bootstrap-vcpkg.bat') @('-disableMetrics')
    Set-Content -Path $toolStamp -Value $VcpkgBaseline -Encoding Ascii
    Add-Change 'bootstrapped vcpkg tool'
} else { Write-Ok (& $vcpkgExe version | Select-Object -First 1) }

Write-Step 'vcpkg environment'
Set-MachineEnv 'VCPKG_ROOT' $VcpkgRoot
Set-MachineEnv 'VCPKG_DEFAULT_BINARY_CACHE' $BinaryCache
Set-MachineEnv 'VCPKG_BINARY_SOURCES' "clear;files,$BinaryCache,readwrite"
Set-MachineEnv 'VCPKG_DISABLE_METRICS' '1'
# Build with the pinned Build Tools even when a newer Visual Studio is installed.
Set-MachineEnv 'VCPKG_VISUAL_STUDIO_PATH' (Get-VcpkgVisualStudioPath $buildToolsPath)
Add-MachinePath $VcpkgRoot

if ($AutologonPasswordFile) {
    Write-Step "Autologon for $env:USERNAME"
    $password = (Get-Content -Raw $AutologonPasswordFile).Trim()
    $winlogon = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    $changed = $false
    $changed = (Set-RegistryValue $winlogon 'AutoAdminLogon' '1') -or $changed
    $changed = (Set-RegistryValue $winlogon 'DefaultUserName' $env:USERNAME) -or $changed
    $changed = (Set-RegistryValue $winlogon 'DefaultDomainName' $env:COMPUTERNAME) -or $changed
    $changed = (Set-RegistryValue $winlogon 'DefaultPassword' $password) -or $changed
    [void](Set-RegistryValue 'HKLM:\SOFTWARE\Microsoft\ServerManager' 'DoNotOpenServerManagerAtLogon' 1 'DWord')
    # Keep the interactive session unlocked so screenshots of GUI programs work.
    [void](Set-RegistryValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization' 'NoLockScreen' 1 'DWord')
    [void](Set-RegistryValue 'HKCU:\Control Panel\Desktop' 'ScreenSaveActive' '0')
    & powercfg /change monitor-timeout-ac 0
    if ($changed) { $script:RebootRequired = $true }
}

Write-Step 'Summary'
$disk = Get-PSDrive C
'    free on C: {0:N1} GB of {1:N1} GB' -f ($disk.Free / 1GB), (($disk.Used + $disk.Free) / 1GB) | Write-Host
if ($script:Changes.Count -eq 0) { Write-Host 'Changes: none' }
else { Write-Host "Changes: $($script:Changes.Count)"; $script:Changes | ForEach-Object { Write-Host "  - $_" } }
if ($script:RebootRequired) { Write-Host 'REBOOT REQUIRED' }
