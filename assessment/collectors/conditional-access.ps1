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
    -Recommendation 'Maak een beleid voor alle gebruikers en alle cloud-apps dat MFA (of een authenticatiesterkte) vereist; sluit alleen de break-glass-accounts uit.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-all-users-mfa-strength' -ScriptBlock {
    Get-CaBaseResult -What 'MFA voor alle gebruikers' -Match { param($Policy) (Test-CaEveryUser $Policy) -and (Test-CaEveryApp $Policy) -and (Test-AssessmentCaRequiresMfa $Policy) }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-03' -Title 'Legacy-authenticatie blokkeren' -Severity High -Requires EntraP1 `
    -Recommendation 'Maak een beleid voor alle gebruikers dat de clients "Exchange ActiveSync" en "Andere clients" blokkeert. Legacy-protocollen kunnen geen MFA en zijn het doelwit van password spraying.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-block-legacy-authentication' -ScriptBlock {
    Get-CaBaseResult -What 'het blokkeren van legacy-authenticatie' -Match {
        param($Policy)
        $types = @($Policy.conditions.clientAppTypes)
        (Test-CaEveryUser $Policy) -and $types -contains 'other' -and $types -contains 'exchangeActiveSync' -and @($Policy.grantControls.builtInControls) -contains 'block'
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-04' -Title 'MFA voor beheerders' -Severity Critical -Requires EntraP1 `
    -Recommendation 'Maak een beleid voor de beheerrollen (minimaal Global, Privileged Role, Security, Exchange, SharePoint, User en Conditional Access Administrator) dat een phishingbestendige authenticatiesterkte vereist.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-admin-phish-resistant-mfa' -ScriptBlock {
    Get-CaBaseResult -What 'MFA voor beheerders' -Match {
        param($Policy)
        ((Test-CaEveryUser $Policy) -or @($Policy.conditions.users.includeRoles) -contains $GlobalAdminRole) -and (Test-CaEveryApp $Policy) -and (Test-AssessmentCaRequiresMfa $Policy)
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'CA-05' -Title 'Risicogebaseerd beleid' -Severity Medium -Requires EntraP1, EntraP2 `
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
    -Recommendation 'Beoordeel in de Conditional Access-inzichten de impact van beleid in rapportagemodus en zet het aan, of verwijder het als het niet meer nodig is.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/concept-conditional-access-report-only' -ScriptBlock {
    $reportOnly = @(Get-AssessmentCaPolicy | Where-Object { $_.state -eq 'enabledForReportingButNotEnforced' })
    @{
        Status          = if ($reportOnly.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} beleid(sregel)s alleen in rapportagemodus: die worden niet afgedwongen.' -f $reportOnly.Count
        AffectedObjects = @($reportOnly | ForEach-Object { Format-CaPolicy $_ })
    }
}
