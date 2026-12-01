<#
.SYNOPSIS
    Downloading files with a checksum; dot-source this file.
#>

# Downloads $Url to $Path unless the file is there already, and checks its
# SHA-256 when $Sha256 is given: a file that is there with another hash is
# downloaded again, and a download with another hash is deleted and fails.
# The download goes to $Path.part first, so an interrupted one never counts.
# Returns $Path.
function Get-VerifiedDownload([string]$Url, [string]$Path, [string]$Sha256) {
    # Invoke-WebRequest of Windows PowerShell 5.1 is very slow with a progress
    # bar, and older .NET defaults may lack TLS 1.2.
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    if ((Test-Path $Path) -and $Sha256 -and (Get-FileHash -Algorithm SHA256 $Path).Hash -ne $Sha256.ToUpperInvariant()) {
        Remove-Item $Path   # e.g. a file of the same name from another version
    }
    if (-not (Test-Path $Path)) {
        New-Item -ItemType Directory -Force (Split-Path -Parent $Path) | Out-Null
        Write-Host "    downloading $Url"
        Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile "$Path.part"
        if ($Sha256 -and (Get-FileHash -Algorithm SHA256 "$Path.part").Hash -ne $Sha256.ToUpperInvariant()) {
            Remove-Item "$Path.part"
            throw "$Url does not match its SHA-256 $Sha256."
        }
        Move-Item -Force "$Path.part" $Path
    }
    return $Path
}
