[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# The shipped actions, with Graph and Exchange mocked: no test ever talks to a tenant.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CHILD = '1'
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    $context = [pscustomobject]@{ PSTypeName = 'JorShell.Context'; Role = 'Reader' }

    function Invoke-TestAction([string]$Id, [hashtable]$Parameters = @{}) {
        $script = Join-Path $repoRoot 'actions' $Id 'action.ps1'
        @(& $script -JorContext $context @Parameters)
    }
}

AfterAll {
    Remove-Item Env:\JORSHELL_CHILD -ErrorAction SilentlyContinue
}

Describe 'entra.users.list' {
    BeforeAll {
        $users = @(
            [pscustomobject]@{
                id = 'u1'; displayName = 'Anna'; userPrincipalName = 'anna@contoso.example'; mail = 'anna@contoso.example'; department = 'IT'; jobTitle = 'Beheer'
                accountEnabled = $true; userType = 'Member'; createdDateTime = '2024-01-01T00:00:00Z'; onPremisesSyncEnabled = $null
                assignedLicenses = @([pscustomobject]@{ skuId = 'sku-e5' }, [pscustomobject]@{ skuId = 'sku-unknown' })
                signInActivity = [pscustomobject]@{ lastSignInDateTime = '2026-11-01T10:00:00Z'; lastNonInteractiveSignInDateTime = '2026-12-01T10:00:00Z' }
            }
            [pscustomobject]@{
                id = 'u2'; displayName = "Gast O'Brien"; userPrincipalName = 'gast_ext#EXT#@contoso.example'; mail = $null; department = $null; jobTitle = $null
                accountEnabled = $false; userType = 'Guest'; createdDateTime = '2025-01-01T00:00:00Z'; onPremisesSyncEnabled = $null
                assignedLicenses = @(); signInActivity = $null
            }
        )
    }

    BeforeEach {
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'subscribedSkus*' } { [pscustomobject]@{ skuId = 'sku-e5'; skuPartNumber = 'SPE_E5' } }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users*' } { $users }
    }

    It 'returns users with licence names and the latest sign-in' {
        $rows = Invoke-TestAction 'entra.users.list'
        $rows.Count | Should -Be 2
        $rows[0].Licenses | Should -Be 'SPE_E5, sku-unknown'
        $rows[0].LastSignIn | Should -Be ([datetime]'2026-12-01T10:00:00Z')
        $rows[1].LastSignIn | Should -BeNullOrEmpty
        Should -Invoke Invoke-JorGraph -ParameterFilter { $Uri -like 'users*signInActivity*' -and $All } -Times 1 -Exactly
    }

    It 'filters disabled accounts and account types' {
        (Invoke-TestAction 'entra.users.list' @{ IncludeDisabled = $false }).displayName | Should -Be @('Anna')
        (Invoke-TestAction 'entra.users.list' @{ UserType = 'Guest' }).DisplayName | Should -Be @("Gast O'Brien")
    }

    It 'escapes quotes in the search filter' {
        $null = Invoke-TestAction 'entra.users.list' @{ Search = "o'b" }
        Should -Invoke Invoke-JorGraph -ParameterFilter { [uri]::UnescapeDataString($Uri) -match "startswith\(displayName,'o''b'\)" } -Times 1 -Exactly
    }

    It 'falls back to a list without sign-in data without Entra ID P1' {
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users*signInActivity*' } { throw 'Response status code does not indicate success: 403 (Forbidden). Authentication_RequestFromNonPremiumTenantOrB2CTenant' }
        Mock Write-JorLog { }
        $rows = Invoke-TestAction 'entra.users.list'
        $rows.Count | Should -Be 2
        Should -Invoke Write-JorLog -ParameterFilter { $Level -eq 'Warn' -and $Message -match 'P1/P2' } -Times 1 -Exactly
    }

    It 'does not hide other errors' {
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users*' } { throw 'Response status code does not indicate success: 500 (Internal Server Error).' }
        { Invoke-TestAction 'entra.users.list' } | Should -Throw '*500*'
    }
}

Describe 'entra.groups.list' {
    BeforeEach {
        Mock Invoke-JorGraph {
            @(
                [pscustomobject]@{ id = 'g1'; displayName = 'Team Sales'; groupTypes = @('Unified'); mailEnabled = $true; securityEnabled = $false; resourceProvisioningOptions = @('Team'); mail = 'sales@contoso.example'; membershipRule = $null; onPremisesSyncEnabled = $null; createdDateTime = $null; visibility = 'Private'; description = $null }
                [pscustomobject]@{ id = 'g2'; displayName = 'SEC Dynamic'; groupTypes = @('DynamicMembership'); mailEnabled = $false; securityEnabled = $true; resourceProvisioningOptions = @(); mail = $null; membershipRule = 'user.department -eq "IT"'; onPremisesSyncEnabled = $true; createdDateTime = $null; visibility = $null; description = $null }
                [pscustomobject]@{ id = 'g3'; displayName = 'Allen'; groupTypes = @(); mailEnabled = $true; securityEnabled = $false; resourceProvisioningOptions = @(); mail = 'allen@contoso.example'; membershipRule = $null; onPremisesSyncEnabled = $null; createdDateTime = $null; visibility = $null; description = $null }
            )
        }
        Mock Invoke-JorGraphBatch {
            [pscustomobject]@{ Id = 'g1'; Status = 200; Body = 12 }
            [pscustomobject]@{ Id = 'g2'; Status = 200; Body = 'Mw==' }
            [pscustomobject]@{ Id = 'g3'; Status = 403; Body = $null }
        }
    }

    It 'labels the type, membership and Teams link of each group' {
        $rows = Invoke-TestAction 'entra.groups.list'
        $rows.Type | Should -Be @('Microsoft 365', 'Beveiliging', 'Distributielijst')
        $rows.Membership | Should -Be @('Toegewezen', 'Dynamisch', 'Toegewezen')
        $rows.IsTeam | Should -Be @($true, $false, $false)
        $rows[0].Members | Should -BeNullOrEmpty
        Should -Invoke Invoke-JorGraphBatch -Times 0
    }

    It 'filters on the group type' {
        (Invoke-TestAction 'entra.groups.list' @{ GroupType = 'Security' }).DisplayName | Should -Be @('SEC Dynamic')
    }

    It 'counts members in batches, also from base64 bodies' {
        $rows = Invoke-TestAction 'entra.groups.list' @{ IncludeMemberCount = $true }
        $rows.Members | Should -Be @(12, 3, $null)
        Should -Invoke Invoke-JorGraphBatch -Times 1 -Exactly -ParameterFilter { $Headers.ConsistencyLevel -eq 'eventual' -and @($Request).Count -eq 3 }
    }
}

Describe 'entra.licenses.summary' {
    BeforeEach {
        Mock Invoke-JorGraph {
            [pscustomobject]@{ skuId = 's1'; skuPartNumber = 'SPE_E5'; consumedUnits = 20; capabilityStatus = 'Enabled'; appliesTo = 'User'; prepaidUnits = [pscustomobject]@{ enabled = 25; warning = 0; suspended = 0 } }
            [pscustomobject]@{ skuId = 's2'; skuPartNumber = 'FLOW_FREE'; consumedUnits = 3; capabilityStatus = 'Enabled'; appliesTo = 'User'; prepaidUnits = [pscustomobject]@{ enabled = 10000; warning = 0; suspended = 0 } }
            [pscustomobject]@{ skuId = 's3'; skuPartNumber = 'CUSTOM_SKU'; consumedUnits = 30; capabilityStatus = 'Warning'; appliesTo = 'User'; prepaidUnits = [pscustomobject]@{ enabled = 30; warning = 5; suspended = 0 } }
        }
    }

    It 'shows paid licences with readable names, most used first' {
        $rows = Invoke-TestAction 'entra.licenses.summary'
        $rows.SkuPartNumber | Should -Be @('CUSTOM_SKU', 'SPE_E5')
        $rows[1].License | Should -Be 'Microsoft 365 E5'
        $rows[1].Available | Should -Be 5
        $rows[0].License | Should -Be 'CUSTOM_SKU'
        $rows[0].Warning | Should -Be 5
    }

    It 'includes free licences on request' {
        (Invoke-TestAction 'entra.licenses.summary' @{ IncludeFree = $true }).SkuPartNumber | Should -Contain 'FLOW_FREE'
    }
}

Describe 'exo.mailboxes.list' {
    BeforeAll {
        # Stand-ins for the ExchangeOnlineManagement cmdlets, which are not loaded in tests.
        function Get-EXOMailbox {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Stand-in that Mock replaces.')]
            [CmdletBinding()]
            param($ResultSize, $Properties, $RecipientTypeDetails, $Anr)
        }
        function Get-EXOMailboxStatistics {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Stand-in that Mock replaces.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Name of the real Exchange Online cmdlet.')]
            [CmdletBinding()]
            param($ExchangeGuid)
        }
    }

    BeforeEach {
        Mock Get-EXOMailbox {
            [pscustomobject]@{
                DisplayName = 'Info'; PrimarySmtpAddress = 'info@contoso.example'; RecipientTypeDetails = 'SharedMailbox'; ExchangeGuid = [guid]'11111111-0000-0000-0000-000000000001'
                ArchiveStatus = 'Active'; LitigationHoldEnabled = $false; ForwardingSmtpAddress = 'smtp:extern@example.org'; ForwardingAddress = $null
                DeliverToMailboxAndForward = $true; HiddenFromAddressListsEnabled = $true; RetentionPolicy = 'Default MRM Policy'; WhenCreated = [datetime]'2024-05-01'; Alias = 'info'
            }
        }
        Mock Get-EXOMailboxStatistics { [pscustomobject]@{ TotalItemSize = '1.5 GB (1,610,612,736 bytes)'; ItemCount = 1234 } }
    }

    It 'lists mailboxes with type, archive and forwarding' {
        $rows = Invoke-TestAction 'exo.mailboxes.list' @{ MailboxType = 'SharedMailbox'; Search = 'info' }
        $rows.Count | Should -Be 1
        $rows[0].Type | Should -Be 'Gedeeld'
        $rows[0].Archive | Should -BeTrue
        $rows[0].ForwardingTo | Should -Be 'extern@example.org'
        $rows[0].KeepCopy | Should -BeTrue
        $rows[0].SizeGB | Should -BeNullOrEmpty
        Should -Invoke Get-EXOMailbox -ParameterFilter { $RecipientTypeDetails -eq 'SharedMailbox' -and $Anr -eq 'info' -and $ResultSize -eq 'Unlimited' } -Times 1 -Exactly
        Should -Invoke Get-EXOMailboxStatistics -Times 0
    }

    It 'reads the size from the exact byte count' {
        $rows = Invoke-TestAction 'exo.mailboxes.list' @{ IncludeSize = $true }
        $rows[0].SizeGB | Should -Be 1.5
        $rows[0].Items | Should -Be 1234
    }
}

Describe 'intune.devices.list' {
    BeforeEach {
        $recent = [datetime]::UtcNow.AddDays(-2).ToString('o')
        $old = [datetime]::UtcNow.AddDays(-60).ToString('o')
        Mock Invoke-JorGraph {
            [pscustomobject]@{ id = 'd1'; deviceName = 'LT-01'; userPrincipalName = 'anna@contoso.example'; userDisplayName = 'Anna'; operatingSystem = 'Windows'; osVersion = '10.0.26100'; complianceState = 'compliant'; lastSyncDateTime = $recent; enrolledDateTime = $old; managedDeviceOwnerType = 'company'; model = 'X1'; manufacturer = 'Lenovo'; serialNumber = 'S1'; isEncrypted = $true; azureADDeviceId = 'a1' }
            [pscustomobject]@{ id = 'd2'; deviceName = 'iPhone'; userPrincipalName = 'bob@contoso.example'; userDisplayName = 'Bob'; operatingSystem = 'iOS'; osVersion = '18.1'; complianceState = 'noncompliant'; lastSyncDateTime = $old; enrolledDateTime = $old; managedDeviceOwnerType = 'personal'; model = 'iPhone'; manufacturer = 'Apple'; serialNumber = 'S2'; isEncrypted = $true; azureADDeviceId = 'a2' }
            [pscustomobject]@{ id = 'd3'; deviceName = 'Nooit'; userPrincipalName = $null; userDisplayName = $null; operatingSystem = 'Android'; osVersion = '14'; complianceState = 'unknown'; lastSyncDateTime = '0001-01-01T00:00:00Z'; enrolledDateTime = $old; managedDeviceOwnerType = 'unknown'; model = $null; manufacturer = $null; serialNumber = $null; isEncrypted = $false; azureADDeviceId = $null }
        }
    }

    It 'lists devices with readable compliance and days since sync' {
        $rows = Invoke-TestAction 'intune.devices.list'
        $rows.Count | Should -Be 3
        $rows[0].Compliance | Should -Be 'Compliant'
        $rows[0].DaysSinceSync | Should -BeIn 1, 2
        $rows[1].Ownership | Should -Be 'Persoonlijk'
        $rows[2].LastSync | Should -BeNullOrEmpty
        $rows[2].DaysSinceSync | Should -BeNullOrEmpty
    }

    It 'filters on <Name>' -ForEach @(
        @{ Name = 'operating system'; Parameters = @{ OperatingSystem = 'iOS' }; Expected = @('iPhone') }
        @{ Name = 'compliance'; Parameters = @{ Compliance = 'noncompliant' }; Expected = @('iPhone') }
        @{ Name = 'other compliance states'; Parameters = @{ Compliance = 'other' }; Expected = @('Nooit') }
        @{ Name = 'days without sync (never synced counts too)'; Parameters = @{ NotSyncedDays = 30 }; Expected = @('iPhone', 'Nooit') }
    ) {
        (Invoke-TestAction 'intune.devices.list' $Parameters).DeviceName | Should -Be $Expected
    }
}

# Actions that change: run as a preview (-WhatIf) and as an execution, with a context like the
# one Invoke-JorActionCore builds. Graph is mocked; Invoke-JorChange itself is real.
Describe 'Actions that change' {
    BeforeAll {
        function Get-ChangeContext {
            [pscustomobject]@{
                PSTypeName = 'JorShell.Context'; Role = 'Operator'; Account = 'admin@contoso.example'
                WhatIf = $false; ChangeGuard = $false; ActiveChange = 0; ApprovedChanges = $null
                Changes = [ordered]@{ planned = 0; done = 0; skipped = 0; failed = 0; declined = 0 }
            }
        }

        function Invoke-TestChangeAction([string]$Id, [hashtable]$Parameters, $Context, [switch]$Preview) {
            $script = Join-Path $repoRoot 'actions' $Id 'action.ps1'
            @(& $script -JorContext $Context @Parameters -WhatIf:$Preview -Confirm:$false 6>$null)
        }
    }

    Context 'entra.groups.members.add' {
        BeforeEach {
            Mock Write-JorLog { }
            $testGroup = [pscustomobject]@{ id = 'g1'; displayName = 'Sales'; mail = $null; groupTypes = @(); mailEnabled = $false; securityEnabled = $true; onPremisesSyncEnabled = $null }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'groups?*' } { $testGroup }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'groups/g1/members?*' } { [pscustomobject]@{ id = 'u-anna' } }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/anna*' } { [pscustomobject]@{ id = 'u-anna'; displayName = 'Anna'; userPrincipalName = 'anna@contoso.example' } }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/bob*' } { [pscustomobject]@{ id = 'u-bob'; displayName = 'Bob'; userPrincipalName = 'bob@contoso.example' } }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/niemand*' } { throw 'Graph-fout 404 op /v1.0/users/niemand: Het object bestaat niet (meer).' }
            Mock Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' } { }
            $users = "anna@contoso.example`nbob@contoso.example; niemand@contoso.example, bob@contoso.example"
            $parameters = @{ Group = 'Sales'; Users = $users }
        }

        It 'plans only users who are not a member yet, and changes nothing in the preview' {
            $context = Get-ChangeContext
            $rows = Invoke-TestChangeAction 'entra.groups.members.add' $parameters $context -Preview
            $rows.Result | Should -Be @('Al lid', 'Gepland', 'Niet gevonden')
            $context.Changes['planned'] | Should -Be 1
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' } -Times 0 -Exactly
            Should -Invoke Invoke-JorGraph -ParameterFilter { [uri]::UnescapeDataString($Uri) -match "displayName eq 'Sales'" } -Times 1 -Exactly
        }

        It 'adds the planned members with one request per user' {
            $context = Get-ChangeContext
            $rows = Invoke-TestChangeAction 'entra.groups.members.add' $parameters $context
            $rows.Result | Should -Be @('Al lid', 'Uitgevoerd', 'Niet gevonden')
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'POST' -and $Uri -eq 'groups/g1/members/$ref' -and $Body['@odata.id'] -like '*/directoryObjects/u-bob' } -Times 1 -Exactly
        }

        It 'refuses <Name>' -ForEach @(
            @{ Name = 'a dynamic group'; Group = @{ groupTypes = @('DynamicMembership') }; Pattern = '*dynamisch*' }
            @{ Name = 'a group from on-prem AD'; Group = @{ onPremisesSyncEnabled = $true }; Pattern = '*on-prem AD*' }
            @{ Name = 'a distribution list'; Group = @{ mailEnabled = $true; securityEnabled = $false }; Pattern = '*Exchange Online*' }
        ) {
            foreach ($key in $Group.Keys) { $testGroup.$key = $Group[$key] }
            { Invoke-TestChangeAction 'entra.groups.members.add' $parameters (Get-ChangeContext) -Preview } | Should -Throw $Pattern
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Uri -like 'users/*' } -Times 0 -Exactly
        }

        It 'refuses an unknown or ambiguous group and too many users' {
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'groups?*' } { }
            { Invoke-TestChangeAction 'entra.groups.members.add' $parameters (Get-ChangeContext) -Preview } | Should -Throw '*niet gevonden*'
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'groups?*' } { $testGroup; $testGroup }
            { Invoke-TestChangeAction 'entra.groups.members.add' $parameters (Get-ChangeContext) -Preview } | Should -Throw '*object-ID*'
            $many = @{ Group = 'Sales'; Users = ((1..501 | ForEach-Object { "u$_@contoso.example" }) -join "`n") }
            { Invoke-TestChangeAction 'entra.groups.members.add' $many (Get-ChangeContext) -Preview } | Should -Throw '*500*'
        }
    }

    Context 'entra.users.delete' {
        BeforeEach {
            Mock Write-JorLog { }
            $make = {
                param($Id, $Upn, $Synced)
                [pscustomobject]@{ id = $Id; displayName = $Id; userPrincipalName = $Upn; accountEnabled = $true; onPremisesSyncEnabled = $Synced; assignedLicenses = @(); createdDateTime = '2025-01-01T00:00:00Z' }
            }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/oud%40*' } { & $make 'id-oud' 'oud@contoso.example' $null }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/admin%40*' } { & $make 'id-me' 'admin@contoso.example' $null }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/sync%40*' } { & $make 'id-sync' 'sync@contoso.example' $true }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/ga%40*' } { & $make 'id-ga' 'ga@contoso.example' $null }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/pim%40*' } { & $make 'id-pim' 'pim@contoso.example' $null }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/weg%40*' } { throw 'Graph-fout 404 op /v1.0/users/weg' }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/*/memberOf/*' } { }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'users/id-ga/memberOf/*' } { [pscustomobject]@{ displayName = 'Global Administrator' } }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'roleManagement/*' } { }
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'roleManagement/*' -and [uri]::UnescapeDataString($Uri) -match "'id-pim'" } {
                [pscustomobject]@{ roleDefinition = [pscustomobject]@{ displayName = 'User Administrator' } }
            }
            Mock Invoke-JorGraph -ParameterFilter { $Method -eq 'DELETE' } { }
            $parameters = @{ Users = "oud@contoso.example`nadmin@contoso.example`nsync@contoso.example`nga@contoso.example`npim@contoso.example`nweg@contoso.example" }
        }

        It 'skips your own account, synced accounts and administrators in the preview' {
            $context = Get-ChangeContext
            $rows = Invoke-TestChangeAction 'entra.users.delete' $parameters $context -Preview
            $rows.Result | Should -Be @(
                'Gepland'
                'Overgeslagen: dit is je eigen account'
                'Overgeslagen: komt uit on-prem AD, verwijder het daar'
                'Overgeslagen: heeft beheerdersrol Global Administrator'
                'Overgeslagen: heeft beheerdersrol User Administrator (PIM)'
                'Niet gevonden'
            )
            $context.Changes['planned'] | Should -Be 1
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'DELETE' } -Times 0 -Exactly
        }

        It 'deletes only the users that passed every check' {
            $rows = Invoke-TestChangeAction 'entra.users.delete' $parameters (Get-ChangeContext)
            $rows[0].Result | Should -Be 'Uitgevoerd'
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'DELETE' } -Times 1 -Exactly
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Method -eq 'DELETE' -and $Uri -eq 'users/id-oud' } -Times 1 -Exactly
        }

        It 'still checks active roles when PIM cannot be read, and says so once' {
            Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'roleManagement/*' } { throw 'Graph-fout 403 op /v1.0/roleManagement' }
            $rows = Invoke-TestChangeAction 'entra.users.delete' $parameters (Get-ChangeContext) -Preview
            ($rows | Where-Object UserPrincipalName -EQ 'ga@contoso.example').Result | Should -Match 'Global Administrator'
            ($rows | Where-Object UserPrincipalName -EQ 'pim@contoso.example').Result | Should -Be 'Gepland'
            Should -Invoke Write-JorLog -ParameterFilter { $Message -match 'PIM-rollen' } -Times 1 -Exactly
            Should -Invoke Invoke-JorGraph -ParameterFilter { $Uri -like 'roleManagement/*' } -Times 1 -Exactly
        }
    }
}
