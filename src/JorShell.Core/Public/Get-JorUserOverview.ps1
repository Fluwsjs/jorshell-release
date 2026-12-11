function Get-JorUserOverview {
    <#
    .SYNOPSIS
        Everything about one user in one call: profile, account, roles, groups, MFA methods,
        licenses, devices, risk, recent sign-ins and a diagnosis of sign-in problems.
    .DESCRIPTION
        Reads only, with the read access of the tenant (your own account in memory, or the
        Reader app), in two Graph batch calls. Every part that Graph refuses (no license for
        sign-in logs, no permission) is reported in 'sections' and left empty; the rest still
        shows. Writes one audit record (jorshell.users.view), because it shows someone's
        sign-in history.

        The sign-ins are the interactive sign-ins of the last -Days days (at most 50). The
        diagnosis (Get-JorUserDiagnosis) explains failed sign-ins in Dutch, with advice and the
        JorShell action that usually helps.
    .PARAMETER Tenant
        Id of the tenant profile.
    .PARAMETER User
        UPN or object id of the user.
    .PARAMETER Days
        How many days of sign-ins to read: 1 to 30, default 14.
    .EXAMPLE
        Connect-JorTenantSession -Tenant contoso-test
        (Get-JorUserOverview -Tenant contoso-test -User anna@contoso.nl).diagnosis | Format-Table severity, title
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9-]{1,40}$')]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [ValidatePattern('^([^\s@''"/\\?#%]+@[^\s@''"/\\?#%]+|[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12})$')]
        [string]
        $User,

        [ValidateRange(1, 30)]
        [int]
        $Days = 14
    )

    $tenantProfile = Get-JorTenant -Id $Tenant
    $token = Get-JorDirectoryToken -TenantProfile $tenantProfile
    $started = [Diagnostics.Stopwatch]::StartNew()
    $value = { param($Object, $Name) Get-JorMemberValue -InputObject $Object -Name $Name }
    $reason = {
        param($Response)
        $message = [string](& $value (& $value $Response.Body 'error') 'message')
        switch ($Response.Status) {
            403 { "Geen toegang (403)$(if ($message) { ": $message" })" }
            404 { 'Niet gevonden.' }
            default { "Fout $($Response.Status)$(if ($message) { ": $message" })" }
        }
    }

    # 1. The user itself: a UPN may be an old one, so resolve to the object id first.
    $userFields = 'id,displayName,userPrincipalName,mail,accountEnabled,userType,createdDateTime,jobTitle,department,officeLocation,companyName,employeeId,' +
    'mobilePhone,businessPhones,usageLocation,onPremisesSyncEnabled,onPremisesLastSyncDateTime,onPremisesSamAccountName,lastPasswordChangeDateTime,passwordPolicies,proxyAddresses'
    $first = Invoke-JorDirectoryBatch -Token $token -Requests ([ordered]@{
            user     = "/users/$([uri]::EscapeDataString($User))?`$select=$userFields"
            activity = "/users/$([uri]::EscapeDataString($User))?`$select=id,signInActivity"
        })
    $userResponse = $first['user']
    if ($userResponse.Status -eq 404) {
        throw "Gebruiker '$User' bestaat niet in $($tenantProfile.displayName)."
    }
    if ($userResponse.Status -ne 200) {
        throw "Gebruiker '$User' lezen mislukte: $(& $reason $userResponse)"
    }
    $raw = $userResponse.Body
    $id = [string](& $value $raw 'id')

    # 2. Everything else in one batch.
    $since = (Get-Date).ToUniversalTime().AddDays(-$Days).ToString('yyyy-MM-ddTHH:mm:ssZ')
    $signInFilter = [uri]::EscapeDataString("userId eq '$id' and createdDateTime ge $since")
    $rest = Invoke-JorDirectoryBatch -Token $token -Requests ([ordered]@{
            manager     = "/users/$id/manager?`$select=displayName,userPrincipalName"
            groups      = "/users/$id/memberOf/microsoft.graph.group?`$select=id,displayName,groupTypes,mailEnabled,securityEnabled,onPremisesSyncEnabled&`$top=999"
            roles       = "/roleManagement/directory/roleAssignments?`$filter=$([uri]::EscapeDataString("principalId eq '$id'"))&`$expand=roleDefinition(`$select=displayName)"
            authMethods = "/users/$id/authentication/methods"
            licenses    = "/users/$id/licenseDetails?`$select=skuId,skuPartNumber"
            devices     = "/users/$id/managedDevices?`$select=id,deviceName,operatingSystem,osVersion,complianceState,lastSyncDateTime,managedDeviceOwnerType,isEncrypted,model"
            risk        = "/identityProtection/riskyUsers/$id"
            signIns     = "/auditLogs/signIns?`$filter=$signInFilter&`$top=50"
        })

    $sections = [ordered]@{}
    $list = {
        param($Name)
        $response = $rest[$Name]
        if ($null -eq $response) {
            $sections[$Name] = [ordered]@{ available = $false; message = 'Geen antwoord van Graph.' }
            return @()
        }
        if ($response.Status -eq 200) {
            $sections[$Name] = [ordered]@{ available = $true; message = $null }
            return @(& $value $response.Body 'value' | Where-Object { $null -ne $_ })
        }
        $sections[$Name] = [ordered]@{ available = $false; message = (& $reason $response) }
        @()
    }

    $activity = & $value $first['activity'].Body 'signInActivity'
    $managerResponse = $rest['manager']
    $manager = $null
    if ($managerResponse -and $managerResponse.Status -eq 200) {
        $manager = [ordered]@{ displayName = & $value $managerResponse.Body 'displayName'; userPrincipalName = & $value $managerResponse.Body 'userPrincipalName' }
    }

    $person = [ordered]@{
        id                         = $id
        displayName                = & $value $raw 'displayName'
        userPrincipalName          = & $value $raw 'userPrincipalName'
        mail                       = & $value $raw 'mail'
        accountEnabled             = [bool](& $value $raw 'accountEnabled')
        userType                   = & $value $raw 'userType'
        createdDateTime            = & $value $raw 'createdDateTime'
        jobTitle                   = & $value $raw 'jobTitle'
        department                 = & $value $raw 'department'
        officeLocation             = & $value $raw 'officeLocation'
        companyName                = & $value $raw 'companyName'
        employeeId                 = & $value $raw 'employeeId'
        mobilePhone                = & $value $raw 'mobilePhone'
        businessPhones             = @(& $value $raw 'businessPhones')
        usageLocation              = & $value $raw 'usageLocation'
        synced                     = [bool](& $value $raw 'onPremisesSyncEnabled')
        onPremisesLastSync         = & $value $raw 'onPremisesLastSyncDateTime'
        samAccountName             = & $value $raw 'onPremisesSamAccountName'
        lastPasswordChange         = & $value $raw 'lastPasswordChangeDateTime'
        passwordNeverExpires       = [string](& $value $raw 'passwordPolicies') -match 'DisablePasswordExpiration'
        aliases                    = @(@(& $value $raw 'proxyAddresses') | Where-Object { $_ -clike 'smtp:*' } | ForEach-Object { $_.Substring(5) })
        manager                    = $manager
        lastSignIn                 = & $value $activity 'lastSignInDateTime'
        lastNonInteractiveSignIn   = & $value $activity 'lastNonInteractiveSignInDateTime'
        lastSuccessfulSignIn       = & $value $activity 'lastSuccessfulSignInDateTime'
    }

    $groups = @(& $list 'groups' | ForEach-Object {
            $types = @(& $value $_ 'groupTypes')
            $kind = if ($types -contains 'Unified') { 'Microsoft 365' }
            elseif ((& $value $_ 'mailEnabled') -and (& $value $_ 'securityEnabled')) { 'Beveiliging met e-mail' }
            elseif (& $value $_ 'mailEnabled') { 'Distributielijst' }
            else { 'Beveiliging' }
            [ordered]@{
                id          = & $value $_ 'id'
                displayName = & $value $_ 'displayName'
                kind        = $kind
                dynamic     = $types -contains 'DynamicMembership'
                synced      = [bool](& $value $_ 'onPremisesSyncEnabled')
            }
        } | Sort-Object { $_.displayName })

    $roles = @(& $list 'roles' | ForEach-Object {
            $scope = [string](& $value $_ 'directoryScopeId')
            [ordered]@{
                name  = & $value (& $value $_ 'roleDefinition') 'displayName'
                scope = $(if ($scope -eq '/' -or -not $scope) { 'Hele tenant' } else { $scope })
            }
        } | Sort-Object { $_.name })

    $methodLabels = @{
        password                     = 'Wachtwoord'
        microsoftAuthenticator       = 'Microsoft Authenticator'
        phone                        = 'Telefoon'
        fido2                        = 'FIDO2-beveiligingssleutel'
        windowsHelloForBusiness      = 'Windows Hello for Business'
        email                        = 'E-mail (alleen wachtwoordreset)'
        softwareOath                 = 'Authenticator-app (OATH)'
        hardwareOath                 = 'Hardwaretoken (OATH)'
        temporaryAccessPass          = 'Temporary Access Pass'
        platformCredential           = 'Platform Credential (macOS)'
        passwordlessMicrosoftAuthenticator = 'Authenticator zonder wachtwoord'
    }
    $authMethods = @(& $list 'authMethods' | ForEach-Object {
            $type = ([string](& $value $_ '@odata.type')) -replace '^#microsoft\.graph\.', '' -replace 'AuthenticationMethod$', ''
            $detail = switch ($type) {
                'microsoftAuthenticator' { & $value $_ 'displayName' }
                'phone' { "$(& $value $_ 'phoneType'): $(& $value $_ 'phoneNumber')" }
                'fido2' { & $value $_ 'displayName' }
                'windowsHelloForBusiness' { & $value $_ 'displayName' }
                'email' { & $value $_ 'emailAddress' }
                'temporaryAccessPass' { "geldig tot $(& $value $_ 'startDateTime')" }
                default { $null }
            }
            [ordered]@{
                type    = $type
                label   = $(if ($methodLabels.ContainsKey($type)) { $methodLabels[$type] } else { $type })
                detail  = $detail
                created = & $value $_ 'createdDateTime'
            }
        })

    $licenses = @(& $list 'licenses' | ForEach-Object {
            $sku = [string](& $value $_ 'skuPartNumber')
            [ordered]@{ sku = $sku; name = Get-JorSkuDisplayName -SkuPartNumber $sku }
        } | Sort-Object { $_.name })

    $devices = @(& $list 'devices' | ForEach-Object {
            [ordered]@{
                id              = & $value $_ 'id'
                deviceName      = & $value $_ 'deviceName'
                operatingSystem = "$(& $value $_ 'operatingSystem') $(& $value $_ 'osVersion')".Trim()
                model           = & $value $_ 'model'
                compliance      = & $value $_ 'complianceState'
                lastSync        = & $value $_ 'lastSyncDateTime'
                ownership       = & $value $_ 'managedDeviceOwnerType'
                encrypted       = & $value $_ 'isEncrypted'
            }
        })

    $riskResponse = $rest['risk']
    $risk = $null
    if ($riskResponse -and $riskResponse.Status -eq 200) {
        $sections['risk'] = [ordered]@{ available = $true; message = $null }
        $risk = [ordered]@{
            riskLevel   = & $value $riskResponse.Body 'riskLevel'
            riskState   = & $value $riskResponse.Body 'riskState'
            riskDetail  = & $value $riskResponse.Body 'riskDetail'
            lastUpdated = & $value $riskResponse.Body 'riskLastUpdatedDateTime'
        }
    }
    elseif ($riskResponse -and $riskResponse.Status -eq 404) {
        $sections['risk'] = [ordered]@{ available = $true; message = $null }
    }
    else {
        $sections['risk'] = [ordered]@{ available = $false; message = $(if ($riskResponse) { & $reason $riskResponse } else { 'Geen antwoord van Graph.' }) }
    }

    $legacyClients = 'Exchange ActiveSync', 'IMAP4', 'POP3', 'Authenticated SMTP', 'Exchange Web Services', 'MAPI Over HTTP', 'Offline Address Book', 'Outlook Anywhere (RPC over HTTP)', 'Other clients', 'AutoDiscover', 'Exchange Online PowerShell', 'Universal Outlook'
    $signIns = @(& $list 'signIns' | ForEach-Object {
            $status = & $value $_ 'status'
            $code = [int](& $value $status 'errorCode')
            $info = Get-JorSignInErrorInfo -Code $code -FailureReason ([string](& $value $status 'failureReason'))
            $location = & $value $_ 'location'
            $device = & $value $_ 'deviceDetail'
            $client = [string](& $value $_ 'clientAppUsed')
            $blockedBy = @(@(& $value $_ 'appliedConditionalAccessPolicies') | Where-Object { (& $value $_ 'result') -eq 'failure' } | ForEach-Object { & $value $_ 'displayName' })
            [ordered]@{
                time          = & $value $_ 'createdDateTime'
                app           = & $value $_ 'appDisplayName'
                client        = $client
                legacy        = $client -in $legacyClients
                ipAddress     = & $value $_ 'ipAddress'
                city          = & $value $location 'city'
                country       = & $value $location 'countryOrRegion'
                device        = (@((& $value $device 'displayName'), (& $value $device 'operatingSystem'), (& $value $device 'browser')) | Where-Object { $_ }) -join ' · '
                status        = $info.Kind
                errorCode     = $code
                title         = $info.Title
                failureReason = & $value $status 'failureReason'
                mfa           = & $value $_ 'authenticationRequirement'
                conditionalAccess = & $value $_ 'conditionalAccessStatus'
                blockedBy     = $blockedBy
            }
        } | Sort-Object { $_.time } -Descending)

    $overview = [ordered]@{
        tenant      = $tenantProfile.id
        readAt      = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        days        = $Days
        user        = $person
        roles       = $roles
        groups      = $groups
        authMethods = $authMethods
        licenses    = $licenses
        devices     = $devices
        risk        = $risk
        signIns     = $signIns
        sections    = $sections
    }
    $overview.diagnosis = @(Get-JorUserDiagnosis -Overview $overview -Days $Days)

    Write-JorAudit -Tenant $tenantProfile.id -Action 'jorshell.users.view' -Result Success -Risk read -DurationMs $started.ElapsedMilliseconds `
        -Parameters @{ user = $person.userPrincipalName } -Detail "Gebruikersoverzicht van $($person.userPrincipalName) bekeken."
    $overview
}
