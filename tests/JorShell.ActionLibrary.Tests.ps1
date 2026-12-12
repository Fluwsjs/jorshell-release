[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Fake Exchange cmdlets must be visible to the action scripts.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Fake cmdlets declare the parameters the actions pass, for the mocks to filter on.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Fake Exchange cmdlets.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Fake Exchange cmdlets keep their real names.')]
param()

# Phase 8: the action library. Graph, Exchange and Intune are mocked: no test talks to a tenant.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CHILD = '1'
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force

    function Get-ChangeContext {
        [pscustomobject]@{
            PSTypeName = 'JorShell.Context'; Role = 'Operator'; Account = 'admin@contoso.example'
            WhatIf = $false; ChangeGuard = $false; ActiveChange = 0; ApprovedChanges = $null
            Changes = [ordered]@{ planned = 0; done = 0; skipped = 0; failed = 0; declined = 0 }
        }
    }

    function Invoke-TestAction([string]$Id, [hashtable]$Parameters, $Context = (Get-ChangeContext), [switch]$Preview) {
        $script = Join-Path $repoRoot 'actions' $Id 'action.ps1'
        $manifest = Get-Content -LiteralPath (Join-Path $repoRoot 'actions' $Id 'action.json') -Raw | ConvertFrom-Json
        if ($manifest.risk -eq 'read') {
            @(& $script -JorContext $Context @Parameters 6>$null)
        }
        else {
            @(& $script -JorContext $Context @Parameters -WhatIf:$Preview -Confirm:$false 6>$null)
        }
    }

    # Exchange Online cmdlets are not loaded in tests: these stand in for them, and Pester mocks them.
    function global:Get-EXOMailbox { param($Identity, $Properties, $RecipientTypeDetails, $ResultSize) }
    function global:Get-EXOMailboxStatistics { param($Identity) }
    function global:Get-EXOMailboxPermission { param($Identity) }
    function global:Get-EXORecipientPermission { param($Identity) }
    function global:Get-EXORecipient { param($Identity, $Properties) }
    function global:Add-MailboxPermission { param($Identity, $User, $AccessRights, $InheritanceType, $AutoMapping) }
    function global:Remove-MailboxPermission { param($Identity, $User, $AccessRights, $InheritanceType) }
    function global:Add-RecipientPermission { param($Identity, $Trustee, $AccessRights) }
    function global:Remove-RecipientPermission { param($Identity, $Trustee, $AccessRights) }
    function global:Set-Mailbox { param($Identity, $Type, $GrantSendOnBehalfTo, $ForwardingAddress, $ForwardingSmtpAddress, $DeliverToMailboxAndForward) }
    function global:Get-MailboxAutoReplyConfiguration { param($Identity) }
    function global:Set-MailboxAutoReplyConfiguration { param($Identity, $AutoReplyState, $InternalMessage, $ExternalMessage, $ExternalAudience, $StartTime, $EndTime) }
    function global:Get-AcceptedDomain { }
    function global:Get-InboxRule { param($Mailbox) }
    function global:Get-MessageTrace { param($StartDate, $EndDate, $SenderAddress, $RecipientAddress, $Status, $PageSize) }
    function global:Get-MessageTraceV2 { param($StartDate, $EndDate, $SenderAddress, $RecipientAddress, $Status, $Subject, $SubjectFilterType, $ResultSize) }

    function New-Recipient([string]$Address, [string]$Name) {
        [pscustomobject]@{ PrimarySmtpAddress = $Address; Alias = ($Address -split '@')[0]; DisplayName = $Name; Name = $Name; Identity = $Name; ExternalDirectoryObjectId = "id-$Name" }
    }
}

AfterAll {
    Remove-Item Env:\JORSHELL_CHILD -ErrorAction SilentlyContinue
    foreach ($name in 'Get-EXOMailbox', 'Get-EXOMailboxStatistics', 'Get-EXOMailboxPermission', 'Get-EXORecipientPermission', 'Get-EXORecipient', 'Add-MailboxPermission',
        'Remove-MailboxPermission', 'Add-RecipientPermission', 'Remove-RecipientPermission', 'Set-Mailbox', 'Get-MailboxAutoReplyConfiguration',
        'Set-MailboxAutoReplyConfiguration', 'Get-AcceptedDomain', 'Get-InboxRule', 'Get-MessageTrace', 'Get-MessageTraceV2') {
        Remove-Item -LiteralPath "Function:\$name" -ErrorAction SilentlyContinue
    }
}

Describe 'Entra ID user actions' {
    BeforeEach {
        Mock Write-JorLog { }
        Mock Write-JorSecret { }
        Mock Invoke-JorGraph { throw "Onverwachte aanroep: $Method $Uri" }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/anna*' } { [pscustomobject]@{ id = 'u-anna'; displayName = 'Anna'; userPrincipalName = 'anna@contoso.example'; accountEnabled = $true; onPremisesSyncEnabled = $null; usageLocation = 'NL'; department = 'IT'; jobTitle = 'Beheer'; assignedLicenses = @(); licenseAssignmentStates = @() } }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/bob*' } { [pscustomobject]@{ id = 'u-bob'; displayName = 'Bob'; userPrincipalName = 'bob@contoso.example'; accountEnabled = $false; onPremisesSyncEnabled = $null; usageLocation = $null; department = $null; assignedLicenses = @(@{ skuId = 'sku-e3' }); licenseAssignmentStates = @(@{ skuId = 'sku-e3'; assignedByGroup = 'g1' }) } }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/sync*' } { [pscustomobject]@{ id = 'u-sync'; displayName = 'Sync'; userPrincipalName = 'sync@contoso.example'; accountEnabled = $true; onPremisesSyncEnabled = $true; usageLocation = 'NL'; department = 'Oud' } }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/admin*' } { [pscustomobject]@{ id = 'u-admin'; displayName = 'Ik'; userPrincipalName = 'admin@contoso.example'; accountEnabled = $true; onPremisesSyncEnabled = $null } }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/niemand*' -or $Uri -like 'users/old*' } { throw 'Graph-fout 404 op /v1.0/users: Het object bestaat niet (meer).' }
        Mock Invoke-JorGraph -ParameterFilter { $Method -in 'PATCH', 'POST', 'PUT', 'DELETE' } { }
    }

    Context 'entra.users.signin.set' {
        It 'plans a block and a session revoke only where needed, and changes nothing in the preview' {
            $context = Get-ChangeContext
            $rows = Invoke-TestAction 'entra.users.signin.set' @{ Users = "anna@contoso.example`nbob@contoso.example`nsync@contoso.example`nadmin@contoso.example`nniemand@contoso.example" } $context -Preview
            $rows.Result | Should -Be @('Gepland; sessies: gepland', 'Was al geblokkeerd', 'Overgeslagen: komt uit on-prem AD, wijzig het daar', 'Overgeslagen: dit is je eigen account', 'Niet gevonden')
            $context.Changes['planned'] | Should -Be 2
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -in 'PATCH', 'POST' } -Times 0 -Exactly
        }

        It 'blocks and revokes, or allows without revoking' {
            $null = Invoke-TestAction 'entra.users.signin.set' @{ Users = 'anna@contoso.example' }
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'PATCH' -and $Uri -eq 'users/u-anna' -and $Body.accountEnabled -eq $false } -Times 1 -Exactly
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' -and $Uri -eq 'users/u-anna/revokeSignInSessions' } -Times 1 -Exactly
            $rows = Invoke-TestAction 'entra.users.signin.set' @{ Users = 'bob@contoso.example'; Mode = 'Allow' }
            $rows.Result | Should -Be 'Uitgevoerd'
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' -and $Uri -eq 'users/u-bob/revokeSignInSessions' } -Times 0 -Exactly
        }
    }

    It 'revokes sessions of every user it finds' {
        $rows = Invoke-TestAction 'entra.users.sessions.revoke' @{ Users = 'anna@contoso.example, niemand@contoso.example' }
        $rows.Result | Should -Be @('Uitgevoerd', 'Niet gevonden')
        Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' -and $Uri -eq 'users/u-anna/revokeSignInSessions' } -Times 1 -Exactly
    }

    Context 'entra.users.password.reset' {
        It 'makes no password in the preview' {
            $rows = Invoke-TestAction 'entra.users.password.reset' @{ Users = "anna@contoso.example`nsync@contoso.example`nadmin@contoso.example" } -Preview
            $rows.Result | Should -Be @('Gepland', 'Overgeslagen: komt uit on-prem AD, reset het daar', 'Overgeslagen: dit is je eigen account')
            Should -Invoke Write-JorSecret -Times 0 -Exactly
        }

        It 'sets a new password and shows it only through Write-JorSecret' {
            $rows = Invoke-TestAction 'entra.users.password.reset' @{ Users = 'anna@contoso.example'; Length = 20; ForceChange = $false }
            $rows.Result | Should -Be 'Uitgevoerd'
            ($rows | ConvertTo-Json) | Should -Not -Match 'password'
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'PATCH' -and $Body.passwordProfile.password.Length -eq 20 -and $Body.passwordProfile.forceChangePasswordNextSignIn -eq $false } -Times 1 -Exactly
            Should -Invoke Write-JorSecret -ParameterFilter { $Target -eq 'anna@contoso.example' -and $Value.Length -eq 20 } -Times 1 -Exactly
        }
    }

    Context 'MFA methods' {
        BeforeEach {
            Mock Invoke-JorGraph -ParameterFilter { $Uri -eq 'users/u-anna/authentication/methods' } {
                [pscustomobject]@{ '@odata.type' = '#microsoft.graph.passwordAuthenticationMethod'; id = 'p1' }
                [pscustomobject]@{ '@odata.type' = '#microsoft.graph.phoneAuthenticationMethod'; id = 'ph1'; phoneNumber = '+31 6 12345678'; phoneType = 'mobile' }
                [pscustomobject]@{ '@odata.type' = '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod'; id = 'ma1' }
                [pscustomobject]@{ '@odata.type' = '#microsoft.graph.fido2AuthenticationMethod'; id = 'f1' }
            }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -eq 'users/u-bob/authentication/methods' } { [pscustomobject]@{ '@odata.type' = '#microsoft.graph.passwordAuthenticationMethod'; id = 'p1' } }
        }

        It 'lists methods with readable names' {
            $rows = Invoke-TestAction 'entra.users.authmethods.list' @{ Users = "anna@contoso.example`nbob@contoso.example" }
            $rows[0].Methods | Should -Be 'Microsoft Authenticator, Passkey (FIDO2), Telefoon'
            $rows[0].HasMfa | Should -BeTrue
            $rows[0].PhishingResistant | Should -BeTrue
            $rows[0].PhoneNumbers | Should -Be '+31 6 12345678 (mobile)'
            $rows[1].HasMfa | Should -BeFalse
        }

        It 'removes every method except the password, the phone last, then revokes sessions' {
            $rows = Invoke-TestAction 'entra.users.authmethods.reset' @{ Users = "anna@contoso.example`nbob@contoso.example`nadmin@contoso.example" }
            $rows.Method | Should -Be @('Microsoft Authenticator', 'Passkey (FIDO2)', 'Telefoon', 'Sessies', $null, $null)
            $rows[-2].Result | Should -Be 'Geen methodes'
            $rows[-1].Result | Should -Be 'Overgeslagen: dit is je eigen account'
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'DELETE' } -Times 3 -Exactly
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'DELETE' -and $Uri -eq 'users/u-anna/authentication/phoneMethods/ph1' } -Times 1 -Exactly
        }
    }

    Context 'entra.users.licenses.set' {
        BeforeEach {
            Mock Invoke-JorGraph -ParameterFilter { $Uri -eq 'subscribedSkus' } {
                [pscustomobject]@{ skuId = 'sku-e3'; skuPartNumber = 'SPE_E3'; consumedUnits = 9; prepaidUnits = [pscustomobject]@{ enabled = 10 } }
            }
        }

        It 'refuses before any change when there are not enough free licences' {
            Mock Invoke-JorGraph -ParameterFilter { $Uri -eq 'subscribedSkus' } { [pscustomobject]@{ skuId = 'sku-e3'; skuPartNumber = 'SPE_E3'; consumedUnits = 10; prepaidUnits = [pscustomobject]@{ enabled = 10 } } }
            { Invoke-TestAction 'entra.users.licenses.set' @{ Users = 'anna@contoso.example'; License = 'SPE_E3' } } | Should -Throw '*0 licentie(s) SPE_E3 vrij, maar 1 nodig*'
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' } -Times 0 -Exactly
        }

        It 'assigns where a usage location is set' {
            $rows = Invoke-TestAction 'entra.users.licenses.set' @{ Users = "anna@contoso.example`nbob@contoso.example"; License = 'spe_e3' }
            $rows.Result | Should -Be @('Uitgevoerd', 'Overgeslagen: gebruikslocatie ontbreekt')
            $rows[0].PSObject.Properties.Name | Should -Not -Contain 'User'
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' -and $Uri -eq 'users/u-anna/assignLicense' -and $Body.addLicenses[0].skuId -eq 'sku-e3' } -Times 1 -Exactly
        }

        It 'does not remove a licence that comes from a group, and names unknown licences' {
            (Invoke-TestAction 'entra.users.licenses.set' @{ Users = "bob@contoso.example`nanna@contoso.example"; License = 'SPE_E3'; Mode = 'Remove' }).Result |
                Should -Be @('Overgeslagen: komt via een groep, haal de gebruiker uit die groep', 'Had de licentie niet')
            { Invoke-TestAction 'entra.users.licenses.set' @{ Users = 'anna@contoso.example'; License = 'E5' } } | Should -Throw "*Licentie 'E5' niet gevonden*Beschikbaar: SPE_E3*"
        }
    }

    Context 'Deleted users' {
        BeforeEach {
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'directory/deletedItems/microsoft.graph.user*' } {
                [pscustomobject]@{ id = 'd-old'; displayName = 'Oud'; userPrincipalName = '0123456789abcdef0123456789abcdefold@contoso.example'; mail = $null; deletedDateTime = [datetime]::UtcNow.AddDays(-10).ToString('o'); userType = 'Member'; onPremisesSyncEnabled = $null }
                [pscustomobject]@{ id = 'd-anna'; displayName = 'Anna (oud)'; userPrincipalName = 'fedcba9876543210fedcba9876543210anna@contoso.example'; mail = $null; deletedDateTime = [datetime]::UtcNow.AddDays(-2).ToString('o'); userType = 'Member'; onPremisesSyncEnabled = $null }
            }
        }

        It 'lists them with the original UPN and the days left' {
            $rows = Invoke-TestAction 'entra.users.deleted.list' @{}
            $rows[0].UserPrincipalName | Should -Be 'old@contoso.example'
            $rows[0].DaysLeft | Should -Be 20
            @(Invoke-TestAction 'entra.users.deleted.list' @{ Search = 'anna' }).Count | Should -Be 1
        }

        It 'restores by original UPN, but not over an active user' {
            $rows = Invoke-TestAction 'entra.users.restore' @{ Users = "old@contoso.example`nanna@contoso.example`nwie@contoso.example" }
            $rows.Result | Should -Be @('Uitgevoerd', 'Overgeslagen: een actieve gebruiker heeft deze UPN al', 'Niet gevonden in de prullenbak')
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' -and $Uri -eq 'directory/deletedItems/d-old/restore' } -Times 1 -Exactly
        }
    }

    Context 'entra.users.update' {
        BeforeEach {
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/u-*/manager*' -and -not $Method } { throw 'Graph-fout 404 op manager: geen manager.' }
        }

        It 'sets only the fields that differ, and only the usage location of synced accounts' {
            $rows = Invoke-TestAction 'entra.users.update' @{ Users = "anna@contoso.example`nsync@contoso.example"; Department = 'IT'; JobTitle = 'Teamleider'; UsageLocation = 'be' }
            $rows[0].Changes | Should -Be "functie 'Teamleider', gebruikslocatie 'BE'"
            $rows[1].Result | Should -Be 'Uitgevoerd (niet: afdeling komt uit on-prem AD; functie komt uit on-prem AD)'
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'PATCH' -and $Uri -eq 'users/u-anna' -and $Body.jobTitle -eq 'Teamleider' -and -not $Body.Contains('department') } -Times 1 -Exactly
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'PATCH' -and $Uri -eq 'users/u-sync' -and $Body.Keys.Count -eq 1 -and $Body.usageLocation -eq 'BE' } -Times 1 -Exactly
        }

        It 'sets the manager, never to the user itself' {
            $rows = Invoke-TestAction 'entra.users.update' @{ Users = "bob@contoso.example`nanna@contoso.example"; Manager = 'anna@contoso.example' }
            $rows.Result | Should -Be @('Uitgevoerd', 'Overgeslagen: kan niet zijn eigen manager zijn')
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'PUT' -and $Uri -eq 'users/u-bob/manager/$ref' -and $Body['@odata.id'] -like '*/users/u-anna' } -Times 1 -Exactly
            { Invoke-TestAction 'entra.users.update' @{ Users = 'bob@contoso.example' } } | Should -Throw '*minstens één veld*'
            { Invoke-TestAction 'entra.users.update' @{ Users = 'bob@contoso.example'; UsageLocation = 'NLD' } } | Should -Throw '*twee letters*'
        }
    }
}

Describe 'Group actions' {
    BeforeEach {
        Mock Write-JorLog { }
        Mock Invoke-JorGraph { throw "Onverwachte aanroep: $Method $Uri" }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'groups?*' } { [pscustomobject]@{ id = 'g1'; displayName = 'Sales'; mail = $null; groupTypes = @('Unified'); mailEnabled = $true; securityEnabled = $false; onPremisesSyncEnabled = $null } }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'groups/g1/members?*' } {
            [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'u-anna'; displayName = 'Anna'; userPrincipalName = 'anna@contoso.example'; accountEnabled = $true; userType = 'Member' }
            [pscustomobject]@{ '@odata.type' = '#microsoft.graph.group'; id = 'g2'; displayName = 'Sub' }
        }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'groups/g1/owners?*' } {
            [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'u-anna'; displayName = 'Anna'; userPrincipalName = 'anna@contoso.example'; accountEnabled = $true; userType = 'Member' }
            [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'u-eve'; displayName = 'Eve'; userPrincipalName = 'eve@contoso.example'; accountEnabled = $true; userType = 'Member' }
        }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/anna*' } { [pscustomobject]@{ id = 'u-anna'; displayName = 'Anna'; userPrincipalName = 'anna@contoso.example' } }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/bob*' } { [pscustomobject]@{ id = 'u-bob'; displayName = 'Bob'; userPrincipalName = 'bob@contoso.example' } }
        Mock Invoke-JorGraph -ParameterFilter { $Method -eq 'DELETE' } { }
    }

    It 'lists members and owners with their role' {
        $rows = Invoke-TestAction 'entra.groups.members.list' @{ Group = 'Sales' }
        @($rows | ForEach-Object { "$($_.DisplayName):$($_.Role):$($_.Type)" }) | Should -Be @('Eve:Eigenaar:Gebruiker', 'Sub:Lid:Groep', 'Anna:Lid en eigenaar:Gebruiker')
    }

    It 'removes only members' {
        $context = Get-ChangeContext
        (Invoke-TestAction 'entra.groups.members.remove' @{ Group = 'Sales'; Users = "anna@contoso.example`nbob@contoso.example" } $context -Preview).Result | Should -Be @('Gepland', 'Geen lid')
        $null = Invoke-TestAction 'entra.groups.members.remove' @{ Group = 'Sales'; Users = 'anna@contoso.example' }
        Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'DELETE' -and $Uri -eq 'groups/g1/members/u-anna/$ref' } -Times 1 -Exactly
    }

    It 'refuses a dynamic group' {
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'groups?*' } { [pscustomobject]@{ id = 'g1'; displayName = 'Dyn'; groupTypes = @('DynamicMembership'); mailEnabled = $false; onPremisesSyncEnabled = $null } }
        { Invoke-TestAction 'entra.groups.members.remove' @{ Group = 'Dyn'; Users = 'anna@contoso.example' } } | Should -Throw '*dynamisch lidmaatschap*'
    }
}

Describe 'Exchange actions' {
    BeforeEach {
        Mock Write-JorLog { }
        $recipients = @{
            'info@contoso.example' = New-Recipient 'info@contoso.example' 'Info'
            'anna@contoso.example' = New-Recipient 'anna@contoso.example' 'Anna'
            'bob@contoso.example'  = New-Recipient 'bob@contoso.example' 'Bob'
        }
        Mock Get-EXORecipient { $recipients[$Identity] }
        Mock Get-EXOMailbox -ParameterFilter { $Identity -eq 'info@contoso.example' } {
            [pscustomobject]@{ PrimarySmtpAddress = 'info@contoso.example'; DisplayName = 'Info'; RecipientTypeDetails = 'SharedMailbox'; GrantSendOnBehalfTo = @('Bob'); ForwardingAddress = $null; ForwardingSmtpAddress = $null; DeliverToMailboxAndForward = $false; ArchiveStatus = 'None'; LitigationHoldEnabled = $false }
        }
        Mock Get-EXOMailbox -ParameterFilter { $Identity -eq 'anna@contoso.example' } {
            [pscustomobject]@{ PrimarySmtpAddress = 'anna@contoso.example'; DisplayName = 'Anna'; RecipientTypeDetails = 'UserMailbox'; GrantSendOnBehalfTo = @(); ForwardingAddress = $null; ForwardingSmtpAddress = 'smtp:x@extern.example'; DeliverToMailboxAndForward = $true; ArchiveStatus = 'Active'; LitigationHoldEnabled = $false }
        }
        Mock Get-EXOMailboxPermission {
            [pscustomobject]@{ User = 'NT AUTHORITY\SELF'; AccessRights = @('FullAccess', 'ReadPermission'); IsInherited = $false }
            [pscustomobject]@{ User = 'anna@contoso.example'; AccessRights = @('FullAccess'); IsInherited = $false }
            [pscustomobject]@{ User = 'Organization Management'; AccessRights = @('FullAccess'); IsInherited = $true }
        }
        Mock Get-EXORecipientPermission { [pscustomobject]@{ Trustee = 'NT AUTHORITY\SELF'; AccessRights = @('SendAs'); IsInherited = $false } }
        Mock Get-EXOMailboxStatistics { [pscustomobject]@{ TotalItemSize = '60.5 GB (64,961,040,384 bytes)' } }
        foreach ($name in 'Add-MailboxPermission', 'Remove-MailboxPermission', 'Add-RecipientPermission', 'Remove-RecipientPermission', 'Set-Mailbox', 'Set-MailboxAutoReplyConfiguration') {
            Mock $name { }
        }
    }

    It 'lists Full Access, Send As and Send on Behalf without system accounts' {
        Mock Get-EXORecipientPermission { [pscustomobject]@{ Trustee = 'bob@contoso.example'; AccessRights = @('SendAs'); IsInherited = $false } }
        $rows = Invoke-TestAction 'exo.mailboxes.permissions.list' @{ Mailbox = 'info@contoso.example' }
        @($rows | ForEach-Object { "$($_.User):$($_.Right)" }) | Should -Be @('anna@contoso.example:Volledige toegang', 'bob@contoso.example:Verzenden als', 'Bob:Verzenden namens')
        @((Invoke-TestAction 'exo.mailboxes.permissions.list' @{ Mailbox = 'info@contoso.example'; User = 'bob@contoso.example' }).Right) | Should -Be @('Verzenden als', 'Verzenden namens')
    }

    It 'adds only rights a user does not have yet' {
        $rows = Invoke-TestAction 'exo.mailboxes.permissions.add' @{ Mailbox = 'info@contoso.example'; Users = 'anna@contoso.example'; Rights = 'Both'; AutoMapping = $false }
        $rows.Result | Should -Be @('Had dit recht al', 'Uitgevoerd')
        Should -Invoke Add-MailboxPermission -Times 0 -Exactly
        Should -Invoke Add-RecipientPermission -ParameterFilter { $Identity -eq 'info@contoso.example' -and $Trustee -eq 'anna@contoso.example' } -Times 1 -Exactly
        $null = Invoke-TestAction 'exo.mailboxes.permissions.add' @{ Mailbox = 'info@contoso.example'; Users = 'bob@contoso.example'; AutoMapping = $false }
        Should -Invoke Add-MailboxPermission -ParameterFilter { $User -eq 'bob@contoso.example' -and $AutoMapping -eq $false } -Times 1 -Exactly
    }

    It 'removes the rights a user has' {
        $rows = Invoke-TestAction 'exo.mailboxes.permissions.remove' @{ Mailbox = 'info@contoso.example'; Users = "anna@contoso.example`nbob@contoso.example" }
        @($rows | ForEach-Object { "$($_.User):$($_.Right):$($_.Result)" }) | Should -Be @('anna@contoso.example:Volledige toegang:Uitgevoerd', 'bob@contoso.example:Verzenden namens:Uitgevoerd')
        Should -Invoke Remove-MailboxPermission -ParameterFilter { $User -eq 'anna@contoso.example' } -Times 1 -Exactly
        Should -Invoke Set-Mailbox -ParameterFilter { $GrantSendOnBehalfTo.Remove -eq 'Bob' } -Times 1 -Exactly
        (Invoke-TestAction 'exo.mailboxes.permissions.remove' @{ Mailbox = 'info@contoso.example'; Users = 'nobody@contoso.example' }).Result | Should -Be 'Niet gevonden'
    }

    Context 'exo.mailboxes.autoreply.set' {
        BeforeEach {
            Mock Get-MailboxAutoReplyConfiguration { [pscustomobject]@{ AutoReplyState = 'Disabled'; StartTime = $null; EndTime = $null } }
        }

        It 'plans a scheduled reply with escaped messages' {
            $rows = Invoke-TestAction 'exo.mailboxes.autoreply.set' @{ Mailbox = 'anna@contoso.example'; Mode = 'Scheduled'; StartDate = '2099-01-01'; EndDate = '2099-01-05'; InternalMessage = "Weg <tot> maandag`nGroet"; ExternalAudience = 'Known' }
            $rows.After | Should -Be 'Gepland (2099-01-01 tot en met 2099-01-05)'
            Should -Invoke Set-MailboxAutoReplyConfiguration -ParameterFilter {
                $AutoReplyState -eq 'Scheduled' -and $InternalMessage -eq 'Weg &lt;tot&gt; maandag<br>Groet' -and $ExternalMessage -eq $InternalMessage -and
                $StartTime -eq [datetime]'2099-01-01' -and $EndTime -eq [datetime]'2099-01-05 23:59' -and $ExternalAudience -eq 'Known'
            } -Times 1 -Exactly
        }

        It 'checks the input and skips turning off what is off' {
            { Invoke-TestAction 'exo.mailboxes.autoreply.set' @{ Mailbox = 'anna@contoso.example'; Mode = 'Scheduled'; InternalMessage = 'x' } } | Should -Throw '*begin- en einddatum*'
            { Invoke-TestAction 'exo.mailboxes.autoreply.set' @{ Mailbox = 'anna@contoso.example'; Mode = 'Enabled' } } | Should -Throw "*bericht voor collega's*"
            (Invoke-TestAction 'exo.mailboxes.autoreply.set' @{ Mailbox = 'anna@contoso.example'; Mode = 'Disabled' }).Result | Should -Be 'Stond al uit'
            { Invoke-TestAction 'exo.mailboxes.autoreply.set' @{ Mailbox = 'weg@contoso.example'; Mode = 'Disabled' } } | Should -Throw "*Mailbox 'weg@contoso.example' niet gevonden*"
        }
    }

    Context 'exo.mailboxes.forwarding.set' {
        It 'forwards to a colleague as ForwardingAddress and to an outsider as ForwardingSmtpAddress' {
            $rows = Invoke-TestAction 'exo.mailboxes.forwarding.set' @{ Mailbox = 'info@contoso.example'; ForwardTo = 'bob@contoso.example'; KeepCopy = $false }
            $rows.After | Should -Be 'Naar bob@contoso.example'
            Should -Invoke Set-Mailbox -ParameterFilter { $ForwardingAddress -eq 'bob@contoso.example' -and $null -eq $ForwardingSmtpAddress -and $DeliverToMailboxAndForward -eq $false } -Times 1 -Exactly
            $null = Invoke-TestAction 'exo.mailboxes.forwarding.set' @{ Mailbox = 'info@contoso.example'; ForwardTo = 'klant@extern.example' }
            Should -Invoke Set-Mailbox -ParameterFilter { $ForwardingSmtpAddress -eq 'smtp:klant@extern.example' } -Times 1 -Exactly
            Should -Invoke Write-JorLog -ParameterFilter { $Level -eq 'Warn' -and $Message -match 'extern adres' } -Times 1 -Exactly
        }

        It 'turns forwarding off, and knows when it already is' {
            (Invoke-TestAction 'exo.mailboxes.forwarding.set' @{ Mailbox = 'info@contoso.example'; Mode = 'Remove' }).Result | Should -Be 'Stond al uit'
            $rows = Invoke-TestAction 'exo.mailboxes.forwarding.set' @{ Mailbox = 'anna@contoso.example'; Mode = 'Remove' }
            $rows.Before | Should -Be 'Naar x@extern.example (met kopie)'
            Should -Invoke Set-Mailbox -ParameterFilter { $Identity -eq 'anna@contoso.example' -and $null -eq $ForwardingSmtpAddress } -Times 1 -Exactly
            { Invoke-TestAction 'exo.mailboxes.forwarding.set' @{ Mailbox = 'info@contoso.example'; ForwardTo = 'geen adres' } } | Should -Throw '*geen e-mailadres*'
        }
    }

    It 'converts mailboxes and says when a shared mailbox needs a licence' {
        $rows = Invoke-TestAction 'exo.mailboxes.convert' @{ Mailboxes = "anna@contoso.example`ninfo@contoso.example" }
        $rows[0].Result | Should -Be 'Uitgevoerd'
        $rows[0].SizeGB | Should -Be 60.5
        $rows[0].Note | Should -Be 'groter dan 50 GB: houd een licentie; heeft een archief: houd een licentie'
        $rows[1].Result | Should -Be 'Was al zo'
        Should -Invoke Set-Mailbox -ParameterFilter { $Identity -eq 'anna@contoso.example' -and $Type -eq 'Shared' } -Times 1 -Exactly
    }

    It 'marks inbox rules that forward outside the organization or hide mail' {
        Mock Get-AcceptedDomain { [pscustomobject]@{ DomainName = 'contoso.example' } }
        Mock Get-InboxRule {
            [pscustomobject]@{ Name = 'Naar Bob'; Enabled = $true; ForwardTo = @('"Bob" [SMTP:bob@contoso.example]'); ForwardAsAttachmentTo = $null; RedirectTo = $null; DeleteMessage = $false; MoveToFolder = $null; MarkAsRead = $false; Description = 'x' }
            [pscustomobject]@{ Name = '..'; Enabled = $true; ForwardTo = $null; ForwardAsAttachmentTo = $null; RedirectTo = @('"X" [SMTP:x@evil.example]'); DeleteMessage = $false; MoveToFolder = 'anna:\RSS Feeds'; MarkAsRead = $true; Description = 'y' }
        }
        $rows = Invoke-TestAction 'exo.mailboxes.inboxrules.list' @{ Mailbox = 'anna@contoso.example' }
        $rows[0].Suspicious | Should -BeNullOrEmpty
        $rows[0].External | Should -BeFalse
        $rows[1].Suspicious | Should -Be 'stuurt extern door; verbergt mail in RSS Feeds; markeert als gelezen; naam zonder letters'
        @(Invoke-TestAction 'exo.mailboxes.inboxrules.list' @{ Mailbox = 'anna@contoso.example'; SuspiciousOnly = $true }).Rule | Should -Be @('..')
    }

    It 'checks one mailbox: forwarding, suspicious rules, delegates, automatic reply and size' {
        Mock Get-AcceptedDomain { [pscustomobject]@{ DomainName = 'contoso.example' } }
        Mock Get-InboxRule {
            [pscustomobject]@{ Name = 'Naar Bob'; Enabled = $true; ForwardTo = @('"Bob" [SMTP:bob@contoso.example]'); ForwardAsAttachmentTo = $null; RedirectTo = $null; DeleteMessage = $false; MoveToFolder = $null; MarkAsRead = $false; Description = 'x' }
            [pscustomobject]@{ Name = '..'; Enabled = $false; ForwardTo = $null; ForwardAsAttachmentTo = $null; RedirectTo = @('"X" [SMTP:x@evil.example]'); DeleteMessage = $false; MoveToFolder = $null; MarkAsRead = $false; Description = 'y' }
        }
        Mock Get-MailboxAutoReplyConfiguration { [pscustomobject]@{ AutoReplyState = 'Scheduled'; StartTime = [datetime]'2099-01-01'; EndTime = [datetime]'2099-01-05 17:00' } }
        $rows = Invoke-TestAction 'exo.mailboxes.check' @{ Mailbox = 'anna@contoso.example' }
        $byItem = @{}
        foreach ($row in $rows) { $byItem[$row.Item] = $row }
        $byItem['Soort'].Value | Should -Be 'Gebruiker'
        $byItem['Grootte'].Value | Should -Be '60.5 GB, met archief'
        $byItem['Doorsturen'].Value | Should -Be 'Naar x@extern.example (met kopie), extern adres'
        $byItem['Inboxregels'].Value | Should -Be '2 regel(s), waarvan 1 verdacht'
        $byItem["Inboxregel '..'"].Value | Should -Be 'stuurt extern door; naam zonder letters (staat uit)'
        $byItem['Volledige toegang'].Value | Should -Be 'anna@contoso.example'
        $byItem['Verzenden als'].Value | Should -Be 'Niemand'
        $byItem['Automatisch antwoord'].Value | Should -Be 'Gepland, tot 5-1-2099 17:00'
        @($rows | Where-Object Attention | ForEach-Object Item) | Should -Be @('Doorsturen', 'Inboxregels', "Inboxregel '..'")
        $info = Invoke-TestAction 'exo.mailboxes.check' @{ Mailbox = 'info@contoso.example' }
        ($info | Where-Object Item -EQ 'Doorsturen').Value | Should -Be 'Uit'
        ($info | Where-Object Item -EQ 'Verzenden namens').Value | Should -Be 'Bob'
    }

    Context 'exo.messagetrace' {
        BeforeEach {
            $trace = {
                [pscustomobject]@{ Received = '2026-12-09T10:00:00Z'; SenderAddress = 'anna@contoso.example'; RecipientAddress = 'klant@extern.example'; Subject = 'Offerte 12'; Status = 'Delivered'; Size = 2048; FromIP = '1.2.3.4'; MessageId = '<a@b>' }
                [pscustomobject]@{ Received = '2026-12-09T11:00:00Z'; SenderAddress = 'anna@contoso.example'; RecipientAddress = 'klant@extern.example'; Subject = 'Lunch'; Status = 'Failed'; Size = 1024; FromIP = '1.2.3.4'; MessageId = '<c@d>' }
            }
            Mock Get-MessageTraceV2 $trace
            Mock Get-MessageTrace $trace
        }

        It 'uses Get-MessageTraceV2 with the filters' {
            $rows = Invoke-TestAction 'exo.messagetrace' @{ SenderAddress = ' anna@contoso.example '; Subject = 'Offerte'; Days = 3; Status = 'Delivered' }
            $rows[0].Status | Should -Be 'Afgeleverd'
            $rows[0].SizeKB | Should -Be 2
            Should -Invoke Get-MessageTraceV2 -ParameterFilter { $SenderAddress -eq 'anna@contoso.example' -and $Subject -eq 'Offerte' -and $SubjectFilterType -eq 'Contains' -and $Status -eq 'Delivered' -and $ResultSize -eq 5000 -and ($EndDate - $StartDate).TotalDays -ge 2.99 } -Times 1 -Exactly
        }

        It 'falls back to Get-MessageTrace and filters the subject itself' {
            Mock Get-Command -ParameterFilter { $Name -eq 'Get-MessageTraceV2' } { }
            $rows = Invoke-TestAction 'exo.messagetrace' @{ Subject = 'lunch' }
            @($rows.Subject) | Should -Be @('Lunch')
            Should -Invoke Get-MessageTrace -Times 1 -Exactly
        }
    }
}

Describe 'Intune actions' {
    BeforeEach {
        Mock Write-JorLog { }
        Mock Invoke-JorGraph { throw "Onverwachte aanroep: $Method $Uri" }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'deviceManagement/managedDevices?*' -and [uri]::UnescapeDataString($Uri) -match "deviceName eq 'LAPTOP-1'" } {
            [pscustomobject]@{ id = 'd1'; deviceName = 'LAPTOP-1'; operatingSystem = 'Windows'; osVersion = '10.0.26100'; userPrincipalName = 'anna@contoso.example'; lastSyncDateTime = '2026-12-01T00:00:00Z'; managedDeviceOwnerType = 'company' }
        }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'deviceManagement/managedDevices?*' -and [uri]::UnescapeDataString($Uri) -match "deviceName eq 'IPHONE'" } {
            [pscustomobject]@{ id = 'd2'; deviceName = 'IPHONE'; operatingSystem = 'iOS'; osVersion = '18.1'; managedDeviceOwnerType = 'personal' }
            [pscustomobject]@{ id = 'd3'; deviceName = 'IPHONE'; operatingSystem = 'iOS'; osVersion = '18.1'; managedDeviceOwnerType = 'personal' }
        }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -eq 'deviceManagement/managedDevices/9d2e2a9c-0000-4000-8000-000000000001?$select=id,deviceName,azureADDeviceId,operatingSystem,osVersion,userPrincipalName,lastSyncDateTime,managedDeviceOwnerType,complianceState' } {
            [pscustomobject]@{ id = '9d2e2a9c-0000-4000-8000-000000000001'; deviceName = 'MAC'; operatingSystem = 'macOS'; osVersion = '15'; managedDeviceOwnerType = 'company' }
        }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'deviceManagement/managedDevices?*' -and [uri]::UnescapeDataString($Uri) -match "deviceName eq 'WEG'" } { }
        Mock Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' } { }
    }

    It 'syncs one device per name and skips names that match more than one' {
        $context = Get-ChangeContext
        $rows = Invoke-TestAction 'intune.devices.action' @{ Devices = "LAPTOP-1`nIPHONE`nWEG" } $context -Preview
        $rows.Result | Should -Be @('Gepland', 'Overgeslagen: 2 apparaten met deze naam, gebruik het Intune-ID', 'Niet gevonden')
        $null = Invoke-TestAction 'intune.devices.action' @{ Devices = 'LAPTOP-1'; Action = 'Reboot' }
        Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' -and $Uri -eq 'deviceManagement/managedDevices/d1/rebootNow' } -Times 1 -Exactly
    }

    It 'wipes and keeps the enrollment only on Windows' {
        $rows = Invoke-TestAction 'intune.devices.retire' @{ Devices = "LAPTOP-1`n9d2e2a9c-0000-4000-8000-000000000001"; Action = 'Wipe' }
        $rows.Ownership | Should -Be @('Bedrijf', 'Bedrijf')
        Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' -and $Uri -eq 'deviceManagement/managedDevices/d1/wipe' -and $Body.keepEnrollmentData -eq $true } -Times 1 -Exactly
        Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' -and $Uri -like '*000000000001/wipe' -and $Body.keepEnrollmentData -eq $false } -Times 1 -Exactly
        $null = Invoke-TestAction 'intune.devices.retire' @{ Devices = 'LAPTOP-1' }
        Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' -and $Uri -eq 'deviceManagement/managedDevices/d1/retire' } -Times 1 -Exactly
    }
}
