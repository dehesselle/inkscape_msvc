<#
.SYNOPSIS
    Set up Inkscape for building and debugging in Visual Studio with MSVC.

.DESCRIPTION
    Runs in three steps and changes nothing before you confirm:

    1. Prerequisites. Checks Windows, Git and Visual Studio 2022 or 2026
       with the C++ tools, and says how to fix what is missing. It installs
       nothing. -Check stops here.
    2. Dependencies. Asks where Inkscape's dependencies come from: a
       prebuilt release of them (the "devlibs"; by default the newest one
       that matches this checkout), or a build from source with vcpkg on the
       first configure.
    3. Plan. Lists everything it is going to do and where, and asks before
       it starts (-Yes: without asking).

    Then it downloads and unpacks the devlibs into devlibs\ of this clone
    and their sources into C:\ink-vcpkg\buildtrees, where their debug
    information expects them; or, for a build from source, it clones vcpkg
    into C:\ink-vcpkg at the version this repository pins. It clones
    Inkscape into inkscape\ of this clone with the MSVC patches on branch
    "msvc" and writes the presets Visual Studio reads. The clone and
    C:\ink-vcpkg are all it writes to; vcpkg's binary cache is in
    C:\ink-vcpkg\archives, and its telemetry is off. It needs no
    administrator rights and changes no environment variables, PATH,
    registry or installed software.

    Run it again after pulling this repository: it moves the checkout to the
    new patch series and keeps a branch of your own.

.PARAMETER Check
    Only check the prerequisites (exit code 1 when something is missing).

.PARAMETER Yes
    Take the default answers and don't ask (scripts, CI).

.PARAMETER Version
    Use the devlibs release YYYY.MM.DD.

.PARAMETER Latest
    Use the newest devlibs release.

.PARAMETER Devlibs
    Use a devlibs archive (.7z file or https URL) or an unpacked devlibs
    folder, such as one made with scripts\export-devlibs.ps1.

.PARAMETER FromSource
    Build the dependencies from source on the first configure, with vcpkg
    in C:\ink-vcpkg (cloned or moved to the pinned baseline by setup).

.PARAMETER Features
    The optional features (vcpkg.json, docs\MANUAL.md): by default every
    feature from source, and those of the devlibs otherwise.

.PARAMETER InkscapeDir
    Where the Inkscape checkout goes (default: inkscape\ in this clone).

.EXAMPLE
    .\setup.cmd

.EXAMPLE
    .\setup.cmd -Check

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File setup.ps1 -Yes -Devlibs C:\Downloads\inkscape-devlibs-msvc-x64-20261129.7z
#>
[CmdletBinding()]
param(
    [switch]$Check,
    [switch]$Yes,
    [string]$Version,
    [switch]$Latest,
    [string]$Devlibs,
    [switch]$FromSource,
    [string[]]$Features,
    [string]$InkscapeDir,
    [string]$DevlibsDir,
    [string]$Repository = 'dehesselle/inkscape_msvc'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is slow with a progress bar
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$repo = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $repo 'scripts\lib\Native.ps1')
. (Join-Path $repo 'scripts\lib\Download.ps1')
. (Join-Path $repo 'scripts\lib\Presets.ps1')
. (Join-Path $repo 'scripts\lib\Prompt.ps1')
. (Join-Path $repo 'scripts\lib\Vcpkg.ps1')
. (Join-Path $repo 'scripts\lib\VisualStudio.ps1')
$InkAssumeYes = [bool]$Yes
$VcpkgRoot = $InkVcpkgRoot
if (-not $InkscapeDir) { $InkscapeDir = Join-Path $repo 'inkscape' }
if (-not $DevlibsDir) { $DevlibsDir = Join-Path $repo 'devlibs' }
$InkscapeDir = [IO.Path]::GetFullPath($InkscapeDir)
$DevlibsDir = [IO.Path]::GetFullPath($DevlibsDir)
$sources = @(@($Version, $Latest.IsPresent, $Devlibs, $FromSource.IsPresent) | Where-Object { $_ })
if ($sources.Count -gt 1) { throw 'Pass only one of -Version, -Latest, -Devlibs and -FromSource.' }
if ($Version) {
    $Version = $Version.TrimStart('v')
    if ($Version -notmatch '^\d{4}\.\d{2}\.\d{2}$') { throw "-Version takes a release version YYYY.MM.DD, not '$Version'." }
}
$baseline = Get-VcpkgBaseline $repo

# ---------------------------------------------------------------------------
# 1. Prerequisites

$checks = New-Object System.Collections.Generic.List[object]

# $For: 'all', or 'devlibs' / 'source' for what only one of the two needs.
function Add-Check([string]$Status, [string]$Text, [string]$Fix = '', [string]$For = 'all') {
    $checks.Add([pscustomobject]@{ Status = $Status; Text = $Text; For = $For })
    $label = @{ ok = '[ok]  '; missing = '[miss]'; warn = '[warn]'; info = '[info]' }[$Status]
    $scope = @{ all = ''; devlibs = ' (for prebuilt dependencies)'; source = ' (for building them from source)' }[$For]
    Write-Host "    $label $Text$scope"
    if ($Fix) { foreach ($line in $Fix -split "`n") { Write-Host "           $line" } }
}

Write-Step 'Prerequisites (nothing is installed or changed)'

$os = Get-CimInstance Win32_OperatingSystem
if ([Environment]::Is64BitOperatingSystem) { Add-Check ok "$($os.Caption) (build $($os.BuildNumber))" }
else { Add-Check missing "$($os.Caption) is 32-bit" 'Inkscape builds for 64-bit Windows only.' }

$tar = Join-Path $env:SystemRoot 'System32\tar.exe'
$tarVersion = if (Test-Path $tar) { (Invoke-NativeQuiet $tar @('--version')).Output -join ' ' } else { '' }
if ($tarVersion -match 'liblzma') {
    Add-Check ok "Windows' tar reads 7z and xz archives" -For devlibs
} else {
    Add-Check missing "Windows' tar can't read 7z and xz archives" ('Windows 11 and Windows Server 2025 have a tar that can. Or unpack the devlibs archive ' +
        'with 7-Zip and pass the folder: setup -Devlibs <folder>') -For devlibs
}

if (Get-Command git -ErrorAction SilentlyContinue) {
    Add-Check ok ((Invoke-NativeQuiet git @('--version')).Output -join ' ')
} else {
    Add-Check missing 'Git' 'Install Git for Windows: https://git-scm.com/download/win'
}

$vsInstaller = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\setup.exe'
$vsconfig = Join-Path $repo '.vsconfig'
$vsComponents = Get-InkVsComponents $repo
$vsInstances = @(Get-VisualStudioInstances)
$vsIdes = @($vsInstances | Where-Object { -not (Test-VsBuildTools $_) })
$installCommunity = ("Install Visual Studio Community (https://visualstudio.microsoft.com/vs/community/) with the workload`n" +
    "`"Desktop development with C++`", or import $vsconfig in the Visual Studio Installer.")
function Get-VsLacks($Instance) {
    return "$($Instance.displayName) $($Instance.installationVersion) lacks: $(@(Get-VsMissingComponents $Instance $vsComponents) -join ', ')"
}
# The installer skips .vsconfig's workload on the Build Tools and adds the rest.
function Get-VsModifyFix($Instance) {
    return ("Add them with the Visual Studio Installer (it asks for administrator rights):`n" +
        "& `"$vsInstaller`" modify --installPath `"$($Instance.installationPath)`" --config `"$vsconfig`"")
}
# A complete Visual Studio first; the Build Tools build too, without the IDE.
$vs = $null
foreach ($instance in @($vsIdes) + @($vsInstances | Where-Object { Test-VsBuildTools $_ })) {
    if (-not @(Get-VsMissingComponents $instance $vsComponents).Count) { $vs = $instance; break }
}
if ($vs -and -not (Test-VsBuildTools $vs)) {
    Add-Check ok "$($vs.displayName) $($vs.installationVersion): Desktop development with C++, C++ CMake tools, Windows SDK"
} elseif ($vs) {
    Add-Check ok "$($vs.displayName) $($vs.installationVersion): MSVC, C++ CMake tools, Windows SDK"
    if ($vsIdes.Count) {
        Add-Check warn "$(Get-VsLacks $vsIdes[0]); build from the command line (scripts\build-inkscape.ps1) or add them" (Get-VsModifyFix $vsIdes[0])
    } else {
        Add-Check warn 'No Visual Studio to open Inkscape in; build from the command line (scripts\build-inkscape.ps1) or' $installCommunity
    }
} elseif ($vsInstances.Count) {
    $instance = if ($vsIdes.Count) { $vsIdes[0] } else { $vsInstances[0] }
    Add-Check missing (Get-VsLacks $instance) (Get-VsModifyFix $instance)
} else {
    Add-Check missing 'Visual Studio 2022 or 2026 with C++' $installCommunity
}

if ($vs -and -not (Test-VsComponent $vs $InkVsClangComponent)) {
    Add-Check warn 'C++ Clang Compiler for Windows is missing; only the spelling feature needs it' (
        "& `"$vsInstaller`" modify --installPath `"$($vs.installationPath)`" --add $InkVsClangComponent") -For source
}

$kitsKey = @('HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows Kits\Installed Roots')
$kits = $kitsKey | ForEach-Object { (Get-ItemProperty $_ -ErrorAction SilentlyContinue).KitsRoot10 } | Where-Object { $_ } | Select-Object -First 1
if (-not $kits) { $kits = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10' }
if (Test-Path (Join-Path $kits 'Debuggers\x64\srcsrv\srctool.exe')) {
    Add-Check ok 'Debugging Tools for Windows' -For source
} else {
    Add-Check missing 'Debugging Tools for Windows' (
        "The build lists each package's sources with their srctool.exe. Run the Windows SDK installer`n" +
        '(https://learn.microsoft.com/windows/apps/windows-sdk/downloads) and select only "Debugging Tools for Windows".') -For source
}

# Setup brings the vcpkg clone to the baseline itself (Update-VcpkgClone).
$vcpkgClone = Get-VcpkgClone $baseline
$baselineShort = $baseline.Substring(0, 10)
if ($vcpkgClone.AtBaseline -and $vcpkgClone.Tool) {
    Add-Check ok "vcpkg in $VcpkgRoot at the baseline $baselineShort" -For source
} elseif ($vcpkgClone.Clone) {
    Add-Check info "vcpkg in $VcpkgRoot is not at the baseline $baselineShort; setup moves it there" -For source
} else {
    Add-Check info "no vcpkg in $VcpkgRoot yet; setup clones it" -For source
}
$ignoredVcpkg = @('VCPKG_BINARY_SOURCES', 'VCPKG_DEFAULT_BINARY_CACHE') | Where-Object { [Environment]::GetEnvironmentVariable($_) }
if ($ignoredVcpkg) {
    Add-Check info "$($ignoredVcpkg -join ', '): set, but not used by the build, which caches in $InkVcpkgBinaryCache" -For source
}
$usedVcpkg = @('VCPKG_OVERLAY_PORTS', 'VCPKG_OVERLAY_TRIPLETS', 'VCPKG_DEFAULT_HOST_TRIPLET', 'VCPKG_FEATURE_FLAGS', 'VCPKG_VISUAL_STUDIO_PATH') |
    Where-Object { [Environment]::GetEnvironmentVariable($_) }
if ($usedVcpkg) {
    Add-Check info "$($usedVcpkg -join ', '): set, and used by vcpkg in the build too" -For source
}

$drive = Get-PSDrive ([IO.Path]::GetPathRoot($repo).Substring(0, 1))
$freeGb = [math]::Round($drive.Free / 1GB)
if ($freeGb -ge 20) { Add-Check ok "$freeGb GB free on $($drive.Name):" }
else { Add-Check warn ("$freeGb GB free on $($drive.Name):; the dependencies, the checkout and one build tree take about 12 GB " +
    '(built from source: 15 GB, and more while the dependencies build)') }

try {
    if ((Get-MpComputerStatus -ErrorAction Stop).RealTimeProtectionEnabled) {
        Add-Check info 'Microsoft Defender scans every file the compiler writes' (
            "Excluding $repo from real-time scanning makes builds much faster (Windows Security >`n" +
            'Virus & threat protection > Manage settings > Exclusions).')
    }
} catch { }

$blocking = @($checks | Where-Object { $_.Status -eq 'missing' -and $_.For -eq 'all' })
if ($Check) {
    Write-Host ''
    if ($blocking) { Write-Host 'Something is missing; see above.'; exit 1 }
    Write-Host 'Everything needed is there.'
    exit 0
}
if ($blocking) { Write-Host ''; Write-Host 'Install what is missing (see above) and run setup again.'; exit 1 }

# ---------------------------------------------------------------------------
# 2. Dependencies

# A GitHub API call for -Repository; a JSON array comes back as its elements.
function Invoke-GitHubApi([string]$Path) {
    $headers = @{ 'Accept' = 'application/vnd.github+json'; 'User-Agent' = 'inkscape_msvc-setup' }
    if ($env:GITHUB_TOKEN) { $headers['Authorization'] = "Bearer $env:GITHUB_TOKEN" }
    # Windows PowerShell 5.1 passes a JSON array on as one object.
    Invoke-RestMethod -UseBasicParsing -Headers $headers -Uri "https://api.github.com/repos/$Repository/$Path" |
        ForEach-Object { $_ }
}

# The devlibs archive of a release (the .sha256 is found next to it by name).
function Get-DevlibsAsset($Release) {
    return @($Release.assets | Where-Object { $_.name -like 'inkscape-devlibs-*.7z' }) | Select-Object -First 1
}

# Whether this checkout's dependency inputs equal those of a commit or tag of
# this repository: $true, $false, or $null when git can't tell.
function Test-DependencyInputs([string]$Rev) {
    $r = Invoke-NativeQuiet git (@('-C', $repo, 'diff', '--quiet', $Rev, '--') + $InkDependencyInputs)
    if ($r.Code -eq 0) { return $true }
    if ($r.Code -eq 1) { return $false }
    return $null
}

# Whether a release fits this checkout; fetches its tag when the clone lacks it.
function Test-ReleaseMatch([string]$Tag) {
    $known = (Invoke-NativeQuiet git @('-C', $repo, 'rev-parse', '--verify', '--quiet', "refs/tags/$Tag^{commit}")).Code -eq 0
    if (-not $known) {
        $fetch = Invoke-NativeQuiet git @('-C', $repo, 'fetch', '--quiet', '--no-tags', "https://github.com/$Repository.git", "refs/tags/${Tag}:refs/tags/$Tag")
        if ($fetch.Code -ne 0) { return $null }
    }
    return Test-DependencyInputs "refs/tags/$Tag"
}

$state = Get-PresetsChoice $InkscapeDir
if ($state -and -not $state.Ours) {
    Write-Host ''
    Write-Host "$($state.File) is not from inkscape_msvc, and setup won't overwrite it. Rename it and run setup again."
    exit 1
}

Write-Step 'Dependencies'
$choice = $null   # Kind: release, devlibs (file, URL or folder) or source
if ($FromSource) {
    $choice = @{ Kind = 'source' }
    Write-Host '    build from source (-FromSource)'
} elseif ($Devlibs) {
    $choice = @{ Kind = 'devlibs'; Path = $Devlibs }
    Write-Host "    devlibs from $Devlibs"
} elseif ($Version -or $Latest) {
    $release = $null
    try {
        $release = if ($Version) { Invoke-GitHubApi "releases/tags/v$Version" } else { Invoke-GitHubApi 'releases/latest' }
    } catch {
        throw "No release $(if ($Version) { "v$Version" } else { '' }) in https://github.com/$Repository/releases: $($_.Exception.Message)"
    }
    if (-not (Get-DevlibsAsset $release)) { throw "Release $($release.tag_name) has no devlibs archive." }
    $choice = @{ Kind = 'release'; Release = $release; Match = (Test-ReleaseMatch $release.tag_name) }
    Write-Host "    prebuilt $($release.tag_name.TrimStart('v'))"
} else {
    $options = @()
    try {
        $releases = @(Invoke-GitHubApi 'releases?per_page=5' | Where-Object { -not $_.draft -and (Get-DevlibsAsset $_) })
        foreach ($r in $releases) { $options += @{ Kind = 'release'; Release = $r; Match = (Test-ReleaseMatch $r.tag_name) } }
    } catch {
        Write-Host "    Could not list the releases of $Repository ($($_.Exception.Message))."
    }
    $options += @{ Kind = 'source' }
    # The default: the newest release that matches; the source build when the
    # checkout was set up that way before or there is no release; else the
    # newest release.
    $default = 0
    $matching = @(0..($options.Count - 1) | Where-Object { $options[$_].Match -eq $true })
    if ($state -and $state.Recorded -and -not $state.Devlibs) { $default = $options.Count - 1 }
    elseif ($matching) { $default = $matching[0] }
    for ($i = 0; $i -lt $options.Count; $i++) {
        $o = $options[$i]
        if ($o.Kind -eq 'release') {
            $note = switch ($o.Match) { $true { 'matches this checkout' } $false { "this checkout's dependencies differ" } default { 'not compared' } }
            $line = 'prebuilt {0,-10}  {1,5:N0} MB  ({2})' -f $o.Release.tag_name.TrimStart('v'), ((Get-DevlibsAsset $o.Release).size / 1MB), $note
        } else {
            $line = 'build from source with vcpkg (about 1.5 hours on 16 cores, on the first configure)'
        }
        Write-Host ('    {0}) {1}' -f ($i + 1), $line)
    }
    if ($options.Count -eq 1) { Write-Host "    (no devlibs releases in https://github.com/$Repository/releases; -Devlibs takes an archive from elsewhere)" }
    do {
        $answer = Read-Answer "Select [1-$($options.Count), Enter = $($default + 1)]" "$($default + 1)"
    } until ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $options.Count)
    $choice = $options[[int]$answer - 1]
}
if ($choice.Kind -eq 'release' -and $choice.Match -eq $false) {
    Write-Warning ("The dependencies of this checkout (vcpkg.json, vcpkg-configuration.json, ports\) differ from those of release " +
        "$($choice.Release.tag_name); the build may fail. A matching release or a build from source avoids that.")
}

$kind = if ($choice.Kind -eq 'source') { 'source' } else { 'devlibs' }
$missingForChoice = @($checks | Where-Object { $_.Status -eq 'missing' -and $_.For -eq $kind })
if ($missingForChoice) {
    Write-Host ''
    Write-Host "Missing for this choice: $(($missingForChoice | ForEach-Object { $_.Text }) -join '; '). See above, then run setup again."
    exit 1
}

# ---------------------------------------------------------------------------
# 3. Plan

function Get-RemoteText([string]$Url) {
    $content = (Invoke-WebRequest -UseBasicParsing -Uri $Url).Content
    if ($content -is [byte[]]) { $content = [Text.Encoding]::ASCII.GetString($content) }
    return "$content"
}
function Get-Sha256Of([string]$Text) { return ($Text.Trim() -split '\s+')[0].ToUpperInvariant() }

$plan = New-Object System.Collections.Generic.List[string]
$archive = $null; $archiveUrl = $null; $expectedHash = $null; $devlibsRoot = $null; $unpack = $false
if ($kind -eq 'devlibs') {
    $source = if ($choice.Kind -eq 'release') { (Get-DevlibsAsset $choice.Release).browser_download_url } else { $choice.Path }
    if (Test-Path -PathType Container $source) {
        $devlibsRoot = (Resolve-Path $source).Path
        $plan.Add("use the devlibs in $devlibsRoot")
    } else {
        if ($source -match '^https://') {
            $archiveUrl = $source
            $name = [IO.Path]::GetFileNameWithoutExtension(([uri]$source).AbsolutePath)
            $archive = Join-Path $DevlibsDir "$name.7z"
            $expectedHash = Get-Sha256Of (Get-RemoteText "$source.sha256")
            $archiveHash = $expectedHash
            if (-not ((Test-Path $archive) -and (Get-FileHash $archive).Hash -eq $expectedHash)) {
                $size = if ($choice.Kind -eq 'release') { ' ({0:N0} MB)' -f ((Get-DevlibsAsset $choice.Release).size / 1MB) } else { '' }
                $plan.Add("download $name.7z$size -> $DevlibsDir")
            }
        } else {
            if (-not (Test-Path -PathType Leaf $source)) { throw "No devlibs archive or folder at $source." }
            $archive = (Resolve-Path $source).Path
            $name = [IO.Path]::GetFileNameWithoutExtension($archive)
            if (Test-Path "$archive.sha256") { $expectedHash = Get-Sha256Of (Get-Content -Raw "$archive.sha256") }
            $archiveHash = (Get-FileHash $archive).Hash
        }
        # The folder records the hash of the archive it was unpacked from.
        $devlibsRoot = Join-Path $DevlibsDir $name
        $stamp = Join-Path $devlibsRoot 'archive.sha256'
        $unpack = -not ((Test-Path $stamp) -and (Get-Content -Raw $stamp).Trim() -eq $archiveHash)
        if ($unpack) { $plan.Add("check and unpack the devlibs (about 2.5 GB) -> $devlibsRoot") }
    }
    $buildtrees = Join-Path $VcpkgRoot 'buildtrees'
    if ($unpack -or -not (Test-Path (Join-Path $devlibsRoot 'pdb-sources.stamp')) -or -not (Test-Path $buildtrees)) {
        $plan.Add("unpack the dependencies' sources (about 420 MB, for the debugger) -> $buildtrees")
    }
} else {
    if (-not $vcpkgClone.Clone) {
        $plan.Add("clone vcpkg (about 150 MB) ->$VcpkgRoot at the baseline $baselineShort, and download its tool")
    } elseif (-not $vcpkgClone.AtBaseline) {
        $plan.Add("move vcpkg in $VcpkgRoot to the baseline $baselineShort (fetching it if needed)")
    } elseif (-not $vcpkgClone.Tool) {
        $plan.Add("download the vcpkg tool that $VcpkgRoot pins")
    }
    $downloads = if ($env:VCPKG_DOWNLOADS) { "$env:VCPKG_DOWNLOADS (VCPKG_DOWNLOADS)" } else { Join-Path $VcpkgRoot 'downloads' }
    $plan.Add("build the dependencies on the first configure -> $(Join-Path $repo 'vcpkg_installed'),")
    $plan.Add("  with vcpkg's binary cache in $InkVcpkgBinaryCache, its downloads in $downloads,")
    $plan.Add("  its build files in $VcpkgRoot, and its telemetry off")
}
if (Test-Path (Join-Path $InkscapeDir '.git')) {
    $current = (Invoke-NativeQuiet git @('-C', $InkscapeDir, 'symbolic-ref', '--quiet', '--short', 'HEAD')).Output | Select-Object -First 1
    $keep = if ($current -and $current -ne 'msvc') { " (only the branch; $current stays checked out)" } else { '' }
    $plan.Add("update Inkscape in $InkscapeDir to the MSVC patch series, branch msvc$keep")
} else {
    $plan.Add("clone Inkscape (about 2 GB) -> $InkscapeDir, with the MSVC patches on branch msvc")
}
$launch = Join-Path $InkscapeDir '.vs\launch.vs.json'
$plan.Add("write CMakeUserPresets.json$(if (-not (Test-Path $launch)) { ' and .vs\launch.vs.json' }) in $InkscapeDir")

Write-Step 'Setup will'
foreach ($line in $plan) { Write-Host "    $line" }
Write-Host '    and change nothing else: no administrator rights, environment variables, PATH, registry or installed software.'
$remove = @($repo, $VcpkgRoot)
if (-not $InkscapeDir.StartsWith($repo + '\', [StringComparison]::OrdinalIgnoreCase)) { $remove += $InkscapeDir }
Write-Host "    To remove everything later, delete $($remove -join ', ')."
if ((Read-Answer 'Proceed? [Y/n]' 'y') -notmatch '^(y|yes)$') { Write-Host 'Nothing done.'; exit 1 }

# ---------------------------------------------------------------------------
# 4. Setting up

if ($archiveUrl) {
    New-Item -ItemType Directory -Force $DevlibsDir | Out-Null
    Write-Step "Devlibs archive $archive"
    [void](Get-VerifiedDownload $archiveUrl $archive $expectedHash)
    Set-Content -Path "$archive.sha256" -Value "$expectedHash  $(Split-Path -Leaf $archive)" -Encoding Ascii
}
if ($unpack) {
    Write-Step "Devlibs into $devlibsRoot"
    $hash = (Get-FileHash $archive).Hash
    if ($expectedHash) {
        if ($hash -ne $expectedHash) { throw "$archive does not match its checksum." }
        Write-Host '    checksum ok'
    } else {
        Write-Warning "No $archive.sha256; the archive is not checked."
    }
    New-Item -ItemType Directory -Force $DevlibsDir | Out-Null
    if (Test-Path $devlibsRoot) { Remove-Item -Recurse -Force $devlibsRoot }
    # Windows' own tar (libarchive) reads 7z.
    & $tar -xf $archive -C $DevlibsDir
    if ($LASTEXITCODE -ne 0) { throw "Unpacking $archive failed (tar exit code $LASTEXITCODE)." }
    if (-not (Test-Path (Join-Path $devlibsRoot 'devlibs.json'))) { throw "$archive does not contain $(Split-Path -Leaf $devlibsRoot)\devlibs.json." }
    Set-Content -Path (Join-Path $devlibsRoot 'archive.sha256') -Value $hash -Encoding Ascii
}
if ($devlibsRoot) {
    # The devlibs' vcpkg.exe runs at every link (z-applocal); without this
    # file next to it, it sends telemetry and writes %LOCALAPPDATA%\vcpkg and
    # %TEMP%\vcpkg. Older archives lack it; setup adds it to those it unpacked.
    $noMetrics = Join-Path $devlibsRoot 'vcpkg.disable-metrics'
    if ($devlibsRoot.StartsWith($DevlibsDir + '\', [StringComparison]::OrdinalIgnoreCase) -and -not (Test-Path $noMetrics)) {
        Set-Content -Path $noMetrics -Value '' -Encoding Ascii
    }
    $info = Get-Content -Raw (Join-Path $devlibsRoot 'devlibs.json') | ConvertFrom-Json
    Write-Host "    $($info.name): $($info.packages.Count) packages, MSVC $($info.msvc), vcpkg $($info.vcpkg_baseline.Substring(0, 10))"
    # Releases were compared by their tag; other devlibs by the commit they
    # were built from.
    if ($choice.Kind -ne 'release' -and $info.inkscape_msvc) {
        $short = $info.inkscape_msvc.Substring(0, 10)
        switch (Test-DependencyInputs $info.inkscape_msvc) {
            $false { Write-Warning "The devlibs were built from inkscape_msvc $short, whose dependencies differ from this checkout's; the build may fail." }
            $null { Write-Host "    built from inkscape_msvc $short, which this clone doesn't have (git pull to compare)" }
        }
    }

    # The sources of the dependencies' PDBs, at the paths the PDBs record.
    $buildtrees = Join-Path $VcpkgRoot 'buildtrees'
    $sourcesStamp = Join-Path $devlibsRoot 'pdb-sources.stamp'
    if (-not ((Test-Path $sourcesStamp) -and (Test-Path $buildtrees))) {
        Write-Step "Dependency sources into $buildtrees"
        try {
            $count = Install-PdbSources (Join-Path $devlibsRoot 'installed\x64-windows')
            if ($count -eq 0) {
                Write-Host '    these devlibs carry no dependency sources'
            } else {
                Write-Host "    sources of $count packages"
                Set-Content -Path $sourcesStamp -Value $buildtrees -Encoding Ascii
            }
        } catch {
            Write-Warning "Could not place the dependency sources in ${buildtrees}: $($_.Exception.Message) The debugger will show 'Source Not Found' in the dependencies."
        }
    }
}

if ($kind -eq 'source') {
    Write-Step "vcpkg in $VcpkgRoot"
    $changes = @(Update-VcpkgClone $baseline)
    if ($changes) { foreach ($c in $changes) { Write-Host "    $c" } } else { Write-Host "    at the baseline $baselineShort" }
}

Write-Host ''
& (Join-Path $repo 'scripts\apply-patches.ps1') -InkscapeDir $InkscapeDir

Write-Step 'CMakeUserPresets.json'
$presetArgs = @{ InkscapeDir = $InkscapeDir }
if ($devlibsRoot) { $presetArgs.Devlibs = $devlibsRoot } else { $presetArgs.FromSource = $true }
if ($PSBoundParameters.ContainsKey('Features')) { $presetArgs.Features = $Features }
& (Join-Path $repo 'scripts\write-presets.ps1') @presetArgs
$presets = Get-Content -Raw (Join-Path $InkscapeDir 'CMakeUserPresets.json') | ConvertFrom-Json
$base = @($presets.configurePresets | Where-Object { $_.name -eq 'msvc-base' })[0]
# The build runs Python scripts, with the dependencies' Python when they have
# the python feature (every release does); only without it does it need one
# from the system. The python.exe in WindowsApps is the Microsoft Store
# installer stub.
if (-not $base.cacheVariables.Python3_EXECUTABLE) {
    $python = Get-Command python, py -ErrorAction SilentlyContinue |
        Where-Object { $_.Source -notlike '*\WindowsApps\*' } | Select-Object -First 1
    if (-not $python) {
        Write-Warning ('These dependencies lack the feature python, so the build needs a Python 3. ' +
            'Install it from https://www.python.org/downloads/windows/ with "Add python.exe to PATH".')
    }
}

# The startup items "Inkscape" and "Inkview" for Visual Studio's Open Folder
# mode, among the target names in the startup item list (which also has every
# test program and the MSVC projects of adaptagrams' libavoid). The build
# tree needs no environment, so the items only name the targets. A file the
# developer has changed is kept.
if (-not (Test-Path $launch)) {
    New-Item -ItemType Directory -Force (Split-Path -Parent $launch) | Out-Null
    $json = @'
{
  "version": "0.2.1",
  "defaults": {},
  "configurations": [
    {
      "type": "default",
      "project": "CMakeLists.txt",
      "projectTarget": "inkscape.exe (bin\\inkscape.exe)",
      "name": "Inkscape"
    },
    {
      "type": "default",
      "project": "CMakeLists.txt",
      "projectTarget": "inkview.exe (bin\\inkview.exe)",
      "name": "Inkview"
    }
  ]
}
'@
    [IO.File]::WriteAllText($launch, $json, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "wrote $launch"
}

Write-Host ''
if ($vs -and (Test-VsBuildTools $vs)) {
    Write-Host 'Done. Next, build from the command line:'
    Write-Host "    scripts\build-inkscape.ps1 -InkscapeDir `"$InkscapeDir`" -Preset msvc-relwithdebinfo -Build"
    Write-Host '(or -Preset msvc-debug); Inkscape is then build\<preset>\bin\inkscape.exe.'
    exit 0
}
Write-Host 'Done. Next, in Visual Studio: File > Open > Folder:'
Write-Host "    $InkscapeDir"
Write-Host 'pick the configure preset (msvc-debug or msvc-relwithdebinfo), select'
Write-Host '"Inkscape" as the startup item, and press F5. For a solution instead:'
Write-Host "    cmake --preset msvc-vs   (in a Developer PowerShell, in $InkscapeDir)"
Write-Host '    then open build\msvc-vs\inkscape.sln; F5 starts Inkscape.'
exit 0
