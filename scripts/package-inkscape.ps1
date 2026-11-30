<#
.SYNOPSIS
    Package a release build of Inkscape as a portable 7z archive.

.DESCRIPTION
    Installs a built Inkscape build tree (scripts\build-inkscape.ps1 -Build)
    with "cmake --install" into a fresh staging folder named "inkscape",
    leaves out the development files, and packs it as <Name>.7z with a
    <Name>.7z.sha256 next to it into -OutputDir.

    The install step makes the prefix self-contained (CMakeScripts\
    InstallVcpkg.cmake of the patch series): the dependency DLLs, the
    app-local Visual C++ runtime, GLib's helpers, the compiled GSettings
    schemas, fontconfig's configuration, and the runtime data of the
    optional features, Python included. The archive needs nothing else on
    the machine: unpack it anywhere and run bin\inkscape.exe.

    The development files that the install step also writes are left out:
    include\ (lib2geom's headers), lib\cmake, lib\pkgconfig and the import
    libraries lib\*.lib. Upstream installs lib2geom's into a component of
    their own (lib2geom_dev), which its Windows installers make optional.

    Only release builds are packaged: a Debug build needs Visual C++'s debug
    runtime, which isn't redistributable. The archive has no PDBs.

    The default name follows upstream's Windows archives,
    inkscape-<version>_<date>_<commit>-msvc-x64, with the version, commit
    and date that "inkscape --version" of the package prints. The archive
    holds the folder "inkscape", as upstream's does.

    The output of the install step goes to <LogDir>\install.log.

.PARAMETER Fast
    Compress with 7-Zip's default level (as upstream's dist-win-7z-fast)
    instead of upstream's dist-win-7z settings (-mx9 -md512m -mfb256), which
    need about 10 GB of memory.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\package-inkscape.ps1 -BuildDir C:\work\inkscape\build\msvc-relwithdebinfo
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BuildDir,
    [string]$Name,
    [string]$OutputDir,
    [string]$LogDir,
    [switch]$Fast,
    [string]$SevenZip = 'C:\Program Files\7-Zip\7z.exe'
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$BuildDir = (Resolve-Path $BuildDir).Path
if (-not $OutputDir) { $OutputDir = Join-Path $repo 'out' }
if (-not $LogDir) { $LogDir = Join-Path $repo 'logs\package-inkscape' }
if (-not (Test-Path $SevenZip)) { throw "$SevenZip not found." }

$cache = Join-Path $BuildDir 'CMakeCache.txt'
if (-not (Test-Path $cache)) { throw "$BuildDir is not a CMake build tree." }
$buildType = (Select-String -Path $cache -Pattern '^CMAKE_BUILD_TYPE:\w+=(.*)$' | Select-Object -First 1).Matches.Groups[1].Value
if ($buildType -notin 'Release', 'RelWithDebInfo', 'MinSizeRel') {
    throw "Only release builds are packaged; $BuildDir has CMAKE_BUILD_TYPE '$buildType' (msvc-vs: not supported, use msvc-relwithdebinfo)."
}

# cmake, and dumpbin for the runtime dependencies of the install step.
. (Join-Path $repo 'scripts\lib\VisualStudio.ps1')
Enter-InkscapeVsDevShell

New-Item -ItemType Directory -Force $OutputDir, $LogDir | Out-Null
# Absolute, because 7-Zip stores a folder given by a relative path with that
# path, and the archive must hold inkscape\ at its top.
$OutputDir = (Resolve-Path $OutputDir).Path
$stagingRoot = Join-Path $OutputDir 'package-staging'
$staging = Join-Path $stagingRoot 'inkscape'

# Removes the staging folder. Right after Inkscape ran from it, its DLLs can
# stay locked for a moment (a virus scanner, the exiting process): retry.
function Remove-Staging {
    for ($try = 1; Test-Path $stagingRoot; $try++) {
        try {
            Remove-Item -Recurse -Force $stagingRoot -ErrorAction Stop
        } catch {
            if ($try -ge 10) { throw }
            Start-Sleep -Seconds 3
        }
    }
}
Remove-Staging

Write-Host "==> cmake --install into $staging"
$log = Join-Path $LogDir 'install.log'
$writer = New-Object System.IO.StreamWriter($log, $false, (New-Object System.Text.UTF8Encoding($false)))
$ErrorActionPreference = 'Continue'
try {
    & cmake --install $BuildDir --prefix $staging 2>&1 | ForEach-Object { $writer.WriteLine("$_") }
    $code = $LASTEXITCODE
} finally {
    $ErrorActionPreference = 'Stop'
    $writer.Close()
}
if ($code -ne 0) { throw "cmake --install failed with exit code $code; see $log" }

# Development files.
$removed = @()
foreach ($path in @('include', 'lib\cmake', 'lib\pkgconfig')) {
    $full = Join-Path $staging $path
    if (Test-Path $full) { Remove-Item -Recurse -Force $full; $removed += "$path\" }
}
foreach ($lib in @(Get-ChildItem (Join-Path $staging 'lib') -Filter '*.lib' -File -ErrorAction SilentlyContinue)) {
    Remove-Item -Force $lib.FullName
    $removed += "lib\$($lib.Name)"
}
if ($removed.Count -gt 0) { Write-Host "    left out: $($removed -join ', ')" }

# Nothing of a debug build or of the debug runtime.
$debugFiles = @(Get-ChildItem -Recurse -File $staging | Where-Object { $_.Extension -eq '.pdb' -or $_.Name -match '^(ucrtbased|vcruntime140d|vcruntime140_1d|msvcp140d)\.dll$' })
if ($debugFiles.Count -gt 0) { throw "Debug files in the package: $(($debugFiles | Select-Object -First 5 | ForEach-Object Name) -join ', ')" }

# Version, commit and date as the package's Inkscape prints them, e.g.
# "Inkscape 1.5-dev (8d4435f6cf, 2026-11-28)".
$inkscape = Join-Path $staging 'bin\inkscape.com'
$ErrorActionPreference = 'Continue'
$versionOutput = @(& $inkscape --version 2>$null)
$ErrorActionPreference = 'Stop'
$versionPattern = '^Inkscape (\S+) \((\w+), (\d{4}-\d{2}-\d{2})[,)]'
$versionLine = "$($versionOutput | Where-Object { "$_" -match $versionPattern } | Select-Object -First 1)"
if (-not ($versionLine -match $versionPattern)) { throw "inkscape --version of the package printed no version: $($versionOutput -join ' / ')" }
$version, $commit, $date = $Matches[1], $Matches[2], $Matches[3]
Write-Host "    $versionLine"
if (-not $Name) { $Name = "inkscape-${version}_${date}_${commit}-msvc-x64" }

$archive = Join-Path $OutputDir "$Name.7z"
foreach ($old in $archive, "$archive.sha256") { if (Test-Path $old) { Remove-Item -Force $old } }
$files = @(Get-ChildItem -Recurse -File $staging)
$size = ($files | Measure-Object Length -Sum).Sum
Write-Host ('==> packing {0} ({1} files, {2:N0} MB)' -f $archive, $files.Count, ($size / 1MB))
$compression = if ($Fast) { @() } else { @('-mx9', '-md512m', '-mfb256') }
& $SevenZip a -t7z @compression -bso0 -bsp0 $archive $staging
if ($LASTEXITCODE -ne 0) { throw "7-Zip failed with exit code $LASTEXITCODE" }
$hash = (Get-FileHash -Algorithm SHA256 $archive).Hash
Set-Content -Path "$archive.sha256" -Value "$hash  $Name.7z" -Encoding Ascii
Remove-Staging

Write-Host ('{0} ({1:N0} MB)' -f $archive, ((Get-Item $archive).Length / 1MB))
Write-Host "sha256 $hash"
exit 0
