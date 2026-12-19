<#
.SYNOPSIS
    Assessment collector Apps: secrets and certificates of app registrations, apps with broad
    permissions, and user consent settings.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'Used inside the script blocks of the checks and by the helpers of _shared.ps1.')]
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
$settings = $Assessment.Settings
$now = [datetime]::UtcNow

function Get-AppCredential {
    <#
    .SYNOPSIS
        Every secret and certificate of every app registration, with its end date. Read once.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'app-credentials' -ScriptBlock {
        foreach ($app in @(Invoke-JorGraph -JorContext $JorContext -Uri 'applications?$select=id,appId,displayName,passwordCredentials,keyCredentials&$top=999' -All)) {
            foreach ($secret in @($app.passwordCredentials)) {
                if ($secret) { [pscustomobject]@{ App = [string]$app.displayName; AppId = [string]$app.appId; Kind = 'geheim'; Name = [string]$secret.displayName; End = ConvertTo-AssessmentDate $secret.endDateTime } }
            }
            foreach ($key in @($app.keyCredentials)) {
                if ($key) { [pscustomobject]@{ App = [string]$app.displayName; AppId = [string]$app.appId; Kind = 'certificaat'; Name = [string]$key.displayName; End = ConvertTo-AssessmentDate $key.endDateTime } }
            }
        }
    }
}

function Format-AppSecret {
    <#
    .SYNOPSIS
        A secret or certificate as one line.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $Item
    )

    '{0} ({1}): {2}{3}, verloopt {4}' -f $Item.App, $Item.AppId, $Item.Kind, $(if ($Item.Name) { " '$($Item.Name)'" }), (Format-AssessmentDate $Item.End)
}

Invoke-JorCheck -Assessment $Assessment -Id 'APP-01' -Title 'Verlopen geheimen en certificaten van apps' -Severity Low `
    -Effort QuickWin -Impact 'Verlopen geheimen maken het overzicht van koppelingen onduidelijk en kunnen een werkende koppeling verbergen.' `
    -Recommendation 'Verwijder verlopen geheimen en certificaten uit de app-registraties. Werkt de app nog, vervang het geheim dan door een certificaat of een managed identity.' `
    -Reference 'https://learn.microsoft.com/entra/identity-platform/how-to-add-credentials' -ScriptBlock {
    $expired = @(Get-AppCredential | Where-Object { $_.End -and $_.End -lt $now } | Sort-Object End)
    @{
        Status          = if ($expired.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} verlopen geheim(en) of certificaat/certificaten.' -f $expired.Count
        AffectedObjects = @($expired | ForEach-Object { Format-AppSecret $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'APP-02' -Title 'Geheimen en certificaten die binnenkort verlopen' -Severity Medium `
    -Effort QuickWin -Impact 'Een koppeling met een verlopen geheim stopt zonder waarschuwing, bijvoorbeeld met de boekhouding of een back-up.' `
    -Recommendation 'Vervang deze geheimen en certificaten voordat ze verlopen; anders stoppen de koppelingen die ze gebruiken.' `
    -Reference 'https://learn.microsoft.com/entra/identity-platform/how-to-add-credentials' -ScriptBlock {
    $limit = $now.AddDays([int]$settings.credentialWarningDays)
    $soon = @(Get-AppCredential | Where-Object { $_.End -and $_.End -ge $now -and $_.End -le $limit } | Sort-Object End)
    @{
        Status          = if ($soon.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} geheim(en) of certificaat/certificaten verlopen binnen {1} dagen.' -f $soon.Count, $settings.credentialWarningDays
        AffectedObjects = @($soon | ForEach-Object { Format-AppSecret $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'APP-03' -Title 'Apps met vergaande rechten' -Severity High `
    -Effort ShortTerm -Impact 'Een app met vergaande rechten kan bij misbruik alle gegevens van de organisatie lezen of wijzigen.' `
    -Recommendation 'Controleer of iedere app deze toepassingsrechten echt nodig heeft, wie de eigenaar is en of de rechten kleiner kunnen (bijvoorbeeld Sites.Selected of RBAC for Applications in Exchange).' `
    -Reference 'https://learn.microsoft.com/entra/identity/enterprise-apps/manage-application-permissions' -ScriptBlock {
    $high = @($settings.highRiskPermissions)
    $found = [System.Collections.Generic.List[string]]::new()
    $apps = [System.Collections.Generic.HashSet[string]]::new()
    # Microsoft Graph and Office 365 Exchange Online: the APIs whose app roles control the tenant.
    foreach ($resourceAppId in '00000003-0000-0000-c000-000000000000', '00000002-0000-0ff1-ce00-000000000000') {
        $resource = @(Invoke-JorGraph -JorContext $JorContext -Uri "servicePrincipals?`$filter=appId eq '$resourceAppId'&`$select=id,displayName,appRoles")[0]
        if (-not $resource) { continue }
        $roleNames = @{}
        foreach ($role in @($resource.appRoles)) { $roleNames[[string]$role.id] = [string]$role.value }
        $byApp = @{}
        foreach ($assignment in @(Invoke-JorGraph -JorContext $JorContext -Uri "servicePrincipals/$($resource.id)/appRoleAssignedTo?`$top=999" -All)) {
            $permission = $roleNames[[string]$assignment.appRoleId]
            if ($permission -notin $high) { continue }
            $key = [string]$assignment.principalDisplayName
            if (-not $byApp.ContainsKey($key)) { $byApp[$key] = [System.Collections.Generic.List[string]]::new() }
            $byApp[$key].Add($permission)
        }
        foreach ($app in $byApp.Keys | Sort-Object) {
            $null = $apps.Add($app)
            $found.Add(('{0}: {1} ({2})' -f $app, ($byApp[$app] -join ', '), $resource.displayName))
        }
    }
    @{
        Status          = if ($found.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} app(s) met vergaande toepassingsrechten (zonder aangemelde gebruiker). Ook de eigen beheer-apps, zoals JorShell-Operator, staan hiertussen.' -f $apps.Count
        AffectedObjects = $found.ToArray()
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'APP-04' -Title 'Toestemming door gebruikers voor apps' -Severity Medium `
    -Effort QuickWin -Impact 'Gebruikers kunnen een kwaadaardige app per ongeluk toegang geven tot hun mail en bestanden.' `
    -Recommendation 'Sta gebruikers alleen toestemming toe voor apps van geverifieerde uitgevers met weinig rechten, of helemaal niet, en zet de werkstroom voor beheerderstoestemming aan.' `
    -Reference 'https://learn.microsoft.com/entra/identity/enterprise-apps/configure-user-consent' -ScriptBlock {
    $policy = Get-JorAssessmentData -Assessment $Assessment -Name 'authorization-policy' -ScriptBlock { Invoke-JorGraph -JorContext $JorContext -Uri 'policies/authorizationPolicy' }
    $assigned = @($policy.defaultUserRolePermissions.permissionGrantPoliciesAssigned | ForEach-Object { [string]$_ })
    if (@($assigned | Where-Object { $_ -like '*microsoft-user-default-legacy' }).Count -gt 0) {
        @{ Status = 'Fail'; Detail = 'Gebruikers mogen zelf toestemming geven aan iedere app, voor alle rechten die de app vraagt (illegal consent grant).' }
    }
    elseif (@($assigned | Where-Object { $_ -like 'ManagePermissionGrantsForSelf.*' }).Count -gt 0) {
        @{ Status = 'Pass'; Detail = "Gebruikers mogen alleen beperkt toestemming geven ($(@($assigned | Where-Object { $_ -like 'ManagePermissionGrantsForSelf.*' }) -join ', '))." }
    }
    else {
        @{ Status = 'Pass'; Detail = 'Gebruikers mogen geen toestemming geven aan apps; een beheerder beslist.' }
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'APP-05' -Title 'Gebruikers mogen apps registreren' -Severity Low `
    -Effort QuickWin -Tags 'SCuBA:MS.AAD.5.1v1' -Impact 'Iedere gebruiker kan apps maken die toegang tot bedrijfsgegevens vragen, buiten het zicht van IT.' `
    -Recommendation 'Zet "Gebruikers kunnen toepassingen registreren" uit en geef de rol Application Developer aan wie dat nodig heeft.' `
    -Reference 'https://learn.microsoft.com/entra/identity/role-based-access-control/delegate-app-roles' -ScriptBlock {
    $policy = Get-JorAssessmentData -Assessment $Assessment -Name 'authorization-policy' -ScriptBlock { Invoke-JorGraph -JorContext $JorContext -Uri 'policies/authorizationPolicy' }
    if ($policy.defaultUserRolePermissions.allowedToCreateApps) {
        @{ Status = 'Warning'; Detail = 'Iedere gebruiker mag app-registraties maken.' }
    }
    else {
        @{ Status = 'Pass'; Detail = 'Alleen beheerders en ontwikkelaars met een rol mogen app-registraties maken.' }
    }
}
