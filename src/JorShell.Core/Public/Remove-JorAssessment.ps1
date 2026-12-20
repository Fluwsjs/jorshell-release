function Remove-JorAssessment {
    <#
    .SYNOPSIS
        Removes one stored assessment of a tenant, with its reports and its snapshot.
    .DESCRIPTION
        Removes data/<tenant>/assessments/<id> (assessment, summary and reports) and
        data/<tenant>/snapshots/<id>, and audits it (jorshell.assessment.delete). The newest complete
        assessment cannot be removed: the next assessment compares with it, as the cleanup keeps it
        too (Clear-JorRunHistory). Throws a recognisable error: Data['JorNotFound'] when the
        assessment does not exist, Data['JorConflict'] when it is the one that must stay.
    .PARAMETER Tenant
        Id of the tenant profile.
    .PARAMETER Id
        Id of the assessment, for example 2026-12-10_143005.
    .EXAMPLE
        Remove-JorAssessment -Tenant contoso -Id 2026-12-10_143005
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-zA-Z0-9-]{1,40}$')]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [ValidatePattern('^\d{4}-\d{2}-\d{2}_\d{6}(-\d{1,2})?$')]
        [string]
        $Id
    )

    $tenantId = $Tenant.ToLowerInvariant()
    $root = Get-JorAssessmentFolder -Tenant $tenantId
    $folder = Join-Path $root $Id
    if (-not (Test-Path -LiteralPath (Join-Path $folder 'assessment.json'))) {
        $exception = [System.Management.Automation.ItemNotFoundException]::new('Dit assessment bestaat niet.')
        $exception.Data['JorNotFound'] = $true
        throw $exception
    }
    if ($Id -eq (Get-JorKeptAssessmentId -AssessmentsPath $root)) {
        $exception = [System.InvalidOperationException]::new('Dit is het nieuwste volledige assessment: het volgende assessment vergelijkt ermee, daarom blijft het bewaard. Voer eerst een nieuw assessment uit.')
        $exception.Data['JorConflict'] = $true
        throw $exception
    }
    if (-not $PSCmdlet.ShouldProcess("$Id ($tenantId)", 'Assessment verwijderen, met rapporten en snapshot')) {
        return
    }
    # The snapshot first: should removing the assessment then fail, it is still listed and can be removed again.
    $snapshot = Join-Path (Get-JorTenantDataPath -Tenant $tenantId -ChildPath 'snapshots') $Id
    if (Test-Path -LiteralPath $snapshot) {
        Remove-Item -LiteralPath $snapshot -Recurse -Force -ErrorAction Stop
    }
    Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction Stop
    Write-JorAudit -Tenant $tenantId -Action 'jorshell.assessment.delete' -Result Success -Parameters @{ assessmentId = $Id } `
        -Detail "Assessment $Id verwijderd, met rapporten en snapshot."
}
