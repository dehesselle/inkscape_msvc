<#
.SYNOPSIS
    Run a GUI program in the interactive desktop session, take a screenshot
    after a while, and report the program's output and exit code.

.DESCRIPTION
    Programs started over SSH run in session 0, which has no visible desktop.
    This script starts the program through a scheduled task in the session of
    the logged-on user (provision-build-machine.ps1 -AutologonPasswordFile sets up
    autologon), waits -WaitSeconds, saves a screenshot of the whole desktop,
    then waits up to -ExitSeconds for the program to exit on its own and kills
    it otherwise.

    The desktop must not be locked or disconnected: an RDP connection takes
    over the console session, and after the RDP client disconnects the
    session is disconnected. Reconnect it to the console with
    `tscon <id> /dest:console` (as Administrator, from that session).

.EXAMPLE
    tests\gui-smoke.ps1 -Exe build\deps-smoke\Release\smoke_gtkmm.exe `
        -Environment GTK_SMOKE_SECONDS=15 -Screenshot C:\work\logs\gtkmm.png

.OUTPUTS
    Exit code 0 if the program was still running at screenshot time and
    exited with 0 (or was still running at -ExitSeconds with -AllowKill).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Exe,
    [string[]]$Arguments = @(),
    [string]$WorkingDirectory,
    [string[]]$Environment = @(),
    [int]$WaitSeconds = 8,
    [int]$ExitSeconds = 30,
    [string]$Screenshot,
    [switch]$AllowKill
)

$ErrorActionPreference = 'Stop'
$Exe = (Resolve-Path $Exe).Path
if (-not $WorkingDirectory) { $WorkingDirectory = Split-Path -Parent $Exe }
if (-not $Screenshot) { $Screenshot = Join-Path $WorkingDirectory ([IO.Path]::GetFileNameWithoutExtension($Exe) + '-screenshot.png') }
$Screenshot = [IO.Path]::GetFullPath($Screenshot)

# Through cmd: in Windows PowerShell, native stderr output throws under 'Stop'.
$sessions = (& cmd.exe /c 'query user 2>nul') -join "`n"
if ($sessions -notmatch "(?im)^\s*>?$([regex]::Escape($env:USERNAME))\s+console\s+\d+\s+Active") {
    throw "No active console session for $env:USERNAME (is autologon set up, or is an RDP session attached?):`n$sessions"
}

$dir = Join-Path $env:TEMP ('gui-smoke-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $dir | Out-Null
@{
    Exe = $Exe; Arguments = $Arguments; WorkingDirectory = $WorkingDirectory; Environment = $Environment
    WaitSeconds = $WaitSeconds; ExitSeconds = $ExitSeconds; Screenshot = $Screenshot; Dir = $dir
} | ConvertTo-Json | Set-Content -Path (Join-Path $dir 'params.json') -Encoding UTF8

# Runs inside the interactive session.
$runner = @'
param([string]$Dir)
$ErrorActionPreference = 'Stop'
$p = Get-Content -Raw (Join-Path $Dir 'params.json') | ConvertFrom-Json
$result = @{ running_at_screenshot = $false; exit_code = $null; killed = $false; error = $null }
try {
    foreach ($e in $p.Environment) { $name, $value = $e -split '=', 2; Set-Item -Path "env:$name" -Value $value }
    $start = @{ FilePath = $p.Exe; WorkingDirectory = $p.WorkingDirectory; PassThru = $true
                RedirectStandardOutput = (Join-Path $Dir 'stdout.txt'); RedirectStandardError = (Join-Path $Dir 'stderr.txt') }
    if ($p.Arguments) { $start.ArgumentList = $p.Arguments }
    $proc = Start-Process @start
    $null = $proc.Handle   # without touching the handle, ExitCode stays empty
    Start-Sleep -Seconds $p.WaitSeconds
    $result.running_at_screenshot = -not $proc.HasExited

    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bitmap = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.CopyFromScreen($bounds.Left, $bounds.Top, 0, 0, $bitmap.Size)
    $bitmap.Save($p.Screenshot, [System.Drawing.Imaging.ImageFormat]::Png)
    $graphics.Dispose(); $bitmap.Dispose()

    if (-not $proc.WaitForExit($p.ExitSeconds * 1000)) { $proc.Kill(); $result.killed = $true; $proc.WaitForExit() }
    $result.exit_code = $proc.ExitCode
} catch {
    $result.error = "$_"
}
$result | ConvertTo-Json | Set-Content -Path (Join-Path $Dir 'result.json') -Encoding UTF8
'@
$runnerFile = Join-Path $dir 'runner.ps1'
Set-Content -Path $runnerFile -Value $runner -Encoding UTF8

# A name of its own per run, so that runs can overlap.
$taskName = 'inkscape-msvc-gui-smoke-' + [guid]::NewGuid().ToString('N')
$action = New-ScheduledTaskAction -Execute 'powershell.exe' `
    -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$runnerFile`" -Dir `"$dir`""
$principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest
Register-ScheduledTask -TaskName $taskName -Action $action -Principal $principal -Force | Out-Null
try {
    Start-ScheduledTask -TaskName $taskName
    $resultFile = Join-Path $dir 'result.json'
    $deadline = (Get-Date).AddSeconds($WaitSeconds + $ExitSeconds + 60)
    while (-not (Test-Path $resultFile) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 500 }
    if (-not (Test-Path $resultFile)) { throw "The GUI run did not finish in time; see $dir" }
    Start-Sleep -Milliseconds 300   # let the runner finish writing
    $result = Get-Content -Raw $resultFile | ConvertFrom-Json
} finally {
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
}

foreach ($stream in 'stdout', 'stderr') {
    $f = Join-Path $dir "$stream.txt"
    if ((Test-Path $f) -and (Get-Item $f).Length -gt 0) { Write-Host "--- $stream"; Get-Content $f | ForEach-Object { Write-Host $_ } }
}
Write-Host ("running at screenshot: {0}, exit code: {1}, killed: {2}" -f $result.running_at_screenshot, $result.exit_code, $result.killed)
if ($result.error) { Write-Host "runner error: $($result.error)" }
Write-Host "screenshot: $Screenshot"

$ok = $result.running_at_screenshot -and -not $result.error -and
      (($result.exit_code -eq 0 -and -not $result.killed) -or ($result.killed -and $AllowKill))
if (-not $ok) { Write-Host 'GUI SMOKE FAILED'; exit 1 }
Write-Host 'GUI smoke passed'
exit 0   # explicit, so callers don't see the exit code of an earlier native command
