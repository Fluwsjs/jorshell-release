# On- and offboarding dossiers: list, plan, tick off tasks, remove. Nothing here changes a tenant.

function Invoke-JorDossierListHandler {
    <#
    .SYNOPSIS
        GET /api/tenants/:id/dossiers: the on- and offboarding dossiers of a tenant.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id
    )

    if (-not (Find-JorTenantProfile -Id $Id)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    New-JorApiResult -Body ([ordered]@{ dossiers = @(Get-JorDossier -Tenant $Id.ToLowerInvariant()) })
}

function Invoke-JorDossierCreateHandler {
    <#
    .SYNOPSIS
        POST /api/tenants/:id/dossiers: plans an on- or offboarding ({ kind, values }).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        $Body
    )

    if (-not (Find-JorTenantProfile -Id $Id)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    $kind = Get-JorApiBodyValue -Body $Body -Name 'kind'
    if ($kind -notin 'onboarding', 'offboarding') {
        return New-JorApiResult -StatusCode 400 -Body @{ error = "'kind' moet onboarding of offboarding zijn." }
    }
    $given = Get-JorApiBodyValue -Body $Body -Name 'values'
    $values = [ordered]@{}
    if ($given -is [System.Collections.IDictionary]) { foreach ($key in $given.Keys) { $values[[string]$key] = $given[$key] } }
    elseif ($given -is [pscustomobject]) { foreach ($property in $given.PSObject.Properties) { $values[$property.Name] = $property.Value } }
    else { return New-JorApiResult -StatusCode 400 -Body @{ error = "'values' moet een object zijn met de waarden van het formulier." } }
    try {
        $dossier = New-JorDossier -Tenant $Id.ToLowerInvariant() -Kind $kind -Values $values -Confirm:$false
    }
    catch [System.ArgumentException] {
        return New-JorApiResult -StatusCode 400 -Body @{ error = $_.Exception.Message }
    }
    New-JorApiResult -Body ([ordered]@{ dossier = $dossier })
}

function Invoke-JorDossierUpdateHandler {
    <#
    .SYNOPSIS
        PATCH /api/tenants/:id/dossiers/:dossierId: ticks a task off or on ({ taskId, done }) or adds one ({ text, due }).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $DossierId,

        $Body
    )

    if (-not (Find-JorTenantProfile -Id $Id)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    $taskId = Get-JorApiBodyValue -Body $Body -Name 'taskId'
    $done = Get-JorApiBodyValue -Body $Body -Name 'done'
    $text = Get-JorApiBodyValue -Body $Body -Name 'text'
    $due = Get-JorApiBodyValue -Body $Body -Name 'due'
    $change = @{ Tenant = $Id.ToLowerInvariant(); Id = $DossierId; Confirm = $false }
    if ($null -ne $taskId) {
        if ($taskId -isnot [string] -or $taskId -notmatch '^[0-9a-f]{8}$' -or $done -isnot [bool]) {
            return New-JorApiResult -StatusCode 400 -Body @{ error = "Stuur 'taskId' en 'done' (true of false)." }
        }
        $change['TaskId'] = $taskId
        $change['Done'] = $done
    }
    else {
        if ($text -isnot [string] -or -not $text.Trim() -or $text.Length -gt 200) {
            return New-JorApiResult -StatusCode 400 -Body @{ error = 'Een taak heeft een tekst van hooguit 200 tekens.' }
        }
        if ($null -ne $due -and ($due -isnot [string] -or $due -notmatch '^(\d{4}-\d{2}-\d{2})?$')) {
            return New-JorApiResult -StatusCode 400 -Body @{ error = "'due' is een datum (jjjj-mm-dd) of leeg." }
        }
        $change['Text'] = $text.Trim()
        $change['Due'] = [string]$due
    }
    try {
        $dossier = Set-JorDossierTask @change
    }
    catch [System.Management.Automation.ItemNotFoundException] {
        return New-JorApiResult -StatusCode 404 -Body @{ error = $_.Exception.Message }
    }
    New-JorApiResult -Body ([ordered]@{ dossier = $dossier })
}

function Invoke-JorDossierRemoveHandler {
    <#
    .SYNOPSIS
        DELETE /api/tenants/:id/dossiers/:dossierId: removes a dossier (the runs stay in the history).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $DossierId
    )

    if (-not (Find-JorTenantProfile -Id $Id)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    try {
        Remove-JorDossier -Tenant $Id.ToLowerInvariant() -Id $DossierId -Confirm:$false
    }
    catch [System.Management.Automation.ItemNotFoundException] {
        return New-JorApiResult -StatusCode 404 -Body @{ error = $_.Exception.Message }
    }
    New-JorApiResult -Body ([ordered]@{ removed = $DossierId })
}
