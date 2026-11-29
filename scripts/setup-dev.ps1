<#
.SYNOPSIS
    Set up an Inkscape checkout for Visual Studio: the patched source, the
    dependencies and CMakeUserPresets.json.

.DESCRIPTION
    1. Checks the prerequisites: Git, Python 3, and Visual Studio 2022 or
       2026 with the C++ desktop tools and CMake.
    2. With -Devlibs: unpacks a devlibs archive (scripts\export-devlibs.ps1)
       into -DevlibsDir, after checking it against its .sha256 file. -Devlibs
       is a .7z file, an https URL of one, or an unpacked devlibs folder.
       Without -Devlibs, the dependencies are built from source by the vcpkg
       clone in -VcpkgRoot on the first configure (about an hour).
    3. Prepares the Inkscape checkout (scripts\prepare-inkscape.ps1): the
       pinned commit with the MSVC patch series, on branch msvc.
    4. Writes CMakeUserPresets.json (scripts\write-presets.ps1). -Features
       selects the optional features (vcpkg.json): by default every feature
       when building from source, and the devlibs' features with -Devlibs.

    Then open the checkout in Visual Studio (File > Open > Folder), pick a
    preset (msvc-debug, msvc-relwithdebinfo, or msvc-vs for a solution),
    select inkscape.exe as the startup item and press F5. Inkscape runs from
    the build tree, which has the layout of an install prefix.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\setup-dev.ps1 -Devlibs C:\Downloads\inkscape-devlibs-msvc-x64-core-20261129.7z

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\setup-dev.ps1 -InkscapeDir D:\src\inkscape
#>
[CmdletBinding()]
param(
    [string]$InkscapeDir,
    [string]$Devlibs,
    [string]$DevlibsDir,
    [string]$VcpkgRoot = $(if ($env:VCPKG_ROOT) { $env:VCPKG_ROOT } else { 'C:\vcpkg' }),
    [string[]]$Features
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is slow with a progress bar
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $InkscapeDir) { $InkscapeDir = Join-Path (Split-Path -Parent $repo) 'inkscape' }
if (-not $DevlibsDir) { $DevlibsDir = Join-Path $repo 'devlibs' }

function Write-Step([string]$Message) { Write-Host "==> $Message" }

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
} else {
    Write-Step "Dependencies from source with vcpkg in $VcpkgRoot"
    if (-not (Test-Path (Join-Path $VcpkgRoot 'scripts\buildsystems\vcpkg.cmake'))) {
        throw "No vcpkg at $VcpkgRoot. Pass -Devlibs, or clone https://github.com/microsoft/vcpkg there (or pass -VcpkgRoot)."
    }
    Write-Host '    the first configure builds them (about an hour)'
}

Write-Step "Inkscape in $InkscapeDir"
& (Join-Path $repo 'scripts\prepare-inkscape.ps1') -InkscapeDir $InkscapeDir

Write-Step 'CMakeUserPresets.json'
$presetArgs = @{ InkscapeDir = $InkscapeDir; VcpkgRoot = $VcpkgRoot }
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
