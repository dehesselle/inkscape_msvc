<#
.SYNOPSIS
    Export the MSVC patch series from an Inkscape working copy into
    patches\inkscape (maintainer tool).

.DESCRIPTION
    The working copy has commits on top of the pinned Inkscape commit in the
    superproject and, where needed, in submodules. This script writes
    - <base>..HEAD of the superproject to patches\inkscape\*.patch
    - <recorded commit>..HEAD of each submodule to
      patches\inkscape\<submodule path>\*.patch
    replacing the previous series. Superproject commits must not change
    submodule pointers; submodule changes belong in the submodule's series.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\export-patches.ps1 -InkscapeDir work\inkscape
#>
[CmdletBinding()]
param(
    [string]$InkscapeDir,
    [string]$Commit
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $InkscapeDir) { $InkscapeDir = Join-Path $repo 'work\inkscape' }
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

# Gitlinks have mode 160000 in the raw diff.
$submoduleChanges = & git -C $InkscapeDir diff-tree -r $Commit HEAD | Where-Object { $_ -match '^:\S*160000 ' }
if ($submoduleChanges) { throw "Superproject commits change submodule pointers:`n$($submoduleChanges -join "`n")" }

$n = Export-Series $InkscapeDir $Commit $patchRoot
Write-Host "superproject: $n patch(es)"

$paths = (& git -C $InkscapeDir config -f .gitmodules --get-regexp '^submodule\..*\.path$') |
    ForEach-Object { ($_ -split ' ', 2)[1] }
foreach ($path in $paths) {
    $subDir = Join-Path $InkscapeDir $path
    if (-not (Test-Path (Join-Path $subDir '.git'))) { continue }
    $base = ((& git -C $InkscapeDir ls-tree $Commit -- $path) -split '\s+')[2]
    $n = Export-Series $subDir $base (Join-Path $patchRoot $path)
    if ($n) { Write-Host "$path`: $n patch(es)" }
}
