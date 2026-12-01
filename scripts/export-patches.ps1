<#
.SYNOPSIS
    Export the MSVC patch series from an Inkscape checkout into
    patches\inkscape (maintainer tool).

.DESCRIPTION
    The checkout (by default inkscape\ of this clone, the one setup.ps1 and
    scripts\apply-patches.ps1 make) has commits on top of the pinned
    Inkscape commit in the superproject and, where needed, in submodules.
    This script writes
    - <base>..HEAD of the superproject to patches\inkscape\*.patch
    - <recorded commit>..HEAD of each submodule, nested ones included, to
      patches\inkscape\<submodule path>\*.patch
    replacing the previous series. The superproject series has three blocks,
    in this order: portable source fixes, MSVC support in CMake, the vcpkg
    integration. Each commit names its block in a trailer of its message
    ("Patch-Block: source", "cmake" or "vcpkg"), and the file numbers of a
    block start at 0001, 1001 and 2001. The subjects are unnumbered
    ([PATCH]), so adding or removing a patch changes only the file names of
    the patches after it in its block, not their content. Commits must not
    change submodule pointers, in the superproject or in a submodule;
    submodule changes belong in the submodule's series.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\export-patches.ps1
#>
[CmdletBinding()]
param(
    [string]$InkscapeDir,
    [string]$Commit
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $InkscapeDir) { $InkscapeDir = Join-Path $repo 'inkscape' }
if (-not $Commit) { $Commit = (Get-Content -Raw (Join-Path $repo 'inkscape.commit')).Trim() }
$patchRoot = Join-Path $repo 'patches\inkscape'

# The blocks of the superproject series in their order, with the number of
# the first patch file of each.
$SeriesBlocks = [ordered]@{ source = 1; cmake = 1001; vcpkg = 2001 }

# The commits of each block as ranges (block, first file number, first and
# last commit). Every commit must name a block in its "Patch-Block:" trailer,
# and the blocks must follow each other in their order.
function Get-BlockRanges([string]$Dir, [string]$Base) {
    $names = @($SeriesBlocks.Keys)
    $ranges = @()
    $current = -1
    $lines = @(& git -C $Dir log --reverse '--format=%H %(trailers:key=Patch-Block,valueonly,separator=%x2C)' "$Base..HEAD")
    if ($LASTEXITCODE -ne 0) { throw "git log failed in $Dir" }
    foreach ($line in $lines) {
        $hash, $block = $line -split ' ', 2
        $block = "$block".Trim()
        $label = "$($hash.Substring(0, 10)) ($(& git -C $Dir log -1 --format=%s $hash))"
        $index = [array]::IndexOf($names, $block)
        if ($index -lt 0) { throw "Commit $label has no valid Patch-Block trailer ('$block'); add one of: $($names -join ', ')." }
        if ($index -lt $current) { throw "Commit $label of block $block comes after block $($names[$current]); move it to the end of its block." }
        if ($index -gt $current) {
            $ranges += [pscustomobject]@{ Block = $block; Start = $SeriesBlocks[$block]; First = $hash; Last = $hash }
            $current = $index
        } else {
            $ranges[-1].Last = $hash
        }
    }
    return $ranges
}

# Writes the series <Base>..HEAD of $Dir to $OutDir, numbered from 0001, or
# per block when $Ranges (Get-BlockRanges) are given.
function Export-Series([string]$Dir, [string]$Base, [string]$OutDir, [object[]]$Ranges) {
    if (Test-Path $OutDir) { Get-ChildItem $OutDir -Filter '*.patch' -File | Remove-Item }
    $count = [int](& git -C $Dir rev-list --count "$Base..HEAD")
    if ($count -eq 0) {
        if ((Test-Path $OutDir) -and -not (Get-ChildItem $OutDir)) { Remove-Item $OutDir }
        return 0
    }
    New-Item -ItemType Directory -Force $OutDir | Out-Null
    $format = @('format-patch', '--quiet', '--no-numbered', '--no-signature', '--zero-commit', '--full-index', '-o', $OutDir)
    if ($Ranges) {
        foreach ($range in $Ranges) {
            & git -C $Dir @format --start-number $range.Start "$($range.First)~1..$($range.Last)"
            if ($LASTEXITCODE -ne 0) { throw "git format-patch failed in $Dir (block $($range.Block))" }
        }
    } else {
        & git -C $Dir @format "$Base..HEAD"
        if ($LASTEXITCODE -ne 0) { throw "git format-patch failed in $Dir" }
    }
    return $count
}

# Commits of a series must not change submodule pointers (gitlinks have mode
# 160000 in the raw diff).
function Assert-NoGitlinkChanges([string]$Dir, [string]$Base, [string]$Label) {
    $changes = & git -C $Dir diff-tree -r $Base HEAD | Where-Object { $_ -match '^:\S*160000 ' }
    if ($changes) { throw "Commits of $Label change submodule pointers:`n$($changes -join "`n")" }
}

# The series of the submodules of $Dir (relative path $Prefix), whose series
# base is $DirBase, and of their submodules. A submodule's base is the commit
# its parent's base records (the series don't change pointers).
function Export-Submodules([string]$Dir, [string]$Prefix, [string]$DirBase) {
    if (-not (Test-Path (Join-Path $Dir '.gitmodules'))) { return }
    $paths = (& git -C $Dir config -f .gitmodules --get-regexp '^submodule\..*\.path$') |
        ForEach-Object { ($_ -split ' ', 2)[1] }
    foreach ($path in $paths) {
        $subDir = Join-Path $Dir $path
        if (-not (Test-Path (Join-Path $subDir '.git'))) { continue }
        $rel = if ($Prefix) { "$Prefix/$path" } else { $path }
        $base = ((& git -C $Dir ls-tree $DirBase -- $path) -split '\s+')[2]
        Assert-NoGitlinkChanges $subDir $base $rel
        $n = Export-Series $subDir $base (Join-Path $patchRoot $rel)
        if ($n) { Write-Host "$rel`: $n patch(es)" }
        Export-Submodules $subDir $rel $base
    }
}

Assert-NoGitlinkChanges $InkscapeDir $Commit 'the superproject'
$ranges = @(Get-BlockRanges $InkscapeDir $Commit)
$n = Export-Series $InkscapeDir $Commit $patchRoot $ranges
Write-Host "superproject: $n patch(es)"
Export-Submodules $InkscapeDir '' $Commit
