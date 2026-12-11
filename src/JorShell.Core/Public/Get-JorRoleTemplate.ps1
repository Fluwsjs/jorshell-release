function Get-JorRoleTemplate {
    <#
    .SYNOPSIS
        Reads the job profiles (role templates) of a tenant for the onboarding workflow.
    .DESCRIPTION
        config/roletemplates.json holds per tenant id the defaults and the job profiles:

            { "tenants": { "contoso-test": {
                "defaults": { "usageLocation": "NL", "upnFormat": "{voornaam}.{achternaam}" },
                "profiles": [ { "id": "verkoop", "name": "Verkoop", "groups": ["SG-Verkoop"] } ] } } }

        Defaults: usageLocation (two letters, default NL), upnFormat (tokens {voornaam},
        {achternaam}, {v}; default {voornaam}.{achternaam}), companyName, mailboxWaitMinutes
        (0-30, default 15), passwordLength (12-64, default 16), tapLifetimeHours (how long a
        Temporary Access Pass works from the start, 1-24, default 8; the tenant policy can set a
        lower maximum), onboardingChecklist and offboardingChecklist (tasks every dossier of that
        kind gets, see Get-JorDossier) and onPrem (hybrid tenants: ou, syncServer,
        remoteRoutingDomain).

        A profile: id (lowercase, digits, dashes), name, description, department, jobTitle,
        groups (cloud groups, also for licences via groups), licenses (licences assigned directly,
        by SKU part number such as SPB, or skuId), adGroups (on-premises AD groups, hybrid), distributionLists, sharedMailboxes (address, or { mailbox, sendAs }), teams and
        checklist (extra tasks in the onboarding dossier).
        Groups, lists and teams are names, e-mail addresses or object ids.

        Problems in the file (unknown fields, wrong types) are returned in Problems; a profile
        with problems is left out. Keys starting with _ are comments.
    .PARAMETER Tenant
        Tenant id.
    .PARAMETER Id
        Return only this profile; throws when it does not exist.
    .OUTPUTS
        PSCustomObject with Tenant, Defaults, Profiles and Problems; with -Id one profile.
    .EXAMPLE
        (Get-JorRoleTemplate -Tenant contoso-test).Profiles | Select-Object id, name
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])?$')]
        [string]
        $Tenant,

        [ValidatePattern('^[a-z0-9][a-z0-9-]{0,49}$')]
        [string]
        $Id
    )

    $problems = [System.Collections.Generic.List[string]]::new()
    $file = (Get-JorConfig).RoleTemplatesFile
    $section = $null
    if (Test-Path -LiteralPath $file) {
        try {
            $raw = Get-Content -LiteralPath $file -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -Depth 20
        }
        catch {
            throw "config/roletemplates.json bevat geen geldige JSON: $($_.Exception.Message)"
        }
        $tenants = if ($raw -is [System.Collections.IDictionary]) { $raw['tenants'] } else { $null }
        if ($tenants -isnot [System.Collections.IDictionary]) {
            $problems.Add("config/roletemplates.json moet een object 'tenants' hebben (tenant-id -> defaults en profiles).")
        }
        else {
            foreach ($key in $tenants.Keys) {
                if ($key -eq $Tenant) { $section = $tenants[$key] }
            }
        }
    }

    $checked = ConvertFrom-JorRoleTemplateSection -Tenant $Tenant -Section $section -Problem $problems.ToArray()
    $defaults = $checked.Defaults
    $profiles = $checked.Profiles
    $problems = $checked.Problems

    if ($Id) {
        $match = $profiles | Where-Object { $_.id -eq $Id } | Select-Object -First 1
        if (-not $match) {
            $reason = if ($problems.Count -gt 0) { " Problemen in config/roletemplates.json: $($problems -join ' ')" } else { '' }
            throw "Functieprofiel '$Id' bestaat niet voor tenant '$Tenant'.$reason"
        }
        $copy = [ordered]@{}
        foreach ($key in $match.Keys) { $copy[$key] = $match[$key] }
        $copy['defaults'] = $defaults
        return $copy
    }
    [pscustomobject]@{
        Tenant   = $Tenant
        Defaults = $defaults
        Profiles = @($profiles)
        Problems = @($problems)
    }
}
