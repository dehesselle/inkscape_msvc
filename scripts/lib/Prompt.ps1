<#
.SYNOPSIS
    Steps and questions of the scripts that ask before they change
    something (setup.ps1, scripts\provision-build-machine.ps1); dot-source
    this file.

.DESCRIPTION
    The script sets $InkAssumeYes from its -Yes switch: Read-Answer then
    takes every default without asking, as scripts and the CI need.
#>

$InkAssumeYes = $false

function Write-Step([string]$Message) { Write-Host ''; Write-Host "==> $Message" }

function Test-Interactive { return [Environment]::UserInteractive -and -not [Console]::IsInputRedirected }

# Asks a question; -Yes and an empty answer take the default.
function Read-Answer([string]$Prompt, [string]$Default) {
    if ($InkAssumeYes) { return $Default }
    if (-not (Test-Interactive)) { throw 'Not an interactive session: pass -Yes to take the defaults.' }
    $answer = Read-Host "    $Prompt"
    if (-not $answer) { return $Default }
    return $answer.Trim()
}
