function Invoke-JorAssessment {
    <#
    .SYNOPSIS
        Runs the tenant assessment: every collector in assessment/collectors, scores, compares
        with the previous assessment and writes the report (HTML, Excel, JSON).
    .DESCRIPTION
        Reads only: it connects with the Reader role, so Invoke-JorGraph refuses every write.

        With -Tenant it runs headless, as the action assessment.tenant.run (Tenant-assessment):
        with the same sign-in, run record and audit record as in the web app. Own-account
        tenants need a sign-in first (Connect-JorTenantSession), otherwise the browser asks.

        With -JorContext it runs inside a run that is already connected (the action itself).

        The result is stored in data/<tenant>/assessments/<date_time>/:
        - assessment.json, the source with all findings;
        - rapport.html, one self-contained file;
        - rapport.xlsx, one sheet per category;
        - summary.json, for the list in the web app.
        The manifest of the data it read goes to data/<tenant>/snapshots/<id>/snapshot.json
        (docs/adr/0008-snapshot-opslag.md); with keepRawData (config/assessment.json) also the data.
        -OutputPath puts a copy of the three reports in another folder as well.
    .PARAMETER Tenant
        Id of the tenant profile (headless).
    .PARAMETER JorContext
        Connected context of a run (inside the action).
    .PARAMETER Category
        Only these categories: identity, conditional-access, apps, licenses, exchange, intune,
        sharepoint, other. Default all. With -Tenant one category at most.
    .PARAMETER OutputPath
        Folder for an extra copy of rapport.html, rapport.xlsx and assessment.json.
    .OUTPUTS
        The assessment (id, summary, findings, comparison, path).
    .EXAMPLE
        Connect-JorTenantSession -Tenant contoso-test
        $assessment = Invoke-JorAssessment -Tenant contoso-test -OutputPath C:\Rapporten
        $assessment.findings | Where-Object status -EQ 'Fail' | Format-Table id, severity, title
    #>
    [CmdletBinding(DefaultParameterSetName = 'Tenant')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Tenant')]
        [ValidatePattern('^[a-z0-9-]{1,40}$')]
        [string]
        $Tenant,

        [Parameter(Mandatory, ParameterSetName = 'Context')]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [ValidateSet('identity', 'conditional-access', 'apps', 'licenses', 'exchange', 'intune', 'sharepoint', 'other')]
        [string[]]
        $Category,

        [string]
        $OutputPath
    )

    if ($PSCmdlet.ParameterSetName -eq 'Tenant') {
        $since = [datetime]::UtcNow.AddSeconds(-1)
        # The action takes one category or all of them, like the form in the web app.
        if (@($Category).Count -gt 1) {
            throw 'Kies met -Tenant één categorie, of laat -Category weg voor alles.'
        }
        $parameters = @{ Category = if ($Category) { $Category[0] } else { 'all' } }
        $run = Invoke-JorAction -Tenant $Tenant -Action 'assessment.tenant.run' -Parameters $parameters -ErrorAction Stop
        $latest = Get-JorAssessment -Tenant $Tenant | Select-Object -First 1
        if (-not $latest -or [datetime]::Parse($latest.startedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime() -lt $since) {
            throw "Run $($run.runId) heeft geen assessment opgeslagen."
        }
        $assessment = Get-JorAssessment -Tenant $Tenant -Id $latest.id
        if ($OutputPath) {
            Copy-JorAssessmentReport -Assessment $assessment -Destination $OutputPath
        }
        return $assessment
    }

    $context = $JorContext
    $tenantProfile = $context.Tenant
    $config = Get-JorConfig
    $identity = Get-JorIdentity
    $started = [datetime]::UtcNow
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $keys = @(if ($Category) { $script:JorAssessmentCategories.Keys | Where-Object { $_ -in $Category } } else { $script:JorAssessmentCategories.Keys })

    # A unique, sortable id: the local date and time, with a suffix within the same second.
    $root = Get-JorAssessmentFolder -Tenant $tenantProfile.id -Create
    $id = [datetime]::Now.ToString('yyyy-MM-dd_HHmmss', [cultureinfo]::InvariantCulture)
    $suffix = 1
    $candidate = $id
    while (Test-Path -LiteralPath (Join-Path $root $candidate)) {
        $suffix++
        $candidate = "$id-$suffix"
    }
    $id = $candidate

    $assessment = [pscustomobject]@{
        PSTypeName = 'JorShell.Assessment'
        Id         = $id
        Tenant     = $tenantProfile
        Context    = $context
        Settings   = Get-JorAssessmentSetting
        Features   = @{}
        Category   = $null
        Findings   = [System.Collections.Generic.List[object]]::new()
        Cache      = @{}
        Datasets   = [System.Collections.Generic.List[object]]::new()
    }
    $assessment.Features = Get-JorAssessmentFeature -Assessment $assessment
    $known = @($assessment.Features.Keys | Where-Object { $null -ne $assessment.Features[$_] })
    if ($known.Count -gt 0) {
        $present = @($script:JorAssessmentFeatures.Keys | Where-Object { $assessment.Features[$_] } | ForEach-Object { $script:JorAssessmentFeatures[$_].Label })
        Write-JorLog -Message ('Licenties: {0}.' -f $(if ($present.Count -gt 0) { $present -join ', ' } else { 'geen Entra ID P1/P2 en geen Intune' }))
    }
    if (-not $context.Services.Contains('Exchange')) {
        Write-JorLog -Level Warn -Message 'Exchange Online is niet verbonden: de Exchange-controles worden overgeslagen.'
    }

    foreach ($key in $keys) {
        $definition = $script:JorAssessmentCategories[$key]
        $assessment.Category = $definition.Label
        $file = Join-Path $config.CollectorsPath "$key.ps1"
        if (-not (Test-Path -LiteralPath $file)) {
            Write-JorLog -Level Warn -Message "Collector $key.ps1 ontbreekt in $($config.CollectorsPath)."
            continue
        }
        Write-JorLog -Message "== $($definition.Label) =="
        $before = $assessment.Findings.Count
        try {
            # Outside this module's session state, like actions: collectors only see the public commands.
            $sandbox = [psmoduleinfo]::new($true)
            $null = & $sandbox { param($Path, $Context, $State) & $Path -JorContext $Context -Assessment $State -ErrorAction Stop } $file $context $assessment
        }
        catch {
            Write-JorLog -Level Error -Message "Collector $($definition.Label) stopte: $($_.Exception.Message)"
            $assessment.Findings.Add((New-JorFinding -Id "$($definition.Prefix)-00" -Category $definition.Label -Title "Collector $($definition.Label)" -Severity Info -Status Error `
                        -Detail "De collector stopte voortijdig; controles daarna ontbreken: $($_.Exception.Message)"))
        }
        Write-JorLog -Message ("{0}: {1} controle(s)." -f $definition.Label, ($assessment.Findings.Count - $before))
    }

    $order = @($script:JorAssessmentCategories.Keys | ForEach-Object { $script:JorAssessmentCategories[$_].Label })
    $findings = @($assessment.Findings | Sort-Object -Property @{ Expression = { [array]::IndexOf($order, $_.category) } }, id |
            ForEach-Object {
                $item = [ordered]@{}
                foreach ($property in $_.PSObject.Properties) { $item[$property.Name] = $property.Value }
                $item['defaultSeverity'] = $null
                $item['exception'] = $null
                [pscustomobject]$item
            })
    # Exceptions as a snapshot of this run, on the local date it started.
    Resolve-JorAssessmentExceptionFinding -Findings $findings -Exceptions (Read-JorAssessmentException -Tenant $tenantProfile.id) -RunDate $started.ToLocalTime().Date
    $summary = Measure-JorAssessmentScore -Findings $findings
    $coverage = Measure-JorAssessmentCoverage -Findings $findings
    $partial = $keys.Count -lt $script:JorAssessmentCategories.Count
    $history = @(Get-JorAssessment -Tenant $tenantProfile.id)
    $previous = $history | Select-Object -First 1
    $comparison = if ($previous) {
        $full = Get-JorAssessment -Tenant $tenantProfile.id -Id $previous.id
        if ($full) { Compare-JorAssessmentFinding -Current $findings -Previous $full }
    }

    $finished = [datetime]::UtcNow
    $null = Save-JorAssessmentSnapshot -Assessment $assessment -Scope $keys -StartedAt $started -FinishedAt $finished -Version $config.Version
    $account = if ($context.Account) { [string]$context.Account } elseif ($context.AppId) { "app $($context.AppId) (JorShell-Reader)" } else { $null }
    $record = [ordered]@{
        schema     = 1
        id         = $id
        version    = $config.Version
        tenant     = [ordered]@{
            id            = $tenantProfile.id
            displayName   = $tenantProfile.displayName
            tenantId      = $tenantProfile.tenantId
            primaryDomain = $tenantProfile.primaryDomain
        }
        startedAt  = $started.ToString('o')
        finishedAt = $finished.ToString('o')
        durationMs = $stopwatch.ElapsedMilliseconds
        user       = $identity.User
        computer   = $identity.Computer
        account    = $account
        runId      = $null
        partial    = $partial
        categories = @($keys | ForEach-Object { $script:JorAssessmentCategories[$_].Label })
        features   = $assessment.Features
        exchange   = [bool]$context.Services.Contains('Exchange')
        settings   = $assessment.Settings
        summary    = $summary
        coverage   = $coverage
        snapshotId = $id
        frameworks = @(Measure-JorFrameworkScore -Findings $findings)
        trend      = @(Get-JorAssessmentTrend -History $history -Id $id -StartedAt $started.ToString('o') -Score $summary.score -Partial $partial)
        comparison = $comparison
        findings   = $findings
    }
    $folder = Save-JorAssessment -Record $record

    $counts = $summary.counts
    Write-JorLog -Message ('Score {0}: {1} niet in orde, {2} aandachtspunt(en), {3} in orde, {4} niet van toepassing, {5} fout(en). Dekking {6}.' -f `
        $(if ($null -ne $summary.score) { "$($summary.score)%" } else { 'onbekend' }), $counts.Fail, $counts.Warning, $counts.Pass, $counts.NotApplicable, $counts.Error,
        $(if ($coverage -and $null -ne $coverage.percent) { "$($coverage.percent)%" } else { 'onbekend' }))
    if ($comparison) {
        Write-JorLog -Message ('Sinds {0}: {1} nieuw, {2} opgelost, {3} ongewijzigd.' -f $comparison.previousId, @($comparison.new).Count, @($comparison.resolved).Count, @($comparison.unchanged).Count)
    }
    Write-JorLog -Message "Rapport opgeslagen in $folder."

    $result = Get-JorAssessment -Tenant $tenantProfile.id -Id $id
    if ($OutputPath) {
        Copy-JorAssessmentReport -Assessment $result -Destination $OutputPath
    }
    $result
}
