<#
.SYNOPSIS
    Running native programs from the scripts; dot-source this file.

.DESCRIPTION
    Windows PowerShell 5.1 turns a native program's stderr into error
    records, which stop a script under $ErrorActionPreference = 'Stop'. These
    functions run the program with 'Continue' and keep stdout and stderr
    apart.
#>

# Runs a program and returns its exit code, stdout lines and stderr lines;
# never throws for the program's failure.
function Invoke-NativeQuiet([string]$Exe, [string[]]$Arguments = @()) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $all = & $Exe @Arguments 2>&1
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    $out = @()
    $err = @()
    foreach ($line in @($all)) {
        if ($line -is [System.Management.Automation.ErrorRecord]) { $err += "$line" } else { $out += "$line" }
    }
    return [pscustomobject]@{ Code = $code; Output = $out; Errors = $err }
}

# Runs a program and returns its stdout lines; throws with its stderr when
# it fails.
function Invoke-Native([string]$Exe, [string[]]$Arguments = @()) {
    $r = Invoke-NativeQuiet $Exe $Arguments
    if ($r.Code -ne 0) {
        $detail = if ($r.Errors) { ":`n" + ($r.Errors -join "`n") } else { '' }
        throw "$Exe $($Arguments -join ' ') failed with exit code $($r.Code)$detail"
    }
    return $r.Output
}

# Runs a program with its output (stdout and stderr) shown and written to
# $Log; returns the exit code.
function Invoke-Logged([string]$Log, [string]$Exe, [string[]]$Arguments = @()) {
    Write-Host "$Exe $($Arguments -join ' ')"
    $writer = New-Object System.IO.StreamWriter($Log, $false, (New-Object System.Text.UTF8Encoding($false)))
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $Exe @Arguments 2>&1 | ForEach-Object { $line = "$_"; $writer.WriteLine($line); Write-Host $line }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
        $writer.Close()
    }
    return $code
}
