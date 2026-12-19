function Invoke-JorCheck {
    <#
    .SYNOPSIS
        Runs one check of the tenant assessment and records its finding.
    .DESCRIPTION
        For collectors (assessment/collectors). The script block reads what it needs and returns
        a hashtable with Status (Pass, Fail, Warning, NotApplicable, NotLicensed, PermissionDenied)
        and optionally Detail, Recommendation, AffectedObjects, Severity (to override the default)
        and Evidence (@{ observed = '...'; expected = '...' }).

        Invoke-JorCheck takes care of the rest:
        - a check whose licence (-Requires) the tenant lacks gets NotLicensed with an
          explanation, without running;
        - a check that needs Exchange Online (-Service Exchange) without a connection gets
          Skipped;
        - an error in the script block becomes NotLicensed when Graph says a licence is missing,
          PermissionDenied when a permission or role is missing, and Error otherwise. One failing
          check never stops the assessment.
        The finding is added to the assessment; nothing is returned.
    .PARAMETER Assessment
        The assessment the collector received (-Assessment).
    .PARAMETER Id
        Unique id: the prefix of the category and a number, for example ID-03.
    .PARAMETER Severity
        How serious it is when the check fails.
    .PARAMETER Recommendation
        What to do when the check fails. The script block can replace it.
    .PARAMETER Requires
        Licence features: EntraP1, EntraP2, Intune or DefenderO365.
    .PARAMETER Service
        Exchange when the check uses Exchange Online cmdlets.
    .PARAMETER Tags
        Framework labels, for example SCuBA:MS.AAD.3.2v2. Only labels that trace back to the
        baseline, with their source in docs/assessment-frameworks.md.
    .PARAMETER Effort
        QuickWin, ShortTerm or Project. Required unless Severity is Info.
    .PARAMETER Impact
        One sentence in plain language on why this matters (max. 200 characters). Required unless
        Severity is Info.
    .EXAMPLE
        Invoke-JorCheck -Assessment $Assessment -Id 'ID-03' -Title 'Aantal Global Administrators' -Severity High -ScriptBlock {
            @{ Status = 'Pass'; Detail = '3 Global Administrators.' }
        }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Assessment')]
        $Assessment,

        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Z]{2,4}-\d{2,3}$')]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Title,

        [Parameter(Mandatory)]
        [ValidateSet('Critical', 'High', 'Medium', 'Low', 'Info')]
        [string]
        $Severity,

        [string]
        $Recommendation,

        [string]
        $Reference,

        [ValidateSet('EntraP1', 'EntraP2', 'Intune', 'DefenderO365')]
        [string[]]
        $Requires = @(),

        [ValidateSet('Exchange')]
        [string[]]
        $Service = @(),

        [ValidatePattern('^(CIS|SCuBA):[A-Za-z0-9.]+$')]
        [string[]]
        $Tags = @(),

        [ValidateSet('QuickWin', 'ShortTerm', 'Project')]
        [string]
        $Effort,

        [ValidateLength(1, 200)]
        [string]
        $Impact,

        [Parameter(Mandatory)]
        [scriptblock]
        $ScriptBlock
    )

    # A programming error in the collector, not a finding.
    if ($Severity -ne 'Info' -and (-not $Effort -or -not $Impact)) {
        throw "Controle $Id mist -Effort of -Impact (verplicht als de ernst niet Info is)."
    }

    if (@($Assessment.Findings | Where-Object { $_.id -eq $Id }).Count -gt 0) {
        throw "Controle $Id bestaat al in dit assessment."
    }
    $finding = @{
        Id             = $Id
        Category       = $Assessment.Category
        Title          = $Title
        Severity       = $Severity
        Recommendation = $Recommendation
        Reference      = $Reference
        Tags           = $Tags
        Effort         = $Effort
        Impact         = $Impact
    }

    $missing = @($Requires | Where-Object { $Assessment.Features[$_] -eq $false })
    $serviceMissing = @($Service | Where-Object { -not $Assessment.Context.Services.Contains($_) })
    if ($missing.Count -gt 0) {
        $labels = ($missing | ForEach-Object { (Get-JorAssessmentFeatureLabel -Name $_) }) -join ' en '
        $finding.Status = 'NotLicensed'
        $finding.Detail = "Vereist $labels; deze tenant heeft die licentie niet."
    }
    elseif ($serviceMissing.Count -gt 0) {
        $finding.Status = 'Skipped'
        $finding.Detail = 'Exchange Online was niet verbonden tijdens dit assessment. Meld je aan met Exchange Online en draai het opnieuw.'
    }
    else {
        Write-JorLog -Message "Controle ${Id}: $Title"
        try {
            $result = @(& $ScriptBlock) | Where-Object { $_ -is [System.Collections.IDictionary] } | Select-Object -Last 1
            if (-not $result -or -not $result.Contains('Status')) {
                throw "controle $Id gaf geen Status terug."
            }
            foreach ($key in 'Status', 'Detail', 'Recommendation', 'AffectedObjects', 'Severity', 'Evidence') {
                if ($result.Contains($key) -and $null -ne $result[$key]) {
                    $finding[$key] = $result[$key]
                }
            }
        }
        catch {
            $resolved = Resolve-JorCheckError -Message $_.Exception.Message
            $finding.Status = $resolved.Status
            $finding.Detail = $resolved.Detail
            $finding.Remove('AffectedObjects')
            $finding.Remove('Evidence')
            $level = if ($resolved.Status -eq 'Error') { 'Warn' } else { 'Info' }
            Write-JorLog -Level $level -Message "Controle ${Id}: $($resolved.Detail)"
        }
    }
    $Assessment.Findings.Add((New-JorFinding @finding))
}

