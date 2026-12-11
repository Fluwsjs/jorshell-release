function Set-JorDossierTask {
    <#
    .SYNOPSIS
        Ticks a task of a dossier off (or on again), or adds a task.
    .DESCRIPTION
        Tasks are the checklist and the follow-ups of an on- or offboarding. A dossier whose
        workflow ran and whose tasks are all done counts as done. Nothing changes in the tenant.
        Writes one audit record (jorshell.dossier.update).
    .PARAMETER Tenant
        Tenant id.
    .PARAMETER Id
        Dossier id.
    .PARAMETER TaskId
        The task to tick off or on.
    .PARAMETER Done
        Done ($true) or open again ($false).
    .PARAMETER Text
        A new task.
    .PARAMETER Due
        Date of the new task (yyyy-MM-dd), optional.
    .OUTPUTS
        The dossier after the change.
    .EXAMPLE
        Set-JorDossierTask -Tenant contoso -Id 20270104-081500-a1b2c3 -Text 'Laptop ophalen' -Due 2027-01-31
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Tick')]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [ValidatePattern('^\d{8}-\d{6}-[0-9a-f]{6}$')]
        [string]
        $Id,

        [Parameter(Mandatory, ParameterSetName = 'Tick')]
        [ValidatePattern('^[0-9a-f]{8}$')]
        [string]
        $TaskId,

        [Parameter(Mandatory, ParameterSetName = 'Tick')]
        [bool]
        $Done,

        [Parameter(Mandatory, ParameterSetName = 'Add')]
        [ValidateLength(1, 200)]
        [string]
        $Text,

        [Parameter(ParameterSetName = 'Add')]
        [AllowEmptyString()]
        [ValidatePattern('^(\d{4}-\d{2}-\d{2})?$')]
        [string]
        $Due
    )

    $lock = Enter-JorDossierLock -Tenant $Tenant
    try {
        $dossier = Get-JorDossier -Tenant $Tenant -Id $Id
        if (-not $dossier) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Dossier '$Id' bestaat niet.")
        }
        $tasks = @(@($dossier['tasks']).Where({ $_ }))
        if ($PSCmdlet.ParameterSetName -eq 'Add') {
            $task = New-JorDossierTask -Text $Text.Trim() -Due $Due
            $tasks += , $task
            $detail = "Taak '$($task.text)' toegevoegd aan het dossier van $($dossier['name'])."
        }
        else {
            $task = $tasks.Where({ $_['id'] -eq $TaskId }, 'First') | Select-Object -First 1
            if (-not $task) {
                throw [System.Management.Automation.ItemNotFoundException]::new("Taak '$TaskId' staat niet in dit dossier.")
            }
            $task['done'] = $Done
            $task['doneAt'] = if ($Done) { [datetime]::UtcNow.ToString('o') } else { $null }
            $task['doneBy'] = if ($Done) { (Get-JorIdentity).User } else { $null }
            $detail = "Taak '$($task['text'])' $(if ($Done) { 'afgevinkt' } else { 'weer open' }) in het dossier van $($dossier['name'])."
        }
        if (-not $PSCmdlet.ShouldProcess("dossier $($dossier['name'])", $detail)) {
            return
        }
        $dossier['tasks'] = $tasks
        Save-JorDossierFile -Tenant $Tenant -Dossier $dossier
        Write-JorAudit -Tenant $Tenant -Action 'jorshell.dossier.update' -Result Success -Parameters ([ordered]@{ dossier = $Id; task = $task['id'] }) -Detail $detail
        $dossier
    }
    finally {
        Exit-JorDossierLock -Lock $lock
    }
}
