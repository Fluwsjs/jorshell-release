function Install-JorUpdate {
    <#
    .SYNOPSIS
        Downloads and installs the newest signed JorShell release next to the current one.
    .DESCRIPTION
        Asks GitHub for the newest release (see Get-JorUpdateStatus), checks the signature of its
        manifest, and the size and SHA-256 of the package. The new version is unpacked in its own
        folder under app; current.txt then points at it and previous.txt at the version that runs
        now, so JorShell.ps1 -Rollback can go back. Configuration and data are not touched.
        The new version starts at the next start, or after a restart from the app.
        Refused while a run is busy. Audited as jorshell.update.install.
    .OUTPUTS
        PSCustomObject with version, previousVersion and path.
    .EXAMPLE
        Install-JorUpdate

        Installs the newest release; restart JorShell to use it.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param()

    $config = Get-JorConfig
    if (-not $config.Release) {
        throw 'Dit is een ontwikkelversie uit de repository. Werk bij met git pull.'
    }
    $key = Get-JorReleaseKey
    if (-not $key) {
        throw 'Updates zijn niet ingesteld: deze versie heeft geen config/release-key.json.'
    }
    $repository = [string]$config.Release.repository
    $found = Get-JorLatestRelease -Repository $repository -PublicKey ([string]$key.publicKey) -Channel $config.Updates.Channel
    $manifest = $found.Manifest
    $version = [string]$manifest.version
    if ([version]$version -le [version]$config.Version) {
        throw "Versie $($config.Version) is al de nieuwste."
    }
    $busy = Get-JorActiveRunCount
    if ($busy -gt 0) {
        throw "Er loopt nog $busy run(s). Wacht tot ze klaar zijn en werk dan bij."
    }
    if (-not $PSCmdlet.ShouldProcess("JorShell $($config.Version)", "Bijwerken naar $version")) {
        return
    }

    $appPath = Join-Path $config.InstallHome 'app'
    $target = Join-Path $appPath $version
    $staging = Join-Path $appPath ".staging-$version"
    $download = Join-Path $config.TempPath "JorShell-$version-$([guid]::NewGuid().ToString('n')).zip"
    $started = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        foreach ($folder in $appPath, $config.TempPath) {
            if (-not (Test-Path -LiteralPath $folder)) { $null = New-Item -ItemType Directory -Path $folder -Force }
        }
        Invoke-JorUpdateDownload -Uri $found.PackageUrl -OutFile $download
        $file = Get-Item -LiteralPath $download
        if ($file.Length -ne [long]$manifest.size) {
            throw "Het gedownloade pakket is $($file.Length) bytes in plaats van $($manifest.size)."
        }
        $hash = (Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($hash -ne [string]$manifest.sha256) {
            throw 'De SHA-256 van het gedownloade pakket klopt niet met het ondertekende manifest.'
        }

        if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
        Expand-Archive -LiteralPath $download -DestinationPath $staging
        $unpacked = Get-JorReleaseInfo -Root $staging
        if (-not $unpacked -or [string]$unpacked.version -ne $version -or -not (Test-Path -LiteralPath (Join-Path $staging 'Start-JorShell.ps1'))) {
            throw "Het pakket bevat geen geldige JorShell $version."
        }
        if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
        Move-Item -LiteralPath $staging -Destination $target

        $previous = $config.Version
        Set-Content -LiteralPath (Join-Path $appPath 'previous.txt') -Value $previous -Encoding ascii
        Set-Content -LiteralPath (Join-Path $appPath 'current.txt') -Value $version -Encoding ascii
        # The launcher updates itself with the release.
        $launcher = Join-Path $target 'install' 'JorShell.ps1'
        if (Test-Path -LiteralPath $launcher) {
            Copy-Item -LiteralPath $launcher -Destination (Join-Path $config.InstallHome 'JorShell.ps1') -Force
        }
        # Keep only the new and the previous version.
        foreach ($old in Get-ChildItem -LiteralPath $appPath -Directory) {
            if ($old.Name -notin $version, $previous) {
                Remove-Item -LiteralPath $old.FullName -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
        Remove-Item -LiteralPath (Join-Path $config.DataPath 'update-check.json') -Force -ErrorAction SilentlyContinue

        Write-JorAudit -Tenant '-' -Action 'jorshell.update.install' -Result Success -Risk change -DurationMs $started.ElapsedMilliseconds `
            -Parameters @{ version = $version; previous = $previous; repository = $repository } -Detail "JorShell bijgewerkt van $previous naar $version."
        [pscustomobject]@{ version = $version; previousVersion = $previous; path = $target }
    }
    catch {
        Write-JorAudit -Tenant '-' -Action 'jorshell.update.install' -Result Failed -Risk change -DurationMs $started.ElapsedMilliseconds `
            -Parameters @{ version = $version; repository = $repository } -Detail $_.Exception.Message
        if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue }
        throw
    }
    finally {
        Remove-Item -LiteralPath $download -Force -ErrorAction SilentlyContinue
    }
}
