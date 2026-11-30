<#
.SYNOPSIS
    The choice recorded in an Inkscape checkout's CMakeUserPresets.json;
    dot-source this file.

.DESCRIPTION
    scripts\write-presets.ps1 records the dependencies (devlibs folder, or
    none for a build from source) and the selected features in the file's
    vendor section, "inkscape_msvc". Get-PresetsChoice reads them back:
    - $null: the checkout has no CMakeUserPresets.json;
    - Ours = $false: the file is the developer's own and must not be
      overwritten;
    - Recorded = $true: Devlibs ($null: from source) and Features ($null:
      the default) are what the last run chose. Files written before the
      vendor section are ours, but record nothing.
#>

function Get-PresetsChoice([string]$InkscapeDir) {
    $file = Join-Path $InkscapeDir 'CMakeUserPresets.json'
    if (-not (Test-Path $file)) { return $null }
    $json = $null
    try { $json = Get-Content -Raw $file | ConvertFrom-Json } catch { }
    if ($json -and $json.vendor -and $json.vendor.inkscape_msvc) {
        $r = $json.vendor.inkscape_msvc
        return [pscustomobject]@{ File = $file; Ours = $true; Recorded = $true; Devlibs = $r.devlibs; Features = $r.features }
    }
    $old = [bool]($json -and @($json.configurePresets | Where-Object { $_.name -eq 'msvc-base' }).Count)
    return [pscustomobject]@{ File = $file; Ours = $old; Recorded = $false; Devlibs = $null; Features = $null }
}
