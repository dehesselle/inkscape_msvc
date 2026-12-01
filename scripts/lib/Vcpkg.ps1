<#
.SYNOPSIS
    The fixed vcpkg root and the dependencies' sources; dot-source this file.

.DESCRIPTION
    The dependencies are built with vcpkg in C:\ink-vcpkg on every machine
    (docs/DESIGN.md, "Dependency sources"): their PDBs record the paths of
    their sources below C:\ink-vcpkg\buildtrees. The overlay triplet
    (triplets\pdb-sources.cmake) packs those files into each package as
    share\<port>\pdb-sources.tar.xz, and Install-PdbSources unpacks them
    from an installed tree to the recorded paths, where the debugger finds
    them.

    The clone itself is managed by Update-VcpkgClone (setup.ps1 for builds
    from source, scripts\provision-build-machine.ps1 on build machines).
    Enter-InkscapeBuildEnvironment gives a script's own process the
    environment for vcpkg. Dot-source Native.ps1 first, and
    VisualStudio.ps1 for Enter-InkscapeBuildEnvironment.
#>

$InkVcpkgRoot = 'C:\ink-vcpkg'
$InkVcpkgUrl = 'https://github.com/microsoft/vcpkg.git'

# vcpkg's binary cache for builds from source. The presets
# (scripts\write-presets.ps1) set it as the only binary source, so a
# developer's own VCPKG_BINARY_SOURCES is left alone: our overlay triplet is
# part of every package's ABI, so neither cache could hit in the other, and
# a writable team feed would get our packages. vcpkg's .gitignore covers
# the folder.
$InkVcpkgBinaryCache = Join-Path $InkVcpkgRoot 'archives'
$InkVcpkgBinarySources = "clear;files,$InkVcpkgBinaryCache,readwrite"

# The files that decide which dependencies a checkout of this repository
# needs; devlibs fit a checkout whose files equal those of the commit they
# were built from.
$InkDependencyInputs = @('vcpkg.json', 'vcpkg-configuration.json', 'ports')

# The environment of vcpkg for the current process (no machine-wide
# variables): our root, our binary cache as the only binary source (as in
# the presets of a build from source), and on build machines the pinned
# Build Tools as vcpkg's compiler (Get-BuildToolsVsPath; vcpkg would take
# the newest Visual Studio). A VCPKG_VISUAL_STUDIO_PATH that is already set
# stays. vcpkg's telemetry is off through vcpkg.disable-metrics in the
# clone (Update-VcpkgClone).
function Enter-InkscapeBuildEnvironment {
    $env:VCPKG_ROOT = $InkVcpkgRoot
    $env:VCPKG_BINARY_SOURCES = $InkVcpkgBinarySources
    if (-not $env:VCPKG_VISUAL_STUDIO_PATH) {
        $buildTools = Get-BuildToolsVsPath
        if ($buildTools) { $env:VCPKG_VISUAL_STUDIO_PATH = $buildTools }
    }
}

# Unpack the pdb-sources.tar.xz of every package in a triplet folder of an
# installed tree (for example <devlibs>\installed\x64-windows) into
# $InkVcpkgRoot\buildtrees. Returns the number of archives.
function Install-PdbSources([string]$TripletDir) {
    $archives = @(Get-ChildItem (Join-Path $TripletDir 'share\*\pdb-sources.tar.xz') -ErrorAction SilentlyContinue)
    if ($archives.Count -eq 0) { return 0 }
    $buildtrees = Join-Path $InkVcpkgRoot 'buildtrees'
    New-Item -ItemType Directory -Force $buildtrees | Out-Null
    # Windows' own tar (libarchive) reads xz.
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    foreach ($archive in $archives) {
        & $tar -xf $archive.FullName -C $buildtrees
        if ($LASTEXITCODE -ne 0) { throw "Unpacking $($archive.FullName) failed (tar exit code $LASTEXITCODE)." }
    }
    return $archives.Count
}

# The vcpkg baseline of this repository (vcpkg-configuration.json).
function Get-VcpkgBaseline([string]$Repo) {
    $config = Get-Content -Raw (Join-Path $Repo 'vcpkg-configuration.json') | ConvertFrom-Json
    $baseline = $config.'default-registry'.baseline
    if (-not $baseline) { throw "No default-registry.baseline in $Repo\vcpkg-configuration.json." }
    return $baseline
}

# Whether vcpkg.exe in the clone is the tool version its checkout pins
# (scripts\vcpkg-tool-metadata.txt), which bootstrap-vcpkg downloads.
function Test-VcpkgTool {
    $exe = Join-Path $InkVcpkgRoot 'vcpkg.exe'
    $metadata = Join-Path $InkVcpkgRoot 'scripts\vcpkg-tool-metadata.txt'
    if (-not ((Test-Path $exe) -and (Test-Path $metadata))) { return $false }
    $tag = Select-String -Path $metadata -Pattern '^VCPKG_TOOL_RELEASE_TAG=(\S+)' | Select-Object -First 1
    if (-not $tag) { return $false }
    $version = (Invoke-NativeQuiet $exe @('version', '--disable-metrics')).Output | Select-Object -First 1
    return [bool]("$version" -match [regex]::Escape($tag.Matches[0].Groups[1].Value))
}

# The state of the vcpkg clone: Clone (a git repository is there),
# AtBaseline (checked out at $Baseline) and Tool (its vcpkg.exe is the
# version the checkout pins).
function Get-VcpkgClone([string]$Baseline) {
    $state = [pscustomobject]@{ Clone = $false; AtBaseline = $false; Tool = $false }
    if (Test-Path (Join-Path $InkVcpkgRoot '.git')) {
        $state.Clone = $true
        $head = (Invoke-NativeQuiet git @('-C', $InkVcpkgRoot, 'rev-parse', '--verify', '--quiet', 'HEAD')).Output | Select-Object -First 1
        $state.AtBaseline = $head -eq $Baseline
        if ($state.AtBaseline) { $state.Tool = Test-VcpkgTool }
    }
    return $state
}

# Brings the clone to $Baseline: makes it a clone of vcpkg (with git init
# and fetch, since the folder may already hold the dependencies' sources,
# and git clone refuses a folder that isn't empty), checks out the baseline,
# downloads the vcpkg tool that the checkout pins, and turns off vcpkg's
# telemetry (vcpkg.disable-metrics next to vcpkg.exe). Returns what it
# changed.
function Update-VcpkgClone([string]$Baseline) {
    $root = $InkVcpkgRoot
    $changes = @()
    if (-not (Test-Path (Join-Path $root '.git'))) {
        New-Item -ItemType Directory -Force $root | Out-Null
        Invoke-Native git @('-C', $root, 'init', '--quiet') | Out-Null
        Invoke-Native git @('-C', $root, 'remote', 'add', 'origin', $InkVcpkgUrl) | Out-Null
        $changes += "made $root a clone of $InkVcpkgUrl"
    }
    $known = (Invoke-NativeQuiet git @('-C', $root, 'rev-parse', '--verify', '--quiet', "$Baseline^{commit}")).Code -eq 0
    if (-not $known) {
        Write-Host "    fetching $InkVcpkgUrl (several minutes the first time)"
        Invoke-Native git @('-C', $root, 'fetch', '--quiet', 'origin') | Out-Null
        $known = (Invoke-NativeQuiet git @('-C', $root, 'rev-parse', '--verify', '--quiet', "$Baseline^{commit}")).Code -eq 0
        if (-not $known) { Invoke-Native git @('-C', $root, 'fetch', '--quiet', 'origin', $Baseline) | Out-Null }
        $changes += 'fetched vcpkg'
    }
    $head = (Invoke-NativeQuiet git @('-C', $root, 'rev-parse', '--verify', '--quiet', 'HEAD')).Output | Select-Object -First 1
    if ($head -ne $Baseline) {
        Invoke-Native git @('-C', $root, '-c', 'advice.detachedHead=false', 'checkout', '--quiet', '--detach', $Baseline) | Out-Null
        $changes += "checked out vcpkg $Baseline"
    }
    if (-not (Test-VcpkgTool)) {
        Invoke-Native (Join-Path $root 'bootstrap-vcpkg.bat') @('-disableMetrics') | Out-Null
        if (-not (Test-VcpkgTool)) { throw "bootstrap-vcpkg.bat did not give the vcpkg tool that $root pins." }
        $changes += 'downloaded the vcpkg tool'
    }
    $noMetrics = Join-Path $root 'vcpkg.disable-metrics'
    if (-not (Test-Path $noMetrics)) {
        Set-Content -Path $noMetrics -Value '' -Encoding Ascii
        $changes += 'turned off vcpkg telemetry'
    }
    return $changes
}
