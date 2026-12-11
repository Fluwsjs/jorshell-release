function New-JorDossier {
    <#
    .SYNOPSIS
        Plans an on- or offboarding: a dossier with a date, before the workflow runs.
    .DESCRIPTION
        The dossier keeps the values of the workflow form and gets the checklist of the tenant
        (and of the job profile, for an onboarding). Nothing changes in the tenant: on the day,
        the web app opens the workflow with these values, and it runs as always (preview first,
        then execute). Writes one audit record (jorshell.dossier.create).
    .PARAMETER Tenant
        Tenant id.
    .PARAMETER Kind
        onboarding or offboarding.
    .PARAMETER Values
        The values for workflow.onboarding (FirstName, LastName and StartDate required) or
        workflow.offboarding (User and LastWorkingDay required): text, numbers, true/false or
        lists of text.
    .OUTPUTS
        The new dossier, as Get-JorDossier returns it.
    .EXAMPLE
        New-JorDossier -Tenant contoso -Kind onboarding -Values @{ FirstName = 'Jan'; LastName = 'Jansen'; StartDate = '2027-01-04'; RoleTemplate = 'verkoop' }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [ValidateSet('onboarding', 'offboarding')]
        [string]
        $Kind,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Values
    )

    $isScalar = { param($Item) $null -eq $Item -or $Item -is [string] -or $Item -is [ValueType] }
    $clean = [ordered]@{}
    foreach ($key in $Values.Keys) {
        $value = $Values[$key]
        if ([string]$key -notmatch '^[A-Za-z][A-Za-z0-9]{0,39}$' -or -not ((& $isScalar $value) -or ($value -is [System.Collections.IList] -and @($value).Where({ -not (& $isScalar $_) }).Count -eq 0))) {
            throw [System.ArgumentException]::new("Waarde '$key' kan niet in een dossier: alleen tekst, getallen, ja/nee of lijsten met tekst.")
        }
        if ($null -ne $value -and [string]$value -ne '') { $clean[[string]$key] = $value }
    }
    $info = Get-JorDossierInfo -Kind $Kind -Values $clean
    $missing = @(if (-not $info.name) { if ($Kind -eq 'onboarding') { 'voornaam en achternaam' } else { 'medewerker' } }
        if (-not $info.date) { if ($Kind -eq 'onboarding') { 'startdatum' } else { 'laatste werkdag' } })
    if ($missing.Count -gt 0) {
        throw [System.ArgumentException]::new("Inplannen kan niet zonder $($missing -join ' en ').")
    }

    $dossier = New-JorDossierRecord -Tenant $Tenant -Kind $Kind -Info $info -Values $clean
    $lock = Enter-JorDossierLock -Tenant $Tenant
    try {
        # A second open dossier for the same person would never get its run: the run goes to one.
        $same = @(Read-JorDossierFile -Tenant $Tenant).Where({ $_['kind'] -eq $Kind -and $_['status'] -ne 'done' -and (($info.user -and $_['user'] -eq $info.user) -or $_['name'] -eq $info.name) }, 'First')
        if ($same.Count -gt 0) {
            throw [System.ArgumentException]::new("Er is al een open $Kind voor $($info.name)$(if ($same[0]['date']) { " ($($same[0]['date']))" }). Verwijder dat dossier eerst als je opnieuw wilt inplannen.")
        }
        if (-not $PSCmdlet.ShouldProcess("$Kind $($info.name) op $($info.date)", 'Inplannen')) {
            return
        }
        Save-JorDossierFile -Tenant $Tenant -Dossier $dossier
        Write-JorAudit -Tenant $Tenant -Action 'jorshell.dossier.create' -Result Success `
            -Parameters ([ordered]@{ dossier = $dossier.id; kind = $Kind; name = $info.name; date = $info.date; ticket = $info.ticket }) `
            -Detail "$(if ($Kind -eq 'onboarding') { 'Onboarding' } else { 'Offboarding' }) van $($info.name) ingepland op $($info.date)."
        $dossier
    }
    finally {
        Exit-JorDossierLock -Lock $lock
    }
}
