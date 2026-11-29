<#
.SYNOPSIS
    Write a large SVG for tests\run-inkscape-benchmark.ps1: many complex paths,
    blur filters, clip paths and gradients. The same seed gives the same file.
#>
param(
    [Parameter(Mandatory)][string]$Path,
    [int]$Groups = 60,
    [int]$PathsPerGroup = 50,
    [int]$Seed = 42
)
$ErrorActionPreference = 'Stop'
$rng = New-Object System.Random($Seed)
$inv = [Globalization.CultureInfo]::InvariantCulture
function Get-Rand([double]$lo, [double]$hi) { return $lo + $rng.NextDouble() * ($hi - $lo) }
function Format-Num([double]$v) { return $v.ToString('0.##', $inv) }
function Color { return '#{0:x2}{1:x2}{2:x2}' -f $rng.Next(256), $rng.Next(256), $rng.Next(256) }

# A closed blob of cubic Bezier segments around (cx, cy).
function Blob([double]$cx, [double]$cy, [double]$r, [int]$n) {
    $pts = for ($i = 0; $i -lt $n; $i++) {
        $a = 2 * [Math]::PI * $i / $n
        $rr = $r * (Get-Rand 0.5 1.3)
        , @(($cx + $rr * [Math]::Cos($a)), ($cy + $rr * [Math]::Sin($a)))
    }
    $d = New-Object System.Text.StringBuilder
    [void]$d.Append("M$(Format-Num $pts[0][0]),$(Format-Num $pts[0][1])")
    for ($i = 0; $i -lt $n; $i++) {
        $p = $pts[$i]; $q = $pts[($i + 1) % $n]
        [void]$d.Append(" C$(Format-Num ($p[0] + (Get-Rand -0.6 0.6) * $r)),$(Format-Num ($p[1] + (Get-Rand -0.6 0.6) * $r)) $(Format-Num ($q[0] + (Get-Rand -0.6 0.6) * $r)),$(Format-Num ($q[1] + (Get-Rand -0.6 0.6) * $r)) $(Format-Num $q[0]),$(Format-Num $q[1])")
    }
    [void]$d.Append(' Z')
    return $d.ToString()
}

$w = 2400; $h = 1600
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('<?xml version="1.0" encoding="UTF-8"?>')
[void]$sb.AppendLine("<svg xmlns=""http://www.w3.org/2000/svg"" width=""$w"" height=""$h"" viewBox=""0 0 $w $h"">")
[void]$sb.AppendLine('<defs>')
for ($g = 0; $g -lt $Groups; $g++) {
    [void]$sb.AppendLine("<linearGradient id=""lg$g"" x1=""0"" y1=""0"" x2=""1"" y2=""1""><stop offset=""0"" stop-color=""$(Color)""/><stop offset=""1"" stop-color=""$(Color)"" stop-opacity=""0.6""/></linearGradient>")
    [void]$sb.AppendLine("<radialGradient id=""rg$g""><stop offset=""0"" stop-color=""$(Color)""/><stop offset=""1"" stop-color=""$(Color)"" stop-opacity=""0.2""/></radialGradient>")
    if ($g % 2 -eq 0) {
        [void]$sb.AppendLine("<filter id=""f$g"" x=""-20%"" y=""-20%"" width=""140%"" height=""140%""><feGaussianBlur stdDeviation=""$(Format-Num (Get-Rand 1.5 6))""/></filter>")
    }
    if ($g % 3 -eq 0) {
        $cx = Get-Rand 200 ($w - 200); $cy = Get-Rand 200 ($h - 200)
        [void]$sb.AppendLine("<clipPath id=""c$g""><path d=""$(Blob $cx $cy (Get-Rand 250 450) 12)""/></clipPath>")
    }
}
[void]$sb.AppendLine('</defs>')
[void]$sb.AppendLine("<rect width=""$w"" height=""$h"" fill=""#f4f1ea""/>")
for ($g = 0; $g -lt $Groups; $g++) {
    $attrs = ''
    if ($g % 2 -eq 0) { $attrs += " filter=""url(#f$g)""" }
    if ($g % 3 -eq 0) { $attrs += " clip-path=""url(#c$g)""" }
    [void]$sb.AppendLine("<g id=""g$g""$attrs opacity=""$(Format-Num (Get-Rand 0.6 1))"">")
    $gx = Get-Rand 150 ($w - 150); $gy = Get-Rand 150 ($h - 150)
    for ($i = 0; $i -lt $PathsPerGroup; $i++) {
        $fill = switch ($rng.Next(3)) { 0 { "url(#lg$g)" } 1 { "url(#rg$g)" } default { Color } }
        $d = Blob ($gx + (Get-Rand -350 350)) ($gy + (Get-Rand -350 350)) (Get-Rand 15 90) ($rng.Next(6, 16))
        [void]$sb.AppendLine("<path d=""$d"" fill=""$fill"" fill-opacity=""$(Format-Num (Get-Rand 0.4 0.95))"" stroke=""$(Color)"" stroke-width=""$(Format-Num (Get-Rand 0.5 4))""/>")
    }
    [void]$sb.AppendLine('</g>')
}
[void]$sb.AppendLine('</svg>')
[IO.File]::WriteAllText($Path, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
