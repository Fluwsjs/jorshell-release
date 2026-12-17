function Invoke-JorUpdateStatusHandler {
    <#
    .SYNOPSIS
        GET /api/update: is a newer release available (force=1 asks GitHub now).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        $Query
    )

    $force = $false
    if ($Query -and $Query['force']) {
        $force = [string]$Query['force'] -in '1', 'true'
    }
    New-JorApiResult -StatusCode 200 -Body (Get-JorUpdateStatus -Force:$force)
}

function Invoke-JorUpdateInstallHandler {
    <#
    .SYNOPSIS
        POST /api/update: installs the newest release next to the current one (not yet active).
    #>
    [CmdletBinding()]
    param()

    if (-not (Get-JorConfig).Release) {
        return New-JorApiResult -StatusCode 409 -Body @{ error = 'Dit is een ontwikkelversie uit de repository. Werk bij met git pull.'; code = 'not-installed' }
    }
    try {
        $installed = Install-JorUpdate -Confirm:$false
        New-JorApiResult -StatusCode 200 -Body @{ version = $installed.version; previousVersion = $installed.previousVersion }
    }
    catch {
        $message = $_.Exception.Message
        $status = if ($message -match 'loopt nog|al de nieuwste|niet ingesteld') { 409 } else { 502 }
        New-JorApiResult -StatusCode $status -Body @{ error = $message }
    }
}

function Invoke-JorUpdateChannelHandler {
    <#
    .SYNOPSIS
        PUT /api/update/channel: chooses the release channel ({ channel: 'stable' | 'beta' }).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        $Body
    )

    $channel = [string](Get-JorApiBodyValue -Body $Body -Name 'channel')
    if ($channel -cnotin 'stable', 'beta') {
        return New-JorApiResult -StatusCode 400 -Body @{ error = "Kies het kanaal 'stable' of 'beta'."; problems = @(@{ field = 'channel'; message = "Kies 'stable' of 'beta'." }) }
    }
    if (-not (Get-JorConfig).Release) {
        return New-JorApiResult -StatusCode 409 -Body @{ error = 'Dit is een ontwikkelversie uit de repository. Werk bij met git pull.'; code = 'not-installed' }
    }
    $changed = Set-JorUpdateChannel -Channel $channel -Confirm:$false
    New-JorApiResult -StatusCode 200 -Body @{ channel = $changed.channel; previousChannel = $changed.previousChannel }
}

function Invoke-JorRestartHandler {
    <#
    .SYNOPSIS
        POST /api/restart: stops the server so that JorShell.ps1 starts the installed new version.
    .DESCRIPTION
        Only for an installation whose current.txt names another version than the one running,
        and only without busy runs. The route closes the server after the answer (status 202).
    #>
    [CmdletBinding()]
    param()

    $config = Get-JorConfig
    if (-not $config.Release) {
        return New-JorApiResult -StatusCode 409 -Body @{ error = 'Herstarten kan alleen bij een geïnstalleerde JorShell.' }
    }
    $currentFile = Join-Path $config.InstallHome 'app' 'current.txt'
    $next = if (Test-Path -LiteralPath $currentFile) { (Get-Content -LiteralPath $currentFile -Raw).Trim() } else { '' }
    if (-not $next -or $next -eq $config.Version) {
        return New-JorApiResult -StatusCode 409 -Body @{ error = 'Er staat geen nieuwe versie klaar.' }
    }
    $busy = if (Test-Path -LiteralPath $config.ActiveRunsPath) { @(Get-ChildItem -LiteralPath $config.ActiveRunsPath -Filter '*.json' -File).Count } else { 0 }
    if ($busy -gt 0) {
        return New-JorApiResult -StatusCode 409 -Body @{ error = "Er loopt nog $busy run(s). Herstart als ze klaar zijn." }
    }
    Set-Content -LiteralPath (Join-Path $config.InstallHome 'restart.flag') -Value $next -Encoding ascii
    Write-JorLog -Message "Herstarten voor JorShell $next."
    New-JorApiResult -StatusCode 202 -Body @{ version = $next }
}
