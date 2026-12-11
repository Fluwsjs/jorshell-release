# Job profiles of the onboarding workflow (config/roletemplates.json): validation shared by
# Get-JorRoleTemplate and Set-JorRoleTemplate.

function ConvertFrom-JorRoleTemplateSection {
    <#
    .SYNOPSIS
        Validates and normalizes the section of one tenant in config/roletemplates.json.
    .OUTPUTS
        PSCustomObject with Defaults, Profiles (valid profiles only) and Problems.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [AllowNull()]
        $Section,

        [string[]]
        $Problem = @()
    )

    $problems = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $Problem) { $problems.Add($item) }
    $section = $Section
    $defaults = [ordered]@{
        usageLocation      = 'NL'
        upnFormat          = '{voornaam}.{achternaam}'
        companyName        = $null
        mailboxWaitMinutes = 15
        passwordLength     = 16
        tapLifetimeHours   = 8
        onboardingChecklist  = @()
        offboardingChecklist = @()
        onPrem             = [ordered]@{ ou = $null; syncServer = $null; remoteRoutingDomain = $null }
    }
    $profiles = [System.Collections.Generic.List[object]]::new()

    $isText = { param($Value) $Value -is [string] -and -not [string]::IsNullOrWhiteSpace($Value) }
    $toList = {
        param($Value, [string]$Field)
        if ($null -eq $Value) { return , @() }
        $items = @($Value)
        if ($Value -is [string] -or @($items | Where-Object { -not (& $isText $_) }).Count -gt 0) {
            $problems.Add("${Field}: moet een lijst met namen zijn.")
            return , @()
        }
        , @($items | ForEach-Object { $_.Trim() } | Select-Object -Unique)
    }

    if ($null -ne $section -and $section -isnot [System.Collections.IDictionary]) {
        $problems.Add("Tenant '$Tenant': moet een object met 'defaults' en 'profiles' zijn.")
        $section = $null
    }
    if ($section) {
        foreach ($key in $section.Keys) {
            if ($key -notin 'defaults', 'profiles' -and -not ([string]$key).StartsWith('_')) {
                $problems.Add("Tenant '$Tenant': onbekend veld '$key'.")
            }
        }
        $given = $section['defaults']
        if ($given -is [System.Collections.IDictionary]) {
            foreach ($key in $given.Keys) {
                if (([string]$key).StartsWith('_')) { continue }
                $value = $given[$key]
                switch ($key) {
                    'usageLocation' {
                        if ($value -is [string] -and $value -match '^[A-Za-z]{2}$') { $defaults.usageLocation = $value.ToUpperInvariant() }
                        else { $problems.Add("defaults.usageLocation: twee letters, zoals NL.") }
                    }
                    'upnFormat' {
                        if ($value -is [string] -and $value -match '\{(voornaam|v)\}|\{achternaam\}' -and $value -match '^[a-z0-9.{}_-]+$') { $defaults.upnFormat = $value }
                        else { $problems.Add("defaults.upnFormat: gebruik {voornaam}, {achternaam} en/of {v}, bijvoorbeeld {voornaam}.{achternaam}.") }
                    }
                    'companyName' {
                        if ($null -eq $value -or ($value -is [string] -and -not $value.Trim())) { $defaults.companyName = $null }
                        elseif (& $isText $value) { $defaults.companyName = $value.Trim() }
                        else { $problems.Add('defaults.companyName: moet tekst zijn.') }
                    }
                    'mailboxWaitMinutes' {
                        if ((Test-JorIntegerValue -Value $value) -and [int]$value -ge 0 -and [int]$value -le 30) { $defaults.mailboxWaitMinutes = [int]$value }
                        else { $problems.Add('defaults.mailboxWaitMinutes: een geheel getal van 0 tot en met 30.') }
                    }
                    'passwordLength' {
                        if ((Test-JorIntegerValue -Value $value) -and [int]$value -ge 12 -and [int]$value -le 64) { $defaults.passwordLength = [int]$value }
                        else { $problems.Add('defaults.passwordLength: een geheel getal van 12 tot en met 64.') }
                    }
                    'tapLifetimeHours' {
                        if ((Test-JorIntegerValue -Value $value) -and [int]$value -ge 1 -and [int]$value -le 24) { $defaults.tapLifetimeHours = [int]$value }
                        else { $problems.Add('defaults.tapLifetimeHours: een geheel getal van 1 tot en met 24.') }
                    }
                    'onPrem' {
                        if ($value -isnot [System.Collections.IDictionary]) {
                            $problems.Add('defaults.onPrem: moet een object zijn (ou, syncServer, remoteRoutingDomain).')
                            continue
                        }
                        foreach ($name in $value.Keys) {
                            if (([string]$name).StartsWith('_')) { continue }
                            if ($name -notin 'ou', 'syncServer', 'remoteRoutingDomain') { $problems.Add("defaults.onPrem: onbekend veld '$name'.") }
                            elseif ($null -eq $value[$name] -or ($value[$name] -is [string] -and -not $value[$name].Trim())) { continue }
                            elseif (& $isText $value[$name]) { $defaults.onPrem[$name] = ([string]$value[$name]).Trim() }
                            else { $problems.Add("defaults.onPrem.${name}: moet tekst zijn.") }
                        }
                    }
                    { $_ -in 'onboardingChecklist', 'offboardingChecklist' } { $defaults[$key] = & $toList $value "defaults.$key" }
                    default { $problems.Add("defaults: onbekend veld '$key'.") }
                }
            }
        }
        elseif ($null -ne $given) {
            $problems.Add("Tenant '$Tenant': 'defaults' moet een object zijn.")
        }

        $ids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $index = 0
        foreach ($item in @($section['profiles'])) {
            $index++
            if ($null -eq $item) { continue }
            $field = "profiles[$index]"
            if ($item -isnot [System.Collections.IDictionary]) {
                $problems.Add("${field}: moet een object zijn.")
                continue
            }
            $before = $problems.Count
            $profileId = $item['id']
            if ($profileId -isnot [string] -or $profileId -cnotmatch '^[a-z0-9][a-z0-9-]{0,49}$') {
                $problems.Add("${field}: 'id' is verplicht: kleine letters, cijfers en streepjes.")
            }
            elseif (-not $ids.Add($profileId)) {
                $problems.Add("${field}: id '$profileId' staat er dubbel in.")
            }
            else {
                $field = "Profiel '$profileId'"
            }
            if (-not (& $isText $item['name'])) {
                $problems.Add("${field}: 'name' is verplicht.")
            }
            $known = 'id', 'name', 'description', 'department', 'jobTitle', 'groups', 'licenses', 'adGroups', 'distributionLists', 'sharedMailboxes', 'teams', 'checklist'
            foreach ($key in $item.Keys) {
                if ($key -notin $known -and -not ([string]$key).StartsWith('_')) {
                    $problems.Add("${field}: onbekend veld '$key'.")
                }
            }
            foreach ($key in 'description', 'department', 'jobTitle') {
                if ($item.Contains($key) -and $null -ne $item[$key] -and $item[$key] -isnot [string]) {
                    $problems.Add("${field}: '$key' moet tekst zijn.")
                }
            }
            $mailboxes = [System.Collections.Generic.List[object]]::new()
            foreach ($entry in @($item['sharedMailboxes'])) {
                if ($null -eq $entry) { continue }
                if (& $isText $entry) {
                    $mailboxes.Add([ordered]@{ mailbox = $entry.Trim(); sendAs = $false })
                }
                elseif ($entry -is [System.Collections.IDictionary] -and (& $isText $entry['mailbox']) -and ($null -eq $entry['sendAs'] -or $entry['sendAs'] -is [bool])) {
                    $mailboxes.Add([ordered]@{ mailbox = ([string]$entry['mailbox']).Trim(); sendAs = [bool]$entry['sendAs'] })
                }
                else {
                    $problems.Add("${field}: 'sharedMailboxes' bevat adressen of objecten { mailbox, sendAs }.")
                }
            }
            $templateProfile = [ordered]@{
                id                = $profileId
                name              = if (& $isText $item['name']) { $item['name'].Trim() } else { $null }
                description       = if (& $isText $item['description']) { $item['description'].Trim() } else { $null }
                department        = if (& $isText $item['department']) { $item['department'].Trim() } else { $null }
                jobTitle          = if (& $isText $item['jobTitle']) { $item['jobTitle'].Trim() } else { $null }
                groups            = & $toList $item['groups'] "${field}: 'groups'"
                licenses          = & $toList $item['licenses'] "${field}: 'licenses'"
                adGroups          = & $toList $item['adGroups'] "${field}: 'adGroups'"
                distributionLists = & $toList $item['distributionLists'] "${field}: 'distributionLists'"
                sharedMailboxes   = $mailboxes.ToArray()
                teams             = & $toList $item['teams'] "${field}: 'teams'"
                checklist         = & $toList $item['checklist'] "${field}: 'checklist'"
            }
            if ($problems.Count -eq $before) {
                $profiles.Add($templateProfile)
            }
        }
    }

    [pscustomobject]@{
        Defaults = $defaults
        Profiles = $profiles.ToArray()
        Problems = $problems.ToArray()
    }
}
