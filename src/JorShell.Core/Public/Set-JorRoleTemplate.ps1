function Set-JorRoleTemplate {
    <#
    .SYNOPSIS
        Saves the defaults and job profiles of one tenant in config/roletemplates.json.
    .DESCRIPTION
        Replaces the section of the tenant (defaults and profiles) after checking it with the
        same rules as Get-JorRoleTemplate; nothing is written when there is a problem. The
        sections of other tenants and comment keys (starting with _) stay as they are. The
        file is written in one go, so a crash never leaves half a file. One audit record
        (jorshell.roletemplates.update) is written.
    .PARAMETER Tenant
        Tenant id.
    .PARAMETER Defaults
        usageLocation, upnFormat, companyName, mailboxWaitMinutes, passwordLength,
        tapLifetimeHours, onboardingChecklist, offboardingChecklist and onPrem (ou, syncServer,
        remoteRoutingDomain). Fields left out get the default value.
    .PARAMETER Profiles
        The job profiles: id, name, description, department, jobTitle, groups, adGroups,
        distributionLists, sharedMailboxes ({ mailbox, sendAs } or an address) and teams.
    .OUTPUTS
        The saved section, as Get-JorRoleTemplate returns it.
    .EXAMPLE
        $templates = Get-JorRoleTemplate -Tenant contoso
        Set-JorRoleTemplate -Tenant contoso -Defaults $templates.Defaults -Profiles ($templates.Profiles + @{ id = 'stage'; name = 'Stagiair'; groups = @('SG-Stage') })
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])?$')]
        [string]
        $Tenant,

        [AllowNull()]
        $Defaults,

        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]
        $Profiles = @()
    )

    # Objects from the API or the console become plain hashtables, as when read from the file.
    $toHashtable = {
        param($Value)
        if ($null -eq $Value) { return $null }
        ConvertTo-Json -InputObject $Value -Depth 10 -Compress | ConvertFrom-Json -AsHashtable -Depth 20
    }
    $given = [ordered]@{
        defaults = if ($null -ne $Defaults) { & $toHashtable $Defaults } else { [ordered]@{} }
        profiles = @(foreach ($item in @($Profiles)) { if ($null -ne $item) { & $toHashtable $item } })
    }
    $checked = ConvertFrom-JorRoleTemplateSection -Tenant $Tenant -Section $given
    if ($checked.Problems.Count -gt 0) {
        $exception = [System.InvalidOperationException]::new("De functieprofielen zijn niet opgeslagen: $($checked.Problems -join ' ')")
        $exception.Data['JorProblems'] = @($checked.Problems)
        throw $exception
    }

    # What is written: every default explicitly, profiles without empty fields.
    $onPrem = [ordered]@{}
    foreach ($key in 'ou', 'syncServer', 'remoteRoutingDomain') {
        if ($checked.Defaults.onPrem[$key]) { $onPrem[$key] = $checked.Defaults.onPrem[$key] }
    }
    $defaultsOut = [ordered]@{
        usageLocation      = $checked.Defaults.usageLocation
        upnFormat          = $checked.Defaults.upnFormat
        mailboxWaitMinutes = $checked.Defaults.mailboxWaitMinutes
        passwordLength     = $checked.Defaults.passwordLength
        tapLifetimeHours   = $checked.Defaults.tapLifetimeHours
    }
    if ($checked.Defaults.companyName) { $defaultsOut['companyName'] = $checked.Defaults.companyName }
    foreach ($key in 'onboardingChecklist', 'offboardingChecklist') {
        if (@($checked.Defaults[$key]).Count -gt 0) { $defaultsOut[$key] = @($checked.Defaults[$key]) }
    }
    if ($onPrem.Count -gt 0) { $defaultsOut['onPrem'] = $onPrem }
    $profilesOut = @(foreach ($item in $checked.Profiles) {
            $entry = [ordered]@{ id = $item.id; name = $item.name }
            foreach ($key in 'description', 'department', 'jobTitle') {
                if ($item[$key]) { $entry[$key] = $item[$key] }
            }
            foreach ($key in 'groups', 'licenses', 'adGroups', 'distributionLists', 'teams', 'checklist') {
                if (@($item[$key]).Count -gt 0) { $entry[$key] = @($item[$key]) }
            }
            if (@($item.sharedMailboxes).Count -gt 0) {
                $entry['sharedMailboxes'] = @($item.sharedMailboxes | ForEach-Object { [ordered]@{ mailbox = $_.mailbox; sendAs = [bool]$_.sendAs } })
            }
            $entry
        })

    $file = (Get-JorConfig).RoleTemplatesFile
    $content = [ordered]@{ tenants = [ordered]@{} }
    if (Test-Path -LiteralPath $file) {
        try {
            $existing = Get-Content -LiteralPath $file -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -Depth 20
        }
        catch {
            throw "config/roletemplates.json bevat geen geldige JSON en wordt niet overschreven. Herstel het bestand eerst: $($_.Exception.Message)"
        }
        if ($existing -is [System.Collections.IDictionary]) {
            $content = $existing
            if ($content['tenants'] -isnot [System.Collections.IDictionary]) {
                throw "config/roletemplates.json heeft geen object 'tenants' en wordt niet overschreven. Herstel het bestand eerst."
            }
        }
    }
    $section = if ($content['tenants'][$Tenant] -is [System.Collections.IDictionary]) { $content['tenants'][$Tenant] } else { [ordered]@{} }
    $section['defaults'] = $defaultsOut
    $section['profiles'] = $profilesOut
    $content['tenants'][$Tenant] = $section

    if (-not $PSCmdlet.ShouldProcess("config/roletemplates.json ($Tenant)", "$($profilesOut.Count) functieprofiel(en) opslaan")) {
        return
    }
    $folder = Split-Path -Parent $file
    if (-not (Test-Path -LiteralPath $folder)) {
        $null = New-Item -ItemType Directory -Path $folder -Force
    }
    Write-JorJsonFile -Path $file -Value $content -Depth 20
    Write-JorAudit -Tenant $Tenant -Action 'jorshell.roletemplates.update' -Result Success `
        -Parameters @{ profiles = @($profilesOut | ForEach-Object { $_.id }) } `
        -Detail "$($profilesOut.Count) functieprofiel(en) opgeslagen."
    Get-JorRoleTemplate -Tenant $Tenant
}
