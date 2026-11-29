<#
.SYNOPSIS
    The optional Inkscape features of this repository's vcpkg manifest.

.DESCRIPTION
    Dot-source this file. Each feature in vcpkg.json lists its dependencies
    and, in "$inkscape-options", the Inkscape CMake options it switches on.
    An option of a feature that is not selected is switched off, so a
    missing feature never goes unnoticed.

    Feature lists are given as names, comma-separated strings (powershell
    -File passes "a,b" as one string), "all" (every feature, the default) or
    "core" (none).
#>

# The features of the manifest: Name, Description, Options, Ports.
function Get-ManifestFeatures([string]$Repo) {
    $manifest = Get-Content -Raw (Join-Path $Repo 'vcpkg.json') | ConvertFrom-Json
    $features = @()
    if ($manifest.features) {
        foreach ($property in $manifest.features.PSObject.Properties) {
            $ports = @($property.Value.dependencies | ForEach-Object {
                if ($_ -is [string]) { $_ } else { $_.name }
            })
            $features += [pscustomobject]@{
                Name        = $property.Name
                Description = $property.Value.description
                Options     = @($property.Value.'$inkscape-options' | Where-Object { $_ })
                Ports       = $ports
            }
        }
    }
    # Unrolled: callers collect the output with @() or iterate it.
    return $features
}

# Expands a feature selection into the list of feature names.
function Resolve-Features([string]$Repo, [string[]]$Selection) {
    $all = @((Get-ManifestFeatures $Repo) | ForEach-Object { $_.Name })
    $names = @($Selection | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if ($names.Count -eq 0 -or $names -contains 'all') { return ,$all }
    if ($names -contains 'core') {
        if ($names.Count -gt 1) { throw "Feature 'core' (no features) can't be combined with others." }
        return ,@()
    }
    foreach ($name in $names) {
        if ($all -notcontains $name) { throw "Unknown feature '$name'; the manifest has: $($all -join ', ')." }
    }
    # Manifest order, without duplicates.
    return ,@($all | Where-Object { $names -contains $_ })
}

# The features whose dependencies are all installed in an installed tree
# (vcpkg_installed or a devlibs "installed" folder).
function Get-InstalledFeatures([string]$Repo, [string]$InstalledDir, [string]$Triplet = 'x64-windows') {
    $info = Join-Path $InstalledDir 'vcpkg\info'
    $installed = @()
    if (Test-Path $info) {
        $installed = @(Get-ChildItem $info -Filter '*.list' | ForEach-Object {
            # <port>_<version>_<triplet>.list
            $parts = $_.BaseName -split '_'
            if ($parts[-1] -eq $Triplet) { $parts[0] }
        })
    }
    return ,@((Get-ManifestFeatures $Repo) | Where-Object {
        $f = $_
        @($f.Ports | Where-Object { $installed -notcontains $_ }).Count -eq 0
    } | ForEach-Object { $_.Name })
}

# The CMake cache variables for a feature selection: every option of a
# selected feature ON, every option of the other features OFF.
function Get-FeatureOptions([string]$Repo, [string[]]$Features) {
    $options = [ordered]@{}
    foreach ($f in @(Get-ManifestFeatures $Repo)) {
        foreach ($o in $f.Options) {
            if ($Features -contains $f.Name) { $options[$o] = 'ON' }
            elseif (-not $options.Contains($o)) { $options[$o] = 'OFF' }
        }
    }
    return $options
}
