[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Action scripts run in their own script scope; the stateful fakes they call must share one state.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingUsernameAndPasswordParams', '', Justification = 'Test fakes carry the names and parameters of the real Exchange and AD cmdlets they stand in for.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '', Justification = 'Test fakes carry the names and parameters of the real Exchange and AD cmdlets they stand in for.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUsePSCredentialType', '', Justification = 'Test fakes carry the names and parameters of the real Exchange and AD cmdlets they stand in for.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fakes carry the names and parameters of the real Exchange and AD cmdlets they stand in for.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Test fakes carry the names and parameters of the real Exchange and AD cmdlets they stand in for.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The fakes mirror the parameters of the real Exchange and AD cmdlets.')]
param()

# On- and offboarding against a fake tenant: Graph, Exchange Online and AD are stateful fakes,
# so a run really creates, changes and finds things, and a second run proves the steps are
# idempotent. No test ever talks to a tenant or a domain controller.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CHILD = '1'
    $env:JORSHELL_CONFIG_PATH = Join-Path $TestDrive 'config'
    $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'data'
    $null = New-Item -ItemType Directory -Path $env:JORSHELL_CONFIG_PATH -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    $module = Get-Module JorShell.Core

    $templates = [ordered]@{
        tenants = [ordered]@{
            'contoso-test' = [ordered]@{
                defaults = [ordered]@{ usageLocation = 'NL'; companyName = 'Contoso'; mailboxWaitMinutes = 0; onPrem = [ordered]@{ ou = 'OU=Medewerkers,DC=contoso,DC=local'; syncServer = 'aadc01'; remoteRoutingDomain = 'contoso.mail.onmicrosoft.com' } }
                profiles = @(
                    [ordered]@{
                        id = 'verkoop'; name = 'Verkoop'; department = 'Verkoop'; jobTitle = 'Verkoper'
                        groups = @('SG-Verkoop', 'LIC-E3'); adGroups = @('AD-Verkoop'); distributionLists = @('verkoop@contoso.example')
                        sharedMailboxes = @([ordered]@{ mailbox = 'info@contoso.example'; sendAs = $true }); teams = @('Team Verkoop')
                    }
                    [ordered]@{ id = 'kapot'; name = 'Kapot'; groups = @('Bestaat-Niet', 'Dynamisch') }
                    [ordered]@{ id = 'basis'; name = 'Basis'; groups = @('LIC-E3') }
                    [ordered]@{ id = 'direct'; name = 'Direct'; licenses = @('SPE_E3'); teams = @('Team Verkoop') }
                )
            }
        }
    }
    $templates | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $env:JORSHELL_CONFIG_PATH 'roletemplates.json')

    $old = '2020-01-01T00:00:00Z'
    function New-TestState {
        $users = [ordered]@{}
        foreach ($u in @(
                @{ id = 'u-maria'; displayName = 'Maria Manager'; givenName = 'Maria'; surname = 'Manager'; userPrincipalName = 'maria@contoso.example'; mail = 'maria@contoso.example' }
                @{ id = 'u-jan-old'; displayName = 'Jan Jansen'; givenName = 'Jan'; surname = 'Jansen'; userPrincipalName = 'jan.jansen@contoso.example'; mail = 'jan.jansen@contoso.example' }
                @{
                    id = 'u-piet'; displayName = 'Piet <Vertrek>'; givenName = 'Piet'; surname = 'Vertrek'; userPrincipalName = 'piet@contoso.example'; mail = 'piet@contoso.example'
                    assignedLicenses = @([pscustomobject]@{ skuId = 'sku-e3' }, [pscustomobject]@{ skuId = 'sku-visio' })
                    licenseAssignmentStates = @([pscustomobject]@{ skuId = 'sku-e3'; assignedByGroup = 'g-lic' }, [pscustomobject]@{ skuId = 'sku-visio'; assignedByGroup = $null })
                }
            )) {
            $user = [ordered]@{ accountEnabled = $true; createdDateTime = $old; department = $null; jobTitle = $null; mobilePhone = $null; companyName = $null; usageLocation = 'NL'; employeeHireDate = $null; onPremisesSyncEnabled = $null; assignedLicenses = @(); licenseAssignmentStates = @() }
            foreach ($key in $u.Keys) { $user[$key] = $u[$key] }
            $users[$u.id] = [pscustomobject]$user
        }
        $groups = [ordered]@{}
        foreach ($g in @(
                @{ id = 'g-sales'; displayName = 'SG-Verkoop'; mail = $null; groupTypes = @(); mailEnabled = $false; securityEnabled = $true }
                @{ id = 'g-lic'; displayName = 'LIC-E3'; mail = $null; groupTypes = @(); mailEnabled = $false; securityEnabled = $true; assignedLicenses = @([pscustomobject]@{ skuId = 'sku-e3' }) }
                @{ id = 'g-team'; displayName = 'Team Verkoop'; mail = 'teamverkoop@contoso.example'; groupTypes = @('Unified'); mailEnabled = $true; securityEnabled = $false; resourceProvisioningOptions = @('Team') }
                @{ id = 'g-dl'; displayName = 'Verkoop DL'; mail = 'verkoop@contoso.example'; groupTypes = @(); mailEnabled = $true; securityEnabled = $false }
                @{ id = 'g-dyn'; displayName = 'Dynamisch'; mail = $null; groupTypes = @('DynamicMembership'); mailEnabled = $false; securityEnabled = $true }
                @{ id = 'g-synced'; displayName = 'AD-Sync-Groep'; mail = $null; groupTypes = @(); mailEnabled = $false; securityEnabled = $true; onPremisesSyncEnabled = $true; onPremisesSecurityIdentifier = 'S-1-5-21-9' }
            )) {
            $group = [ordered]@{ onPremisesSyncEnabled = $null; onPremisesSecurityIdentifier = $null; resourceProvisioningOptions = @(); assignedLicenses = @() }
            foreach ($key in $g.Keys) { $group[$key] = $g[$key] }
            $groups[$g.id] = [pscustomobject]$group
        }
        $members = @{}
        foreach ($id in $groups.Keys) { $members[$id] = [System.Collections.Generic.HashSet[string]]::new() }
        foreach ($id in 'g-sales', 'g-lic', 'g-team', 'g-dl', 'g-dyn') { $null = $members[$id].Add('u-piet') }
        @{
            Users       = $users
            Groups      = $groups
            Members     = $members
            Managers    = @{ 'u-piet' = 'u-maria' }
            # Piet is the only owner of the team; the security group has a second owner.
            Owners      = @{ 'g-team' = [System.Collections.Generic.HashSet[string]]@('u-piet'); 'g-sales' = [System.Collections.Generic.HashSet[string]]@('u-piet', 'u-jan-old') }
            Reports     = @{ 'u-piet' = @('u-jan-old') }
            Skus        = @(
                [pscustomobject]@{ skuId = 'sku-e3'; skuPartNumber = 'SPE_E3'; prepaidUnits = [pscustomobject]@{ enabled = 10 }; consumedUnits = 3 }
                [pscustomobject]@{ skuId = 'sku-visio'; skuPartNumber = 'VISIOCLIENT'; prepaidUnits = [pscustomobject]@{ enabled = 2 }; consumedUnits = 2 }
            )
            TapPolicy   = [pscustomobject]@{ state = 'enabled'; minimumLifetimeInMinutes = 60; maximumLifetimeInMinutes = 480; isUsableOnce = $false; includeTargets = @([pscustomobject]@{ id = 'all_users' }) }
            Taps        = @{}
            Rules       = @{ 'piet@contoso.example' = [System.Collections.Generic.List[object]]::new() }
            Methods     = @{ 'u-piet' = [System.Collections.Generic.List[object]]@(
                    [pscustomobject]@{ '@odata.type' = '#microsoft.graph.passwordAuthenticationMethod'; id = 'pw' }
                    [pscustomobject]@{ '@odata.type' = '#microsoft.graph.phoneAuthenticationMethod'; id = 'ph1' }
                    [pscustomobject]@{ '@odata.type' = '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod'; id = 'ma1' }
                )
            }
            Devices     = @{ 'u-piet' = @([pscustomobject]@{ id = 'd1'; deviceName = 'LAPTOP-PIET'; operatingSystem = 'Windows'; managedDeviceOwnerType = 'company'; managementState = 'managed' }) }
            Drive       = @{ 'u-piet' = [pscustomobject]@{ id = 'drive-piet'; webUrl = 'https://contoso-my.sharepoint.com/personal/piet' } }
            DriveShares = [System.Collections.Generic.List[string]]::new()
            Writes      = [System.Collections.Generic.List[string]]::new()
            Passwords   = @{}
            SignIns     = @()
            SignInsFail = $false
            Grants      = @{}
            Apps        = @{}
            BlockedSenders = [System.Collections.Generic.HashSet[string]]::new()
            NewId       = 0
            # Exchange Online
            Mailboxes   = [ordered]@{
                'info@contoso.example' = [pscustomobject]@{ PrimarySmtpAddress = 'info@contoso.example'; DisplayName = 'Info'; RecipientTypeDetails = 'SharedMailbox' }
                'piet@contoso.example' = [pscustomobject]@{ PrimarySmtpAddress = 'piet@contoso.example'; DisplayName = 'Piet'; RecipientTypeDetails = 'UserMailbox'; ArchiveStatus = 'None'; LitigationHoldEnabled = $false; ForwardingAddress = $null; ForwardingSmtpAddress = $null; HiddenFromAddressListsEnabled = $false }
            }
            MailboxBytes = 2GB
            Permissions = [System.Collections.Generic.List[object]]::new()
            SendAs      = [System.Collections.Generic.List[object]]::new()
            AutoReply   = @{}
            Exchange    = [System.Collections.Generic.List[string]]::new()
            # On-premises AD
            AdUsers     = [ordered]@{}
            AdGroups    = @{ 'AD-Verkoop' = [System.Collections.Generic.HashSet[string]]::new() }
            Ad          = [System.Collections.Generic.List[string]]::new()
        }
    }

    function Get-TestTenantProfile([switch]$Hybrid) {
        [pscustomobject]@{
            id = 'contoso-test'; displayName = 'Contoso'; tenantId = '11111111-2222-3333-4444-555555555555'; primaryDomain = 'contoso.example'
            authMode = 'app'; isHybrid = [bool]$Hybrid; adServer = $(if ($Hybrid) { 'dc01.contoso.local' }); exchangeHybrid = [bool]$Hybrid; exchangeServer = $(if ($Hybrid) { 'exch01.contoso.local' })
            apps = [pscustomobject]@{ reader = [pscustomobject]@{ appId = 'r'; certThumbprint = 'x' }; operator = [pscustomobject]@{ appId = 'o'; certThumbprint = 'y' } }
        }
    }

    function Invoke-TestWorkflow([string]$Id, [hashtable]$Parameters, [switch]$Preview, [switch]$Hybrid, [object[]]$Approved, [string]$Account) {
        $tenantProfile = Get-TestTenantProfile -Hybrid:$Hybrid
        $context = & $module { New-JorContextObject -TenantProfile $args[0] -Role Operator -AuthMode AppOnly } $tenantProfile
        if ($Account) { $context.Account = $Account }
        $context.Services['Graph'] = [pscustomobject]@{ Connected = $true }
        $context.Services['Exchange'] = [pscustomobject]@{ Connected = $true }
        if ($Hybrid) { $context.Services['AD'] = [pscustomobject]@{ Connected = $true; Server = 'dc01.contoso.local'; Credential = $null } }
        $context.WhatIf = [bool]$Preview
        $context.ChangeGuard = $true
        if ($Approved) {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($item in $Approved) { $null = $set.Add("$($item.operation)`n$($item.target)") }
            $context.ApprovedChanges = $set
        }
        $script:lastContext = $context
        $script:lastLog = [System.Collections.Generic.List[object]]::new()
        $script:lastError = $null
        $log = $script:lastLog
        Register-JorLogHandler -Name 'WorkflowTest' -ScriptBlock { param($Entry) $log.Add($Entry) }
        try {
            $rows = @(& (Join-Path $repoRoot 'actions' $Id 'action.ps1') -JorContext $context @Parameters -WhatIf:$Preview -Confirm:$false -ErrorAction Stop)
        }
        catch {
            $script:lastError = $_.Exception.Message
            $rows = @()
        }
        finally {
            Unregister-JorLogHandler -Name 'WorkflowTest'
        }
        $script:lastRows = $rows
        $rows
    }

    function Get-TestChange([string]$Status) {
        @($script:lastLog | Where-Object { $_.data -and $_.data.change -and $_.data.change.status -eq $Status } | ForEach-Object { $_.data.change })
    }

    # Graph: reads and writes against the state, with the change guard of the real wrapper.
    $graph = {
        param($Method, $Uri, $Body, $Context)
        $s = $global:JorWfState
        if ($Method -ne 'GET') {
            if ($Context.WhatIf) { throw "Schrijven in een preview: $Method $Uri" }
            if ($Context.ActiveChange -le 0) { throw "Schrijven buiten Invoke-JorChange: $Method $Uri" }
            $s.Writes.Add("$Method $Uri")
        }
        $path = [uri]::UnescapeDataString(($Uri -split '\?')[0])
        $query = [uri]::UnescapeDataString($Uri)
        $notFound = { throw "Graph-fout 404: $path bestaat niet." }
        $findUser = { param($Key) @($s.Users.Values | Where-Object { $_.id -eq $Key -or $_.userPrincipalName -eq $Key }) | Select-Object -First 1 }
        switch -Regex ($path) {
            '^domains$' { return @([pscustomobject]@{ id = 'contoso.example'; isVerified = $true }, [pscustomobject]@{ id = 'contoso.onmicrosoft.com'; isVerified = $true }) }
            '^subscribedSkus$' { return @($s.Skus) }
            '^policies/authenticationMethodsPolicy/authenticationMethodConfigurations/TemporaryAccessPass$' { return $s.TapPolicy }
            '^users/([^/]+)/authentication/temporaryAccessPassMethods$' {
                $id = $Matches[1]
                if ($Method -eq 'POST') {
                    $s.Taps[$id] = [pscustomobject]@{ id = 'tap1'; temporaryAccessPass = 'TAP-GEHEIM-1'; startDateTime = $Body['startDateTime']; lifetimeInMinutes = $Body['lifetimeInMinutes']; methodUsabilityReason = 'NotYetValid' }
                    return $s.Taps[$id]
                }
                return @($s.Taps[$id] | Where-Object { $_ })
            }
            '^users$' {
                $id = "u-new-$(++$s.NewId)"
                $s.Passwords[$Body.userPrincipalName] = $Body.passwordProfile.password
                $user = [ordered]@{ id = $id; createdDateTime = [datetime]::UtcNow.ToString('o'); onPremisesSyncEnabled = $null; mail = $Body.userPrincipalName; assignedLicenses = @(); licenseAssignmentStates = @() }
                foreach ($key in $Body.Keys) { if ($key -ne 'passwordProfile') { $user[$key] = $Body[$key] } }
                $s.Users[$id] = [pscustomobject]$user
                # Like Graph: the response has only the default properties (no department, usageLocation...).
                return $s.Users[$id] | Select-Object -Property id, displayName, givenName, surname, userPrincipalName, jobTitle, mail, officeLocation
            }
            '^users/([^/]+)/memberOf/microsoft.graph.group$' {
                $id = (& $findUser $Matches[1]).id
                return @($s.Groups.Values | Where-Object { $s.Members[$_.id].Contains($id) })
            }
            '^users/([^/]+)/memberOf/microsoft.graph.directoryRole$' { return @() }
            '^users/([^/]+)/manager/\$ref$' { $s.Managers[$Matches[1]] = ($Body.'@odata.id' -split '/')[-1]; return }
            '^users/([^/]+)/manager$' {
                $id = $Matches[1]
                if (-not $s.Managers.ContainsKey($id)) { & $notFound }
                return $s.Users[$s.Managers[$id]]
            }
            '^users/([^/]+)/managedDevices$' { return @($s.Devices[$Matches[1]]) }
            '^users/([^/]+)/authentication/methods$' { return @($s.Methods[$Matches[1]]) }
            '^users/([^/]+)/authentication/([A-Za-z]+)/(.+)$' { $u = $Matches[1]; $m = $Matches[3]; $null = $s.Methods[$u].RemoveAll({ param($x) $x.id -eq $m }); return }
            '^users/([^/]+)/revokeSignInSessions$' { return [pscustomobject]@{ value = $true } }
            '^users/([^/]+)/assignLicense$' {
                $user = $s.Users[$Matches[1]]
                $user.assignedLicenses = @($user.assignedLicenses | Where-Object { $_.skuId -notin $Body.removeLicenses }) + @($Body.addLicenses | ForEach-Object { [pscustomobject]@{ skuId = $_.skuId } })
                return $user
            }
            '^users/([^/]+)/ownedObjects$' {
                $id = $Matches[1]
                return @($s.Groups.Values | Where-Object { $s.Owners[$_.id] -and $s.Owners[$_.id].Contains($id) } | Select-Object *, @{ n = '@odata.type'; e = { '#microsoft.graph.group' } })
            }
            '^users/([^/]+)/directReports$' { $id = $Matches[1]; return @($s.Reports[$id] | Where-Object { $_ } | ForEach-Object { $s.Users[$_] }) }
            '^users/([^/]+)/drive$' { $d = $s.Drive[$Matches[1]]; if (-not $d) { & $notFound }; return $d }
            '^users/([^/]+)$' {
                $user = & $findUser $Matches[1]
                if (-not $user) { & $notFound }
                if ($Method -eq 'PATCH') {
                    foreach ($key in $Body.Keys) { if ($key -ne 'passwordProfile') { $user.$key = $Body[$key] } }
                }
                return $user
            }
            '^drives/([^/]+)/root/permissions$' { return @($s.DriveShares | ForEach-Object { [pscustomobject]@{ grantedToV2 = [pscustomobject]@{ user = [pscustomobject]@{ id = $_ } } } }) }
            '^drives/([^/]+)/root/invite$' { $s.DriveShares.Add(($s.Users.Values | Where-Object { $_.userPrincipalName -eq $Body.recipients[0].email -or $_.mail -eq $Body.recipients[0].email }).id); return }
            '^groups/([^/]+)/owners$' { return @($s.Owners[$Matches[1]] | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ id = $_ } }) }
            '^groups/([^/]+)/owners/\$ref$' { $null = $s.Owners[$Matches[1]].Add((($Body.'@odata.id') -split '/')[-1]); return }
            '^groups/([^/]+)/members/\$ref$' { $null = $s.Members[$Matches[1]].Add((($Body.'@odata.id') -split '/')[-1]); return }
            '^groups/([^/]+)/members/([^/]+)/\$ref$' { $null = $s.Members[$Matches[1]].Remove($Matches[2]); return }
            '^groups/([^/]+)$' { $g = $s.Groups[$Matches[1]]; if (-not $g) { & $notFound }; return $g }
            '^groups$' {
                if ($query -match "(displayName|mail) eq '(.+?)'") {
                    $field = $Matches[1]; $value = $Matches[2].Replace("''", "'")
                    return @($s.Groups.Values | Where-Object { $_.$field -eq $value })
                }
                return @($s.Groups.Values)
            }
            '^deviceManagement/managedDevices/([^/]+)/(retire|wipe)$' { return }
            '^auditLogs/signIns$' { if ($s.SignInsFail) { throw 'Graph-fout 403: Forbidden.' }; return @($s.SignIns) }
            '^users/([^/]+)/oauth2PermissionGrants$' { return @($s.Grants[$Matches[1]] | Where-Object { $_ }) }
            '^servicePrincipals/([^/]+)$' { return $s.Apps[$Matches[1]] }
            default { throw "Onverwachte Graph-aanroep: $Method $Uri" }
        }
    }

    # Exchange Online.
    function Get-TestMailbox([string]$Identity) {
        $s = $global:JorWfState
        if ($s.Mailboxes.Contains($Identity)) { return $s.Mailboxes[$Identity] }
        # A licence via the LIC-E3 group makes a mailbox.
        $user = @($s.Users.Values | Where-Object { $_.userPrincipalName -eq $Identity }) | Select-Object -First 1
        if ($user -and $s.Members['g-lic'].Contains($user.id) -and -not $s.NoAutoMailbox) {
            $s.Mailboxes[$Identity] = [pscustomobject]@{ PrimarySmtpAddress = $Identity; DisplayName = $user.displayName; RecipientTypeDetails = 'UserMailbox'; ArchiveStatus = 'None'; LitigationHoldEnabled = $false; ForwardingAddress = $null; ForwardingSmtpAddress = $null }
            return $s.Mailboxes[$Identity]
        }
        $null
    }
    function Get-EXOMailbox {
        param($Identity, $Properties, $RecipientTypeDetails, $ResultSize)
        if ($RecipientTypeDetails) { return @($global:JorWfState.Mailboxes.Values | Where-Object { $_.RecipientTypeDetails -eq $RecipientTypeDetails }) }
        Get-TestMailbox -Identity $Identity
    }
    function Get-EXORecipient {
        param($Identity)
        $s = $global:JorWfState
        $user = @($s.Users.Values | Where-Object { $_.mail -eq $Identity -or $_.userPrincipalName -eq $Identity }) | Select-Object -First 1
        if ($user) { return [pscustomobject]@{ Identity = $user.userPrincipalName; Name = $user.displayName; ExternalDirectoryObjectId = $user.id } }
        if ($s.Mailboxes.Contains($Identity)) { return [pscustomobject]@{ Identity = $Identity; Name = $Identity; ExternalDirectoryObjectId = 'mbx' } }
        $null
    }
    function Get-EXOMailboxStatistics { param($Identity) [pscustomobject]@{ TotalItemSize = "1 GB ($($global:JorWfState.MailboxBytes.ToString('N0', [cultureinfo]'en-US')) bytes)" } }
    function Get-EXOMailboxPermission {
        param($Identity, $User)
        @($global:JorWfState.Permissions | Where-Object { $_.Identity -eq $Identity -and (-not $User -or $_.User -eq $User) })
    }
    function Get-EXORecipientPermission {
        param($Identity, $Trustee)
        @($global:JorWfState.SendAs | Where-Object { $_.Identity -eq $Identity -and (-not $Trustee -or $_.Trustee -eq $Trustee) })
    }
    function Add-MailboxPermission {
        param($Identity, $User, $AccessRights, $InheritanceType, $AutoMapping)
        $global:JorWfState.Exchange.Add("FullAccess $User -> $Identity")
        $global:JorWfState.Permissions.Add([pscustomobject]@{ Identity = $Identity; User = $User; AccessRights = @('FullAccess'); Deny = $false; IsInherited = $false })
    }
    function Add-RecipientPermission {
        param($Identity, $Trustee, $AccessRights)
        $global:JorWfState.Exchange.Add("SendAs $Trustee -> $Identity")
        $global:JorWfState.SendAs.Add([pscustomobject]@{ Identity = $Identity; Trustee = $Trustee; AccessRights = @('SendAs') })
    }
    function Add-DistributionGroupMember {
        param($Identity, $Member, [switch]$BypassSecurityGroupManagerCheck)
        $s = $global:JorWfState
        $s.Exchange.Add("DL+ $Member -> $Identity")
        $group = @($s.Groups.Values | Where-Object { $_.mail -eq $Identity })[0]
        $null = $s.Members[$group.id].Add((@($s.Users.Values | Where-Object { $_.userPrincipalName -eq $Member })[0]).id)
    }
    function Remove-DistributionGroupMember {
        param($Identity, $Member, [switch]$BypassSecurityGroupManagerCheck)
        $s = $global:JorWfState
        $s.Exchange.Add("DL- $Member -> $Identity")
        $group = @($s.Groups.Values | Where-Object { $_.mail -eq $Identity })[0]
        $null = $s.Members[$group.id].Remove((@($s.Users.Values | Where-Object { $_.userPrincipalName -eq $Member })[0]).id)
    }
    function Set-Mailbox {
        param($Identity, $Type, $ForwardingAddress, $DeliverToMailboxAndForward, $ForwardingSmtpAddress, $HiddenFromAddressListsEnabled)
        $mailbox = $global:JorWfState.Mailboxes[$Identity]
        if ($Type) { $mailbox.RecipientTypeDetails = "$($Type)Mailbox"; $global:JorWfState.Exchange.Add("Type $Identity $Type") }
        if ($ForwardingAddress) { $mailbox.ForwardingAddress = $ForwardingAddress; $global:JorWfState.Exchange.Add("Forward $Identity $ForwardingAddress") }
        if ($PSBoundParameters.ContainsKey('ForwardingSmtpAddress')) { $mailbox.ForwardingSmtpAddress = $ForwardingSmtpAddress; $global:JorWfState.Exchange.Add("ForwardSmtp $Identity '$ForwardingSmtpAddress'") }
        if ($HiddenFromAddressListsEnabled) { $mailbox.HiddenFromAddressListsEnabled = $true; $global:JorWfState.Exchange.Add("Hidden $Identity") }
    }
    function Get-AcceptedDomain { @([pscustomobject]@{ DomainName = 'contoso.example' }) }
    function Get-InboxRule { param($Mailbox) @($global:JorWfState.Rules[$Mailbox]) }
    function Disable-InboxRule {
        param($Identity, $Mailbox, [switch]$Force)
        $rule = @($global:JorWfState.Rules[$Mailbox] | Where-Object { $_.RuleIdentity -eq $Identity })[0]
        $rule.Enabled = $false
        $global:JorWfState.Exchange.Add("RuleOff $Mailbox $($rule.Name)")
    }
    function Get-BlockedSenderAddress { param($SenderAddress) if ($global:JorWfState.BlockedSenders.Contains($SenderAddress)) { [pscustomobject]@{ SenderAddress = $SenderAddress } } }
    function Remove-BlockedSenderAddress { param($SenderAddress) $null = $global:JorWfState.BlockedSenders.Remove($SenderAddress); $global:JorWfState.Exchange.Add("Unblock $SenderAddress") }
    function Remove-CalendarEvents { param($Identity, [switch]$CancelOrganizedMeetings, $QueryWindowInDays) $global:JorWfState.Exchange.Add("Cancel $Identity $QueryWindowInDays") }
    function Get-MailboxAutoReplyConfiguration { param($Identity) [pscustomobject]@{ AutoReplyState = $(if ($global:JorWfState.AutoReply[$Identity]) { 'Enabled' } else { 'Disabled' }); ExternalMessage = $global:JorWfState.AutoReply[$Identity] } }
    function Set-MailboxAutoReplyConfiguration {
        param($Identity, $AutoReplyState, $InternalMessage, $ExternalMessage, $ExternalAudience)
        $global:JorWfState.AutoReply[$Identity] = $ExternalMessage
        $global:JorWfState.Exchange.Add("AutoReply $Identity")
    }

    # On-premises AD.
    function Get-ADUser {
        param($Filter, $Identity, $Properties, $Server, $Credential)
        $s = $global:JorWfState
        if ($Identity) { return @($s.AdUsers.Values | Where-Object { $_.SID -eq $Identity -or $_.DistinguishedName -eq $Identity }) | Select-Object -First 1 }
        $values = [regex]::Matches($Filter, "-eq '([^']*)'") | ForEach-Object { $_.Groups[1].Value }
        @($s.AdUsers.Values | Where-Object { $_.UserPrincipalName -in $values -or $_.SamAccountName -in $values })
    }
    function New-ADUser {
        param($Name, $DisplayName, $GivenName, $Surname, $UserPrincipalName, $SamAccountName, $EmailAddress, $Path, $AccountPassword, $Enabled, $ChangePasswordAtLogon,
            $Department, $Title, $Company, $MobilePhone, $Office, $EmployeeID, $Manager, $Server, $Credential)
        $s = $global:JorWfState
        $s.Ad.Add("New $UserPrincipalName in $Path manager=$Manager")
        $s.AdUsers[$UserPrincipalName] = [pscustomobject]@{
            UserPrincipalName = $UserPrincipalName; SamAccountName = $SamAccountName; GivenName = $GivenName; Surname = $Surname; DistinguishedName = "CN=$Name,$Path"
            SID = "S-1-5-21-$($s.AdUsers.Count + 100)"; Enabled = $true; whenCreated = Get-Date; MemberOf = @(); msExchRecipientTypeDetails = $null; msExchRemoteRecipientType = $null
            Department = $Department; Password = [System.Net.NetworkCredential]::new('', $AccountPassword).Password
        }
    }
    function Get-ADGroup { param($Filter, $Server, $Credential) $name = [regex]::Match($Filter, "-eq '([^']*)'").Groups[1].Value; if ($global:JorWfState.AdGroups.ContainsKey($name)) { [pscustomobject]@{ Name = $name; DistinguishedName = "CN=$name,OU=Groepen" } } }
    function Add-ADGroupMember { param($Identity, $Members, $Server, $Credential) $global:JorWfState.Ad.Add("GroupAdd $Members -> $Identity") }
    function Remove-ADGroupMember { param($Identity, $Members, $Server, $Credential) $global:JorWfState.Ad.Add("GroupRemove $Members -> $Identity") }
    function Disable-ADAccount { param($Identity, $Server, $Credential) $global:JorWfState.Ad.Add("Disable $Identity") }
    function Set-ADUser { param($Identity, $ChangePasswordAtLogon, $Server, $Credential) $global:JorWfState.Ad.Add("MustChange $Identity") }
    function Set-ADAccountPassword { param($Identity, [switch]$Reset, $NewPassword, $Server, $Credential) $global:JorWfState.Ad.Add("Reset $Identity") }

    $script:secrets = [System.Collections.Generic.List[object]]::new()
    $script:files = [System.Collections.Generic.List[object]]::new()
    $secretList = $script:secrets
    $fileList = $script:files
    & $module { param($Secret, $File) $script:JorSecretHandler = $Secret; $script:JorFileHandler = $File } { param($Item) $secretList.Add($Item) }.GetNewClosure() { param($Item) $fileList.Add($Item) }.GetNewClosure()
}

AfterAll {
    & (Get-Module JorShell.Core) { $script:JorSecretHandler = $null; $script:JorFileHandler = $null }
    Remove-Item Env:\JORSHELL_CONFIG_PATH, Env:\JORSHELL_DATA_PATH, Env:\JORSHELL_CHILD -ErrorAction SilentlyContinue
    Remove-Variable -Name JorWfState -Scope Global -ErrorAction SilentlyContinue
}

Describe 'On- and offboarding (phase 6)' {
    BeforeEach {
        $global:JorWfState = New-TestState
        $script:state = $global:JorWfState
        $script:secrets.Clear()
        $script:files.Clear()
        Mock Invoke-JorGraph { & $graph $(if ($Method) { $Method } else { 'GET' }) $Uri $Body $JorContext }
        Mock Start-Sleep { }
    }

    Describe 'Get-JorRoleTemplate' {
        It 'reads the profiles of a tenant with defaults' {
            $all = Get-JorRoleTemplate -Tenant 'contoso-test'
            @($all.Profiles.id) | Should -Be @('verkoop', 'kapot', 'basis', 'direct')
            @(($all.Profiles | Where-Object id -EQ 'direct').licenses) | Should -Be @('SPE_E3')
            $all.Defaults.tapLifetimeHours | Should -Be 8
            $all.Defaults.usageLocation | Should -Be 'NL'
            $all.Defaults.upnFormat | Should -Be '{voornaam}.{achternaam}'
            $all.Defaults.passwordLength | Should -Be 16
            $all.Problems | Should -BeNullOrEmpty
            $one = Get-JorRoleTemplate -Tenant 'contoso-test' -Id 'verkoop'
            $one.sharedMailboxes[0].sendAs | Should -BeTrue
            @($one.groups) | Should -Be @('SG-Verkoop', 'LIC-E3')
            $one.defaults.onPrem.ou | Should -Be 'OU=Medewerkers,DC=contoso,DC=local'
        }

        It 'gives an empty list for a tenant without profiles and throws for an unknown profile' {
            (Get-JorRoleTemplate -Tenant 'fabrikam').Profiles | Should -BeNullOrEmpty
            { Get-JorRoleTemplate -Tenant 'contoso-test' -Id 'onbekend' } | Should -Throw "*Functieprofiel 'onbekend' bestaat niet*"
        }

        It 'reports mistakes and leaves broken profiles out' {
            $path = Join-Path $env:JORSHELL_CONFIG_PATH 'roletemplates.json'
            $saved = Get-Content -LiteralPath $path -Raw
            try {
                @{ tenants = @{ 'contoso-test' = @{ defaults = @{ usageLocation = 'Nederland'; extra = 1 }; profiles = @(@{ id = 'Goed'; name = 'x' }, @{ id = 'ok'; name = 'Ok'; groups = 'geen-lijst' }, @{ id = 'fijn'; name = 'Fijn' }) } } } |
                    ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $path
                $result = Get-JorRoleTemplate -Tenant 'contoso-test'
                @($result.Profiles.id) | Should -Be @('fijn')
                ($result.Problems -join ' ') | Should -Match 'usageLocation'
                ($result.Problems -join ' ') | Should -Match "onbekend veld 'extra'"
                ($result.Problems -join ' ') | Should -Match "'id' is verplicht"
                ($result.Problems -join ' ') | Should -Match "'groups'"
            }
            finally {
                Set-Content -LiteralPath $path -Value $saved
            }
        }
    }

    Describe 'Workflow steps' {
        It 'generates strong passwords' {
            $passwords = 1..20 | ForEach-Object { New-JorPassword -Length 14 }
            $passwords | ForEach-Object { $_.Length | Should -Be 14; $_ | Should -MatchExactly '[A-Z]'; $_ | Should -MatchExactly '[a-z]'; $_ | Should -Match '\d'; $_ | Should -Match '[^A-Za-z0-9]' }
            @($passwords | Select-Object -Unique).Count | Should -Be 20
        }

        It 'runs steps in the scope of the action script, so the next steps see their variables' {
            $script = Join-Path $TestDrive 'scope.ps1'
            Set-Content -LiteralPath $script -Value @(
                'param($JorContext)'
                '$workflow = New-JorWorkflow -JorContext $JorContext -Name Test'
                'Invoke-JorWorkflowStep -Workflow $workflow -Name Een -ScriptBlock { $shared = ''uit stap 1'' }'
                'Invoke-JorWorkflowStep -Workflow $workflow -Name Twee -ScriptBlock { "gezien: $shared" }'
                '(Complete-JorWorkflow -Workflow $workflow)[1].Details'
            )
            $context = & $module { New-JorContextObject -TenantProfile $args[0] -Role Reader -AuthMode None } (Get-TestTenantProfile)
            & ([psmoduleinfo]::new($true)) { param($Path, $Context) & $Path -JorContext $Context } $script $context | Should -Be 'gezien: uit stap 1'
        }

        It 'labels steps from their changes and stops after a failure' {
            $context = & $module { New-JorContextObject -TenantProfile $args[0] -Role Operator -AuthMode None } (Get-TestTenantProfile)
            $context.ChangeGuard = $true
            $workflow = New-JorWorkflow -JorContext $context -Name 'Test'
            # A cmdlet object for Invoke-JorChange, as an action script has one (kept in a file: the analyzer trips over it inline).
            $cmdletScript = Join-Path $TestDrive 'cmdlet.ps1'
            Set-Content -LiteralPath $cmdletScript -Value '[CmdletBinding(SupportsShouldProcess)] param() $PSCmdlet'
            $cmdlet = & $cmdletScript
            Invoke-JorWorkflowStep -Workflow $workflow -Name 'Een' -ScriptBlock {
                $null = Invoke-JorChange -JorContext $context -Cmdlet $cmdlet -Target 't' -Operation 'iets' -ScriptBlock { }
            }
            Invoke-JorWorkflowStep -Workflow $workflow -Name 'Twee' -ScriptBlock { 'niets nodig' }
            Invoke-JorWorkflowStep -Workflow $workflow -Name 'Drie' -SkipReason 'Niet gekozen.' -ScriptBlock { throw 'nee' }
            Invoke-JorWorkflowStep -Workflow $workflow -Name 'Vier' -ScriptBlock { throw 'stuk' }
            Invoke-JorWorkflowStep -Workflow $workflow -Name 'Vijf' -ScriptBlock { throw 'mag niet draaien' }
            $rows = [System.Collections.Generic.List[object]]::new()
            { Complete-JorWorkflow -Workflow $workflow | ForEach-Object { $rows.Add($_) } } | Should -Throw '*Stap 4 (Vier) is mislukt: stuk.*'
            @($rows.Status) | Should -Be @('Gelukt', 'Overgeslagen', 'Overgeslagen', 'Mislukt', 'Niet uitgevoerd')
            $rows[1].Details | Should -Be 'niets nodig'
            $rows[2].Details | Should -Be 'Niet gekozen.'
            $rows[4].Details | Should -Be 'Niet uitgevoerd omdat stap 4 mislukte.'
        }
    }

    Describe 'workflow.onboarding (cloud)' {
        BeforeAll {
            $parameters = @{ FirstName = 'Jan'; LastName = 'Jansen'; RoleTemplate = 'verkoop'; Manager = 'maria@contoso.example'; StartDate = '2027-01-04'; MobilePhone = '+31 6 12345678' }
        }

        It 'plans every step in the preview without changing anything' {
            $rows = Invoke-TestWorkflow 'workflow.onboarding' $parameters -Preview
            $lastError | Should -BeNullOrEmpty
            @($rows.Onderdeel) | Should -Be @('Gegevens en UPN controleren', 'Account aanmaken', 'Attributen', 'Manager', 'Licenties (direct)', 'Groepslidmaatschappen (licenties via groepen)', 'Teams', 'Tijdelijke toegangspas', 'Wachten op mailbox', 'Distributielijsten', 'Gedeelde mailboxen', 'Samenvatting, inloggegevens en welkomstbrief')
            @($rows.Status) | Should -Be @('Gelukt', 'Gepland', 'Overgeslagen', 'Gepland', 'Overgeslagen', 'Gepland', 'Gepland', 'Overgeslagen', 'Gepland', 'Gepland', 'Gepland', 'Gepland')
            $rows[0].Details | Should -Match 'UPN jan\.jansen2@contoso\.example'
            $rows[0].Details | Should -Match 'jan\.jansen@contoso\.example is al in gebruik'
            $state.Writes | Should -BeNullOrEmpty
            $state.Exchange | Should -BeNullOrEmpty
            $secrets | Should -BeNullOrEmpty
            @(Get-TestChange planned).operation | Should -Contain "Toevoegen aan groep 'LIC-E3'"
            @(Get-TestChange planned).operation | Should -Contain "Verzenden als gedeelde mailbox 'info@contoso.example'"
        }

        It 'creates the account and everything of the profile, and shows the password once' {
            $rows = Invoke-TestWorkflow 'workflow.onboarding' $parameters
            $lastError | Should -BeNullOrEmpty
            @($rows.Status | Select-Object -Unique) | Should -Be @('Gelukt', 'Overgeslagen')
            $user = @($state.Users.Values | Where-Object { $_.userPrincipalName -eq 'jan.jansen2@contoso.example' })[0]
            $user.department | Should -Be 'Verkoop'
            $user.jobTitle | Should -Be 'Verkoper'
            $user.companyName | Should -Be 'Contoso'
            $user.employeeHireDate | Should -Be '2027-01-04T00:00:00Z'
            $user.usageLocation | Should -Be 'NL'
            $state.Managers[$user.id] | Should -Be 'u-maria'
            foreach ($group in 'g-sales', 'g-lic', 'g-team', 'g-dl') { $state.Members[$group].Contains($user.id) | Should -BeTrue }
            $state.Exchange | Should -Contain 'FullAccess jan.jansen2@contoso.example -> info@contoso.example'
            $state.Exchange | Should -Contain 'SendAs jan.jansen2@contoso.example -> info@contoso.example'

            $secrets.Count | Should -Be 1
            $secrets[0].name | Should -Be 'Tijdelijk wachtwoord'
            $secrets[0].value | Should -Be $state.Passwords['jan.jansen2@contoso.example']
            $secrets[0].value.Length | Should -Be 16
            ($lastLog.message -join "`n") | Should -Not -Match ([regex]::Escape($secrets[0].value))
            ($rows | ConvertTo-Json) | Should -Not -Match ([regex]::Escape($secrets[0].value))

            @($files.name) | Should -Be @('welkom-janjansen2.html')
            $letter = Get-Content -LiteralPath $files[0].path -Raw
            $letter | Should -Match 'Welkom bij Contoso, Jan'
            $letter | Should -Match 'jan\.jansen2@contoso\.example'
            $letter | Should -Match 'Teams:</strong> Team Verkoop'
            $letter | Should -Match 'tijdelijke wachtwoord'
            $letter | Should -Not -Match ([regex]::Escape($secrets[0].value))
            $letter | Should -Not -Match '(src|href)="http'
        }

        It 'skips everything on a second run and shows no new password' {
            $null = Invoke-TestWorkflow 'workflow.onboarding' $parameters
            $state.Writes.Clear(); $state.Exchange.Clear(); $secrets.Clear()
            $rows = Invoke-TestWorkflow 'workflow.onboarding' $parameters
            $lastError | Should -BeNullOrEmpty
            $rows[0].Details | Should -Match 'Bestaande account .* wordt gebruikt'
            @($rows[1..10].Status | Select-Object -Unique) | Should -Be @('Overgeslagen')
            $rows[11].Details | Should -Match 'Bestond al: geen nieuw wachtwoord'
            $state.Writes | Should -BeNullOrEmpty
            $state.Exchange | Should -BeNullOrEmpty
            $secrets | Should -BeNullOrEmpty
        }

        It 'only executes what the approved preview planned' {
            $null = Invoke-TestWorkflow 'workflow.onboarding' $parameters -Preview
            $approved = @(Get-TestChange planned | Where-Object { $_.operation -notlike '*gedeelde mailbox*' })
            $rows = Invoke-TestWorkflow 'workflow.onboarding' $parameters -Approved $approved
            $lastError | Should -BeNullOrEmpty
            @($rows | Where-Object Details -Match 'niet in de preview').Onderdeel | Should -Be @('Gedeelde mailboxen')
            $state.Exchange | Should -Not -Contain 'FullAccess jan.jansen2@contoso.example -> info@contoso.example'
            $state.Members['g-dl'].Count | Should -Be 2
        }

        It 'skips the Exchange steps when the mailbox does not come in time' {
            $state.NoAutoMailbox = $true
            $rows = Invoke-TestWorkflow 'workflow.onboarding' $parameters
            $lastError | Should -BeNullOrEmpty
            ($rows | Where-Object Onderdeel -EQ 'Wachten op mailbox').Details | Should -Match "Onboarding afronden"
            ($rows | Where-Object Onderdeel -EQ 'Distributielijsten').Status | Should -Be 'Overgeslagen'
            $state.Exchange | Should -BeNullOrEmpty

            # Later: the mailbox is there, the finishing workflow does the rest.
            $state.NoAutoMailbox = $false
            $done = Invoke-TestWorkflow 'workflow.onboarding.complete' @{ User = 'jan.jansen2@contoso.example'; RoleTemplate = 'verkoop' }
            $lastError | Should -BeNullOrEmpty
            @($done.Status) | Should -Be @('Gelukt', 'Overgeslagen', 'Overgeslagen', 'Gelukt', 'Gelukt', 'Gelukt')
            $state.Exchange | Should -Contain 'DL+ jan.jansen2@contoso.example -> verkoop@contoso.example'
        }

        It 'gives a Temporary Access Pass from the start date and assigns licences directly' {
            $run = @{ FirstName = 'Zoë'; LastName = 'de Vries'; RoleTemplate = 'direct'; StartDate = '2099-01-05'; SignInMethod = 'tap'; OfficeLocation = 'Utrecht'; EmployeeId = 'P-1234'; Ticket = 'INC-1' }
            $preview = Invoke-TestWorkflow 'workflow.onboarding' $run -Preview
            $lastError | Should -BeNullOrEmpty
            @(Get-TestChange planned).operation | Should -Contain 'Licenties toewijzen: SPE_E3'
            @(Get-TestChange planned).operation | Should -Contain 'Tijdelijke toegangspas maken (geldig vanaf 5 januari 2099 07:00, 8 uur)'

            $rows = Invoke-TestWorkflow 'workflow.onboarding' $run
            $lastError | Should -BeNullOrEmpty
            $preview.Count | Should -Be $rows.Count
            $user = @($state.Users.Values | Where-Object { $_.userPrincipalName -eq 'zoe.devries@contoso.example' })[0]
            @($user.assignedLicenses.skuId) | Should -Be @('sku-e3')
            $user.officeLocation | Should -Be 'Utrecht'
            $user.employeeId | Should -Be 'P-1234'
            $state.Taps[$user.id].lifetimeInMinutes | Should -Be 480
            $state.Taps[$user.id].startDateTime | Should -Match '^2099-01-0[45]T\d\d:00:00Z$'
            @($secrets.name) | Should -Be @('Tijdelijke toegangspas') -Because 'the random password of a TAP onboarding is never shown'
            $secrets[0].value | Should -Be 'TAP-GEHEIM-1'
            $rows[-1].Details | Should -Match 'Ticket INC-1'
            $letter = Get-Content -LiteralPath $files[0].path -Raw
            $letter | Should -Match 'tijdelijke toegangspas'
            $letter | Should -Not -Match 'TAP-GEHEIM-1'

            $secrets.Clear(); $state.Writes.Clear()
            $again = Invoke-TestWorkflow 'workflow.onboarding' $run
            $lastError | Should -BeNullOrEmpty
            ($again | Where-Object Onderdeel -EQ 'Tijdelijke toegangspas').Details | Should -Match 'Heeft al een tijdelijke toegangspas'
            ($again | Where-Object Onderdeel -EQ 'Licenties (direct)').Status | Should -Be 'Overgeslagen'
            $secrets | Should -BeNullOrEmpty
            $state.Writes | Should -BeNullOrEmpty
        }

        It 'stops in the preview when the TAP policy is off or no licence is free' {
            $state.TapPolicy.state = 'disabled'
            $null = Invoke-TestWorkflow 'workflow.onboarding' @{ FirstName = 'Zoë'; LastName = 'de Vries'; RoleTemplate = 'basis'; SignInMethod = 'tap' } -Preview
            $lastError | Should -Match 'Tijdelijke toegangspassen staan uit'
            $state.Skus[0].consumedUnits = 10
            $null = Invoke-TestWorkflow 'workflow.onboarding' @{ FirstName = 'Zoë'; LastName = 'de Vries'; RoleTemplate = 'direct' } -Preview
            $lastError | Should -Match 'Geen vrije licentie SPE_E3'
            $state.Writes | Should -BeNullOrEmpty
        }

        It 'stops before changing anything when the profile does not match the tenant' {
            $rows = Invoke-TestWorkflow 'workflow.onboarding' @{ FirstName = 'Jan'; LastName = 'Jansen'; RoleTemplate = 'kapot' }
            $lastError | Should -Match 'Stap 1 \(Gegevens en UPN controleren\) is mislukt'
            $lastError | Should -Match "'Bestaat-Niet' niet gevonden"
            $lastError | Should -Match 'dynamisch lidmaatschap'
            $rows | Should -BeNullOrEmpty -Because 'the action throws; the engine keeps its rows (see the run engine tests)'
            $state.Writes | Should -BeNullOrEmpty
        }

        It 'refuses a domain the tenant does not own and an own UPN that is taken' {
            $null = Invoke-TestWorkflow 'workflow.onboarding' @{ FirstName = 'Jan'; LastName = 'Jansen'; RoleTemplate = 'basis'; Domain = 'fabrikam.example' } -Preview
            $lastError | Should -Match "Domein 'fabrikam.example' is geen geverifieerd domein"
            $null = Invoke-TestWorkflow 'workflow.onboarding' @{ FirstName = 'Jan'; LastName = 'Jansen'; RoleTemplate = 'basis'; UserPrincipalName = 'maria@contoso.example' } -Preview
            $lastError | Should -Match 'Geen vrij adres gevonden'
        }

        It 'makes addresses without accents or spaces' {
            $rows = Invoke-TestWorkflow 'workflow.onboarding' @{ FirstName = 'Zoë'; LastName = "de Vries-O'Neill"; RoleTemplate = 'basis' } -Preview
            $rows[0].Details | Should -Match 'UPN zoe\.devries-oneill@contoso\.example'
        }
    }

    Describe 'workflow.onboarding (hybrid)' {
        BeforeEach {
            # The sync: every AD account appears in Entra ID; the Exchange server enables the mailbox.
            Mock Invoke-Command -ModuleName JorShell.Core -ParameterFilter { $ComputerName } {
                $s = $global:JorWfState
                $s.Ad.Add("Sync $ComputerName")
                foreach ($adUser in $s.AdUsers.Values) {
                    if (-not ($s.Users.Values | Where-Object { $_.userPrincipalName -eq $adUser.UserPrincipalName })) {
                        $id = "u-sync-$(++$s.NewId)"
                        $s.Users[$id] = [pscustomobject]@{ id = $id; userPrincipalName = $adUser.UserPrincipalName; mail = $adUser.UserPrincipalName; displayName = "$($adUser.GivenName) $($adUser.Surname)"; givenName = $adUser.GivenName; surname = $adUser.Surname; usageLocation = $null; onPremisesSyncEnabled = $true; createdDateTime = [datetime]::UtcNow.ToString('o'); accountEnabled = $true; department = $adUser.Department; jobTitle = $null; mobilePhone = $null; companyName = $null; employeeHireDate = $null; assignedLicenses = @(); licenseAssignmentStates = @() }
                    }
                }
            }
            Mock Invoke-Command -ModuleName JorShell.Core -ParameterFilter { $ConnectionUri } { $global:JorWfState.Ad.Add("Exchange $ConnectionUri $($ArgumentList -join ' ')") }
        }

        It 'creates the account in AD, enables the remote mailbox, syncs and continues in the cloud' {
            $rows = Invoke-TestWorkflow 'workflow.onboarding' @{ FirstName = 'Jan'; LastName = 'Jansen'; RoleTemplate = 'verkoop'; Manager = 'maria@contoso.example' } -Hybrid
            $lastError | Should -BeNullOrEmpty
            @($rows.Onderdeel)[1..5] | Should -Be @('Account aanmaken in on-prem AD', 'AD-groepen', 'Mailbox inschakelen (Exchange hybride)', 'Synchroniseren naar Entra ID', 'Gebruikslocatie (voor licenties)')
            @($rows[1..5].Status | Select-Object -Unique) | Should -Be @('Gelukt')
            $state.Ad[0] | Should -Match '^New jan\.jansen2@contoso\.example in OU=Medewerkers,DC=contoso,DC=local manager=$'
            $state.Ad | Should -Contain 'Exchange http://exch01.contoso.local/PowerShell/ jan.jansen2@contoso.example jan.jansen2@contoso.mail.onmicrosoft.com'
            $state.Ad | Should -Contain 'Sync aadc01'
            $user = @($state.Users.Values | Where-Object { $_.userPrincipalName -eq 'jan.jansen2@contoso.example' })[0]
            $user.usageLocation | Should -Be 'NL'
            $state.Members['g-lic'].Contains($user.id) | Should -BeTrue
            $secrets[0].value | Should -Be $state.AdUsers['jan.jansen2@contoso.example'].Password
            ($rows | Where-Object Onderdeel -EQ 'Manager').Details | Should -Match 'on-prem AD'
        }

        It 'stops when the profile asks for hybrid settings that are missing' {
            $path = Join-Path $env:JORSHELL_CONFIG_PATH 'roletemplates.json'
            $saved = Get-Content -LiteralPath $path -Raw
            try {
                @{ tenants = @{ 'contoso-test' = @{ profiles = @(@{ id = 'basis'; name = 'Basis' }) } } } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $path
                $null = Invoke-TestWorkflow 'workflow.onboarding' @{ FirstName = 'Jan'; LastName = 'Jansen'; RoleTemplate = 'basis' } -Hybrid -Preview
                $lastError | Should -Match 'defaults\.onPrem\.ou'
            }
            finally {
                Set-Content -LiteralPath $path -Value $saved
            }
        }
    }

    Describe 'workflow.offboarding' {
        BeforeAll {
            $parameters = @{ User = 'piet@contoso.example'; RemoveMfa = $true; AutoReply = 'Piet werkt hier niet meer. Mail maria@contoso.example.'; ForwardMail = $true; DeviceAction = 'retire' }
        }

        It 'plans the offboarding in the preview without writing anything' {
            $rows = Invoke-TestWorkflow 'workflow.offboarding' $parameters -Preview
            $lastError | Should -BeNullOrEmpty
            $rows.Count | Should -Be 19
            $rows[0].Details | Should -Match 'Overnemer: de manager, Maria Manager'
            $rows[0].Details | Should -Match 'Enige eigenaar van 1 groep\(en\): Team Verkoop'
            $rows[0].Details | Should -Match 'manager van 1 medewerker'
            ($rows | Where-Object Onderdeel -EQ 'Eigenaarschap naar overnemer').Status | Should -Be 'Gepland'
            ($rows | Where-Object Onderdeel -EQ 'Offboardingrapport').Status | Should -Be 'Gepland'
            $state.Writes | Should -BeNullOrEmpty
            $state.Exchange | Should -BeNullOrEmpty
            Get-ChildItem -LiteralPath $env:JORSHELL_DATA_PATH -Recurse -Filter 'snapshot.json' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        }

        It 'offboards the employee, keeps a snapshot and publishes the report' {
            $rows = Invoke-TestWorkflow 'workflow.offboarding' $parameters
            $lastError | Should -BeNullOrEmpty
            @($rows.Status | Where-Object { $_ -notin 'Gelukt', 'Overgeslagen' }) | Should -BeNullOrEmpty
            $piet = $state.Users['u-piet']
            $piet.accountEnabled | Should -BeFalse
            $state.Writes | Should -Contain 'POST users/u-piet/revokeSignInSessions'
            @($state.Methods['u-piet'].id) | Should -Be @('pw')
            $state.Mailboxes['piet@contoso.example'].RecipientTypeDetails | Should -Be 'SharedMailbox'
            $state.Exchange | Should -Contain 'FullAccess maria@contoso.example -> piet@contoso.example'
            $state.Exchange | Should -Contain 'AutoReply piet@contoso.example'
            $state.Exchange | Should -Contain 'Forward piet@contoso.example maria@contoso.example'
            $state.DriveShares | Should -Contain 'u-maria'
            $state.Exchange | Should -Contain 'DL- piet@contoso.example -> verkoop@contoso.example'
            foreach ($group in 'g-sales', 'g-lic', 'g-team') { $state.Members[$group].Contains('u-piet') | Should -BeFalse }
            $state.Members['g-dyn'].Contains('u-piet') | Should -BeTrue
            @($piet.assignedLicenses.skuId) | Should -Be @('sku-e3') -Because 'only the direct licence is removed; E3 comes from the group'
            $state.Writes | Should -Contain 'POST deviceManagement/managedDevices/d1/retire'
            ($rows | Where-Object Onderdeel -EQ 'Uit groepen halen').Details | Should -Match 'Dynamisch: dynamisch'
            $state.Owners['g-team'].Contains('u-maria') | Should -BeTrue
            $state.Members['g-team'].Contains('u-maria') | Should -BeTrue -Because 'a team owner must also be a member'
            $state.Owners['g-sales'].Contains('u-maria') | Should -BeFalse -Because 'the group has another owner'

            $snapshot = Get-ChildItem -LiteralPath $env:JORSHELL_DATA_PATH -Recurse -Filter 'snapshot.json' | Select-Object -First 1
            $saved = Get-Content -LiteralPath $snapshot.FullName -Raw | ConvertFrom-Json
            @($saved.groups).Count | Should -Be 5
            @($saved.licenses.sku) | Should -Be @('SPE_E3', 'VISIOCLIENT')
            $saved.successor.userPrincipalName | Should -Be 'maria@contoso.example'
            @($files.name) | Should -Be @('offboarding-piet.html', 'offboarding-piet-snapshot.json')
            $html = Get-Content -LiteralPath $files[0].path -Raw
            $html | Should -Match 'Piet &lt;Vertrek&gt;'
            $html | Should -Not -Match '<Vertrek>'
            $html | Should -Match 'Sessies intrekken'
            $html | Should -Match 'Team Verkoop \(enige eigenaar\)'
            $html | Should -Match 'Jan Jansen \(jan.jansen@contoso.example\)'
            $html | Should -Not -Match '(src|href)="http'
        }

        It 'skips what is done already on a second run' {
            $null = Invoke-TestWorkflow 'workflow.offboarding' $parameters
            $state.Writes.Clear(); $state.Exchange.Clear()
            $rows = Invoke-TestWorkflow 'workflow.offboarding' $parameters
            $lastError | Should -BeNullOrEmpty
            foreach ($name in 'Aanmelden blokkeren', 'MFA-methodes verwijderen', 'Extern doorsturen uitzetten', 'Automatisch antwoord', 'Mail doorsturen naar overnemer', 'OneDrive-toegang voor overnemer', 'Eigenaarschap naar overnemer', 'Licenties verwijderen') {
                ($rows | Where-Object Onderdeel -EQ $name).Status | Should -Be 'Overgeslagen' -Because $name
            }
            $state.Exchange | Should -BeNullOrEmpty
            @($state.Writes | Where-Object { $_ -match '/owners/' }) | Should -BeNullOrEmpty
        }

        It 'switches off external forwarding, keeps internal forwarding and never wipes a private device' {
            $state.Mailboxes['piet@contoso.example'].ForwardingSmtpAddress = 'smtp:piet.prive@gmail.example'
            foreach ($rule in @(
                    @{ Name = 'Naar prive'; RuleIdentity = '101'; Enabled = $true; ForwardTo = @('"Piet" [SMTP:piet.prive@gmail.example]') }
                    @{ Name = 'Naar Maria'; RuleIdentity = '102'; Enabled = $true; RedirectTo = @('maria@contoso.example') }
                    @{ Name = 'Oud'; RuleIdentity = '103'; Enabled = $false; ForwardAsAttachmentTo = @('[SMTP:oud@extern.example]') }
                    @{ Name = 'Map'; RuleIdentity = '104'; Enabled = $true; MoveToFolder = 'Inbox\Nieuws' }
                )) {
                $fields = @{ ForwardTo = $null; RedirectTo = $null; ForwardAsAttachmentTo = $null }
                foreach ($key in $rule.Keys) { $fields[$key] = $rule[$key] }
                $state.Rules['piet@contoso.example'].Add([pscustomobject]$fields)
            }
            $state.Devices['u-piet'] += [pscustomobject]@{ id = 'd2'; deviceName = 'IPHONE-PIET'; operatingSystem = 'iOS'; managedDeviceOwnerType = 'personal'; managementState = 'managed' }
            $run = @{ User = 'piet@contoso.example'; DeviceAction = 'wipe'; CancelMeetings = $true; HideFromAddressList = $true; Ticket = ' INC-4711 '; RequestedBy = 'HR' }

            $preview = Invoke-TestWorkflow 'workflow.offboarding' $run -Preview
            $lastError | Should -BeNullOrEmpty
            $state.Exchange | Should -BeNullOrEmpty
            (Get-TestChange 'planned').operation | Should -Contain 'Wissen (fabrieksinstellingen): LAPTOP-PIET (Windows, bedrijf)'
            (Get-TestChange 'planned').operation | Should -Contain 'Buiten gebruik stellen: IPHONE-PIET (iOS, privé)'

            $rows = Invoke-TestWorkflow 'workflow.offboarding' $run
            $lastError | Should -BeNullOrEmpty
            $preview.Count | Should -Be $rows.Count
            $mailbox = $state.Mailboxes['piet@contoso.example']
            $mailbox.ForwardingSmtpAddress | Should -BeNullOrEmpty
            $mailbox.HiddenFromAddressListsEnabled | Should -BeTrue
            $state.Exchange | Should -Contain 'RuleOff piet@contoso.example Naar prive'
            $state.Exchange | Should -Not -Contain 'RuleOff piet@contoso.example Naar Maria'
            $state.Exchange | Should -Not -Contain 'RuleOff piet@contoso.example Oud'
            $state.Exchange | Should -Contain 'Cancel piet@contoso.example 1825'
            ($rows | Where-Object Onderdeel -EQ 'Extern doorsturen uitzetten').Details | Should -Match "'Naar Maria' stuurt intern door"
            $state.Writes | Should -Contain 'POST deviceManagement/managedDevices/d1/wipe'
            $state.Writes | Should -Contain 'POST deviceManagement/managedDevices/d2/retire'
            $state.Writes | Should -Not -Contain 'POST deviceManagement/managedDevices/d2/wipe'
            ($rows | Where-Object Onderdeel -EQ 'Intune-apparaten').Details | Should -Match '1 privé-apparaat'

            $snapshot = Get-ChildItem -LiteralPath $env:JORSHELL_DATA_PATH -Recurse -Filter 'snapshot.json' | Sort-Object FullName | Select-Object -Last 1
            $saved = Get-Content -LiteralPath $snapshot.FullName -Raw | ConvertFrom-Json
            $saved.request.ticket | Should -Be 'INC-4711'
            @($saved.forwardingRules.name) | Should -Be @('Naar prive', 'Naar Maria', 'Oud')
            $html = Get-Content -LiteralPath $files[0].path -Raw
            $html | Should -Match 'ticket INC-4711'
            $html | Should -Match 'aangevraagd door HR'
            $html | Should -Match 'Naar prive: naar piet.prive@gmail.example \(extern\)'

            $state.Exchange.Clear()
            $null = Invoke-TestWorkflow 'workflow.offboarding' $run
            $lastError | Should -BeNullOrEmpty
            @($state.Exchange | Where-Object { $_ -notlike 'Cancel *' }) | Should -BeNullOrEmpty -Because 'forwarding and the address list are already done'
        }

        It 'keeps licences when the shared mailbox needs one' {
            $state.Mailboxes['piet@contoso.example'].ArchiveStatus = 'Active'
            $rows = Invoke-TestWorkflow 'workflow.offboarding' @{ User = 'piet@contoso.example' }
            $lastError | Should -BeNullOrEmpty
            ($rows | Where-Object Onderdeel -EQ 'Licenties verwijderen').Details | Should -Match 'archief actief'
            $state.Members['g-lic'].Contains('u-piet') | Should -BeTrue
            $state.Members['g-sales'].Contains('u-piet') | Should -BeFalse
            @($state.Users['u-piet'].assignedLicenses).Count | Should -Be 2
        }

        It 'refuses a synchronized account when the tenant is not hybrid' {
            $state.Users['u-piet'].onPremisesSyncEnabled = $true
            $null = Invoke-TestWorkflow 'workflow.offboarding' @{ User = 'piet@contoso.example' } -Preview
            $lastError | Should -Match 'niet als hybride ingesteld'
        }

        It 'blocks, resets and removes synced groups in AD for a hybrid account' {
            Mock Invoke-Command -ModuleName JorShell.Core -ParameterFilter { $ComputerName } { $global:JorWfState.Ad.Add("Sync $ComputerName") }
            Mock Invoke-Command -ModuleName JorShell.Core -ParameterFilter { $ConnectionUri } { $global:JorWfState.Ad.Add("Exchange $($ArgumentList -join ' ')") }
            $state.Users['u-piet'].onPremisesSyncEnabled = $true
            $state.Users['u-piet'] | Add-Member -NotePropertyName onPremisesSecurityIdentifier -NotePropertyValue 'S-1-5-21-77' -Force
            $state.AdUsers['piet@contoso.example'] = [pscustomobject]@{ UserPrincipalName = 'piet@contoso.example'; SamAccountName = 'piet'; SID = 'S-1-5-21-77'; DistinguishedName = 'CN=Piet,OU=Medewerkers'; Enabled = $true; MemberOf = @() }
            $null = $state.Members['g-synced'].Add('u-piet')
            $rows = Invoke-TestWorkflow 'workflow.offboarding' @{ User = 'piet@contoso.example'; HideFromAddressList = $true } -Hybrid
            $lastError | Should -BeNullOrEmpty
            $state.Ad | Should -Contain 'Disable CN=Piet,OU=Medewerkers'
            @($state.Ad | Where-Object { $_ -eq 'Exchange piet@contoso.example' }).Count | Should -Be 2 -Because 'the remote mailbox is made shared and hidden on-premises'
            $state.Exchange | Should -Not -Contain 'Hidden piet@contoso.example'
            $state.Ad | Should -Contain 'Reset CN=Piet,OU=Medewerkers'
            $state.Ad | Should -Contain 'GroupRemove CN=Piet,OU=Medewerkers -> S-1-5-21-9'
            $state.Ad | Should -Contain 'Sync aadc01'
            $state.Ad | Should -Contain 'Exchange piet@contoso.example'
            $state.Users['u-piet'].accountEnabled | Should -BeTrue -Because 'a synced account is disabled in AD, not in Entra ID'
            ($rows | Where-Object Onderdeel -EQ 'Synchroniseren met Entra ID').Status | Should -Be 'Gelukt'
        }
    }
    Describe 'workflow.compromised' {
        BeforeEach {
            $state.Mailboxes['piet@contoso.example'].ForwardingSmtpAddress = 'smtp:piet.prive@gmail.example'
            foreach ($rule in @(
                    @{ Name = 'Naar prive'; RuleIdentity = '101'; Enabled = $true; ForwardTo = @('"Piet" [SMTP:piet.prive@gmail.example]') }
                    @{ Name = '..'; RuleIdentity = '102'; Enabled = $true; MoveToFolder = 'piet@contoso.example:\RSS Feeds'; MarkAsRead = $true }
                    @{ Name = 'Nieuwsbrieven'; RuleIdentity = '103'; Enabled = $true; MoveToFolder = 'Inbox\Nieuws' }
                    @{ Name = 'Oud'; RuleIdentity = '104'; Enabled = $false; RedirectTo = @('oud@extern.example') }
                )) {
                $fields = @{ ForwardTo = $null; RedirectTo = $null; ForwardAsAttachmentTo = $null }
                foreach ($key in $rule.Keys) { $fields[$key] = $rule[$key] }
                $state.Rules['piet@contoso.example'].Add([pscustomobject]$fields)
            }
            $state.Methods['u-piet'].Add([pscustomobject]@{ '@odata.type' = '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod'; id = 'ma2'; displayName = 'Onbekende telefoon'; createdDateTime = [datetime]::UtcNow.AddDays(-2).ToString('o') })
            $state.Grants['u-piet'] = @([pscustomobject]@{ clientId = 'sp-mail'; scope = ' Mail.Read offline_access ' })
            $state.Apps['sp-mail'] = [pscustomobject]@{ displayName = 'Mail Sync Pro'; publisherName = 'Onbekend BV' }
            $state.SignIns = @(
                [pscustomobject]@{ createdDateTime = [datetime]::UtcNow.AddDays(-1).ToString('o'); appDisplayName = 'Office 365 Exchange Online'; clientAppUsed = 'Browser'; ipAddress = '203.0.113.7'; location = [pscustomobject]@{ city = 'Lagos'; countryOrRegion = 'NG' }; status = [pscustomobject]@{ errorCode = 0 } }
                [pscustomobject]@{ createdDateTime = [datetime]::UtcNow.AddDays(-3).ToString('o'); appDisplayName = 'Outlook'; clientAppUsed = 'Mobile Apps and Desktop clients'; ipAddress = '198.51.100.1'; location = [pscustomobject]@{ city = 'Utrecht'; countryOrRegion = 'NL' }; status = [pscustomobject]@{ errorCode = 50126 } }
            )
            $null = $state.BlockedSenders.Add('piet@contoso.example')
            $parameters = @{ User = 'piet@contoso.example'; Ticket = ' INC-9001 ' }
        }

        It 'collects the evidence and plans every step in the preview without writing anything' {
            $rows = Invoke-TestWorkflow 'workflow.compromised' $parameters -Preview
            $lastError | Should -BeNullOrEmpty
            $rows.Count | Should -Be 11
            $rows[0].Details | Should -Match '3 verdachte inboxregel\(s\): Naar prive, \.\., Oud'
            $rows[0].Details | Should -Match 'extern adres piet\.prive@gmail\.example'
            $rows[0].Details | Should -Match '1 MFA-methode\(s\) toegevoegd in de laatste 14 dagen: Microsoft Authenticator'
            $rows[0].Details | Should -Match '2 aanmelding\(en\) in 14 dagen, gelukt vanuit NG'
            $rows[0].Details | Should -Match 'Mail Sync Pro'
            $rows[0].Details | Should -Match 'Geblokkeerd voor verzenden'
            $planned = @((Get-TestChange 'planned').operation)
            $planned | Should -Contain "Inboxregel 'Naar prive' uitzetten (stuurt extern door)"
            $planned | Should -Contain "Inboxregel '..' uitzetten (verbergt mail in RSS Feeds, markeert als gelezen, naam zonder letters)"
            @($planned | Where-Object { $_ -match 'Nieuwsbrieven|Oud' }) | Should -BeNullOrEmpty
            $planned | Should -Contain 'Doorsturen naar piet.prive@gmail.example uitzetten'
            $planned | Should -Contain 'Verzendblokkade opheffen'
            ($rows | Where-Object Onderdeel -EQ 'Wachtwoord resetten').Details | Should -Match 'na het uitvoeren'
            $state.Writes | Should -BeNullOrEmpty
            $state.Exchange | Should -BeNullOrEmpty
            $secrets | Should -BeNullOrEmpty
            Get-ChildItem -LiteralPath $env:JORSHELL_DATA_PATH -Recurse -Filter 'snapshot.json' -ErrorAction SilentlyContinue | Where-Object FullName -Match 'incidents' | Should -BeNullOrEmpty
        }

        It 'secures the account, shows the new password once and keeps the evidence' {
            $rows = Invoke-TestWorkflow 'workflow.compromised' $parameters
            $lastError | Should -BeNullOrEmpty
            @($rows.Status | Where-Object { $_ -notin 'Gelukt', 'Overgeslagen' }) | Should -BeNullOrEmpty
            $state.Users['u-piet'].accountEnabled | Should -BeFalse
            $state.Writes | Should -Contain 'POST users/u-piet/revokeSignInSessions'
            $secrets.Count | Should -Be 1
            $secrets[0].name | Should -Be 'Tijdelijk wachtwoord'
            $secrets[0].value.Length | Should -Be 16
            $password = [regex]::Escape($secrets[0].value)
            @($lastLog | Where-Object { ($_ | ConvertTo-Json -Depth 8 -Compress) -match $password }) | Should -BeNullOrEmpty
            ($rows | Where-Object Onderdeel -EQ 'Wachtwoord resetten').Details | Should -Match 'onder het resultaat'
            @($state.Methods['u-piet'].id) | Should -Be @('pw')
            $state.Mailboxes['piet@contoso.example'].ForwardingSmtpAddress | Should -BeNullOrEmpty
            $state.Exchange | Should -Contain 'RuleOff piet@contoso.example Naar prive'
            $state.Exchange | Should -Contain 'RuleOff piet@contoso.example ..'
            $state.Exchange | Should -Not -Contain 'RuleOff piet@contoso.example Nieuwsbrieven'
            $state.Exchange | Should -Contain 'Unblock piet@contoso.example'

            @($files.name) | Should -Be @('incident-piet.html', 'incident-piet-bewijs.json')
            $saved = Get-Content -LiteralPath $files[1].path -Raw | ConvertFrom-Json
            $saved.ticket | Should -Be 'INC-9001'
            @($saved.inboxRules).Count | Should -Be 4
            $saved.forwarding.smtpAddress | Should -Be 'piet.prive@gmail.example'
            $saved.appConsents[0].scope | Should -Be 'Mail.Read offline_access'
            @($saved.signIns).Count | Should -Be 2
            $html = Get-Content -LiteralPath $files[0].path -Raw
            $html | Should -Match 'Gehackt account Piet &lt;Vertrek&gt;'
            $html | Should -Match 'verdacht: stuurt extern door'
            $html | Should -Match 'Lagos, NG'
            $html | Should -Match 'Autoriteit Persoonsgegevens'
            $html | Should -Not -Match '(src|href)="http'
        }

        It 'skips what is already safe on a second run' {
            $null = Invoke-TestWorkflow 'workflow.compromised' $parameters
            $state.Exchange.Clear()
            $rows = Invoke-TestWorkflow 'workflow.compromised' $parameters
            $lastError | Should -BeNullOrEmpty
            foreach ($name in 'Aanmelden blokkeren', 'MFA-methodes verwijderen', 'Extern doorsturen uitzetten', 'Inboxregels uitzetten', 'Verzendblokkade opheffen') {
                ($rows | Where-Object Onderdeel -EQ $name).Status | Should -Be 'Overgeslagen' -Because $name
            }
            $state.Exchange | Should -BeNullOrEmpty
        }

        It 'turns off every rule when asked, and goes on when the sign-ins cannot be read' {
            $state.SignInsFail = $true
            $rows = Invoke-TestWorkflow 'workflow.compromised' ($parameters + @{ DisableAllRules = $true; BlockSignIn = $false; RemoveMfa = $false })
            $lastError | Should -BeNullOrEmpty
            $rows[0].Details | Should -Match 'Aanmeldingen niet gelezen'
            $state.Exchange | Should -Contain 'RuleOff piet@contoso.example Nieuwsbrieven'
            ($rows | Where-Object Onderdeel -EQ 'Aanmelden blokkeren').Details | Should -Be 'Niet gekozen.'
            $state.Users['u-piet'].accountEnabled | Should -BeTrue
            @($state.Methods['u-piet']).Count | Should -Be 4
        }

        It 'refuses the account you are signed in with' {
            $null = Invoke-TestWorkflow 'workflow.compromised' $parameters -Account 'piet@contoso.example'
            $lastError | Should -Match 'waarmee je nu bent aangemeld'
            $state.Writes | Should -BeNullOrEmpty
            $state.Exchange | Should -BeNullOrEmpty
        }

        It 'blocks and resets a synced account in AD, then syncs' {
            Mock Invoke-Command -ModuleName JorShell.Core -ParameterFilter { $ComputerName } { $global:JorWfState.Ad.Add("Sync $ComputerName") }
            $state.Users['u-piet'].onPremisesSyncEnabled = $true
            $state.Users['u-piet'] | Add-Member -NotePropertyName onPremisesSecurityIdentifier -NotePropertyValue 'S-1-5-21-77' -Force
            $state.AdUsers['piet@contoso.example'] = [pscustomobject]@{ UserPrincipalName = 'piet@contoso.example'; SamAccountName = 'piet'; SID = 'S-1-5-21-77'; DistinguishedName = 'CN=Piet,OU=Medewerkers'; Enabled = $true; MemberOf = @() }
            $rows = Invoke-TestWorkflow 'workflow.compromised' $parameters -Hybrid
            $lastError | Should -BeNullOrEmpty
            $state.Ad | Should -Contain 'Disable CN=Piet,OU=Medewerkers'
            $state.Ad | Should -Contain 'Reset CN=Piet,OU=Medewerkers'
            $state.Ad | Should -Contain 'MustChange CN=Piet,OU=Medewerkers'
            $state.Ad | Should -Contain 'Sync aadc01'
            $secrets.Count | Should -Be 1
            $state.Users['u-piet'].accountEnabled | Should -BeTrue -Because 'a synced account is blocked in AD, not in Entra ID'
            ($rows | Where-Object Onderdeel -EQ 'Synchroniseren met Entra ID').Status | Should -Be 'Gelukt'
        }
    }
}
