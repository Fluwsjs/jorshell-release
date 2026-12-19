#Requires -Version 7.4
<#
.SYNOPSIS
    Starts JorShell: checks modules, builds the frontend when needed, starts the local
    server on 127.0.0.1 and opens JorShell in its own window with a one-time sign-in link.
.DESCRIPTION
    1. Checks the required and recommended PowerShell modules and offers to install missing
       ones from the PowerShell Gallery (CurrentUser scope, via PSResourceGet).
    2. Builds the frontend (frontend/dist) when it is missing or older than its sources.
       Node.js is only needed for this build step.
    3. Starts the Pode server on 127.0.0.1 with a new random session token and opens an app
       window (Edge or Chrome; else the default browser). Closing the window, or Ctrl+C, stops
       the server.
.PARAMETER Port
    Preferred port. Default: server.port in config/jorshell.json (8765). When the port is in
    use, the next free port is taken.
.PARAMETER NoBrowser
    Do not open the browser. The sign-in link is printed in the console.
.PARAMETER Build
    Always rebuild the frontend.
.PARAMETER SkipBuild
    Never build the frontend; use the existing frontend/dist.
.PARAMETER InstallMissing
    Install missing modules without asking.
.PARAMETER Dev
    Frontend development: start only the API (port 8765) and print the sign-in link for the
    Vite dev server (npm run dev in the frontend folder).
.EXAMPLE
    .\Start-JorShell.ps1
.EXAMPLE
    .\Start-JorShell.ps1 -Build -NoBrowser
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive console launcher; output is meant for the person starting JorShell.')]
[CmdletBinding()]
param(
    [ValidateRange(1024, 65535)]
    [int]
    $Port,

    [switch]
    $NoBrowser,

    [switch]
    $Build,

    [switch]
    $SkipBuild,

    [switch]
    $InstallMissing,

    [switch]
    $Dev
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

# The launcher's token must not stay in this process's environment: every child process would inherit it.
$launcherToken = $env:JORSHELL_SESSION_TOKEN
$fromLauncher = [bool]$launcherToken
Remove-Item -Path Env:JORSHELL_SESSION_TOKEN -ErrorAction SilentlyContinue

# The tested module versions (config/modules.json); a newer version is accepted too.
$moduleSpecs = @(
    (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'config' 'modules.json') -Raw | ConvertFrom-Json).modules |
        ForEach-Object { [pscustomobject]@{ Name = $_.name; MinimumVersion = $_.version; Required = [bool]$_.required; Purpose = $_.purpose } }
)
# An installed release (Install-JorShell.ps1) ships a built frontend and has no sources.
$installed = Test-Path -LiteralPath (Join-Path $PSScriptRoot 'release.json')

function Get-MissingModule {
    foreach ($spec in $moduleSpecs) {
        $installed = Get-Module -ListAvailable -Name $spec.Name |
            Where-Object { $_.Version -ge [version]$spec.MinimumVersion } |
            Select-Object -First 1
        if (-not $installed) {
            $spec
        }
    }
}

# The loading screen of JorShell.ps1 shows these steps, and moves its bar towards Percent while
# the step runs; without it (a console) nothing is written.
function Write-StartupStatus([string]$Text, [int]$Percent) {
    if ($env:JORSHELL_STARTUP_STATUS) {
        Set-Content -LiteralPath $env:JORSHELL_STARTUP_STATUS -Value "$Percent $Text" -Encoding utf8 -ErrorAction SilentlyContinue
    }
}

Write-Host ''
Write-Host '  JorShell' -ForegroundColor Yellow
Write-Host ''

# 1. Modules -------------------------------------------------------------------------------
Write-StartupStatus 'Onderdelen controleren...' 12
$missing = @(Get-MissingModule)
if ($missing.Count -gt 0) {
    Write-Host '  Ontbrekende modules:' -ForegroundColor Cyan
    foreach ($spec in $missing) {
        $kind = if ($spec.Required) { 'vereist' } else { 'aanbevolen' }
        Write-Host ('    - {0} >= {1}  ({2}, {3})' -f $spec.Name, $spec.MinimumVersion, $kind, $spec.Purpose)
    }

    # Ask only when a required module is missing; recommended modules are installed on request
    # (-InstallMissing), so a normal start never blocks on a question.
    $install = [bool]$InstallMissing
    $requiredMissing = @($missing | Where-Object Required)
    if (-not $install -and $requiredMissing.Count -gt 0) {
        try {
            $install = $PSCmdlet.ShouldContinue(
                'De ontbrekende modules installeren vanaf de PowerShell Gallery (alleen voor jouw account)?',
                'Modules installeren')
        }
        catch {
            # Non-interactive host: no prompt possible.
            $install = $false
        }
    }

    if ($install) {
        foreach ($spec in $missing) {
            Write-Host "  Installeren: $($spec.Name)..." -ForegroundColor Cyan
            Install-PSResource -Name $spec.Name -Version "[$($spec.MinimumVersion),)" -Scope CurrentUser -Repository PSGallery -TrustRepository -Quiet
        }
        $missing = @(Get-MissingModule)
    }

    $requiredMissing = @($missing | Where-Object Required)
    if ($requiredMissing.Count -gt 0) {
        $names = ($requiredMissing.Name -join ', ')
        throw "Vereiste module(s) ontbreken: $names. Installeer met: Install-PSResource -Name $names -Scope CurrentUser"
    }
    if ($missing.Count -gt 0) {
        Write-Host '  JorShell start wel; installeer ze wanneer je ze nodig hebt met:' -ForegroundColor DarkYellow
        Write-Host '    .\Start-JorShell.ps1 -InstallMissing' -ForegroundColor DarkYellow
    }
    Write-Host ''
}

Write-StartupStatus 'JorShell laden...' 28
Import-Module (Join-Path $PSScriptRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
Import-Module (Join-Path $PSScriptRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force

$config = Get-JorConfig
foreach ($folder in @($config.DataPath, $config.AuditPath, $config.LogPath)) {
    if (-not (Test-Path -LiteralPath $folder)) {
        $null = New-Item -ItemType Directory -Path $folder -Force
    }
}

# 2. Frontend ------------------------------------------------------------------------------
$frontendRoot = Join-Path $PSScriptRoot 'frontend'
$distPath = Join-Path $frontendRoot 'dist'
$distIndex = Join-Path $distPath 'index.html'

if (-not $Dev -and -not $SkipBuild -and -not $installed) {
    $needsBuild = $Build -or -not (Test-Path -LiteralPath $distIndex)
    if (-not $needsBuild) {
        $builtAt = (Get-Item -LiteralPath $distIndex).LastWriteTimeUtc
        $sources = @(
            Get-ChildItem -LiteralPath (Join-Path $frontendRoot 'src') -Recurse -File
            Get-ChildItem -LiteralPath (Join-Path $frontendRoot 'public') -Recurse -File -ErrorAction SilentlyContinue
            Get-Item -LiteralPath (Join-Path $frontendRoot 'index.html'), (Join-Path $frontendRoot 'package.json'), (Join-Path $frontendRoot 'vite.config.ts')
        )
        $needsBuild = [bool]($sources | Where-Object { $_.LastWriteTimeUtc -gt $builtAt } | Select-Object -First 1)
    }

    if ($needsBuild) {
        $npm = Get-Command -Name 'npm' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $npm) {
            if (Test-Path -LiteralPath $distIndex) {
                Write-Host '  Node.js niet gevonden: de bestaande frontend-build wordt gebruikt.' -ForegroundColor DarkYellow
            }
            else {
                throw 'De frontend is nog niet gebouwd en Node.js (npm) is niet gevonden. Installeer Node.js LTS en start opnieuw.'
            }
        }
        else {
            Write-Host '  Frontend bouwen...' -ForegroundColor Cyan
            Push-Location -LiteralPath $frontendRoot
            try {
                $lockFile = Join-Path $frontendRoot 'package-lock.json'
                $installedLock = Join-Path $frontendRoot 'node_modules' '.package-lock.json'
                if (-not (Test-Path -LiteralPath $installedLock) -or
                    (Get-Item -LiteralPath $lockFile).LastWriteTimeUtc -gt (Get-Item -LiteralPath $installedLock).LastWriteTimeUtc) {
                    & $npm.Source ci --no-audit --no-fund
                    if ($LASTEXITCODE -ne 0) { throw 'npm ci is mislukt.' }
                }
                & $npm.Source run build
                if ($LASTEXITCODE -ne 0) { throw 'De frontend-build is mislukt. Zie de uitvoer hierboven.' }
            }
            finally {
                Pop-Location
            }
            Write-Host ''
        }
    }
}

# 3. Server --------------------------------------------------------------------------------
$preferredPort = if ($PSBoundParameters.ContainsKey('Port')) { $Port } else { $config.Server.Port }
$serverPort = Find-JorFreePort -PreferredPort $preferredPort
# JorShell.ps1 of an installation keeps one session over restarts after an update.
$token = if ($launcherToken) { $launcherToken } else { New-JorSessionToken }
$baseUrl = "http://127.0.0.1:$serverPort"

Register-JorLogHandler -Name 'AppLog' -Path (Join-Path $config.LogPath ('jorshell-{0}.jsonl' -f (Get-Date -Format 'yyyy-MM-dd')))
Write-JorLog -Message "JorShell $($config.Version) gestart op $baseUrl." -Data @{ port = $serverPort; dev = [bool]$Dev }

Write-Host ("  Versie    : {0}" -f $config.Version)
Write-Host ("  Server    : {0}  (alleen bereikbaar vanaf deze computer)" -f $baseUrl)
Write-Host ("  Data      : {0}" -f $config.DataPath)
Write-StartupStatus 'Acties laden...' 40
$actionLoad = @(Get-JorAction -IncludeInvalid -WarningAction SilentlyContinue)
$invalidActions = @($actionLoad | Where-Object { -not $_.Valid })
Write-Host ("  Acties    : {0} geladen uit {1}" -f ($actionLoad.Count - $invalidActions.Count), $config.ActionsPath)
foreach ($invalid in $invalidActions) {
    Write-Host ("  Let op    : actie '{0}' is overgeslagen: {1}" -f $invalid.id, ($invalid.Problems -join ' ')) -ForegroundColor DarkYellow
}
if ($serverPort -ne $preferredPort) {
    Write-Host ("  Let op    : poort {0} was bezet, {1} wordt gebruikt." -f $preferredPort, $serverPort) -ForegroundColor DarkYellow
}
if ($Dev) {
    $devUrl = "http://127.0.0.1:5173/auth?token=$token"
    Write-Host ''
    Write-Host '  Dev-modus: start in een tweede terminal de Vite-devserver:' -ForegroundColor Cyan
    if ($serverPort -ne 8765) {
        Write-Host ("    cd frontend; `$env:JORSHELL_API = '{0}'; npm run dev" -f $baseUrl)
    }
    else {
        Write-Host '    cd frontend; npm run dev'
    }
    Write-Host "  en open daarna: $devUrl"
}
else {
    Write-Host ("  Aanmelden : {0}/auth?token={1}" -f $baseUrl, $token)
    if (-not $NoBrowser) {
        Write-Host '  JorShell opent in een eigen venster met deze eenmalige link.'
    }
}
Write-Host '  Stoppen   : sluit het JorShell-venster, of Ctrl+C'
Write-Host ''

# JorShell.ps1 restarts after an update with -NoBrowser and the same session: keep its window.
$keepWindow = $NoBrowser -and -not $Dev -and $fromLauncher
Write-StartupStatus 'Server starten...' 95
Start-JorShellServer -Port $serverPort -Token $token -FrontendPath $distPath -OpenBrowser:(-not $NoBrowser -and -not $Dev) -KeepWindow:$keepWindow

# Stopped to restart after an update: JorShell.ps1 starts the new version (exit code 75).
if ($config.InstallHome) {
    $restartFlag = Join-Path $config.InstallHome 'restart.flag'
    if (Test-Path -LiteralPath $restartFlag) {
        Remove-Item -LiteralPath $restartFlag -Force
        exit 75
    }
}
