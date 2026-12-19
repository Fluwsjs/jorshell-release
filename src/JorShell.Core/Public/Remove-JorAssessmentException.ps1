function Remove-JorAssessmentException {
    <#
    .SYNOPSIS
        Removes the assessment exception of one check for a tenant.
    .DESCRIPTION
        Writes the file in one go and audits the removal. Throws a recognisable error
        (Data['JorNotFound']) when the check has no exception, and never writes a broken file.
    .PARAMETER Tenant
        Tenant id.
    .PARAMETER CheckId
        The check, for example ID-08.
    .EXAMPLE
        Remove-JorAssessmentException -Tenant contoso -CheckId CA-03
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-zA-Z0-9-]{1,40}$')]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [string]
        $CheckId
    )

    $tenantId = $Tenant.ToLowerInvariant()
    $items = Read-JorAssessmentExceptionFile -Tenant $tenantId
    if (-not $items.Contains($CheckId)) {
        $exception = [System.Management.Automation.ItemNotFoundException]::new("Controle $CheckId heeft geen uitzondering.")
        $exception.Data['JorNotFound'] = $true
        throw $exception
    }
    if (-not $PSCmdlet.ShouldProcess("$CheckId ($tenantId)", 'Uitzondering verwijderen')) {
        return
    }
    $items.Remove($CheckId)
    Write-JorJsonFile -Path (Get-JorAssessmentExceptionFile -Tenant $tenantId) -Value ([ordered]@{ exceptions = $items }) -Depth 10
    Write-JorAudit -Tenant $tenantId -Action 'jorshell.assessment.exception.delete' -Result Success -Parameters @{ checkId = $CheckId } -Detail "Uitzondering op $CheckId verwijderd."
}
