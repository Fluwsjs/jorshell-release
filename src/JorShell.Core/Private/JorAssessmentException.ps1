# Assessment exceptions per tenant (data/<tenant>/assessment-exceptions.json): a check can get
# another severity for that tenant, or its risk can be accepted until a date. They apply from the
# next assessment on, as a snapshot in the findings (see Invoke-JorAssessment).

$script:JorExceptionCheckIdPattern = '^[A-Z]{2,4}-\d{2,3}$'
$script:JorExceptionFields = @('severity', 'accepted', 'until', 'reason')

function Get-JorAssessmentExceptionFile {
    <#
    .SYNOPSIS
        The path of the exceptions file of a tenant.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant
    )

    Get-JorTenantDataPath -Tenant $Tenant -ChildPath 'assessment-exceptions.json'
}

function Read-JorAssessmentExceptionFile {
    <#
    .SYNOPSIS
        The exceptions of a tenant (check id -> item). Empty when the file is missing or empty;
        throws a recognisable error (Data['JorCorrupt']) when it is not valid.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant
    )

    $file = Get-JorAssessmentExceptionFile -Tenant $Tenant
    $items = [ordered]@{}
    if (-not (Test-Path -LiteralPath $file)) { return $items }
    $text = Get-Content -LiteralPath $file -Raw -Encoding utf8
    if ([string]::IsNullOrWhiteSpace($text)) { return $items }
    try {
        $content = $text | ConvertFrom-Json -AsHashtable -Depth 10
        if ($content -isnot [System.Collections.IDictionary] -or ($content.Contains('exceptions') -and $content['exceptions'] -isnot [System.Collections.IDictionary])) {
            throw "er is geen object 'exceptions'."
        }
    }
    catch {
        $exception = [System.InvalidOperationException]::new("Het bestand met uitzonderingen van $Tenant is beschadigd en wordt niet gewijzigd. Herstel of verwijder assessment-exceptions.json: $($_.Exception.Message)")
        $exception.Data['JorCorrupt'] = $true
        throw $exception
    }
    if ($content.Contains('exceptions')) {
        foreach ($key in @($content['exceptions'].Keys)) { $items[[string]$key] = $content['exceptions'][$key] }
    }
    $items
}

function Read-JorAssessmentException {
    <#
    .SYNOPSIS
        The exceptions for an assessment run: never throws. A broken file gives no exceptions and a
        warning in the log, so the assessment still runs.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant
    )

    try {
        Read-JorAssessmentExceptionFile -Tenant $Tenant
    }
    catch {
        Write-JorLog -Level Warn -Message "Uitzonderingen niet toegepast: $($_.Exception.Message)"
        [ordered]@{}
    }
}

function ConvertTo-JorAssessmentExceptionItem {
    <#
    .SYNOPSIS
        One stored exception in the shape of the API: checkId, severity, accepted, until, reason,
        updatedAt and updatedBy.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $CheckId,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Item
    )

    [ordered]@{
        checkId   = $CheckId
        severity  = if ($Item['severity']) { [string]$Item['severity'] } else { $null }
        accepted  = $Item['accepted'] -eq $true
        until     = if ($Item['until']) { [string]$Item['until'] } else { $null }
        reason    = [string]$Item['reason']
        updatedAt = [string]$Item['updatedAt']
        updatedBy = [string]$Item['updatedBy']
    }
}

function Test-JorAssessmentExceptionInput {
    <#
    .SYNOPSIS
        Problems ({ field; message }) with the values of one exception; empty when it is valid.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [AllowEmptyString()]
        [string]
        $CheckId,

        [AllowEmptyString()]
        [string]
        $Severity,

        [bool]
        $Accepted,

        [AllowEmptyString()]
        [string]
        $Until,

        [AllowEmptyString()]
        [string]
        $Reason
    )

    $problem = { param($Field, $Message) [ordered]@{ field = $Field; message = $Message } }
    if ($CheckId -cnotmatch $script:JorExceptionCheckIdPattern) {
        & $problem 'checkId' 'Ongeldig controle-id (bijvoorbeeld ID-08).'
    }
    if ($Severity -and $Severity -cnotin @($script:JorSeverityWeight.Keys)) {
        & $problem 'severity' 'Kies een ernst: Critical, High, Medium, Low of Info.'
    }
    $trimmed = ([string]$Reason).Trim()
    if ($trimmed.Length -lt 3 -or $trimmed.Length -gt 500) {
        & $problem 'reason' 'Geef een reden van 3 tot 500 tekens.'
    }
    if ($Accepted) {
        $date = [datetime]::MinValue
        if (-not $Until) {
            & $problem 'until' 'Geef een einddatum voor het geaccepteerde risico.'
        }
        elseif (-not [datetime]::TryParseExact($Until, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$date)) {
            & $problem 'until' 'De einddatum moet een datum zijn (jjjj-mm-dd).'
        }
        else {
            $today = [datetime]::Today
            if ($date -le $today) {
                & $problem 'until' 'De einddatum moet na vandaag liggen.'
            }
            elseif ($date -gt $today.AddMonths(12)) {
                & $problem 'until' 'De einddatum mag hoogstens 12 maanden vooruit liggen.'
            }
        }
    }
    else {
        if ($Until) {
            & $problem 'until' 'Een einddatum hoort alleen bij een geaccepteerd risico.'
        }
        if (-not $Severity) {
            & $problem 'severity' 'Kies een andere ernst of accepteer het risico.'
        }
    }
}

function Resolve-JorAssessmentExceptionFinding {
    <#
    .SYNOPSIS
        Applies the exceptions to the findings of a run: another severity (with defaultSeverity),
        and for Fail and Warning an accepted risk (exception, expired after its end date). The
        status never changes.
    .PARAMETER RunDate
        The local date of the run; an exception still applies on the day of its end date.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Findings,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Exceptions,

        [Parameter(Mandatory)]
        [datetime]
        $RunDate
    )

    foreach ($finding in $Findings) {
        $item = $Exceptions[[string]$finding.id]
        if ($item -isnot [System.Collections.IDictionary]) { continue }
        $severity = [string]$item['severity']
        if ($severity -and $script:JorSeverityWeight.ContainsKey($severity) -and $severity -ne $finding.severity) {
            $finding.defaultSeverity = $finding.severity
            $finding.severity = $severity
        }
        if ($item['accepted'] -eq $true -and $finding.status -in 'Fail', 'Warning') {
            $until = [datetime]::MinValue
            if ([datetime]::TryParseExact([string]$item['until'], 'yyyy-MM-dd', [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$until)) {
                $finding.exception = [ordered]@{ reason = [string]$item['reason']; until = [string]$item['until']; expired = $until.Date -lt $RunDate.Date }
            }
        }
    }
}
