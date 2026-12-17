function Set-JorUpdateChannel {
    <#
    .SYNOPSIS
        Chooses the release channel of the updater: stable or beta.
    .DESCRIPTION
        Writes updates.channel in config/jorshell.json and keeps every other setting. The file is
        replaced in one step, with the previous version as jorshell.json.bak. Beta also offers
        prereleases; back to stable never downgrades: JorShell stays on its version until a higher
        stable version is out (docs/adr/0001-releasekanalen.md). Audited as jorshell.update.channel.
    .PARAMETER Channel
        stable or beta.
    .OUTPUTS
        PSCustomObject with channel and previousChannel.
    .EXAMPLE
        Set-JorUpdateChannel -Channel beta

        Offers beta versions from the next update check on.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Low')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('stable', 'beta')]
        [string]
        $Channel
    )

    $Channel = $Channel.ToLowerInvariant()
    $config = Get-JorConfig
    $previous = $config.Updates.Channel
    $file = Join-Path $config.ConfigPath 'jorshell.json'
    $settings = [ordered]@{}
    if (Test-Path -LiteralPath $file) {
        try {
            $settings = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
        }
        catch {
            throw "Configuratiebestand '$file' bevat geen geldige JSON: $($_.Exception.Message)"
        }
        if ($settings -isnot [System.Collections.IDictionary]) { $settings = [ordered]@{} }
    }
    if ($settings['updates'] -isnot [System.Collections.IDictionary]) { $settings['updates'] = [ordered]@{} }
    $settings['updates']['channel'] = $Channel

    if (-not $PSCmdlet.ShouldProcess($file, "Updatekanaal $previous -> $Channel")) {
        return
    }
    if (-not (Test-Path -LiteralPath $config.ConfigPath)) {
        $null = New-Item -ItemType Directory -Path $config.ConfigPath -Force
    }
    $temp = "$file.tmp"
    ConvertTo-Json -InputObject $settings -Depth 20 | Set-Content -LiteralPath $temp -Encoding utf8
    if (Test-Path -LiteralPath $file) {
        [System.IO.File]::Replace($temp, $file, "$file.bak")
    }
    else {
        Move-Item -LiteralPath $temp -Destination $file
    }

    Write-JorAudit -Tenant '-' -Action 'jorshell.update.channel' -Result Success -Parameters @{ channel = $Channel; previousChannel = $previous } `
        -Detail "Updatekanaal van $previous naar $Channel."
    [pscustomobject]@{ channel = $Channel; previousChannel = $previous }
}
