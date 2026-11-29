<#
.SYNOPSIS
    Helpers for the Inkscape test scripts; dot-source this file.
#>

Add-Type -AssemblyName System.Drawing

# Runs a program with extra environment variables (a hashtable), writes its
# stdout and stderr to $Log, and returns the exit code ('timeout' if it had
# to be killed).
function Invoke-Program([string]$Exe, [string[]]$Arguments, [string]$Log, [int]$TimeoutSeconds = 120, [hashtable]$Environment = @{}) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = ($Arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    foreach ($key in $Environment.Keys) { $psi.EnvironmentVariables[$key] = $Environment[$key] }
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEndAsync()
    $err = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutSeconds * 1000)) {
        $p.Kill()
        $p.WaitForExit()
        $code = 'timeout'
    } else {
        $code = $p.ExitCode
    }
    $envText = ($Environment.Keys | ForEach-Object { "$_=$($Environment[$_]) " }) -join ''
    $text = "> $envText$Exe $($psi.Arguments)`r`nexit code: $code`r`n--- stdout`r`n$($out.Result)`r`n--- stderr`r`n$($err.Result)"
    Set-Content -Path $Log -Value $text -Encoding UTF8
    return $code
}

# Width, height, number of distinct colors (sampled on a 50x50 grid) and
# the color at a relative position of a PNG.
function Get-PngInfo([string]$Path, [double]$X = 0.5, [double]$Y = 0.5) {
    $bmp = New-Object System.Drawing.Bitmap($Path)
    try {
        $colors = @{}
        $stepX = [Math]::Max(1, [int]($bmp.Width / 50))
        $stepY = [Math]::Max(1, [int]($bmp.Height / 50))
        for ($j = 0; $j -lt $bmp.Height; $j += $stepY) {
            for ($i = 0; $i -lt $bmp.Width; $i += $stepX) {
                $colors[$bmp.GetPixel($i, $j).ToArgb()] = $true
            }
        }
        $pixel = $bmp.GetPixel([int](($bmp.Width - 1) * $X), [int](($bmp.Height - 1) * $Y))
        return @{ Width = $bmp.Width; Height = $bmp.Height; Colors = $colors.Count; Pixel = $pixel }
    } finally {
        $bmp.Dispose()
    }
}
