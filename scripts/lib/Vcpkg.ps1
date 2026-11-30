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
#>

$InkVcpkgRoot = 'C:\ink-vcpkg'

# The files that decide which dependencies a checkout of this repository
# needs; devlibs fit a checkout whose files equal those of the commit they
# were built from.
$InkDependencyInputs = @('vcpkg.json', 'vcpkg-configuration.json', 'ports')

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
