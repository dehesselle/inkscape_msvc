<#
.SYNOPSIS
    Provision a throwaway Windows build machine to build Inkscape and its
    dependencies with MSVC. Not for a developer's workstation: use setup.ps1
    there.

.DESCRIPTION
    Checks the machine first, lists every change it would make, and asks
    before it makes them (-Yes: without asking). The changes are
    machine-wide: it installs software, enables long paths, adds Defender
    exclusions for the build folders and sets Git's system configuration.

    It installs Visual Studio 2022 Build Tools at a pinned version (the
    compiler of the dependencies, $InkBuildTools in
    scripts\lib\VisualStudio.ps1), Visual Studio 2022 Community as IDE
    (unless -NoIde), both with the components of the repository's .vsconfig
    and the C++ Clang compiler, Git, Python, 7-Zip, the Debugging Tools for
    Windows (srctool for the dependencies' sources, cdb for crash traces),
    ImageMagick (for Inkscape's tests; -NoTestTools skips it), and clones
    vcpkg at the baseline from vcpkg-configuration.json into the fixed root
    C:\ink-vcpkg, with its binary cache in C:\ink-vcpkg\archives.
    Optionally it configures autologon so GUI programs can run in an
    interactive desktop session.

    It sets no environment variables and doesn't change PATH for vcpkg: the
    scripts give their own process vcpkg's environment and find the pinned
    Build Tools themselves (Enter-InkscapeBuildEnvironment in
    scripts\lib\Vcpkg.ps1).

    A second run reports "Changes: none".

    Must run elevated (as Administrator). Windows PowerShell 5.1 or later.

.PARAMETER AutologonPasswordFile
    File containing the current user's password. When given, autologon is
    configured for the current user (password stored in the registry in plain
    text, so only use this on throwaway build machines).

.PARAMETER Yes
    Make the changes without asking (scripts, the CI, SSH sessions).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\provision-build-machine.ps1
#>
[CmdletBinding()]
param(
    [string]$WorkRoot = 'C:\work',
    [string]$AutologonPasswordFile,
    [switch]$NoIde,
    [switch]$NoTestTools,
    [switch]$SkipDefenderExclusions,
    [switch]$Yes
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $repo 'scripts\lib\Native.ps1')
. (Join-Path $repo 'scripts\lib\Download.ps1')
. (Join-Path $repo 'scripts\lib\Prompt.ps1')
. (Join-Path $repo 'scripts\lib\Vcpkg.ps1')
. (Join-Path $repo 'scripts\lib\VisualStudio.ps1')
$InkAssumeYes = [bool]$Yes
# The fixed vcpkg root (docs/DESIGN.md): the dependencies' PDBs record their
# source paths below it, and developers get the sources at those paths.
$VcpkgRoot = $InkVcpkgRoot
$VcpkgBaseline = Get-VcpkgBaseline $repo

# Pinned tool versions. Bump deliberately (the compiler: scripts\lib\VisualStudio.ps1).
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
# Debugging Tools for Windows from the Windows SDK installer: srctool.exe lists
# the source files that the dependencies' PDBs name (triplets\pdb-sources.cmake),
# cdb.exe gives stack traces of crashes over SSH. Source: https://learn.microsoft.com/windows/apps/windows-sdk/downloads
$DebuggersVersion       = '10.0.26100.9457'
$DebuggersUrl           = 'https://go.microsoft.com/fwlink/?linkid=2382321'
$DebuggersSha256        = 'B0BDBAD38AE74C40CCAE8CDBCF229807627FBA2BC3100BE28301C4BA884F755E'
$CdbExe                 = 'C:\Program Files (x86)\Windows Kits\10\Debuggers\x64\cdb.exe'
# The Community IDE follows its release channel (Microsoft offers no
# fixed-version Community bootstrapper) and is not used for builds.
$CommunityUrl           = 'https://aka.ms/vs/17/release/vs_community.exe'
# The workload of each product, the components of .vsconfig (what developers
# need too), and the C++ Clang compiler, which the libspelling port needs.
# .vsconfig's workload is Community's; the Build Tools have their own.
$VsComponents           = @(Get-InkVsComponents $repo | Where-Object { $_ -notlike 'Microsoft.VisualStudio.Workload.*' }) + $InkVsClangComponent
$BuildToolsRequired     = @('Microsoft.VisualStudio.Workload.VCTools') + $VsComponents
$CommunityRequired      = @('Microsoft.VisualStudio.Workload.NativeDesktop') + $VsComponents

$script:RebootRequired = $false
$DownloadDir = Join-Path $env:TEMP 'inkscape-msvc-provision'

function Get-ToolDownload([string]$Url, [string]$Sha256, [string]$FileName) {
    if (-not $FileName) { $FileName = [IO.Path]::GetFileName(([Uri]$Url).AbsolutePath) }
    return Get-VerifiedDownload $Url (Join-Path $DownloadDir $FileName) $Sha256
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

function Get-RegistryValue([string]$Path, [string]$Name) {
    return (Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue).$Name
}

function Set-RegistryValue([string]$Path, [string]$Name, $Value, [string]$Type = 'String') {
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
}

# The state of a Visual Studio product in a version range: Path when it is
# installed with every required component, Existing when it is installed
# but lacks one (one added to the lists later).
function Get-VsProductState([string]$Product, [string]$VersionRange, [string[]]$Required) {
    $state = [pscustomobject]@{ Path = $null; Existing = $null }
    $vswhere = Get-VsWherePath
    if (-not $vswhere) { return $state }
    $productId = "Microsoft.VisualStudio.Product.$Product"
    $state.Path = & $vswhere -version $VersionRange -products $productId -requires @Required -property installationPath | Select-Object -First 1
    if (-not $state.Path) {
        $state.Existing = & $vswhere -version $VersionRange -products $productId -property installationPath | Select-Object -First 1
    }
    return $state
}

# Installs a Visual Studio product, or adds the missing components to an
# installation in the version range with "modify", which keeps its version.
function Install-VsProduct([string]$Product, [string]$VersionRange, [string]$Url, [string]$Sha256, [string[]]$Required) {
    $state = Get-VsProductState $Product $VersionRange $Required
    $componentArgs = foreach ($c in $Required) { '--add'; $c }
    if ($state.Existing) {
        $installer = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\setup.exe'
        $installArgs = @('modify', '--installPath', $state.Existing, '--quiet', '--norestart', '--includeRecommended') + $componentArgs
        Write-Host "    adding components to $($state.Existing)"
    } else {
        $installer = Get-ToolDownload $Url $Sha256
        $installArgs = @('--quiet', '--wait', '--norestart', '--nocache', '--includeRecommended', '--addProductLang', 'en-US') + $componentArgs
        Write-Host '    installing (takes 10-30 minutes)'
    }
    $code = Start-Installer $installer $installArgs @(0, 3010)
    if ($code -eq 3010) { $script:RebootRequired = $true }
    if (-not (Get-VsProductState $Product $VersionRange $Required).Path) {
        throw "Visual Studio $Product set up, but vswhere does not find it in $VersionRange with the required components."
    }
}

# --------------------------------------------------------------------------
# Checking: every step finds out what it would change, nothing is changed.

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'provision-build-machine.ps1 must run elevated (as Administrator).'
}

$plan = New-Object System.Collections.Generic.List[object]

# A step: $Ok describes the state when nothing needs to change; $Change, when
# given, what the step would change, and $Apply changes it.
function Add-Step([string]$Ok, [string]$Change, [scriptblock]$Apply) {
    if ($Change) {
        Write-Host "    change: $Change"
        $plan.Add([pscustomobject]@{ Change = $Change; Apply = $Apply })
    } else {
        Write-Host "    ok:     $Ok"
    }
}

Write-Step 'Checking this machine (nothing is changed yet)'

$fileSystemKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'
Add-Step 'long paths enabled' $(if ((Get-RegistryValue $fileSystemKey 'LongPathsEnabled') -ne 1) { 'enable long paths (registry LongPathsEnabled=1)' }) {
    Set-RegistryValue $fileSystemKey 'LongPathsEnabled' 1 'DWord'
}

foreach ($dir in @($WorkRoot, (Join-Path $WorkRoot 'logs'), $InkVcpkgBinaryCache)) {
    Add-Step $dir $(if (-not (Test-Path $dir)) { "create $dir" }) { New-Item -ItemType Directory -Force $dir | Out-Null }.GetNewClosure()
}

if (-not $SkipDefenderExclusions -and (Get-Command Add-MpPreference -ErrorAction SilentlyContinue)) {
    $existing = @((Get-MpPreference).ExclusionPath)
    foreach ($dir in @($WorkRoot, $VcpkgRoot)) {
        Add-Step "Defender excludes $dir" $(if ($existing -notcontains $dir) { "exclude $dir from Defender's scans (much faster compiles)" }) {
            Add-MpPreference -ExclusionPath $dir
        }.GetNewClosure()
    }
}

$gitExe = 'C:\Program Files\Git\cmd\git.exe'
$gitHave = if (Test-Path $gitExe) { (& $gitExe --version) } else { '' }
Add-Step $gitHave $(if ($gitHave -notmatch [regex]::Escape("version $GitVersion")) { "install Git $GitVersion (adds Git to PATH)" }) {
    $installer = Get-ToolDownload $GitUrl
    [void](Start-Installer $installer @('/VERYSILENT', '/NORESTART', '/NOCANCEL', '/SP-', '/SUPPRESSMSGBOXES', '/o:PathOption=Cmd'))
    Update-SessionPath
}
$longPaths = if ($gitHave) { (Invoke-NativeQuiet $gitExe @('config', '--system', '--get', 'core.longpaths')).Output } else { '' }
Add-Step 'git core.longpaths=true' $(if ("$longPaths" -ne 'true') { "set Git's system core.longpaths=true" }) {
    Invoke-Native $gitExe @('config', '--system', 'core.longpaths', 'true') | Out-Null
}

$pythonExe = Join-Path $PythonDir 'python.exe'
$pythonHave = if (Test-Path $pythonExe) { (& $pythonExe --version) } else { '' }
Add-Step $pythonHave $(if ($pythonHave -ne "Python $PythonVersion") { "install Python $PythonVersion for all users (adds it to PATH)" }) {
    $installer = Get-ToolDownload $PythonUrl
    # All-users default target is $PythonDir.
    [void](Start-Installer $installer @('/quiet', 'InstallAllUsers=1', 'PrependPath=1', 'Include_test=0'))
    Update-SessionPath
}

$sevenZipExe = Join-Path $SevenZipDir '7z.exe'
$sevenZipHave = if (Test-Path $sevenZipExe) { (Get-Item $sevenZipExe).VersionInfo.ProductVersion } else { '' }
Add-Step "7-Zip $sevenZipHave" $(if ($sevenZipHave -notlike "$SevenZipVersion*") { "install 7-Zip $SevenZipVersion" }) {
    $installer = Get-ToolDownload $SevenZipUrl
    # Installs to C:\Program Files\7-Zip ($SevenZipDir); /D= fails when Start-Process passes it.
    [void](Start-Installer $installer @('/S'))
}

if (-not $NoTestTools) {
    $magickExe = Join-Path $ImageMagickDir 'magick.exe'
    $magickHave = if (Test-Path $magickExe) { (& $magickExe -version | Select-Object -First 1) } else { '' }
    Add-Step $magickHave $(if ($magickHave -notmatch [regex]::Escape("ImageMagick $ImageMagickVersion ")) { "install ImageMagick $ImageMagickVersion (test tool) into $ImageMagickDir" }) {
        $archive = Get-ToolDownload $ImageMagickUrl $ImageMagickSha256
        if (Test-Path $ImageMagickDir) { Remove-Item -Recurse -Force $ImageMagickDir }
        Invoke-Native $sevenZipExe @('x', '-y', "-o$ImageMagickDir", $archive) | Out-Null
        # The portable build has no convert.exe. Like the other legacy tools it is
        # magick.exe under another name (the installer's "legacy utilities").
        Copy-Item $magickExe (Join-Path $ImageMagickDir 'convert.exe')
    }
}

$buildTools = Get-VsProductState 'BuildTools' $InkBuildTools.VersionRange $BuildToolsRequired
$change = if ($buildTools.Existing) { "add components to Visual Studio Build Tools in $($buildTools.Existing)" }
          elseif (-not $buildTools.Path) { "install Visual Studio Build Tools $($InkBuildTools.Version) (the pinned compiler)" }
Add-Step "Visual Studio Build Tools $($InkBuildTools.Version) in $($buildTools.Path)" $change {
    Install-VsProduct 'BuildTools' $InkBuildTools.VersionRange $InkBuildTools.Url $InkBuildTools.Sha256 $BuildToolsRequired
}

$cdbHave = if (Test-Path $CdbExe) { (Get-Item $CdbExe).VersionInfo.ProductVersion } else { '' }
Add-Step "Debugging Tools for Windows $cdbHave" $(if ($cdbHave -ne $DebuggersVersion) { "install the Debugging Tools for Windows $DebuggersVersion (srctool, cdb)" }) {
    $installer = Get-ToolDownload $DebuggersUrl $DebuggersSha256 'winsdksetup.exe'
    [void](Start-Installer $installer @('/features', 'OptionId.WindowsDesktopDebuggers', '/quiet', '/norestart'))
    foreach ($tool in 'cdb.exe', 'srcsrv\srctool.exe') {
        if (-not (Test-Path (Join-Path (Split-Path -Parent $CdbExe) $tool))) { throw "Windows SDK debuggers installed, but $tool is missing." }
    }
}

if (-not $NoIde) {
    $community = Get-VsProductState 'Community' '[17.0,18.0)' $CommunityRequired
    $change = if ($community.Existing) { "add components to Visual Studio 2022 Community in $($community.Existing)" }
              elseif (-not $community.Path) { 'install Visual Studio 2022 Community (the IDE)' }
    Add-Step "Visual Studio 2022 Community in $($community.Path)" $change {
        Install-VsProduct 'Community' '[17.0,18.0)' $CommunityUrl '' $CommunityRequired
    }
}

# The same as setup.ps1 for builds from source: clone (into the folder that
# already holds the binary cache), check out, download the pinned tool,
# telemetry off.
$vcpkgClone = Get-VcpkgClone $VcpkgBaseline
$change = if (-not $vcpkgClone.Clone) { "clone vcpkg into $VcpkgRoot at the baseline $VcpkgBaseline" }
          elseif (-not $vcpkgClone.AtBaseline) { "move vcpkg in $VcpkgRoot to the baseline $VcpkgBaseline" }
          elseif (-not $vcpkgClone.Tool -or -not (Test-Path (Join-Path $VcpkgRoot 'vcpkg.disable-metrics'))) { "download the vcpkg tool that $VcpkgRoot pins, telemetry off" }
Add-Step "vcpkg in $VcpkgRoot at the baseline $VcpkgBaseline" $change {
    foreach ($c in @(Update-VcpkgClone $VcpkgBaseline)) { Write-Host "    $c" }
}

if ($AutologonPasswordFile) {
    $password = (Get-Content -Raw $AutologonPasswordFile).Trim()
    $winlogon = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    $autologon = [ordered]@{
        "$winlogon|AutoAdminLogon" = @('1', 'String')
        "$winlogon|DefaultUserName" = @($env:USERNAME, 'String')
        "$winlogon|DefaultDomainName" = @($env:COMPUTERNAME, 'String')
        "$winlogon|DefaultPassword" = @($password, 'String')
        'HKLM:\SOFTWARE\Microsoft\ServerManager|DoNotOpenServerManagerAtLogon' = @(1, 'DWord')
        # Keep the interactive session unlocked so screenshots of GUI programs work.
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization|NoLockScreen' = @(1, 'DWord')
        'HKCU:\Control Panel\Desktop|ScreenSaveActive' = @('0', 'String')
    }
    $differ = @($autologon.Keys | Where-Object {
        $path, $name = $_ -split '\|'
        "$(Get-RegistryValue $path $name)" -ne "$($autologon[$_][0])"
    })
    $change = if ($differ) { "configure autologon for $env:USERNAME (password in the registry), no lock screen or screen saver" }
    Add-Step "autologon for $env:USERNAME" $change {
        foreach ($key in $autologon.Keys) {
            $path, $name = $key -split '\|'
            Set-RegistryValue $path $name $autologon[$key][0] $autologon[$key][1]
        }
        & powercfg /change monitor-timeout-ac 0
        $script:RebootRequired = $true
    }
}

# --------------------------------------------------------------------------
# Changing

if ($plan.Count) {
    Write-Step 'Provisioning will change this machine'
    foreach ($step in $plan) { Write-Host "    - $($step.Change)" }
    if ((Read-Answer 'Proceed? [Y/n]' 'y') -notmatch '^(y|yes)$') { Write-Host 'Nothing changed.'; exit 1 }
    foreach ($step in $plan) {
        Write-Step $step.Change
        & $step.Apply
    }
}

Write-Step 'Summary'
$vcpkgVs = Get-BuildToolsVsPath
if ($vcpkgVs) { Write-Host "    vcpkg and the scripts build with $vcpkgVs" }
$disk = Get-PSDrive C
'    free on C: {0:N1} GB of {1:N1} GB' -f ($disk.Free / 1GB), (($disk.Used + $disk.Free) / 1GB) | Write-Host
if ($plan.Count -eq 0) { Write-Host 'Changes: none' }
else { Write-Host "Changes: $($plan.Count)"; $plan | ForEach-Object { Write-Host "  - $($_.Change)" } }
if ($script:RebootRequired) { Write-Host 'REBOOT REQUIRED' }
