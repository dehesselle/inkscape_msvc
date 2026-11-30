<#
.SYNOPSIS
    Prepare an Inkscape checkout: upstream at the pinned commit plus this
    repository's MSVC patch series, on branch "msvc".

.DESCRIPTION
    - Clones Inkscape (partial clone) if -InkscapeDir does not exist yet.
    - Superproject: applies patches\inkscape\*.patch onto the commit in
      inkscape.commit.
    - Submodules: initializes them, then applies
      patches\inkscape\<submodule path>\*.patch onto the commit the
      superproject records for that submodule. Nested submodules the same
      way, with their full path (share\extensions\other\inkman), onto the
      commit that their parent's prepared commit records.

    Each series is applied with "git am" in a temporary worktree, with fixed
    committer data, so the same patches always give the same commit. The
    checkout then moves to that commit, which only rewrites files that differ:
    an unchanged series leaves the tree (and the timestamps a build depends
    on) alone.

    When a developer has a branch of their own checked out (in the
    superproject or a submodule), only branch "msvc" moves; their branch and
    working tree stay as they are, and the script prints how to rebase the
    branch onto the new series.

    Patches never change submodule pointers, in the superproject or in a
    submodule; submodule changes live in their own series.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\prepare-inkscape.ps1 -InkscapeDir C:\work\inkscape
#>
[CmdletBinding()]
param(
    [string]$InkscapeDir,
    [string]$Commit,
    [string]$Remote = 'https://gitlab.com/inkscape/inkscape.git',
    [string]$Branch = 'msvc'
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $repo 'scripts\lib\Native.ps1')
if (-not $InkscapeDir) { $InkscapeDir = Join-Path $repo 'inkscape' }
if (-not $Commit) { $Commit = (Get-Content -Raw (Join-Path $repo 'inkscape.commit')).Trim() }
$patchRoot = Join-Path $repo 'patches\inkscape'

function Invoke-Git {
    param([Parameter(Mandatory)][string]$Dir, [Parameter(ValueFromRemainingArguments)][string[]]$GitArgs)
    $out = & git -C $Dir @GitArgs
    if ($LASTEXITCODE -ne 0) { throw "git -C $Dir $($GitArgs -join ' ') failed with exit code $LASTEXITCODE" }
    return $out
}

# Runs git and returns its first stdout line, ignoring failures and stderr.
function Invoke-GitQuiet {
    param([Parameter(Mandatory)][string]$Dir, [Parameter(ValueFromRemainingArguments)][string[]]$GitArgs)
    return (Invoke-NativeQuiet 'git' (@('-C', $Dir) + $GitArgs)).Output | Select-Object -First 1
}

# Apply a patch series onto $Base in a temporary worktree; return the commit.
function Get-SeriesCommit([string]$Dir, [string]$Base, [string[]]$Patches) {
    if (-not $Patches) { return $Base }
    $wt = Join-Path $env:TEMP ('inkscape-am-' + [guid]::NewGuid().ToString('N'))
    Invoke-Git $Dir worktree add --detach --quiet $wt $Base | Out-Null
    try {
        # Fixed committer data: the same series gives the same commit id. The
        # date is that of the base commit, which Inkscape shows in its version
        # string.
        # --keep-cr: some upstream files are committed with CRLF line endings,
        # and "git am" would otherwise strip the CR from the patch lines.
        $env:GIT_COMMITTER_NAME = 'inkscape_msvc'
        $env:GIT_COMMITTER_EMAIL = 'inkscape_msvc@invalid'
        $env:GIT_COMMITTER_DATE = (Invoke-Git $Dir show -s --format=%cI $Base)
        & git -C $wt -c core.autocrlf=false am --quiet --keep-cr @Patches
        if ($LASTEXITCODE -ne 0) {
            # git am --quiet names only the file; the patches before the
            # failing one are committed.
            $applied = [int](Invoke-Git $wt rev-list --count "$Base..HEAD")
            $failed = Split-Path -Leaf $Patches[$applied]
            Invoke-GitQuiet $wt am --abort | Out-Null
            throw "Patch $failed of the series for $Dir does not apply onto $Base."
        }
        return (Invoke-Git $wt rev-parse HEAD)
    } finally {
        Remove-Item env:GIT_COMMITTER_NAME, env:GIT_COMMITTER_EMAIL, env:GIT_COMMITTER_DATE -ErrorAction SilentlyContinue
        Invoke-GitQuiet $Dir worktree remove --force $wt | Out-Null
        if (Test-Path $wt) { Remove-Item -Recurse -Force $wt }
        Invoke-GitQuiet $Dir worktree prune | Out-Null
    }
}

# Puts branch $Branch of $Dir at $Target and checks it out, unless the
# developer has another branch checked out ($Fresh: a clone made just now,
# whose default branch nobody works on yet): then only $Branch moves.
function Set-Target([string]$Dir, [string]$Target, [string]$Label, [switch]$Fresh) {
    $short = $Target.Substring(0, 10)
    $current = Invoke-GitQuiet $Dir symbolic-ref --quiet --short HEAD
    if ($current -and $current -ne $Branch -and -not $Fresh) {
        $old = Invoke-GitQuiet $Dir rev-parse --verify --quiet "refs/heads/$Branch"
        if ($old -eq $Target) { Write-Host "    $Label`: $Branch up to date; $current stays checked out"; return }
        Invoke-Git $Dir branch --force $Branch $Target | Out-Null
        Write-Host "    $Label`: $Branch now at $short; $current stays checked out"
        if ($old) {
            Write-Host "      to move $current onto the new series: git -C $Dir rebase --onto $Branch $($old.Substring(0, 10)) $current"
        } else {
            Write-Host "      to switch to it: git -C $Dir checkout $Branch"
        }
        return
    }
    $head = Invoke-GitQuiet $Dir rev-parse --verify --quiet HEAD
    if ($head -eq $Target -and $current -eq $Branch) { Write-Host "    $Label`: up to date"; return }
    Invoke-Git $Dir -c advice.detachedHead=false checkout --quiet -B $Branch $Target | Out-Null
    Write-Host "    $Label`: now at $short"
}

function Get-Patches([string]$Dir) {
    if (-not (Test-Path $Dir)) { return @() }
    return @(Get-ChildItem -Path $Dir -Filter '*.patch' -File | Sort-Object Name | ForEach-Object { $_.FullName })
}

Write-Host "==> Inkscape at $Commit in $InkscapeDir"
$fresh = -not (Test-Path (Join-Path $InkscapeDir '.git'))
if ($fresh) {
    # LF line endings as upstream, whatever core.autocrlf says (Git for Windows
    # sets it to true), so that the patch series applies byte-exactly.
    & git -c core.autocrlf=false clone --filter=blob:none --no-checkout $Remote $InkscapeDir
    if ($LASTEXITCODE -ne 0) { throw "git clone $Remote failed" }
}
if (-not (& git -C $InkscapeDir rev-parse --verify --quiet "$Commit^{commit}")) {
    Invoke-Git $InkscapeDir fetch --quiet origin | Out-Null
}
Invoke-Git $InkscapeDir config core.longpaths true | Out-Null
Invoke-Git $InkscapeDir config core.autocrlf false | Out-Null

$superPatches = Get-Patches $patchRoot
Write-Host "==> Superproject: $($superPatches.Count) patch(es)"
$target = Get-SeriesCommit $InkscapeDir $Commit $superPatches
Set-Target $InkscapeDir $target 'superproject' -Fresh:$fresh

# The submodules of $Dir (relative path $Prefix below the checkout), whose
# own prepared commit is $DirTarget; then their submodules, and so on. Each
# one starts at the commit that its parent's prepared commit records.
function Set-Submodules([string]$Dir, [string]$Prefix, [string]$DirTarget) {
    if (-not (Test-Path (Join-Path $Dir '.gitmodules'))) { return }
    $paths = (Invoke-Git $Dir config -f .gitmodules --get-regexp '^submodule\..*\.path$') |
        ForEach-Object { ($_ -split ' ', 2)[1] }
    foreach ($path in $paths) {
        $subDir = Join-Path $Dir $path
        $rel = if ($Prefix) { "$Prefix/$path" } else { $path }
        if (-not (Test-Path (Join-Path $subDir '.git'))) {
            # The superproject's core.longpaths doesn't reach a submodule's
            # clone (share/extensions has test files with long names).
            Invoke-Git $Dir -c core.autocrlf=false -c core.longpaths=true submodule update --init --filter=blob:none -- $path | Out-Null
            Invoke-Git $subDir config core.autocrlf false | Out-Null
            Invoke-Git $subDir config core.longpaths true | Out-Null
        }
        $base = ((Invoke-Git $Dir ls-tree $DirTarget -- $path) -split '\s+')[2]
        $patches = Get-Patches (Join-Path $patchRoot $rel)
        $subTarget = Get-SeriesCommit $subDir $base $patches
        Set-Target $subDir $subTarget "$rel ($($patches.Count) patch(es))"
        Set-Submodules $subDir $rel $subTarget
    }
}

Write-Host '==> Submodules'
Set-Submodules $InkscapeDir '' $target

# Generated developer files never belong to the tracked tree.
$exclude = Join-Path $InkscapeDir '.git\info\exclude'
$existing = if (Test-Path $exclude) { Get-Content $exclude } else { @() }
foreach ($pattern in '/CMakeUserPresets.json', '/.vs/', '/build/') {
    if ($existing -notcontains $pattern) { Add-Content -Path $exclude -Value $pattern }
}
Write-Host "Inkscape prepared in $InkscapeDir"
