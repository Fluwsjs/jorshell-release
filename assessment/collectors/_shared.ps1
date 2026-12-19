<#
.SYNOPSIS
    Helpers for the assessment collectors. Dot-sourced by each collector; not a collector itself
    (Invoke-JorAssessment only runs the files named after a category).
.DESCRIPTION
    The helpers read $JorContext and $Assessment from the collector that dot-sources this file.
    Data that several collectors use is read once per assessment (Get-JorAssessmentData).
#>

# Variables for the collectors that dot-source this file.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Used by the collectors that dot-source this file.')]
param()

# Highly privileged directory roles, by template id (the same in every tenant).
$PrivilegedRoles = [ordered]@{
    '62e90394-69f5-4237-9190-012177145e10' = 'Global Administrator'
    'e8611ab8-c189-46e8-94e1-60213ab1f814' = 'Privileged Role Administrator'
    '7be44c8a-adaf-4e2a-84d6-ab2649e08a13' = 'Privileged Authentication Administrator'
    '194ae4cb-b126-40b2-bd5b-6091b380977d' = 'Security Administrator'
    '29232cdf-9323-42fd-ade2-1d097af3e4de' = 'Exchange Administrator'
    'f28a1f50-f6e7-4571-818b-6a12f2af6b6c' = 'SharePoint Administrator'
    'fe930be7-5e62-47db-91af-98c3a49a38b1' = 'User Administrator'
    '9b895d92-2cd3-44c7-9d02-a6ac2d5ea5c3' = 'Application Administrator'
    '158c047a-c907-4556-b7ef-446551a6b5f7' = 'Cloud Application Administrator'
    'b1be1c3e-b65d-4f19-8427-f6fa0d97feb9' = 'Conditional Access Administrator'
    '3a2c62db-5318-420d-8d74-23affee5d9d5' = 'Intune Administrator'
    'c4e39bd9-1100-46d3-8c65-fb160da0071f' = 'Authentication Administrator'
    '729827e3-9c14-49f7-bb1b-9608f156bbb8' = 'Helpdesk Administrator'
    '8ac3fc64-6eca-42ea-9e69-59f4c7b60eb2' = 'Hybrid Identity Administrator'
}
$GlobalAdminRole = '62e90394-69f5-4237-9190-012177145e10'

function ConvertTo-AssessmentDate {
    <#
    .SYNOPSIS
        A Graph date (text or [datetime]) as UTC [datetime], or $null.
    #>
    [CmdletBinding()]
    [OutputType([datetime])]
    param(
        [AllowNull()]
        $Value
    )

    if ($null -eq $Value -or [string]$Value -eq '') { return $null }
    if ($Value -is [datetime]) {
        if ($Value.Kind -eq [System.DateTimeKind]::Unspecified) { return [datetime]::SpecifyKind($Value, [System.DateTimeKind]::Utc) }
        return $Value.ToUniversalTime()
    }
    $parsed = [datetime]::MinValue
    if ([datetime]::TryParse([string]$Value, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$parsed)) {
        return $parsed.ToUniversalTime()
    }
    $null
}

function Format-AssessmentDate {
    <#
    .SYNOPSIS
        A date as yyyy-MM-dd (local time), or 'nooit'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        $Value
    )

    $date = ConvertTo-AssessmentDate $Value
    if ($date) { $date.ToLocalTime().ToString('yyyy-MM-dd') } else { 'nooit' }
}

function Format-AssessmentPrincipal {
    <#
    .SYNOPSIS
        A user, group or app as readable text.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        $Principal
    )

    if (-not $Principal) { return '(onbekend object)' }
    $type = [string]$Principal.'@odata.type'
    $name = [string]$Principal.displayName
    if ($type -like '*group') { return "$name (groep)" }
    if ($type -like '*servicePrincipal') { return "$name (app)" }
    $upn = [string]$Principal.userPrincipalName
    if ($upn -and $upn -ne $name) { "$name ($upn)" } else { $name }
}

function Get-AssessmentUser {
    <#
    .SYNOPSIS
        All users, with sign-in activity when the tenant allows it (Entra ID P1). Read once.
        Without sign-in activity, SignInStatus says why: NotLicensed or PermissionDenied.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'users' -ScriptBlock {
        $select = 'id,displayName,userPrincipalName,accountEnabled,userType,createdDateTime,onPremisesSyncEnabled,assignedLicenses'
        try {
            $users = @(Invoke-JorGraph -JorContext $JorContext -Uri "users?`$select=$select,signInActivity&`$top=999" -All)
            [pscustomobject]@{ Users = $users; HasSignIn = $true; SignInStatus = $null }
        }
        catch {
            if ($_.Exception.Message -notmatch 'NonPremium|licen|Premium|Graph-fout 403') { throw }
            $signInStatus = if ((Get-JorCheckErrorKind -Message $_.Exception.Message) -eq 'NoAccess') { 'PermissionDenied' } else { 'NotLicensed' }
            Write-JorLog -Level Warn -Message 'Aanmeldgegevens van gebruikers zijn niet leesbaar (Entra ID P1 en AuditLog.Read.All nodig); controles op inactiviteit worden overgeslagen.'
            $users = @(Invoke-JorGraph -JorContext $JorContext -Uri "users?`$select=$select&`$top=999" -All)
            [pscustomobject]@{ Users = $users; HasSignIn = $false; SignInStatus = $signInStatus }
        }
    }
}

function Get-AssessmentLastSignIn {
    <#
    .SYNOPSIS
        The latest sign-in of a user (interactive, non-interactive or successful), or $null.
    #>
    [CmdletBinding()]
    [OutputType([datetime])]
    param(
        [Parameter(Mandatory)]
        $User
    )

    $activity = $User.signInActivity
    if (-not $activity) { return $null }
    $dates = @('lastSignInDateTime', 'lastNonInteractiveSignInDateTime', 'lastSuccessfulSignInDateTime' |
            ForEach-Object { ConvertTo-AssessmentDate $activity.$_ } | Where-Object { $_ })
    if ($dates.Count -eq 0) { return $null }
    ($dates | Sort-Object -Descending)[0]
}

function Get-AssessmentRole {
    <#
    .SYNOPSIS
        Assignments of the privileged roles: active, and with PIM (Entra ID P2) also eligible and
        the active schedules (to tell permanent from time-bound). Read once.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'roles' -ScriptBlock {
        $active = [System.Collections.Generic.List[object]]::new()
        foreach ($roleId in $PrivilegedRoles.Keys) {
            foreach ($assignment in @(Invoke-JorGraph -JorContext $JorContext -Uri "roleManagement/directory/roleAssignments?`$filter=roleDefinitionId eq '$roleId'&`$expand=principal" -All)) {
                $active.Add($assignment)
            }
        }
        $eligible = $null
        $schedules = $null
        if ($Assessment.Features['EntraP2'] -ne $false) {
            try {
                $eligible = [System.Collections.Generic.List[object]]::new()
                $schedules = [System.Collections.Generic.List[object]]::new()
                foreach ($roleId in $PrivilegedRoles.Keys) {
                    foreach ($item in @(Invoke-JorGraph -JorContext $JorContext -Uri "roleManagement/directory/roleEligibilitySchedules?`$filter=roleDefinitionId eq '$roleId'&`$expand=principal" -All)) { $eligible.Add($item) }
                    foreach ($item in @(Invoke-JorGraph -JorContext $JorContext -Uri "roleManagement/directory/roleAssignmentSchedules?`$filter=roleDefinitionId eq '$roleId'&`$expand=principal" -All)) { $schedules.Add($item) }
                }
            }
            catch {
                Write-JorLog -Level Warn -Message "PIM-gegevens zijn niet leesbaar: $($_.Exception.Message)"
                $eligible = $null
                $schedules = $null
            }
        }
        [pscustomobject]@{ Active = $active.ToArray(); Eligible = $(if ($null -ne $eligible) { , $eligible.ToArray() }); Schedules = $(if ($null -ne $schedules) { , $schedules.ToArray() }) }
    }
}

function Get-AssessmentSecurityDefault {
    <#
    .SYNOPSIS
        Whether security defaults are on. Read once.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $policy = Get-JorAssessmentData -Assessment $Assessment -Name 'security-defaults' -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Uri 'policies/identitySecurityDefaultsEnforcementPolicy'
    }
    [bool]$policy.isEnabled
}

function Get-AssessmentCaPolicy {
    <#
    .SYNOPSIS
        All Conditional Access policies. Read once; throws without Entra ID P1.
    #>
    [CmdletBinding()]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'ca-policies' -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Uri 'identity/conditionalAccess/policies' -All
    }
}

function Test-AssessmentCaRequiresMfa {
    <#
    .SYNOPSIS
        Whether a Conditional Access policy demands MFA or an authentication strength.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        $Policy
    )

    $grant = $Policy.grantControls
    if (-not $grant) { return $false }
    (@($grant.builtInControls) -contains 'mfa') -or [bool]$grant.authenticationStrength
}

function Get-AssessmentRegistration {
    <#
    .SYNOPSIS
        Registered authentication methods per user (reports/authenticationMethods), keyed by id.
        $null when the report is not available (it needs Entra ID P1). Read once.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    if ($Assessment.Features['EntraP1'] -eq $false) { return $null }
    $data = Get-JorAssessmentData -Assessment $Assessment -Name 'registration' -ScriptBlock {
        try {
            $byId = @{}
            foreach ($item in @(Invoke-JorGraph -JorContext $JorContext -Uri 'reports/authenticationMethods/userRegistrationDetails?$top=999' -All)) {
                $byId[[string]$item.id] = $item
            }
            [pscustomobject]@{ ById = $byId }
        }
        catch {
            Write-JorLog -Level Warn -Message "Registratie van aanmeldmethoden is niet leesbaar: $($_.Exception.Message)"
            [pscustomobject]@{ ById = $null }
        }
    }
    $data.ById
}

function Get-AssessmentUserMethod {
    <#
    .SYNOPSIS
        MFA and phishing-resistant methods of one user: from the registration report when there
        is one, otherwise from the user's own authentication methods.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $UserId
    )

    $phishingResistant = '^(fido2|windowsHelloForBusiness|passKey.*|x509Certificate.*|platformCredential)$'
    $registration = Get-AssessmentRegistration
    if ($null -ne $registration) {
        $item = $registration[$UserId]
        if (-not $item) { return [pscustomobject]@{ Mfa = $false; PhishingResistant = $false; Methods = @() } }
        $methods = @($item.methodsRegistered | ForEach-Object { [string]$_ })
        return [pscustomobject]@{
            Mfa               = [bool]$item.isMfaRegistered
            PhishingResistant = [bool](@($methods | Where-Object { $_ -match $phishingResistant }).Count)
            Methods           = $methods
        }
    }
    $types = @(Get-JorAssessmentData -Assessment $Assessment -Name "methods-$UserId" -ScriptBlock {
            Invoke-JorGraph -JorContext $JorContext -Uri "users/$UserId/authentication/methods" -All |
                ForEach-Object { ([string]$_.'@odata.type') -replace '^#microsoft\.graph\.', '' -replace 'AuthenticationMethod$', '' }
        })
    [pscustomobject]@{
        Mfa               = [bool](@($types | Where-Object { $_ -in 'microsoftAuthenticator', 'phone', 'softwareOath', 'fido2', 'windowsHelloForBusiness', 'x509Certificate', 'platformCredential', 'hardwareOath' }).Count)
        PhishingResistant = [bool](@($types | Where-Object { $_ -in 'fido2', 'windowsHelloForBusiness', 'x509Certificate', 'platformCredential' }).Count)
        Methods           = $types
    }
}

function Get-AssessmentAdmin {
    <#
    .SYNOPSIS
        Users with a privileged role: directly or through a group, active or eligible (PIM).
        Per user the roles, whether a role is permanent, and the way it was assigned. Read once.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'admins' -ScriptBlock {
        $roles = Get-AssessmentRole
        # $expand=principal does not return onPremisesSyncEnabled: take it from the user list (ID-06, ID-19).
        $syncedIds = @{}
        try {
            foreach ($user in @((Get-AssessmentUser).Users)) { if ($user.onPremisesSyncEnabled) { $syncedIds[[string]$user.id] = $true } }
        }
        catch {
            Write-JorLog -Level Warn -Message "Synchronisatiestatus van beheerders niet leesbaar uit de gebruikerslijst: $($_.Exception.Message)"
        }
        $admins = [ordered]@{}
        $groupMembers = @{}
        $add = {
            param($Principal, [string]$RoleId, [string]$Kind, [bool]$Permanent)
            $type = [string]$Principal.'@odata.type'
            $users = @()
            if ($type -like '*group') {
                $groupId = [string]$Principal.id
                if (-not $groupMembers.ContainsKey($groupId)) {
                    $groupMembers[$groupId] = @(Invoke-JorGraph -JorContext $JorContext -Uri "groups/$groupId/transitiveMembers/microsoft.graph.user?`$select=id,displayName,userPrincipalName,accountEnabled,onPremisesSyncEnabled" -All)
                }
                $users = $groupMembers[$groupId]
            }
            elseif ($type -like '*user') {
                $users = @($Principal)
            }
            foreach ($user in $users) {
                $id = [string]$user.id
                if (-not $admins.Contains($id)) {
                    $admins[$id] = [pscustomobject]@{
                        Id                = $id
                        DisplayName       = [string]$user.displayName
                        UserPrincipalName = [string]$user.userPrincipalName
                        AccountEnabled    = $user.accountEnabled
                        Synced            = [bool]$user.onPremisesSyncEnabled -or $syncedIds.ContainsKey($id)
                        Roles             = [System.Collections.Generic.List[string]]::new()
                        Permanent         = [System.Collections.Generic.List[string]]::new()
                        Eligible          = [System.Collections.Generic.List[string]]::new()
                    }
                }
                $admin = $admins[$id]
                $name = $PrivilegedRoles[$RoleId]
                if (-not $admin.Roles.Contains($name)) { $admin.Roles.Add($name) }
                if ($Kind -eq 'Eligible' -and -not $admin.Eligible.Contains($name)) { $admin.Eligible.Add($name) }
                if ($Permanent -and -not $admin.Permanent.Contains($name)) { $admin.Permanent.Add($name) }
            }
        }

        $permanentKeys = $null
        if ($null -ne $roles.Schedules) {
            # With PIM: an active assignment is permanent when it was assigned (not activated) without an end date.
            $permanentKeys = @{}
            foreach ($schedule in @($roles.Schedules)) {
                if ([string]$schedule.assignmentType -eq 'Assigned' -and [string]$schedule.scheduleInfo.expiration.type -eq 'noExpiration') {
                    $permanentKeys["$($schedule.principalId)|$($schedule.roleDefinitionId)"] = $true
                }
            }
        }
        foreach ($assignment in @($roles.Active)) {
            $permanent = if ($null -eq $permanentKeys) { $true } else { $permanentKeys.ContainsKey("$($assignment.principalId)|$($assignment.roleDefinitionId)") }
            & $add $assignment.principal ([string]$assignment.roleDefinitionId) 'Active' $permanent
        }
        foreach ($eligibility in @($roles.Eligible)) {
            if ($eligibility) { & $add $eligibility.principal ([string]$eligibility.roleDefinitionId) 'Eligible' $false }
        }
        [pscustomobject]@{ Users = @($admins.Values) }
    }
}

function Format-AssessmentAdmin {
    <#
    .SYNOPSIS
        An admin as one line: name, account and roles.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $Admin
    )

    '{0} ({1}): {2}' -f $Admin.DisplayName, $Admin.UserPrincipalName, ($Admin.Roles -join ', ')
}

function Get-AssessmentPercent {
    <#
    .SYNOPSIS
        Part of a whole as a whole percentage; 100 when the whole is 0.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        [double]
        $Part,

        [Parameter(Mandatory)]
        [double]
        $Whole
    )

    if ($Whole -le 0) { return 100 }
    [int][Math]::Floor(100 * $Part / $Whole)
}

function Get-AssessmentSku {
    <#
    .SYNOPSIS
        The subscriptions of the tenant. Read once (usually already by the licence detection).
    #>
    [CmdletBinding()]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'skus' -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Uri 'subscribedSkus?$select=skuId,skuPartNumber,capabilityStatus,consumedUnits,prepaidUnits,servicePlans' -All
    }
}
