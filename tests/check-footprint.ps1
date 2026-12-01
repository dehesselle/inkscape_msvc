<#
.SYNOPSIS
    Check that setting up and building changed nothing outside this clone
    and C:\ink-vcpkg (docs\DESIGN.md, principle 14).

.DESCRIPTION
    -Save writes a snapshot of the places where a setup or a build could
    leave traces outside the two folders; -Compare takes a new one and
    reports every difference to the saved snapshot outside the allowed
    folders, with exit code 1.

    The snapshot holds:
    - the entries at the top of every fixed drive, the user profile,
      %LOCALAPPDATA%, %APPDATA% and %TEMP%;
    - every file in vcpkg's user folders (%LOCALAPPDATA%\vcpkg,
      %APPDATA%\vcpkg, %TEMP%\vcpkg), where vcpkg keeps its default binary
      cache, registries and telemetry state;
    - the user and machine environment variables;
    - the keys at the top of HKCU\Software and HKLM\SOFTWARE, and the
      installed programs (the Uninstall keys).

    Allowed are this clone, C:\ink-vcpkg and the folders in -Allow (for
    example an Inkscape checkout outside the clone).

    -Ignore names entries of the snapshot that something other than the
    setup or the build changes (for example a program of the machine that
    creates its user folders by itself): an entry is ignored when it equals
    one of them or lies below it ('path|C:\x' covers 'path|C:\x\y'). Ignored
    changes are listed but don't fail the check.

    Inkscape itself writes %APPDATA%\inkscape and a fontconfig cache when it
    runs (docs\MANUAL.md), so the comparison belongs before running it.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tests\check-footprint.ps1 -Save $env:TEMP\footprint.json

.EXAMPLE
    & tests\check-footprint.ps1 -Compare $env:TEMP\footprint.json -Allow C:\ci\inkscape, C:\ccache

.EXAMPLE
    & tests\check-footprint.ps1 -Compare $env:TEMP\footprint.json -Ignore "path|$env:APPDATA\Mozilla", 'reg|HKEY_CURRENT_USER\Software\Mozilla'
#>
[CmdletBinding(DefaultParameterSetName = 'Save')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Save')][string]$Save,
    [Parameter(Mandatory, ParameterSetName = 'Compare')][string]$Compare,
    [Parameter(ParameterSetName = 'Compare')][string[]]$Allow = @(),
    [Parameter(ParameterSetName = 'Compare')][string[]]$Ignore = @()
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $repo 'scripts\lib\Vcpkg.ps1')

function Get-Footprint {
    $items = New-Object System.Collections.Generic.List[string]
    $drives = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object { $_.RootDirectory.FullName })
    $tops = @($drives) + @($env:USERPROFILE, $env:LOCALAPPDATA, $env:APPDATA, $env:TEMP) | Where-Object { $_ } | Select-Object -Unique
    foreach ($dir in $tops) {
        Get-ChildItem -Force -LiteralPath $dir -ErrorAction SilentlyContinue | ForEach-Object { $items.Add("path|$($_.FullName)") }
    }
    foreach ($dir in @((Join-Path $env:LOCALAPPDATA 'vcpkg'), (Join-Path $env:APPDATA 'vcpkg'), (Join-Path $env:TEMP 'vcpkg'))) {
        if (Test-Path $dir) {
            Get-ChildItem -Force -Recurse -File -LiteralPath $dir -ErrorAction SilentlyContinue |
                ForEach-Object { $items.Add("file|$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.ToString('o'))") }
        }
    }
    foreach ($scope in 'User', 'Machine') {
        $vars = [Environment]::GetEnvironmentVariables($scope)
        foreach ($name in $vars.Keys) { $items.Add("env|$scope|$name=$($vars[$name])") }
    }
    $keys = @('HKCU:\Software', 'HKLM:\SOFTWARE',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')
    foreach ($key in $keys) {
        Get-ChildItem $key -ErrorAction SilentlyContinue | ForEach-Object { $items.Add("reg|$($_.Name)") }
    }
    return @($items | Sort-Object -Unique)
}

if ($Save) {
    $snapshot = Get-Footprint
    ConvertTo-Json -InputObject $snapshot | Set-Content -Path $Save -Encoding UTF8
    Write-Host "footprint: $($snapshot.Count) entries -> $Save"
    exit 0
}

# Windows PowerShell 5.1 passes a JSON array on as one object.
$before = [Collections.Generic.HashSet[string]]::new([string[]]@(Get-Content -Raw $Compare | ConvertFrom-Json | ForEach-Object { $_ }))
$afterList = Get-Footprint
$after = [Collections.Generic.HashSet[string]]::new([string[]]$afterList)
$allowed = @($repo, $InkVcpkgRoot) + $Allow | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') }

function Test-Allowed([string]$Entry) {
    if ($Entry -notmatch '^path\|(.+)$') { return $false }
    $path = $Matches[1]
    foreach ($a in $allowed) {
        if ($path -eq $a -or $path.StartsWith($a + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Test-Ignored([string]$Entry) {
    foreach ($i in $Ignore) {
        if ($Entry -eq $i -or $Entry.StartsWith($i + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

$added = @($afterList | Where-Object { -not $before.Contains($_) -and -not (Test-Allowed $_) })
$removed = @($before | Sort-Object | Where-Object { -not $after.Contains($_) -and -not (Test-Allowed $_) })
Write-Host "footprint: $($after.Count) entries; allowed: $($allowed -join ', ')"
if ($Ignore) { Write-Host "ignored: $($Ignore -join ', ')" }
foreach ($e in $added) { if (Test-Ignored $e) { Write-Host "  ignored + $e" } }
foreach ($e in $removed) { if (Test-Ignored $e) { Write-Host "  ignored - $e" } }
$added = @($added | Where-Object { -not (Test-Ignored $_) })
$removed = @($removed | Where-Object { -not (Test-Ignored $_) })
if (-not ($added.Count + $removed.Count)) {
    Write-Host 'nothing changed outside the allowed folders'
    exit 0
}
foreach ($e in $added) { Write-Host "  + $e" }
foreach ($e in $removed) { Write-Host "  - $e" }
Write-Host "$($added.Count + $removed.Count) change(s) outside the allowed folders"
exit 1
