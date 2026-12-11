#Requires -Version 7.4
<#
.SYNOPSIS
    Starts the installed JorShell, and starts it again after an update from the app.
.DESCRIPTION
    Lives in the installation folder (%LOCALAPPDATA%\JorShell) and is placed there by
    Install-JorShell.ps1; every update replaces it. It starts the version named in
    app\current.txt. When that version stops to restart after an update (exit code 75), the new
    version starts with the same session, so the open browser tab carries on.
.PARAMETER Rollback
    Go back to the previous version (app\previous.txt) and start it.
.PARAMETER NoBrowser
    Do not open the browser; the sign-in link is printed in the console.
.EXAMPLE
    & "$env:LOCALAPPDATA\JorShell\JorShell.ps1"
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive launcher; output is meant for the console.')]
[CmdletBinding()]
param(
    [switch]
    $Rollback,

    [switch]
    $NoBrowser
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$installHome = $PSScriptRoot
$appPath = Join-Path $installHome 'app'
$currentFile = Join-Path $appPath 'current.txt'
$previousFile = Join-Path $appPath 'previous.txt'

function Get-VersionFromFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $value = (Get-Content -LiteralPath $Path -Raw).Trim()
    if ($value -notmatch '^[0-9]+(\.[0-9]+){1,3}$' -or -not (Test-Path -LiteralPath (Join-Path $appPath $value 'Start-JorShell.ps1'))) {
        return $null
    }
    $value
}

if ($Rollback) {
    $current = Get-VersionFromFile $currentFile
    $previous = Get-VersionFromFile $previousFile
    if (-not $previous) {
        throw 'Er is geen vorige versie om naar terug te gaan.'
    }
    Set-Content -LiteralPath $currentFile -Value $previous -Encoding ascii
    if ($current) { Set-Content -LiteralPath $previousFile -Value $current -Encoding ascii }
    Write-Host "Teruggezet naar JorShell $previous." -ForegroundColor Yellow
}

# One session for every restart, so the browser tab stays signed in after an update.
$env:JORSHELL_HOME = $installHome
$env:JORSHELL_SESSION_TOKEN = [Convert]::ToBase64String([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
$pwsh = (Get-Process -Id $PID).Path
$restarted = $false
try {
    while ($true) {
        $version = Get-VersionFromFile $currentFile
        if (-not $version) {
            throw "Geen geldige JorShell-versie in $currentFile. Installeer opnieuw met Install-JorShell.ps1."
        }
        $arguments = @('-NoProfile', '-File', (Join-Path $appPath $version 'Start-JorShell.ps1'))
        if ($NoBrowser -or $restarted) { $arguments += '-NoBrowser' }
        & $pwsh @arguments
        if ($LASTEXITCODE -ne 75) {
            exit $LASTEXITCODE
        }
        $restarted = $true
        Write-Host ''
        Write-Host '  JorShell herstart met de nieuwe versie...' -ForegroundColor Cyan
    }
}
finally {
    Remove-Item -Path Env:JORSHELL_SESSION_TOKEN -ErrorAction SilentlyContinue
}
