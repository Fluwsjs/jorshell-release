function Get-JorDossier {
    <#
    .SYNOPSIS
        Reads the on- and offboarding dossiers of a tenant.
    .DESCRIPTION
        A dossier keeps one on- or offboarding together: who, the date, the runs of the workflow,
        the checklist of the tenant and job profile, and follow-ups such as 'Onboarding afronden'.
        JorShell starts one when a workflow is executed (not a preview) or planned with
        New-JorDossier. Each dossier is a JSON file in data/<tenant>/dossiers. Status: planned
        (no run yet), active (open tasks) or done.
    .PARAMETER Tenant
        Tenant id.
    .PARAMETER Id
        One dossier; nothing is returned when it does not exist.
    .OUTPUTS
        Dictionaries with id, kind, name, user, date, roleTemplate, ticket, requestedBy, values,
        status, runs, tasks, createdAt, createdBy and updatedAt; sorted by date.
    .EXAMPLE
        Get-JorDossier -Tenant contoso | Where-Object { $_.status -ne 'done' }

        The on- and offboardings that still have something open.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [ValidatePattern('^\d{8}-\d{6}-[0-9a-f]{6}$')]
        [string]
        $Id
    )

    $all = @(Read-JorDossierFile -Tenant $Tenant)
    if ($Id) {
        return $all.Where({ $_['id'] -eq $Id }, 'First') | Select-Object -First 1
    }
    $all | Sort-Object { [string]$_['date'] }, { [string]$_['createdAt'] }
}
