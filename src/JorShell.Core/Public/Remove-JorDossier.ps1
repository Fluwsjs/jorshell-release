function Remove-JorDossier {
    <#
    .SYNOPSIS
        Removes a dossier, for example a planned onboarding that does not go ahead.
    .DESCRIPTION
        Removes only the dossier file in data/<tenant>/dossiers. Nothing changes in the tenant;
        the runs of the workflow stay in the run history and the audit log. Writes one audit
        record (jorshell.dossier.remove).
    .PARAMETER Tenant
        Tenant id.
    .PARAMETER Id
        Dossier id.
    .EXAMPLE
        Remove-JorDossier -Tenant contoso -Id 20270104-081500-a1b2c3
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [ValidatePattern('^\d{8}-\d{6}-[0-9a-f]{6}$')]
        [string]
        $Id
    )

    $lock = Enter-JorDossierLock -Tenant $Tenant
    try {
        $dossier = Get-JorDossier -Tenant $Tenant -Id $Id
        if (-not $dossier) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Dossier '$Id' bestaat niet.")
        }
        if (-not $PSCmdlet.ShouldProcess("dossier $($dossier['name'])", 'Verwijderen')) {
            return
        }
        Remove-Item -LiteralPath (Join-Path (Get-JorTenantDataPath -Tenant $Tenant -ChildPath 'dossiers') "$Id.json") -Force
        Write-JorAudit -Tenant $Tenant -Action 'jorshell.dossier.remove' -Result Success -Parameters ([ordered]@{ dossier = $Id; kind = $dossier['kind']; name = $dossier['name'] }) `
            -Detail "Dossier van $($dossier['name']) verwijderd ($($dossier['status']))."
    }
    finally {
        Exit-JorDossierLock -Lock $lock
    }
}
