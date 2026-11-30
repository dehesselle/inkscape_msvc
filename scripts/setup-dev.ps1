<#
.SYNOPSIS
    Set up an Inkscape checkout for Visual Studio: the patched source, the
    dependencies and CMakeUserPresets.json.

.DESCRIPTION
    1. Checks the prerequisites: Git, Python 3, and Visual Studio 2022 or
       2026 with the C++ desktop tools and CMake.
    2. Gets the dependencies, from one of these:
       - a released devlibs archive (the default): the script lists the
         newest five releases of -Repository on GitHub (vYYYY.MM.DD, made by
         the CI) and asks which one to set up. -Latest takes the newest
         without asking, -Version YYYY.MM.DD a given one.
       - -Devlibs: a devlibs archive (scripts\export-devlibs.ps1) as a .7z
         file, an https URL of one, or an unpacked devlibs folder.
       - -FromSource: the vcpkg clone in C:\ink-vcpkg builds them from source
         on the first configure (1.5 hours on 16 cores); check the clone
         out at the baseline of vcpkg-configuration.json, or the packages
         differ from the tested ones (the script warns).
       An archive is checked against its .sha256 file and unpacked into
       -DevlibsDir. When the devlibs were built from a commit of this
       repository whose dependencies differ from the checkout's, the script
       warns. The sources of the dependencies' PDBs are unpacked into
       C:\ink-vcpkg\buildtrees, the paths the PDBs record, so the debugger
       shows them (vcpkg builds keep them in its buildtrees there).
    3. Prepares the Inkscape checkout (scripts\prepare-inkscape.ps1): the
       pinned commit with the MSVC patch series, on branch msvc.
    4. Writes CMakeUserPresets.json (scripts\write-presets.ps1). -Features
       selects the optional features (vcpkg.json): by default every feature
       when building from source, and the devlibs' features otherwise.

    Then open the checkout in Visual Studio (File > Open > Folder), pick a
    preset (msvc-debug, msvc-relwithdebinfo, or msvc-vs for a solution),
    select inkscape.exe as the startup item and press F5. Inkscape runs from
    the build tree, which has the layout of an install prefix.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\setup-dev.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\setup-dev.ps1 -Version 2026.11.29 -InkscapeDir D:\src\inkscape

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\setup-dev.ps1 -Devlibs C:\Downloads\inkscape-devlibs-msvc-x64-core-20261129.7z
#>
[CmdletBinding()]
param(
    [string]$InkscapeDir,
    [string]$Version,
    [switch]$Latest,
    [string]$Devlibs,
    [switch]$FromSource,
    [string]$Repository = 'dehesselle/inkscape_msvc',
    [string]$DevlibsDir,
    [string[]]$Features
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is slow with a progress bar
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $repo 'scripts\VcpkgRoot.ps1')
$VcpkgRoot = $InkVcpkgRoot
if (-not $InkscapeDir) { $InkscapeDir = Join-Path (Split-Path -Parent $repo) 'inkscape' }
if (-not $DevlibsDir) { $DevlibsDir = Join-Path $repo 'devlibs' }
$sources = @(@($Version, $Latest.IsPresent, $Devlibs, $FromSource.IsPresent) | Where-Object { $_ })
if ($sources.Count -gt 1) { throw 'Pass only one of -Version, -Latest, -Devlibs and -FromSource.' }
if ($Version) {
    $Version = $Version.TrimStart('v')
    if ($Version -notmatch '^\d{4}\.\d{2}\.\d{2}$') { throw "-Version takes a release version YYYY.MM.DD, not '$Version'." }
}

function Write-Step([string]$Message) { Write-Host "==> $Message" }

# A GitHub API call for -Repository; a JSON array comes back as its elements.
function Invoke-GitHubApi([string]$Path) {
    $headers = @{ 'Accept' = 'application/vnd.github+json'; 'User-Agent' = 'inkscape_msvc-setup-dev' }
    if ($env:GITHUB_TOKEN) { $headers['Authorization'] = "Bearer $env:GITHUB_TOKEN" }
    # Windows PowerShell 5.1 passes a JSON array on as one object.
    Invoke-RestMethod -UseBasicParsing -Headers $headers -Uri "https://api.github.com/repos/$Repository/$Path" |
        ForEach-Object { $_ }
}

# The devlibs archive of a release (the .sha256 is found next to it by name).
function Get-DevlibsAsset($Release) {
    return @($Release.assets | Where-Object { $_.name -like 'inkscape-devlibs-*.7z' }) | Select-Object -First 1
}

# The release to set up: -Version, -Latest, or the user's choice of the
# newest five.
function Select-Release {
    $releasesUrl = "https://github.com/$Repository/releases"
    if ($Version) {
        try { return Invoke-GitHubApi "releases/tags/v$Version" }
        catch { throw "No release v$Version in $Repository ($releasesUrl): $($_.Exception.Message)" }
    }
    if ($Latest) {
        try { return Invoke-GitHubApi 'releases/latest' }
        catch { throw "No release in $Repository yet ($releasesUrl): $($_.Exception.Message)" }
    }
    if (-not [Environment]::UserInteractive -or [Console]::IsInputRedirected) {
        throw 'Not an interactive session: pass -Latest or -Version YYYY.MM.DD (or -Devlibs, -FromSource).'
    }
    $releases = @(Invoke-GitHubApi 'releases?per_page=5' | Where-Object { -not $_.draft -and (Get-DevlibsAsset $_) })
    if ($releases.Count -eq 0) { throw "No devlibs releases in $Repository yet ($releasesUrl); pass -Devlibs or -FromSource." }
    Write-Host "    devlibs releases of $Repository (older ones: -Version YYYY.MM.DD, see $releasesUrl):"
    for ($i = 0; $i -lt $releases.Count; $i++) {
        $r = $releases[$i]
        $date = if ($r.published_at -is [datetime]) { $r.published_at.ToString('yyyy-MM-dd') } else { "$($r.published_at)".Substring(0, 10) }
        Write-Host ('    {0}) {1,-12} published {2}  {3,5:N0} MB' -f ($i + 1), $r.tag_name.TrimStart('v'), $date, ((Get-DevlibsAsset $r).size / 1MB))
    }
    do {
        $answer = Read-Host "    Select [1-$($releases.Count), Enter = 1]"
        if (-not $answer) { $answer = '1' }
    } until ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $releases.Count)
    return $releases[[int]$answer - 1]
}

Write-Step 'Prerequisites'
$missing = @()
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { $missing += 'Git (https://git-scm.com)' }
# The python.exe in WindowsApps is the Microsoft Store installer stub.
$python = Get-Command python, py -ErrorAction SilentlyContinue |
    Where-Object { $_.Source -notlike '*\WindowsApps\*' } | Select-Object -First 1
if (-not $python) { $missing += 'Python 3 (https://www.python.org)' }
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs = $null
if (Test-Path $vswhere) {
    $vs = & $vswhere -version '[17.0,19.0)' -products '*' -latest -format json `
        -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 Microsoft.VisualStudio.Component.VC.CMake.Project |
        Out-String | ConvertFrom-Json | ForEach-Object { $_ } | Select-Object -First 1
}
if (-not $vs) { $missing += 'Visual Studio 2022 or 2026 with "Desktop development with C++" (MSVC and C++ CMake tools)' }
if ($missing) { throw "Missing: $($missing -join '; ')" }
Write-Host "    Visual Studio $($vs.installationVersion) in $($vs.installationPath)"
Write-Host "    $($python.Source)"

if (-not $Devlibs -and -not $FromSource) {
    Write-Step "Devlibs release ($Repository)"
    $release = Select-Release
    $asset = Get-DevlibsAsset $release
    if (-not $asset) { throw "Release $($release.tag_name) has no devlibs archive (inkscape-devlibs-*.7z)." }
    Write-Host "    $($release.tag_name): $($asset.name)"
    if (-not $Version -and -not $Latest) {
        $answer = Read-Host "    Set up Inkscape in $InkscapeDir with these devlibs? [Y/n]"
        if ($answer -and $answer -notmatch '^(y|yes)$') { Write-Host 'Nothing done.'; exit 1 }
    }
    $Devlibs = $asset.browser_download_url
}

$devlibsRoot = $null
if ($Devlibs) {
    Write-Step "Devlibs from $Devlibs"
    if (Test-Path -PathType Container $Devlibs) {
        $devlibsRoot = (Resolve-Path $Devlibs).Path
    } else {
        New-Item -ItemType Directory -Force $DevlibsDir | Out-Null
        $archive = $Devlibs
        $checksum = "$Devlibs.sha256"
        if ($Devlibs -match '^https://') {
            $archive = Join-Path $DevlibsDir ([IO.Path]::GetFileName(([uri]$Devlibs).AbsolutePath))
            $checksum = "$archive.sha256"
            Invoke-WebRequest -UseBasicParsing -Uri "$Devlibs.sha256" -OutFile $checksum
            if (-not (Test-Path $archive) -or
                (Get-FileHash $archive).Hash -ne ((Get-Content $checksum -Raw).Trim() -split '\s+')[0]) {
                Write-Host "    downloading $Devlibs"
                Invoke-WebRequest -UseBasicParsing -Uri $Devlibs -OutFile $archive
            }
        }
        if (-not (Test-Path $archive)) { throw "$archive not found." }
        $name = [IO.Path]::GetFileNameWithoutExtension($archive)
        $devlibsRoot = Join-Path $DevlibsDir $name
        # The hash of the archive a folder was unpacked from.
        $stamp = Join-Path $devlibsRoot 'archive.sha256'
        $hash = (Get-FileHash $archive).Hash
        if ((Test-Path $stamp) -and (Get-Content -Raw $stamp).Trim() -eq $hash) {
            Write-Host "    already unpacked in $devlibsRoot"
        } else {
            if (Test-Path $checksum) {
                $expected = ((Get-Content $checksum -Raw).Trim() -split '\s+')[0]
                if ($hash -ne $expected) { throw "$archive does not match $checksum." }
                Write-Host '    checksum ok'
            } else {
                Write-Warning "No $checksum; the archive is not checked."
            }
            if (Test-Path $devlibsRoot) { Remove-Item -Recurse -Force $devlibsRoot }
            Write-Host "    unpacking into $DevlibsDir"
            # Windows' own tar (libarchive) reads 7z.
            & "$env:SystemRoot\System32\tar.exe" -xf $archive -C $DevlibsDir
            if ($LASTEXITCODE -ne 0) { throw "Unpacking $archive failed (tar exit code $LASTEXITCODE)." }
            if (-not (Test-Path (Join-Path $devlibsRoot 'devlibs.json'))) { throw "$archive does not contain $name\devlibs.json." }
            Set-Content -Path $stamp -Value $hash -Encoding Ascii
        }
    }
    $info = Get-Content -Raw (Join-Path $devlibsRoot 'devlibs.json') | ConvertFrom-Json
    Write-Host "    $($info.name): $($info.packages.Count) packages, MSVC $($info.msvc), vcpkg $($info.vcpkg_baseline.Substring(0, 10))"
    # Devlibs fit the patch series of the commit they were built from; warn
    # when this checkout's dependencies differ from that commit's.
    if ($info.inkscape_msvc) {
        $previous = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'   # native stderr would stop the script
        & git -C $repo cat-file -e "$($info.inkscape_msvc)^{commit}" 2>$null
        $known = $LASTEXITCODE -eq 0
        $changed = @()
        if ($known) { $changed = @(& git -C $repo diff --name-only $info.inkscape_msvc -- vcpkg.json vcpkg-configuration.json ports 2>$null) }
        $ErrorActionPreference = $previous
        $short = $info.inkscape_msvc.Substring(0, 10)
        if (-not $known) {
            Write-Host "    built from inkscape_msvc $short, which this clone doesn't have (git pull to compare)"
        } elseif ($changed.Count -gt 0) {
            Write-Warning ("The devlibs were built from inkscape_msvc $short; this checkout's dependencies differ from it in " +
                "$($changed -join ', '). The build may fail: use the devlibs release that matches this checkout (-Version), or -FromSource.")
        }
    }

    # The sources of the dependencies' PDBs, at the paths the PDBs record.
    $buildtrees = Join-Path $VcpkgRoot 'buildtrees'
    $sourcesStamp = Join-Path $devlibsRoot 'pdb-sources.stamp'
    if ((Test-Path $sourcesStamp) -and (Test-Path $buildtrees)) {
        Write-Host "    dependency sources already in $buildtrees"
    } else {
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
} else {
    Write-Step "Dependencies from source with vcpkg in $VcpkgRoot"
    if (-not (Test-Path (Join-Path $VcpkgRoot 'scripts\buildsystems\vcpkg.cmake'))) {
        throw "No vcpkg at $VcpkgRoot. Use devlibs (no -FromSource), or clone https://github.com/microsoft/vcpkg there; builds from source need vcpkg in exactly that folder."
    }
    # vcpkg's own scripts are part of every package ABI: a clone at another
    # commit than the baseline builds packages that no devlibs or CI cache
    # has (they work, but differ from the tested ones).
    $baseline = ((Get-Content -Raw (Join-Path $repo 'vcpkg-configuration.json') | ConvertFrom-Json).'default-registry').baseline
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $head = (& git -C $VcpkgRoot rev-parse HEAD 2>$null | Select-Object -First 1)
    $ErrorActionPreference = $previous
    if ($head -and $head.Trim() -ne $baseline) {
        Write-Warning ("vcpkg in $VcpkgRoot is at $($head.Trim().Substring(0, 10)), not at the baseline $($baseline.Substring(0, 10)) of vcpkg-configuration.json. " +
            "The dependencies build, but differ from the tested ones and from the devlibs. To build exactly those: git -C $VcpkgRoot checkout $baseline")
    } elseif ($head) {
        Write-Host "    vcpkg at the baseline $($baseline.Substring(0, 10))"
    }
    Write-Host '    the first configure builds them (1.5 hours on 16 cores with all features)'
}

Write-Step "Inkscape in $InkscapeDir"
& (Join-Path $repo 'scripts\prepare-inkscape.ps1') -InkscapeDir $InkscapeDir

Write-Step 'CMakeUserPresets.json'
$presetArgs = @{ InkscapeDir = $InkscapeDir }
if ($devlibsRoot) { $presetArgs.Devlibs = $devlibsRoot }
if ($PSBoundParameters.ContainsKey('Features')) { $presetArgs.Features = $Features }
& (Join-Path $repo 'scripts\write-presets.ps1') @presetArgs

# The startup items "Inkscape" and "Inkview" for Visual Studio's Open Folder
# mode, among the target names in the startup item list (which also has every
# test program and the MSVC projects of adaptagrams' libavoid). The build
# tree needs no environment, so the items only name the targets. A file the
# developer has changed is kept.
$launch = Join-Path $InkscapeDir '.vs\launch.vs.json'
if (-not (Test-Path $launch)) {
    Write-Step 'Startup items (.vs\launch.vs.json)'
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
    Write-Host "    wrote $launch"
}

Write-Host ''
Write-Host 'Next: in Visual Studio, File > Open > Folder:'
Write-Host "    $InkscapeDir"
Write-Host 'pick the configure preset (msvc-debug or msvc-relwithdebinfo), select'
Write-Host '"Inkscape" as the startup item, and press F5. For a solution instead:'
Write-Host "    cmake --preset msvc-vs   (in a Developer PowerShell, in $InkscapeDir)"
Write-Host '    then open build\msvc-vs\inkscape.sln; F5 starts Inkscape.'
exit 0
