function Get-JorUpdateStatus {
    <#
    .SYNOPSIS
        Says whether a newer JorShell release is available on GitHub.
    .DESCRIPTION
        Only an installed release looks for updates; a repository checkout is updated with git.
        The newest release on GitHub counts only when its manifest is signed with the key in
        config/release-key.json of this version. The answer is kept for one hour in
        update-check.json in the data folder, but never across a restart: the first check after
        JorShell starts always asks GitHub. -Force asks GitHub again. The update channel
        (updates.channel in jorshell.json, see Set-JorUpdateChannel) decides whether prereleases count.
    .PARAMETER Force
        Ignore the kept answer and ask GitHub now.
    .OUTPUTS
        PSCustomObject with installed, currentVersion, channel, repository, latestVersion, available, notes,
        publishedAt, checkedAt and message.
    .EXAMPLE
        Get-JorUpdateStatus -Force

        Asks GitHub for the newest release and says whether it is newer than this version.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch]
        $Force
    )

    $config = Get-JorConfig
    $status = [ordered]@{
        installed      = $null -ne $config.Release
        currentVersion = $config.Version
        channel        = $config.Updates.Channel
        repository     = $null
        latestVersion  = $null
        available      = $false
        notes          = $null
        publishedAt    = $null
        checkedAt      = $null
        message        = $null
    }

    if (-not $config.Release) {
        $status.message = 'Dit is een ontwikkelversie uit de repository. Werk bij met git pull.'
        return [pscustomobject]$status
    }
    $status.repository = [string]$config.Release.repository
    $key = Get-JorReleaseKey
    if (-not $key) {
        $status.message = 'Updates zijn niet ingesteld: deze versie heeft geen config/release-key.json.'
        return [pscustomobject]$status
    }

    $cacheFile = Join-Path $config.DataPath 'update-check.json'
    $latest = $null
    if (-not $Force -and (Test-Path -LiteralPath $cacheFile)) {
        try {
            $cached = Get-Content -LiteralPath $cacheFile -Raw | ConvertFrom-Json
            $age = [datetime]::UtcNow - [datetime]::Parse([string]$cached.checkedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
            $started = [System.Diagnostics.Process]::GetCurrentProcess().StartTime.ToUniversalTime()
            $checkedAfterStart = ([datetime]::UtcNow - $age) -ge $started
            # A check of 0.26 has no channel: it was a stable one.
            $cachedChannel = if ($cached.PSObject.Properties['channel']) { [string]$cached.channel } else { 'stable' }
            if ($age.TotalHours -lt 1 -and $checkedAfterStart -and [string]$cached.repository -eq $status.repository -and $cachedChannel -eq $status.channel) {
                $latest = $cached
            }
        }
        catch {
            $latest = $null
        }
    }

    if (-not $latest) {
        try {
            $found = Get-JorLatestRelease -Repository $status.repository -PublicKey ([string]$key.publicKey) -Channel $status.channel
            $latest = [pscustomobject]@{
                checkedAt   = [datetime]::UtcNow.ToString('o')
                repository  = $status.repository
                channel     = $status.channel
                version     = [string]$found.Manifest.version
                notes       = if ($found.Manifest.PSObject.Properties.Name -contains 'notes') { [string]$found.Manifest.notes } else { $null }
                publishedAt = if ($found.Manifest.PSObject.Properties.Name -contains 'publishedAt') { [string]$found.Manifest.publishedAt } else { $null }
            }
            if (-not (Test-Path -LiteralPath $config.DataPath)) {
                $null = New-Item -ItemType Directory -Path $config.DataPath -Force
            }
            $latest | ConvertTo-Json | Set-Content -LiteralPath $cacheFile -Encoding utf8
        }
        catch {
            $status.message = "Zoeken naar updates is mislukt: $($_.Exception.Message)"
            return [pscustomobject]$status
        }
    }

    $status.checkedAt = [string]$latest.checkedAt
    $status.latestVersion = [string]$latest.version
    $status.notes = $latest.notes
    $status.publishedAt = $latest.publishedAt
    $status.available = [version]$latest.version -gt [version]$config.Version
    $status.message = if ($status.available) { "Versie $($latest.version) is beschikbaar." } else { 'JorShell is bijgewerkt.' }
    [pscustomobject]$status
}
