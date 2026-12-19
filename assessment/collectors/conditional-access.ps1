<#
.SYNOPSIS
    Assessment collector Conditional Access: the policies in readable form and the base
    policies every tenant should have.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'Used by the helpers of _shared.ps1.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Assessment')]
    $Assessment
)

. (Join-Path $PSScriptRoot '_shared.ps1')

$stateLabels = @{ enabled = 'Aan'; disabled = 'Uit'; enabledForReportingButNotEnforced = 'Alleen rapporteren' }
$specialNames = @{
    All                                    = 'iedereen'
    None                                   = 'niemand'
    GuestsOrExternalUsers                  = 'gasten en externe gebruikers'
    Office365                              = 'Office 365'
    MicrosoftAdminPortals                  = 'Microsoft-beheerportals'
    '00000002-0000-0ff1-ce00-000000000000' = 'Exchange Online'
    '00000003-0000-0ff1-ce00-000000000000' = 'SharePoint Online'
    '797f4846-ba00-4fd7-ba43-dac1f8f63013' = 'Windows Azure Service Management API'
}

function Resolve-CaName {
    <#
    .SYNOPSIS
        Display names for the ids in the policies: users, groups, roles and apps. Read once.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'ca-names' -ScriptBlock {
        $names = @{}
        $policies = @(Get-AssessmentCaPolicy)
        $objectIds = [System.Collections.Generic.HashSet[string]]::new()
        $roleIds = [System.Collections.Generic.HashSet[string]]::new()
        $appIds = [System.Collections.Generic.HashSet[string]]::new()
        $isGuid = '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$'
        foreach ($policy in $policies) {
            $users = $policy.conditions.users
            foreach ($id in @($users.includeUsers) + @($users.excludeUsers) + @($users.includeGroups) + @($users.excludeGroups)) {
                if ([string]$id -match $isGuid) { $null = $objectIds.Add([string]$id) }
            }
            foreach ($id in @($users.includeRoles) + @($users.excludeRoles)) {
                if ([string]$id -match $isGuid) { $null = $roleIds.Add([string]$id) }
            }
            $apps = $policy.conditions.applications
            foreach ($id in @($apps.includeApplications) + @($apps.excludeApplications)) {
                if ([string]$id -match $isGuid -and -not $specialNames.ContainsKey([string]$id)) { $null = $appIds.Add([string]$id) }
            }
        }
        $ids = @($objectIds)
        for ($i = 0; $i -lt $ids.Count; $i += 1000) {
            $chunk = $ids[$i..([Math]::Min($i + 999, $ids.Count - 1))]
            $body = @{ ids = @($chunk); types = @('user', 'group') }
            foreach ($item in @(Invoke-JorGraph -JorContext $JorContext -Uri 'directoryObjects/getByIds' -Method POST -Body $body -ReadOnlyPost)) {
                $names[[string]$item.id] = Format-AssessmentPrincipal $item
            }
        }
        if ($roleIds.Count -gt 0) {
            foreach ($template in @(Invoke-JorGraph -JorContext $JorContext -Uri 'roleManagement/directory/roleDefinitions?$select=id,templateId,displayName' -All)) {
                $names[[string]$template.templateId] = "$($template.displayName) (rol)"
                $names[[string]$template.id] = "$($template.displayName) (rol)"
            }
        }
        foreach ($appId in @($appIds | Select-Object -First 100)) {
            try {
                $app = Invoke-JorGraph -JorContext $JorContext -Uri "servicePrincipals(appId='$appId')?`$select=displayName"
                $names[$appId] = [string]$app.displayName
            }
            catch {
                $names[$appId] = "app $appId"
            }
        }
        [pscustomobject]@{ Names = $names }
    }
}

function Format-CaList {
    <#
    .SYNOPSIS
        Ids of a policy condition as names.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object[]]
        $Ids
    )

    $names = (Resolve-CaName).Names
    $items = @($Ids | Where-Object { $_ } | ForEach-Object {
            $id = [string]$_
            if ($specialNames.ContainsKey($id)) { $specialNames[$id] } elseif ($names.ContainsKey($id)) { $names[$id] } else { $id }
        })
    $items -join ', '
}

function Format-CaPolicy {
    <#
    .SYNOPSIS
        A policy as one readable line: state, who, which apps, conditions and controls.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $Policy
    )

    $users = $Policy.conditions.users
    $apps = $Policy.conditions.applications
    $parts = [System.Collections.Generic.List[string]]::new()
    $who = (@((Format-CaList $users.includeUsers), (Format-CaList $users.includeGroups), (Format-CaList $users.includeRoles)) | Where-Object { $_ }) -join ', '
    if ($users.includeGuestsOrExternalUsers) { $who = (@($who, 'gasten/externen') | Where-Object { $_ }) -join ', ' }
    $parts.Add("voor: $(if ($who) { $who } else { '-' })")
    $except = (@((Format-CaList $users.excludeUsers), (Format-CaList $users.excludeGroups), (Format-CaList $users.excludeRoles)) | Where-Object { $_ }) -join ', '
    if ($except) { $parts.Add("behalve: $except") }
    $target = Format-CaList $apps.includeApplications
    if (@($apps.includeUserActions | Where-Object { $_ }).Count -gt 0) { $target = (@($target, (@($apps.includeUserActions) -join ', ')) | Where-Object { $_ }) -join ', ' }
    $parts.Add("apps: $(if ($target) { $target } else { '-' })")
    $conditions = $Policy.conditions
    if (@($conditions.clientAppTypes | Where-Object { $_ -and $_ -ne 'all' }).Count -gt 0) { $parts.Add("clients: $(@($conditions.clientAppTypes) -join ', ')") }
    if (@($conditions.userRiskLevels | Where-Object { $_ }).Count -gt 0) { $parts.Add("gebruikersrisico: $(@($conditions.userRiskLevels) -join ', ')") }
    if (@($conditions.signInRiskLevels | Where-Object { $_ }).Count -gt 0) { $parts.Add("aanmeldrisico: $(@($conditions.signInRiskLevels) -join ', ')") }
    if ($conditions.platforms -and @($conditions.platforms.includePlatforms | Where-Object { $_ }).Count -gt 0) { $parts.Add("platforms: $(@($conditions.platforms.includePlatforms) -join ', ')") }
    if ($conditions.locations -and @($conditions.locations.includeLocations | Where-Object { $_ }).Count -gt 0) { $parts.Add('met locatievoorwaarde') }
    $grant = $Policy.grantControls
    $controls = @()
    if ($grant) {
        $controls = @($grant.builtInControls | ForEach-Object { switch ([string]$_) { 'block' { 'blokkeren' } 'mfa' { 'MFA' } 'compliantDevice' { 'compliant apparaat' } 'domainJoinedDevice' { 'hybride apparaat' } 'approvedApplication' { 'goedgekeurde app' } 'compliantApplication' { 'app-beveiligingsbeleid' } 'passwordChange' { 'wachtwoord wijzigen' } default { [string]$_ } } })
        if ($grant.authenticationStrength) { $controls += "authenticatiesterkte $($grant.authenticationStrength.displayName)" }
        $operator = if ($grant.operator -eq 'AND') { ' en ' } else { ' of ' }
        $parts.Add("vereist: $(if ($controls) { $controls -join $operator } else { '-' })")
    }
    if ($Policy.sessionControls) { $parts.Add('met sessie-instellingen') }
    '{0} [{1}] - {2}' -f $Policy.displayName, $stateLabels[[string]$Policy.state], ($parts -join '; ')
}

function Test-CaEveryUser {
    <#
    .SYNOPSIS
        Whether a policy applies to all users.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        $Policy
    )

    @($Policy.conditions.users.includeUsers) -contains 'All'
}

function Test-CaEveryApp {
    <#
    .SYNOPSIS
        Whether a policy applies to all cloud apps.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        $Policy
    )

    @($Policy.conditions.applications.includeApplications) -contains 'All'
}

function Get-CaBaseResult {
    <#
    .SYNOPSIS
        Shared result for a base policy: Pass when a policy matches, Pass with security defaults,
        otherwise Fail; a matching policy in report-only mode is a Warning.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [scriptblock]
        $Match,

        [Parameter(Mandatory)]
        [string]
        $What
    )

    $policies = @(Get-AssessmentCaPolicy)
    $enabled = @($policies | Where-Object { $_.state -eq 'enabled' -and (& $Match $_) })
    $reportOnly = @($policies | Where-Object { $_.state -eq 'enabledForReportingButNotEnforced' -and (& $Match $_) })
    if ($enabled.Count -gt 0) {
        return @{ Status = 'Pass'; Detail = "$What wordt afgedwongen door: $(@($enabled.displayName) -join ', ')."; AffectedObjects = @($enabled | ForEach-Object { Format-CaPolicy $_ }) }
    }
    if (Get-AssessmentSecurityDefault) {
        return @{ Status = 'Pass'; Detail = "Geen Conditional Access-beleid voor $What, maar security defaults staan aan en dekken dit af." }
    }
    if ($reportOnly.Count -gt 0) {
        return @{ Status = 'Warning'; Detail = "$What staat alleen in rapportagemodus: $(@($reportOnly.displayName) -join ', '). Het wordt nog niet afgedwongen."; AffectedObjects = @($reportOnly | ForEach-Object { Format-CaPolicy $_ }) }
    }
    @{ Status = 'Fail'; Detail = "Geen actief Conditional Access-beleid voor $What." }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-01' -Title 'Overzicht Conditional Access-beleid' -Severity Info -Requires EntraP1 `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/overview' -ScriptBlock {
    $policies = @(Get-AssessmentCaPolicy | Sort-Object displayName)
    $counts = @{}
    foreach ($policy in $policies) { $counts[[string]$policy.state] = 1 + [int]$counts[[string]$policy.state] }
    @{
        Status          = 'Pass'
        Detail          = '{0} beleid(sregel)s: {1} aan, {2} alleen rapporteren, {3} uit.' -f $policies.Count, [int]$counts['enabled'], [int]$counts['enabledForReportingButNotEnforced'], [int]$counts['disabled']
        AffectedObjects = @($policies | ForEach-Object { Format-CaPolicy $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-02' -Title 'MFA voor alle gebruikers' -Severity High -Requires EntraP1 `
    -Effort ShortTerm -Tags 'SCuBA:MS.AAD.3.2v2' -Impact 'Zonder MFA is één gestolen wachtwoord genoeg om een account over te nemen.' `
    -Recommendation 'Maak een beleid voor alle gebruikers en alle cloud-apps dat MFA (of een authenticatiesterkte) vereist; sluit alleen de break-glass-accounts uit.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-all-users-mfa-strength' -ScriptBlock {
    Get-CaBaseResult -What 'MFA voor alle gebruikers' -Match { param($Policy) (Test-CaEveryUser $Policy) -and (Test-CaEveryApp $Policy) -and (Test-AssessmentCaRequiresMfa $Policy) }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-03' -Title 'Legacy-authenticatie blokkeren' -Severity High -Requires EntraP1 `
    -Effort QuickWin -Tags 'SCuBA:MS.AAD.1.1v1' -Impact 'Oude aanmeldprotocollen omzeilen MFA en zijn het favoriete doelwit van aanvallen op wachtwoorden.' `
    -Recommendation 'Maak een beleid voor alle gebruikers dat de clients "Exchange ActiveSync" en "Andere clients" blokkeert. Legacy-protocollen kunnen geen MFA en zijn het doelwit van password spraying.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-block-legacy-authentication' -ScriptBlock {
    Get-CaBaseResult -What 'het blokkeren van legacy-authenticatie' -Match {
        param($Policy)
        $types = @($Policy.conditions.clientAppTypes)
        (Test-CaEveryUser $Policy) -and $types -contains 'other' -and $types -contains 'exchangeActiveSync' -and @($Policy.grantControls.builtInControls) -contains 'block'
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-04' -Title 'MFA voor beheerders' -Severity Critical -Requires EntraP1 `
    -Effort QuickWin -Impact 'Een overgenomen beheerdersaccount geeft een aanvaller de sleutels van de hele omgeving.' `
    -Recommendation 'Maak een beleid voor de beheerrollen (minimaal Global, Privileged Role, Security, Exchange, SharePoint, User en Conditional Access Administrator) dat een phishingbestendige authenticatiesterkte vereist.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-admin-phish-resistant-mfa' -ScriptBlock {
    Get-CaBaseResult -What 'MFA voor beheerders' -Match {
        param($Policy)
        ((Test-CaEveryUser $Policy) -or @($Policy.conditions.users.includeRoles) -contains $GlobalAdminRole) -and (Test-CaEveryApp $Policy) -and (Test-AssessmentCaRequiresMfa $Policy)
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-05' -Title 'Risicogebaseerd beleid' -Severity Medium -Requires EntraP1, EntraP2 `
    -Effort ShortTerm -Impact 'Verdachte aanmeldingen worden niet automatisch tegengehouden of extra gecontroleerd.' `
    -Recommendation 'Maak beleid op aanmeldrisico (MFA bij gemiddeld en hoog) en op gebruikersrisico (veilige wachtwoordwijziging bij hoog) met Entra ID Protection.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-risk-based-sign-in' -ScriptBlock {
    $policies = @(Get-AssessmentCaPolicy)
    $signIn = @($policies | Where-Object { $_.state -eq 'enabled' -and @($_.conditions.signInRiskLevels | Where-Object { $_ }).Count -gt 0 })
    $user = @($policies | Where-Object { $_.state -eq 'enabled' -and @($_.conditions.userRiskLevels | Where-Object { $_ }).Count -gt 0 })
    $status = if ($signIn.Count -gt 0 -and $user.Count -gt 0) { 'Pass' } elseif ($signIn.Count -gt 0 -or $user.Count -gt 0) { 'Warning' } else { 'Fail' }
    @{
        Status          = $status
        Detail          = 'Actief beleid op aanmeldrisico: {0}; op gebruikersrisico: {1}.' -f $signIn.Count, $user.Count
        AffectedObjects = @($signIn + $user | Select-Object -Unique | ForEach-Object { Format-CaPolicy $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-06' -Title 'Beleid in rapportagemodus' -Severity Low -Requires EntraP1 `
    -Effort QuickWin -Impact 'Beleid in rapportagemodus lijkt bescherming te bieden, maar houdt niets tegen.' `
    -Recommendation 'Beoordeel in de Conditional Access-inzichten de impact van beleid in rapportagemodus en zet het aan, of verwijder het als het niet meer nodig is.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/concept-conditional-access-report-only' -ScriptBlock {
    $reportOnly = @(Get-AssessmentCaPolicy | Where-Object { $_.state -eq 'enabledForReportingButNotEnforced' })
    @{
        Status          = if ($reportOnly.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} beleid(sregel)s alleen in rapportagemodus: die worden niet afgedwongen.' -f $reportOnly.Count
        AffectedObjects = @($reportOnly | ForEach-Object { Format-CaPolicy $_ })
    }
}

$settings = $Assessment.Settings
$AzureManagementApp = '797f4846-ba00-4fd7-ba43-dac1f8f63013'

function Get-CaEnabledPolicy {
    <#
    .SYNOPSIS
        The Conditional Access policies that are switched on.
    #>
    [CmdletBinding()]
    param()

    @(Get-AssessmentCaPolicy | Where-Object { $_.state -eq 'enabled' })
}

function Test-CaIncludesGuest {
    <#
    .SYNOPSIS
        Whether a policy applies to guests and external users: named, or as part of all users.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        $Policy
    )

    $users = $Policy.conditions.users
    if ($users.includeGuestsOrExternalUsers -or @($users.includeUsers) -contains 'GuestsOrExternalUsers') { return $true }
    (Test-CaEveryUser $Policy) -and -not $users.excludeGuestsOrExternalUsers -and @($users.excludeUsers) -notcontains 'GuestsOrExternalUsers'
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-07' -Title 'Actief beleid dat niemand raakt' -Severity Low -Requires EntraP1 `
    -Effort QuickWin -Impact 'Beleid dat aan staat maar op niemand van toepassing is, geeft schijnzekerheid.' `
    -Recommendation 'Wijs het beleid toe aan de bedoelde gebruikers, groepen of rollen, of zet het uit en verwijder het.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/concept-conditional-access-users-groups' -ScriptBlock {
    $empty = @(Get-CaEnabledPolicy | Where-Object {
            $users = $_.conditions.users
            $included = @(@($users.includeUsers) + @($users.includeGroups) + @($users.includeRoles) | Where-Object { $_ -and $_ -ne 'None' })
            $included.Count -eq 0 -and -not $users.includeGuestsOrExternalUsers
        })
    @{
        Status          = if ($empty.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} actief beleid sluit geen gebruikers, groepen, rollen of gasten in.' -f $empty.Count
        AffectedObjects = @($empty | ForEach-Object { Format-CaPolicy $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-08' -Title 'Brede uitsluitingen' -Severity Medium -Requires EntraP1 `
    -Effort ShortTerm -Impact 'Elke uitsluiting is een gat in de bescherming; veel uitsluitingen maken beleid makkelijk te omzeilen.' `
    -Recommendation ('Sluit zo min mogelijk uit: hoogstens {0} gebruikers en groepen per beleid (zoals de break-glass-accounts) en geen directoryrollen.' -f $settings.caExclusionMax) `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/concept-conditional-access-users-groups' -ScriptBlock {
    $broad = @(Get-CaEnabledPolicy | Where-Object {
            $users = $_.conditions.users
            @(@($users.excludeUsers) + @($users.excludeGroups) | Where-Object { $_ }).Count -gt [int]$settings.caExclusionMax -or
            @($users.excludeRoles | Where-Object { $_ }).Count -gt 0
        })
    @{
        Status          = if ($broad.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} actief beleid sluit meer dan {1} gebruikers en groepen of een directoryrol uit.' -f $broad.Count, $settings.caExclusionMax
        AffectedObjects = @($broad | ForEach-Object { Format-CaPolicy $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-09' -Title 'Uitgesloten accounts buiten break-glass' -Severity High -Requires EntraP1 `
    -Effort QuickWin -Impact 'Een account dat buiten het MFA-beleid valt, is met alleen een wachtwoord over te nemen.' `
    -Recommendation 'Sluit alleen de break-glass-accounts uit van het MFA-beleid voor alle gebruikers. Gebruik voor andere uitzonderingen een apart, strenger beleid.' `
    -Reference 'https://learn.microsoft.com/entra/identity/role-based-access-control/security-emergency-access' -ScriptBlock {
    $policies = @(Get-CaEnabledPolicy | Where-Object { (Test-CaEveryUser $_) -and (Test-AssessmentCaRequiresMfa $_) })
    if ($policies.Count -eq 0) { return @{ Status = 'NotApplicable'; Detail = 'Geen actief MFA-beleid voor alle gebruikers (zie CA-02).' } }
    $names = (Resolve-CaName).Names
    $excluded = [System.Collections.Generic.List[string]]::new()
    foreach ($policy in $policies) {
        foreach ($id in @($policy.conditions.users.excludeUsers | Where-Object { $_ })) {
            $name = if ($names.ContainsKey([string]$id)) { $names[[string]$id] } else { [string]$id }
            if ($name -notmatch $settings.breakGlassPattern) { $excluded.Add("$name (uitgesloten in $($policy.displayName))") }
        }
    }
    @{
        Status          = if ($excluded.Count -gt 0) { 'Fail' } else { 'Pass' }
        Detail          = '{0} gebruiker(s) buiten de break-glass-accounts uitgesloten van MFA voor alle gebruikers.' -f $excluded.Count
        AffectedObjects = $excluded.ToArray()
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-10' -Title 'Apparaat vereist (compliant of hybride join)' -Severity Medium -Requires EntraP1, Intune `
    -Effort Project -Impact 'Zonder apparaateis kan een aanvaller met een gestolen account vanaf elk eigen apparaat bij bedrijfsgegevens.' `
    -Recommendation 'Vereis een compliant of hybride apparaat voor toegang tot bedrijfsgegevens, eerst in rapportagemodus en dan voor alle gebruikers.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-all-users-device-compliance' -ScriptBlock {
    $found = @(Get-CaEnabledPolicy | Where-Object { @($_.grantControls.builtInControls | Where-Object { $_ -in 'compliantDevice', 'domainJoinedDevice' }).Count -gt 0 })
    @{
        Status          = if ($found.Count -gt 0) { 'Pass' } else { 'Fail' }
        Detail          = if ($found.Count -gt 0) { "Een compliant of hybride apparaat wordt vereist door: $(@($found.displayName) -join ', ')." } else { 'Geen actief beleid vereist een compliant of hybride apparaat.' }
        AffectedObjects = @($found | ForEach-Object { Format-CaPolicy $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-11' -Title 'MFA voor gasten' -Severity Medium -Requires EntraP1 `
    -Effort QuickWin -Impact 'Een gast met een zwak of gestolen wachtwoord kan zonder extra controle bij gedeelde gegevens.' `
    -Recommendation 'Vereis MFA voor gasten en externe gebruikers, met een eigen beleid of door ze niet uit te sluiten van het MFA-beleid voor alle gebruikers.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-guests-mfa-strength' -ScriptBlock {
    $found = @(Get-CaEnabledPolicy | Where-Object { (Test-AssessmentCaRequiresMfa $_) -and (Test-CaIncludesGuest $_) })
    @{
        Status          = if ($found.Count -gt 0) { 'Pass' } else { 'Fail' }
        Detail          = if ($found.Count -gt 0) { "MFA voor gasten wordt afgedwongen door: $(@($found.displayName) -join ', ')." } else { 'Geen actief beleid vereist MFA voor gasten en externe gebruikers.' }
        AffectedObjects = @($found | ForEach-Object { Format-CaPolicy $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-12' -Title 'Aanmeldfrequentie voor beheerders' -Severity Low -Requires EntraP1 `
    -Effort QuickWin -Impact 'Een gestolen sessie van een beheerder blijft lang bruikbaar als er nooit opnieuw aangemeld hoeft te worden.' `
    -Recommendation 'Stel voor beheerrollen een aanmeldfrequentie in (bijvoorbeeld 4 tot 12 uur), zodat een beheerder regelmatig opnieuw aanmeldt.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/concept-session-lifetime' -ScriptBlock {
    $found = @(Get-CaEnabledPolicy | Where-Object { @($_.conditions.users.includeRoles | Where-Object { $_ }).Count -gt 0 -and $_.sessionControls.signInFrequency.isEnabled })
    @{
        Status          = if ($found.Count -gt 0) { 'Pass' } else { 'Warning' }
        Detail          = if ($found.Count -gt 0) { "Aanmeldfrequentie voor beheerrollen in: $(@($found.displayName) -join ', ')." } else { 'Geen actief beleid op beheerrollen heeft een aanmeldfrequentie.' }
        AffectedObjects = @($found | ForEach-Object { Format-CaPolicy $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-13' -Title 'Device code flow blokkeren' -Severity Medium -Requires EntraP1 `
    -Effort QuickWin -Tags 'SCuBA:MS.AAD.3.9v1' -Impact 'Aanvallers misbruiken de aanmelding met een apparaatcode om via phishing toegang te krijgen.' `
    -Recommendation 'Blokkeer de device code flow met Conditional Access, met uitzondering van bekende vergaderapparaten.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-block-authentication-flows' -ScriptBlock {
    $blocking = @(Get-CaEnabledPolicy | Where-Object {
            @(([string]$_.conditions.authenticationFlows.transferMethods) -split ',') -contains 'deviceCodeFlow' -and
            @($_.grantControls.builtInControls) -contains 'block'
        })
    $evidence = @{ observed = "$($blocking.Count) actief beleid blokkeert deviceCodeFlow"; expected = 'Minstens 1 actief beleid met transferMethods deviceCodeFlow en Block' }
    if ($blocking.Count -gt 0) { @{ Status = 'Pass'; Detail = "Geblokkeerd door: $(@($blocking.displayName) -join ', ')."; Evidence = $evidence; AffectedObjects = @($blocking | ForEach-Object { Format-CaPolicy $_ }) } }
    else { @{ Status = 'Fail'; Detail = 'Geen actief beleid blokkeert de device code flow.'; Evidence = $evidence } }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-14' -Title 'MFA voor Azure-beheer' -Severity High -Requires EntraP1 `
    -Effort QuickWin -Impact 'Zonder MFA kan een gestolen wachtwoord toegang geven tot het beheer van Azure-resources.' `
    -Recommendation 'Vereis MFA voor de app Windows Azure Service Management API (Azure-portal, CLI en PowerShell), of voor alle apps en alle gebruikers.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-old-require-mfa-azure-mgmt' -ScriptBlock {
    $found = @(Get-CaEnabledPolicy | Where-Object {
            (Test-AssessmentCaRequiresMfa $_) -and (
                @($_.conditions.applications.includeApplications) -contains $AzureManagementApp -or
                ((Test-CaEveryApp $_) -and (Test-CaEveryUser $_)))
        })
    @{
        Status          = if ($found.Count -gt 0) { 'Pass' } else { 'Fail' }
        Detail          = if ($found.Count -gt 0) { "MFA voor Azure-beheer wordt afgedwongen door: $(@($found.displayName) -join ', ')." } else { 'Geen actief beleid vereist MFA voor Azure-beheer.' }
        AffectedObjects = @($found | ForEach-Object { Format-CaPolicy $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-15' -Title 'Registratie van beveiligingsgegevens beschermen' -Severity Medium -Requires EntraP1 `
    -Effort QuickWin -Impact 'Wie een wachtwoord steelt, kan anders zijn eigen MFA-methode registreren en het account blijvend overnemen.' `
    -Recommendation 'Maak een beleid voor de gebruikersactie "Beveiligingsgegevens registreren", bijvoorbeeld alleen vanaf een vertrouwde locatie of een compliant apparaat.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-all-users-security-info-registration' -ScriptBlock {
    $found = @(Get-CaEnabledPolicy | Where-Object { @($_.conditions.applications.includeUserActions) -contains 'urn:user:registersecurityinfo' })
    @{
        Status          = if ($found.Count -gt 0) { 'Pass' } else { 'Fail' }
        Detail          = if ($found.Count -gt 0) { "Registratie van beveiligingsgegevens is beschermd door: $(@($found.displayName) -join ', ')." } else { 'Geen actief beleid voor de registratie van beveiligingsgegevens.' }
        AffectedObjects = @($found | ForEach-Object { Format-CaPolicy $_ })
    }
}
