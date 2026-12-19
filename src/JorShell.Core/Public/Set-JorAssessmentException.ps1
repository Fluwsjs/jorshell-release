function Set-JorAssessmentException {
    <#
    .SYNOPSIS
        Saves the assessment exception of one check for a tenant.
    .DESCRIPTION
        Replaces the whole item of the check: fields left out are gone. Valid are another severity,
        an accepted risk with an end date (tomorrow up to 12 months ahead), or both; a reason is
        always needed. Problems are thrown with Data['JorProblems'] ({ field; message }) and nothing
        is written. The file is written in one go and the change is audited. It applies from the
        next assessment on.
    .PARAMETER Tenant
        Tenant id.
    .PARAMETER CheckId
        The check, for example ID-08. A check this version does not know is allowed.
    .PARAMETER Severity
        The severity for this tenant.
    .PARAMETER Accepted
        Accept the risk until -Until.
    .PARAMETER Until
        Last day the acceptance applies (yyyy-MM-dd).
    .PARAMETER Reason
        Why (3 to 500 characters).
    .EXAMPLE
        Set-JorAssessmentException -Tenant contoso -CheckId CA-03 -Accepted -Until 2027-06-30 -Reason 'Oude scanner, vervanging in Q2'
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-zA-Z0-9-]{1,40}$')]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $CheckId,

        [AllowEmptyString()]
        [string]
        $Severity,

        [switch]
        $Accepted,

        [AllowEmptyString()]
        [string]
        $Until,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Reason
    )

    $tenantId = $Tenant.ToLowerInvariant()
    $problems = @(Test-JorAssessmentExceptionInput -CheckId $CheckId -Severity $Severity -Accepted $Accepted.IsPresent -Until $Until -Reason $Reason)
    if ($problems.Count -gt 0) {
        $exception = [System.InvalidOperationException]::new("De uitzondering is niet opgeslagen: $(@($problems.message) -join ' ')")
        $exception.Data['JorProblems'] = $problems
        throw $exception
    }
    # Throws on a broken file before anything is written.
    $items = Read-JorAssessmentExceptionFile -Tenant $tenantId
    $item = [ordered]@{}
    if ($Severity) { $item['severity'] = $Severity }
    if ($Accepted) {
        $item['accepted'] = $true
        $item['until'] = $Until
    }
    $item['reason'] = $Reason.Trim()
    $item['updatedAt'] = [datetime]::UtcNow.ToString('o')
    $item['updatedBy'] = (Get-JorIdentity).User
    $items[$CheckId] = $item
    $kind = if ($Severity -and $Accepted) { 'Ernst aangepast en geaccepteerd' } elseif ($Accepted) { 'Geaccepteerd' } else { 'Ernst aangepast' }
    if (-not $PSCmdlet.ShouldProcess("$CheckId ($tenantId)", "Uitzondering opslaan: $kind")) {
        return
    }
    $file = Get-JorAssessmentExceptionFile -Tenant $tenantId
    $folder = Split-Path -Parent $file
    if (-not (Test-Path -LiteralPath $folder)) { $null = New-Item -ItemType Directory -Path $folder -Force }
    Write-JorJsonFile -Path $file -Value ([ordered]@{ exceptions = $items }) -Depth 10
    Write-JorAudit -Tenant $tenantId -Action 'jorshell.assessment.exception.set' -Result Success `
        -Parameters @{ checkId = $CheckId; kind = $kind; severity = $Severity; until = $Until } -Detail $item['reason']
    ConvertTo-JorAssessmentExceptionItem -CheckId $CheckId -Item $item
}
