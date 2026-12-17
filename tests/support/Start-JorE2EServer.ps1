<#
.SYNOPSIS
    Runs the real JorShell server for the Playwright e2e tests, on a fresh seeded environment.
.DESCRIPTION
    Playwright (frontend/playwright.config.ts) starts this script as its web server and stops it
    afterwards. Every start builds the environment anew in -Path: two test tenants, fixture
    actions, an assessment and a dossier (see JorTestServer.ps1). The server serves the built
    frontend (frontend/dist) and runs in the foreground until it is stopped.
.PARAMETER Path
    Folder for the environment; removed and created anew on every start.
.PARAMETER Port
    Port of the server.
.PARAMETER Token
    Session token; the tests sign in with /auth?token=<Token>.
.PARAMETER Features
    Feature flags to switch on, comma-separated, for example toolbox,cases. The other workspace flags are switched off,
    whatever their default, so the 'kern' project keeps testing the app with every workspace off.
.EXAMPLE
    .\tests\support\Start-JorE2EServer.ps1 -Port 18990 -Token test-token
#>
[CmdletBinding()]
param(
    [string]
    $Path = (Join-Path $PSScriptRoot '..' 'out' 'e2e'),

    [Parameter(Mandatory)]
    [ValidateRange(1024, 65535)]
    [int]
    $Port,

    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9-]{16,}$')]
    [string]
    $Token,

    [ValidatePattern('^([a-z]+(,[a-z]+)*)?$')]
    [string]
    $Features = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..' '..')).Path
# .NET resolves relative paths against the process folder, PowerShell against its location: make it absolute.
$Path = [System.IO.Path]::GetFullPath($Path, (Get-Location).Path)
$frontend = Join-Path $repoRoot 'frontend' 'dist'
if (-not (Test-Path -LiteralPath (Join-Path $frontend 'index.html'))) {
    throw "Geen gebouwde frontend in $frontend. Voer eerst 'npm run build' uit in frontend."
}

. (Join-Path $PSScriptRoot 'JorTestServer.ps1')
if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Recurse -Force }
$switched = @{ toolbox = $false; cases = $false }
foreach ($name in @($Features -split ',' | Where-Object { $_ })) { $switched[$name] = $true }
$environment = Initialize-JorTestEnvironment -Path $Path -Seed -Features $switched
# The real onboarding workflow, for its form; its run is mocked in the browser (it needs a tenant).
foreach ($folder in 'workflow.onboarding', '_workflows') {
    Copy-Item -LiteralPath (Join-Path $repoRoot 'actions' $folder) -Destination $environment.ActionsPath -Recurse
}

$env:JORSHELL_DATA_PATH = $environment.DataPath
$env:JORSHELL_CONFIG_PATH = $environment.ConfigPath
$env:JORSHELL_ACTIONS_PATH = $environment.ActionsPath
Import-Module (Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1')
Start-JorShellServer -Port $Port -Token $Token -FrontendPath $frontend
