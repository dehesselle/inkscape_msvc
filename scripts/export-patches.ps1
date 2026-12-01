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
    replacing the previous series. Commits must not change submodule
    pointers, in the superproject or in a submodule; submodule changes belong
    in the submodule's series.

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

function Export-Series([string]$Dir, [string]$Base, [string]$OutDir) {
    if (Test-Path $OutDir) { Get-ChildItem $OutDir -Filter '*.patch' -File | Remove-Item }
    $count = [int](& git -C $Dir rev-list --count "$Base..HEAD")
    if ($count -eq 0) {
        if ((Test-Path $OutDir) -and -not (Get-ChildItem $OutDir)) { Remove-Item $OutDir }
        return 0
    }
    New-Item -ItemType Directory -Force $OutDir | Out-Null
    & git -C $Dir format-patch --quiet --no-signature --zero-commit --full-index -o $OutDir "$Base..HEAD"
    if ($LASTEXITCODE -ne 0) { throw "git format-patch failed in $Dir" }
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
$n = Export-Series $InkscapeDir $Commit $patchRoot
Write-Host "superproject: $n patch(es)"
Export-Submodules $InkscapeDir '' $Commit
