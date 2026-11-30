<#
.SYNOPSIS
    Check the optional features of an installed Inkscape, or one in its build
    tree, from the command line.

.DESCRIPTION
    Runs inkscape.com from <Prefix>\bin with the environment of the caller,
    like tests\run-inkscape-smoke.ps1, and checks each feature in -Features
    (scripts\lib\Features.ps1; default every feature of the manifest):

      pdf             tests\inkscape-smoke\shapes.svg to PDF with cairo and
                      with CapyPDF, and both PDFs back to PNG (poppler);
                      the Japanese text of tests\inkscape-features\
                      cjk-cmap.pdf imports (poppler-data)
      raster          GraphicsMagick's Negate on an embedded red image gives
                      cyan; needs a window, so from session 0 (SSH) it runs
                      through scripts\gui-smoke.ps1 in the interactive session
      gtksourceview   GtkSourceView's DLL is in the prefix (its language
                      definitions and styles are resources in it)
      spelling        libspelling's DLL is in the prefix, and enchant from the
                      prefix finds the winspell provider and checks words in
                      en_US (tests\inkscape-features\check-enchant.ps1)
      pixbuf-loaders  tests\inkscape-features\*.webp, *.jxl, *.heic and *.avif import
                      (gdk-pixbuf loaders) with their size and colors
      nls             --help in German (LANGUAGE=de)
      python          the prefix's Python imports the extensions' packages,
                      pycairo and PyGObject with GTK 4's typelibs
                      (tests\inkscape-features\check-python.py); Inkscape
                      runs a Python output extension (scour) and a Python
                      effect (Negative, from --actions)

    Output goes to <OutDir>\<check>.log and the PNGs and PDFs next to it.
    librevenge has no check here. Inkscape's ctest suite covers it
    (cli_import_*) and more of the other features in a build tree
    (tests\run-inkscape-ctest.ps1).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-inkscape-features.ps1 -Prefix C:\work\inkscape\build\msvc-relwithdebinfo
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Prefix,
    [string[]]$Features = @('all'),
    [string]$OutDir,
    [int]$TimeoutSeconds = 120
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $repo 'scripts\lib\Features.ps1')
. (Join-Path $repo 'tests\InkscapeTest.ps1')
$Features = Resolve-Features $repo $Features
$Prefix = (Resolve-Path $Prefix).Path
if (-not $OutDir) {
    $label = if ($Prefix -match '\\build\\(.+)$') { $Matches[1] -replace '\\', '-' } else { Split-Path -Leaf $Prefix }
    $OutDir = Join-Path $repo ('logs\inkscape-features\' + $label)
}
New-Item -ItemType Directory -Force $OutDir | Out-Null
$inkscape = Join-Path $Prefix 'bin\inkscape.com'
if (-not (Test-Path $inkscape)) { throw "$inkscape not found" }
$samples = Join-Path $repo 'tests\inkscape-features'

$script:failed = @()
function Write-Result([string]$Check, [bool]$Ok, [string]$Detail) {
    if ($Ok) { Write-Host "ok: $Check $Detail" }
    else { Write-Host "FAILED: $Check $Detail"; $script:failed += $Check }
}

# Converts $In with Inkscape (extra arguments in $Arguments) to $Out, and
# checks that it exists. Returns $true on success.
function Convert-File([string]$Check, [string]$In, [string]$Out, [string[]]$Arguments = @(), [hashtable]$Environment = @{}) {
    if (Test-Path $Out) { Remove-Item $Out }
    $log = Join-Path $OutDir "$Check.log"
    $code = Invoke-Program $inkscape (@($In, "--export-filename=$Out") + $Arguments) $log $TimeoutSeconds $Environment
    if ($code -ne 0 -or -not (Test-Path $Out)) {
        Write-Result $Check $false "(exit code $code), see $log"
        return $false
    }
    return $true
}

# A PNG of the given size (0: any) with more than one color.
function Test-Png([string]$Check, [string]$Png, [int]$Width = 0, [int]$Height = 0) {
    $info = Get-PngInfo $Png
    $ok = ($Width -eq 0 -or $info.Width -eq $Width) -and ($Height -eq 0 -or $info.Height -eq $Height) -and $info.Colors -gt 1
    Write-Result $Check $ok ("{0}x{1}, {2} colors sampled" -f $info.Width, $info.Height, $info.Colors)
}

if ($Features -contains 'pdf') {
    Write-Host '--> pdf'
    $svg = Join-Path $repo 'tests\inkscape-smoke\shapes.svg'
    # With CapyPDF built in, it is the default PDF export; name both.
    foreach ($exporter in @(@{ Name = 'cairo'; Args = @('--export-extension=org.inkscape.output.pdf.cairorenderer') },
                            @{ Name = 'capypdf'; Args = @('--export-extension=org.inkscape.output.pdf.capypdf') })) {
        $pdf = Join-Path $OutDir "pdf-$($exporter.Name).pdf"
        if (Convert-File "pdf-export-$($exporter.Name)" $svg $pdf $exporter.Args) {
            Write-Result "pdf-export-$($exporter.Name)" $true ("{0} bytes" -f (Get-Item $pdf).Length)
            $png = Join-Path $OutDir "pdf-$($exporter.Name).png"
            if (Convert-File "pdf-import-$($exporter.Name)" $pdf $png @('--export-type=png')) {
                Test-Png "pdf-import-$($exporter.Name)" $png
            }
        }
    }
    # Japanese text in a font that the PDF doesn't embed, encoded with a
    # predefined CMap (UniJIS-UCS2-H): poppler reads it only with the CMap and
    # the Adobe-Japan1 cidToUnicode file of poppler-data. "keep" leaves it as
    # text instead of drawing it.
    $cjkSvg = Join-Path $OutDir 'pdf-cjk.svg'
    if (Convert-File 'pdf-import-cjk' (Join-Path $samples 'cjk-cmap.pdf') $cjkSvg @('--pdf-font-strategy=keep', '--export-plain-svg')) {
        $content = [IO.File]::ReadAllText($cjkSvg, [Text.Encoding]::UTF8)
        $found = @(0x65E5, 0x672C, 0x8A9E | Where-Object { $content.Contains([string][char]$_) }).Count
        Write-Result 'pdf-import-cjk' ($found -eq 3) "$found of 3 characters of the text"
    }
}

if ($Features -contains 'raster') {
    Write-Host '--> raster'
    # A 16x16 red PNG, embedded, negated by GraphicsMagick: cyan.
    $red = New-Object System.Drawing.Bitmap 16, 16
    $g = [System.Drawing.Graphics]::FromImage($red)
    $g.Clear([System.Drawing.Color]::FromArgb(255, 255, 0, 0))
    $g.Dispose()
    $stream = New-Object System.IO.MemoryStream
    $red.Save($stream, [System.Drawing.Imaging.ImageFormat]::Png)
    $red.Dispose()
    $data = [Convert]::ToBase64String($stream.ToArray())
    $svg = Join-Path $OutDir 'raster.svg'
    Set-Content -Path $svg -Encoding Ascii -Value @"
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="16" height="16" viewBox="0 0 16 16">
  <image id="image" x="0" y="0" width="16" height="16" xlink:href="data:image/png;base64,$data"/>
</svg>
"@
    $png = Join-Path $OutDir 'raster.png'
    if (Test-Path $png) { Remove-Item $png }
    # The raster effects work on the selection of a window, so Inkscape runs
    # with one (--with-gui --batch-process). Session 0 (SSH) has no desktop:
    # there it runs in the interactive session through scripts\gui-smoke.ps1.
    $inkArgs = @($svg, '--with-gui', '--batch-process',
                 "--actions=select-by-id:image;org.inkscape.effect.bitmap.negate.noprefs;export-filename:$png;export-do")
    $log = Join-Path $OutDir 'raster-negate.log'
    if ((Get-Process -Id $PID).SessionId -eq 0) {
        & (Join-Path $repo 'scripts\gui-smoke.ps1') -Exe (Join-Path $Prefix 'bin\inkscape.exe') -Arguments $inkArgs `
            -WaitSeconds 20 -ExitSeconds 60 *> $log
    } else {
        Invoke-Program $inkscape $inkArgs $log $TimeoutSeconds | Out-Null
    }
    if (Test-Path $png) {
        $p = (Get-PngInfo $png).Pixel
        Write-Result 'raster-negate' ($p.R -lt 16 -and $p.G -gt 240 -and $p.B -gt 240) ("center pixel {0},{1},{2}" -f $p.R, $p.G, $p.B)
    } else {
        Write-Result 'raster-negate' $false "no PNG, see $log"
    }
}

if ($Features -contains 'gtksourceview') {
    Write-Host '--> gtksourceview'
    # The language definitions and styles are resources in the DLL.
    $dll = Join-Path $Prefix 'bin\gtksourceview-5-0.dll'
    Write-Result 'gtksourceview-dll' (Test-Path $dll) $dll
}

if ($Features -contains 'spelling') {
    Write-Host '--> spelling'
    $dll = Join-Path $Prefix 'bin\spelling-1-2.dll'
    Write-Result 'spelling-dll' (Test-Path $dll) $dll
    # enchant with the winspell provider, in a process of its own. Its GLib
    # warnings go to stderr, which Windows PowerShell turns into errors.
    $log = Join-Path $OutDir 'spelling-enchant.log'
    $ErrorActionPreference = 'Continue'
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $samples 'check-enchant.ps1') -Prefix $Prefix 2>&1 |
        ForEach-Object { "$_" } | Set-Content -Encoding UTF8 $log
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $output = @(Get-Content -Encoding UTF8 $log)
    $warnings = @($output | Where-Object { $_ -match 'WARNING|CRITICAL' })
    Write-Result 'spelling-enchant' ($code -eq 0 -and -not $warnings) ("(exit code $code) " + ($output -join '; '))
}

if ($Features -contains 'pixbuf-loaders') {
    Write-Host '--> pixbuf-loaders'
    foreach ($sample in @(@{ File = 'quadrants.webp'; Width = 64; Height = 48 },
                          @{ File = 'quadrants.jxl'; Width = 64; Height = 48 },
                          @{ File = 'clap_cropped.heic'; Width = 64; Height = 64 },
                          @{ File = 'quadrants.avif'; Width = 64; Height = 48 })) {
        $name = 'import-' + ($sample.File -replace '\.', '-')
        $png = Join-Path $OutDir "$name.png"
        if (Convert-File $name (Join-Path $samples $sample.File) $png @('--export-type=png')) {
            Test-Png $name $png $sample.Width $sample.Height
        }
    }
}

if ($Features -contains 'nls') {
    Write-Host '--> nls'
    $log = Join-Path $OutDir 'nls-help.log'
    $code = Invoke-Program $inkscape @('--help') $log $TimeoutSeconds @{ LANGUAGE = 'de' }
    $german = 'Versionsnummer von Inkscape ausgeben'   # "Print Inkscape version"
    Write-Result 'nls-help-de' ((Get-Content -Raw -Encoding UTF8 $log) -match $german) "(exit code $code), see $log"
}

if ($Features -contains 'python') {
    Write-Host '--> python'
    # The packages, pycairo and PyGObject with GTK's typelibs, imported by the
    # prefix's Python.
    $log = Join-Path $OutDir 'python-imports.log'
    $code = Invoke-Program (Join-Path $Prefix 'bin\python.exe') @((Join-Path $samples 'check-python.py')) $log $TimeoutSeconds
    $output = @(Get-Content -Encoding UTF8 $log | Where-Object { $_ -match '^(ok|FAILED):' })
    Write-Result 'python-imports' ($code -eq 0) ("(exit code $code) " + ($output -join '; '))
    # A Python output extension (scour, Optimized SVG).
    $svg = Join-Path $repo 'tests\inkscape-smoke\shapes.svg'
    $out = Join-Path $OutDir 'python-scour.svg'
    if (Convert-File 'python-output-scour' $svg $out @('--export-extension=org.inkscape.output.scour_inkscape')) {
        $ok = $true
        try { [xml](Get-Content -Raw -Encoding UTF8 $out) | Out-Null } catch { $ok = $false }
        Write-Result 'python-output-scour' $ok ("{0} bytes" -f (Get-Item $out).Length)
    }
    # A Python effect from --actions: Negative turns a red square cyan.
    $svg = Join-Path $OutDir 'python-red.svg'
    Set-Content -Path $svg -Encoding Ascii -Value @"
<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">
  <rect id="rect" x="0" y="0" width="16" height="16" style="fill:#ff0000"/>
</svg>
"@
    $png = Join-Path $OutDir 'python-negative.png'
    if (Test-Path $png) { Remove-Item $png }
    $log = Join-Path $OutDir 'python-effect-negative.log'
    $code = Invoke-Program $inkscape @($svg, "--actions=select-by-id:rect;org.inkscape.color.negative.noprefs;export-filename:$png;export-do") $log $TimeoutSeconds
    if (Test-Path $png) {
        $p = (Get-PngInfo $png).Pixel
        Write-Result 'python-effect-negative' ($p.R -lt 16 -and $p.G -gt 240 -and $p.B -gt 240) ("center pixel {0},{1},{2}" -f $p.R, $p.G, $p.B)
    } else {
        Write-Result 'python-effect-negative' $false "(exit code $code), no PNG, see $log"
    }
}

if ($script:failed) {
    Write-Host "FAILED: $($script:failed -join ', '); output in $OutDir"
    exit 1
}
Write-Host "OK; output in $OutDir"
exit 0
