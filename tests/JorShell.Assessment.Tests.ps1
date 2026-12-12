[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The collectors run in a sandbox that only sees global commands and variables; the fakes must live there.')]
param()

# The tenant assessment against a fake tenant: Graph, DNS and Exchange are mocked, no test ever
# talks to a tenant.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CHILD = '1'
    $env:JORSHELL_CONFIG_PATH = Join-Path $TestDrive 'config'
    $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'data'
    $null = New-Item -ItemType Directory -Path $env:JORSHELL_CONFIG_PATH -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force

    $GlobalAdmin = '62e90394-69f5-4237-9190-012177145e10'
    $GraphApp = '00000003-0000-0000-c000-000000000000'
    $old = '2025-01-01T00:00:00Z'
    $recent = [datetime]::UtcNow.AddDays(-2).ToString('o')

    function Get-TestContext([switch]$Exchange) {
        $services = [ordered]@{ Graph = @{} }
        if ($Exchange) { $services['Exchange'] = @{} }
        [pscustomobject]@{
            PSTypeName = 'JorShell.Context'
            Role       = 'Reader'
            AuthMode   = 'AppOnly'
            AppId      = '11111111-1111-1111-1111-111111111111'
            Account    = $null
            Services   = $services
            Tenant     = [pscustomobject]@{ id = 'contoso-test'; displayName = 'Contoso <Test>'; tenantId = '22222222-2222-2222-2222-222222222222'; primaryDomain = 'contoso.example' }
        }
    }

    # The fake tenant. Tests change it to simulate a later assessment.
    function Get-TestTenant {
        @{
            Skus     = @(
                [pscustomobject]@{ skuId = 's1'; skuPartNumber = 'SPB'; capabilityStatus = 'Enabled'; consumedUnits = 3; prepaidUnits = [pscustomobject]@{ enabled = 5 }
                    servicePlans = @([pscustomobject]@{ servicePlanName = 'AAD_PREMIUM'; provisioningStatus = 'Success' }, [pscustomobject]@{ servicePlanName = 'INTUNE_A'; provisioningStatus = 'Success' })
                }
            )
            Users    = @(
                [pscustomobject]@{ id = 'u-admin'; displayName = 'Anna Admin'; userPrincipalName = 'anna@contoso.example'; accountEnabled = $true; userType = 'Member'; createdDateTime = $old; assignedLicenses = @([pscustomobject]@{ skuId = 's1' }); signInActivity = [pscustomobject]@{ lastSignInDateTime = $recent } }
                [pscustomobject]@{ id = '0b0b0b0b-0000-4000-8000-00000000b0b0'; displayName = 'Break Glass 1'; userPrincipalName = 'breakglass1@contoso.example'; accountEnabled = $true; userType = 'Member'; createdDateTime = $old; assignedLicenses = @(); signInActivity = [pscustomobject]@{ lastSignInDateTime = $recent } }
                [pscustomobject]@{ id = 'u-old'; displayName = '<b>Oud</b>'; userPrincipalName = 'oud@contoso.example'; accountEnabled = $true; userType = 'Member'; createdDateTime = $old; assignedLicenses = @([pscustomobject]@{ skuId = 's1' }); signInActivity = $null }
                [pscustomobject]@{ id = 'u-off'; displayName = 'Uit Dienst'; userPrincipalName = 'uit@contoso.example'; accountEnabled = $false; userType = 'Member'; createdDateTime = $old; assignedLicenses = @([pscustomobject]@{ skuId = 's1' }); signInActivity = $null }
                [pscustomobject]@{ id = 'u-guest'; displayName = 'Gast'; userPrincipalName = 'gast#EXT#@contoso.example'; accountEnabled = $true; userType = 'Guest'; createdDateTime = $old; assignedLicenses = @(); signInActivity = $null }
            )
            Mfa      = @{ '0b0b0b0b-0000-4000-8000-00000000b0b0' = @('fido2'); 'u-old' = @('microsoftAuthenticatorPush') }
            Admins   = @(
                [pscustomobject]@{ principalId = 'u-admin'; roleDefinitionId = $GlobalAdmin; principal = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'u-admin'; displayName = 'Anna Admin'; userPrincipalName = 'anna@contoso.example'; accountEnabled = $true } }
                [pscustomobject]@{ principalId = '0b0b0b0b-0000-4000-8000-00000000b0b0'; roleDefinitionId = $GlobalAdmin; principal = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = '0b0b0b0b-0000-4000-8000-00000000b0b0'; displayName = 'Break Glass 1'; userPrincipalName = 'breakglass1@contoso.example'; accountEnabled = $true } }
            )
            Policies = @(
                [pscustomobject]@{ id = 'p1'; displayName = 'MFA iedereen'; state = 'enabled'; conditions = [pscustomobject]@{ users = [pscustomobject]@{ includeUsers = @('All'); excludeUsers = @('0b0b0b0b-0000-4000-8000-00000000b0b0') }; applications = [pscustomobject]@{ includeApplications = @('All') }; clientAppTypes = @('all') }; grantControls = [pscustomobject]@{ operator = 'OR'; builtInControls = @('mfa') } }
                [pscustomobject]@{ id = 'p2'; displayName = 'Legacy blokkeren'; state = 'enabledForReportingButNotEnforced'; conditions = [pscustomobject]@{ users = [pscustomobject]@{ includeUsers = @('All') }; applications = [pscustomobject]@{ includeApplications = @('All') }; clientAppTypes = @('exchangeActiveSync', 'other') }; grantControls = [pscustomobject]@{ operator = 'OR'; builtInControls = @('block') } }
            )
            Apps     = @(
                [pscustomobject]@{ id = 'a1'; appId = 'app-1'; displayName = 'Oude koppeling'; passwordCredentials = @([pscustomobject]@{ displayName = 'geheim'; endDateTime = $old }); keyCredentials = @() }
                [pscustomobject]@{ id = 'a2'; appId = 'app-2'; displayName = 'Boekhouding'; passwordCredentials = @(); keyCredentials = @([pscustomobject]@{ displayName = 'cert'; endDateTime = [datetime]::UtcNow.AddDays(10).ToString('o') }) }
            )
            Consent  = 'ManagePermissionGrantsForSelf.microsoft-user-default-legacy'
            Devices  = @(
                [pscustomobject]@{ id = 'd1'; deviceName = 'PC-01'; operatingSystem = 'Windows'; osVersion = '10.0.26100.2000'; complianceState = 'compliant'; lastSyncDateTime = $recent; managedDeviceOwnerType = 'company'; serialNumber = 'SN1'; userPrincipalName = 'anna@contoso.example' }
                [pscustomobject]@{ id = 'd2'; deviceName = 'PC-02'; operatingSystem = 'Windows'; osVersion = '10.0.19045.5000'; complianceState = 'noncompliant'; lastSyncDateTime = $old; managedDeviceOwnerType = 'company'; serialNumber = 'SN2'; userPrincipalName = 'oud@contoso.example' }
                [pscustomobject]@{ id = 'd3'; deviceName = 'iPhone'; operatingSystem = 'iOS'; osVersion = '17.5.1'; complianceState = 'compliant'; lastSyncDateTime = $recent; managedDeviceOwnerType = 'personal'; serialNumber = 'SN3'; userPrincipalName = 'anna@contoso.example' }
            )
            Sharing  = 'externalUserAndGuestSharing'
            Score    = 30
        }
    }
    $script:tenant = Get-TestTenant

    $graph = {
        param($Uri)
        $t = $script:tenant
        switch -Regex ($Uri) {
            '^subscribedSkus' { return $t.Skus }
            '^users/([^/]+)/authentication/methods' { return @() }
            '^users' { return $t.Users }
            '^reports/authenticationMethods/userRegistrationDetails' {
                return @($t.Users | ForEach-Object { $methods = @(if ($t.Mfa.ContainsKey($_.id)) { $t.Mfa[$_.id] }); [pscustomobject]@{ id = $_.id; isMfaRegistered = $methods.Count -gt 0; methodsRegistered = $methods } })
            }
            "^roleManagement/directory/roleAssignments\?\`$filter=roleDefinitionId eq '$GlobalAdmin'" { return $t.Admins }
            '^roleManagement/directory/roleAssignments' { return @() }
            '^roleManagement/directory/roleDefinitions' { return @([pscustomobject]@{ id = $GlobalAdmin; templateId = $GlobalAdmin; displayName = 'Global Administrator' }) }
            '^policies/identitySecurityDefaultsEnforcementPolicy' { return [pscustomobject]@{ isEnabled = $false } }
            '^identity/conditionalAccess/policies' { return $t.Policies }
            '^directoryObjects/getByIds' { return @($t.Users | ForEach-Object { [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = $_.id; displayName = $_.displayName; userPrincipalName = $_.userPrincipalName } }) }
            '^applications' { return $t.Apps }
            "^servicePrincipals\?\`$filter=appId eq '$GraphApp'" { return [pscustomobject]@{ id = 'sp-graph'; displayName = 'Microsoft Graph'; appRoles = @([pscustomobject]@{ id = 'r1'; value = 'Directory.ReadWrite.All' }, [pscustomobject]@{ id = 'r2'; value = 'User.Read.All' }) } }
            '^servicePrincipals\?' { return @() }
            '^servicePrincipals/sp-graph/appRoleAssignedTo' { return @([pscustomobject]@{ appRoleId = 'r1'; principalDisplayName = 'Sync-tool' }, [pscustomobject]@{ appRoleId = 'r2'; principalDisplayName = 'Rapportage' }) }
            '^policies/authorizationPolicy' { return [pscustomobject]@{ defaultUserRolePermissions = [pscustomobject]@{ permissionGrantPoliciesAssigned = @($t.Consent); allowedToCreateApps = $true } } }
            '^domains' { return @([pscustomobject]@{ id = 'contoso.example'; isVerified = $true; supportedServices = @('Email') }, [pscustomobject]@{ id = 'contoso.onmicrosoft.com'; isVerified = $true; supportedServices = @('Email') }) }
            '^deviceManagement/managedDevices' { return $t.Devices }
            '^deviceManagement/configurationPolicies' { return @([pscustomobject]@{ id = 'c1'; name = 'BitLocker'; templateReference = [pscustomobject]@{ templateFamily = 'endpointSecurityDiskEncryption' }; isAssigned = $true }) }
            '^deviceManagement/deviceConfigurations' { return @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.windowsUpdateForBusinessConfiguration'; displayName = 'Ring productie' }) }
            '^deviceManagement/intents' { return @() }
            '^deviceManagement/windowsAutopilotDeviceIdentities' { return @([pscustomobject]@{ serialNumber = 'SN1' }) }
            '^admin/sharepoint/settings' { return [pscustomobject]@{ sharingCapability = $t.Sharing; sharingDomainRestrictionMode = 'none'; isResharingByExternalUsersEnabled = $false } }
            '^security/secureScores' { return [pscustomobject]@{ currentScore = $t.Score; maxScore = 100; createdDateTime = $recent; averageComparativeScores = @(); controlScores = @([pscustomobject]@{ controlName = 'MFARegistrationV2'; score = 5 }) } }
            '^security/secureScoreControlProfiles' { return @([pscustomobject]@{ id = 'MFARegistrationV2'; title = 'Registreer MFA'; maxScore = 9; controlCategory = 'Identity'; deprecated = $false }) }
            '^organization' { return [pscustomobject]@{ id = 'o1'; onPremisesSyncEnabled = $null } }
            default { return @() }
        }
    }

    # Collectors run in a sandbox that only sees global commands, not the mocks of this file.
    # These global stand-ins forward Graph to the mock inside the module (so Should -Invoke
    # -ModuleName counts every call) and fake DNS and Exchange Online.
    $global:JorTestExchange = @{}
    function global:Invoke-JorGraph {
        & (Get-Module JorShell.Core) { Invoke-JorGraph @args } @args
    }
    function global:Resolve-DnsName {
        param($Name)
        if ($Name -eq 'contoso.example') { return [pscustomobject]@{ Type = 'TXT'; Strings = @('v=spf1 include:spf.protection.outlook.com -all') } }
        throw "${Name}: DNS name does not exist"
    }
    foreach ($name in 'Get-EXOMailbox', 'Get-AcceptedDomain', 'Get-TransportRule', 'Get-HostedOutboundSpamFilterPolicy', 'Get-OrganizationConfig', 'Get-DkimSigningConfig') {
        $null = New-Item -Path "function:global:$name" -Value ([scriptblock]::Create("`$global:JorTestExchange['$name']")) -Force
    }

    function Invoke-TestAssessment([hashtable]$Parameters = @{}, [switch]$Exchange) {
        Invoke-JorAssessment -JorContext (Get-TestContext -Exchange:$Exchange) @Parameters
    }

    function Get-TestFinding($Assessment, [string]$Id) {
        @($Assessment.findings | Where-Object { $_.id -eq $Id })[0]
    }
}

AfterAll {
    Remove-Item Env:\JORSHELL_CONFIG_PATH, Env:\JORSHELL_DATA_PATH, Env:\JORSHELL_CHILD -ErrorAction SilentlyContinue
    Remove-Variable -Name JorTestExchange -Scope Global -ErrorAction SilentlyContinue
    foreach ($name in 'Invoke-JorGraph', 'Resolve-DnsName', 'Get-EXOMailbox', 'Get-AcceptedDomain', 'Get-TransportRule', 'Get-HostedOutboundSpamFilterPolicy', 'Get-OrganizationConfig', 'Get-DkimSigningConfig') {
        Remove-Item "function:global:$name" -ErrorAction SilentlyContinue
    }
    # Restore the real Invoke-JorGraph for the other test files.
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
}

Describe 'Invoke-JorAssessment' {
    BeforeEach {
        $script:tenant = Get-TestTenant
        Remove-Item (Join-Path $env:JORSHELL_DATA_PATH 'contoso-test') -Recurse -Force -ErrorAction SilentlyContinue
        Mock Invoke-JorGraph $graph -ModuleName JorShell.Core
        Mock Write-JorLog { } -ModuleName JorShell.Core
    }

    It 'runs every category and stores the report as JSON, HTML and Excel' {
        $assessment = Invoke-TestAssessment
        $assessment.id | Should -Match '^\d{4}-\d{2}-\d{2}_\d{6}$'
        @($assessment.findings.category | Select-Object -Unique) | Should -Be @('Identiteit', 'Conditional Access', 'Apps', 'Licenties', 'Exchange', 'Intune', 'SharePoint', 'Overig')
        @($assessment.findings.id | Select-Object -Unique).Count | Should -Be @($assessment.findings).Count
        $assessment.path | Should -BeLike "*contoso-test*assessments*$($assessment.id)"
        foreach ($name in 'assessment.json', 'summary.json', 'rapport.html', 'rapport.xlsx') {
            Join-Path $assessment.path $name | Should -Exist
        }
        $assessment.comparison | Should -BeNullOrEmpty
        @($assessment.findings | Where-Object status -EQ 'Error') | ForEach-Object { "$($_.id): $($_.detail)" } | Should -BeNullOrEmpty
    }

    It 'finds the weak spots of the fake tenant' {
        $assessment = Invoke-TestAssessment
        $expect = [ordered]@{
            'ID-01'  = 'Fail'           # 2 of 3 enabled members without MFA
            'ID-02'  = 'Fail'           # Anna is Global Admin without MFA
            'ID-03'  = 'Warning'
            'ID-04'  = 'Pass'           # 2 Global Admins
            'ID-05'  = 'NotApplicable'  # no Entra ID P2
            'ID-06'  = 'Pass'           # break-glass found
            'ID-07'  = 'Warning'        # Oud never signed in
            'ID-10'  = 'Pass'
            'CA-02'  = 'Pass'
            'CA-03'  = 'Warning'        # report-only
            'CA-04'  = 'Pass'           # all users covers admins
            'CA-05'  = 'NotApplicable'
            'CA-06'  = 'Warning'
            'APP-01' = 'Warning'
            'APP-02' = 'Warning'
            'APP-03' = 'Warning'
            'APP-04' = 'Fail'
            'LIC-01' = 'Warning'
            'LIC-02' = 'Warning'
            'EXO-01' = 'NotApplicable'  # Exchange not connected
            'EXO-05' = 'Pass'           # SPF via DNS needs no Exchange
            'EXO-07' = 'Fail'           # no DMARC
            'INT-01' = 'Fail'
            'INT-02' = 'Warning'
            'INT-03' = 'Warning'
            'INT-04' = 'Warning'
            'INT-05' = 'Pass'
            'INT-06' = 'Fail'
            'INT-07' = 'Pass'
            'SPO-01' = 'Warning'
            'OTH-01' = 'Fail'
            'OTH-02' = 'Warning'
            'OTH-03' = 'NotApplicable'  # cloud-only
        }
        foreach ($id in $expect.Keys) {
            "${id}: $((Get-TestFinding $assessment $id).status)" | Should -Be "${id}: $($expect[$id])"
        }
        (Get-TestFinding $assessment 'ID-02').affectedObjects | Should -Be @('Anna Admin (anna@contoso.example): Global Administrator')
        (Get-TestFinding $assessment 'APP-03').affectedObjects | Should -Be @('Sync-tool: Directory.ReadWrite.All (Microsoft Graph)')
        (Get-TestFinding $assessment 'CA-01').affectedObjects[0] | Should -BeLike 'Legacy blokkeren `[Alleen rapporteren`]*'
        (Get-TestFinding $assessment 'CA-01').affectedObjects[1] | Should -BeLike '*behalve: Break Glass 1 (breakglass1@contoso.example)*'
        (Get-TestFinding $assessment 'EXO-05').affectedObjects | Should -Be @('contoso.example: in orde, v=spf1 include:spf.protection.outlook.com -all')
        (Get-TestFinding $assessment 'INT-02').affectedObjects.Count | Should -Be 2
    }

    It 'reads shared data once per assessment' {
        $null = Invoke-TestAssessment
        Should -Invoke Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'users?*' } -Times 1 -Exactly
        Should -Invoke Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'identity/conditionalAccess/policies*' } -Times 1 -Exactly
    }

    It 'runs only the chosen category and marks the assessment as partial' {
        $assessment = Invoke-TestAssessment -Parameters @{ Category = 'sharepoint' }
        @($assessment.findings.category | Select-Object -Unique) | Should -Be @('SharePoint')
        $assessment.partial | Should -BeTrue
        Should -Invoke Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'users*' } -Times 0 -Exactly
    }

    It 'skips licensed checks without the licence, with an explanation' {
        $script:tenant.Skus = @([pscustomobject]@{ skuId = 's2'; skuPartNumber = 'O365_BUSINESS_ESSENTIALS'; capabilityStatus = 'Enabled'; consumedUnits = 1; prepaidUnits = [pscustomobject]@{ enabled = 1 }; servicePlans = @() })
        $assessment = Invoke-TestAssessment
        foreach ($id in 'ID-01', 'ID-07', 'CA-01', 'CA-02', 'INT-01', 'INT-05') {
            $finding = Get-TestFinding $assessment $id
            "${id}: $($finding.status)" | Should -Be "${id}: NotApplicable"
            $finding.detail | Should -Match 'Vereist Microsoft (Entra ID P1|Intune)'
        }
        Should -Invoke Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'identity/conditionalAccess*' } -Times 0 -Exactly
        # Admins without the registration report: their own methods are read.
        Should -Invoke Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'users/u-admin/authentication/methods' } -Times 1 -Exactly
        (Get-TestFinding $assessment 'ID-10').status | Should -Be 'Fail'
    }

    It 'turns errors into Error or NotApplicable findings and goes on' {
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'admin/sharepoint/settings*' } { throw 'Graph-fout 403 op admin/sharepoint/settings (accessDenied): Access denied.' }
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'security/secureScores*' } { throw 'Graph-fout 500 op security/secureScores (generalException): kapot' }
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'deviceManagement/windowsAutopilot*' } { throw 'Graph-fout 400 op x (BadRequest): Tenant is not licensed for this feature' }
        $assessment = Invoke-TestAssessment
        (Get-TestFinding $assessment 'SPO-01').status | Should -Be 'Error'
        (Get-TestFinding $assessment 'SPO-01').detail | Should -Match '^Geen toegang'
        (Get-TestFinding $assessment 'OTH-01').status | Should -Be 'Error'
        (Get-TestFinding $assessment 'OTH-02').detail | Should -Match 'kapot'
        (Get-TestFinding $assessment 'INT-04').status | Should -Be 'NotApplicable'
        (Get-TestFinding $assessment 'OTH-03').status | Should -Be 'NotApplicable'
    }

    It 'records a collector that stops as one Error finding' {
        $collectors = Join-Path $TestDrive 'collectors'
        $null = New-Item -ItemType Directory -Path $collectors -Force
        Set-Content -Path (Join-Path $collectors 'apps.ps1') -Value @'
param($JorContext, $Assessment)
Invoke-JorCheck -Assessment $Assessment -Id 'APP-01' -Title 'Eerste' -Severity Low -ScriptBlock { @{ Status = 'Pass' } }
Invoke-JorCheck -Assessment $Assessment -Id 'APP-01' -Title 'Dubbel' -Severity Low -ScriptBlock { @{ Status = 'Pass' } }
'@
        $env:JORSHELL_COLLECTORS_PATH = $collectors
        try {
            $assessment = Invoke-TestAssessment -Parameters @{ Category = 'apps' }
        }
        finally {
            Remove-Item Env:\JORSHELL_COLLECTORS_PATH
        }
        @($assessment.findings.id) | Should -Be @('APP-00', 'APP-01')
        (Get-TestFinding $assessment 'APP-00').detail | Should -Match 'APP-01 bestaat al'
    }

    It 'uses Exchange Online when it is connected' {
        $global:JorTestExchange['Get-EXOMailbox'] = @(
            [pscustomobject]@{ DisplayName = 'Info'; PrimarySmtpAddress = 'info@contoso.example'; RecipientTypeDetails = 'SharedMailbox'; ExternalDirectoryObjectId = 'u-admin'; ForwardingSmtpAddress = 'smtp:lek@extern.example'; DeliverToMailboxAndForward = $true; AuditEnabled = $true }
            [pscustomobject]@{ DisplayName = 'Intern'; PrimarySmtpAddress = 'intern@contoso.example'; RecipientTypeDetails = 'UserMailbox'; ExternalDirectoryObjectId = 'u-old'; ForwardingSmtpAddress = 'smtp:anna@contoso.example'; DeliverToMailboxAndForward = $false; AuditEnabled = $false }
        )
        $global:JorTestExchange['Get-AcceptedDomain'] = @([pscustomobject]@{ DomainName = 'contoso.example' }, [pscustomobject]@{ DomainName = 'contoso.onmicrosoft.com' })
        $global:JorTestExchange['Get-TransportRule'] = @([pscustomobject]@{ Name = 'Kopie naar accountant'; State = 'Enabled'; BlindCopyTo = @('boek@accountant.example'); RedirectMessageTo = $null; CopyTo = $null; AddToRecipients = $null })
        $global:JorTestExchange['Get-HostedOutboundSpamFilterPolicy'] = @([pscustomobject]@{ Name = 'Default'; AutoForwardingMode = 'Automatic' })
        $global:JorTestExchange['Get-OrganizationConfig'] = [pscustomobject]@{ AuditDisabled = $false }
        $global:JorTestExchange['Get-DkimSigningConfig'] = @([pscustomobject]@{ Domain = 'contoso.example'; Enabled = $false })
        $assessment = Invoke-TestAssessment -Parameters @{ Category = 'exchange' } -Exchange
        (Get-TestFinding $assessment 'EXO-01').status | Should -Be 'Fail' -Because (Get-TestFinding $assessment 'EXO-01').detail
        (Get-TestFinding $assessment 'EXO-01').affectedObjects | Should -Be @('Info (info@contoso.example) -> lek@extern.example, houdt ook een kopie')
        (Get-TestFinding $assessment 'EXO-02').affectedObjects | Should -Be @('Kopie naar accountant [Enabled]: boek@accountant.example')
        (Get-TestFinding $assessment 'EXO-03').status | Should -Be 'Pass'
        (Get-TestFinding $assessment 'EXO-04').status | Should -Be 'Warning'
        (Get-TestFinding $assessment 'EXO-06').status | Should -Be 'Fail'
        (Get-TestFinding $assessment 'EXO-08').affectedObjects | Should -Be @('Info (info@contoso.example)')
    }

    It 'compares with the previous assessment' {
        $first = Invoke-TestAssessment
        $script:tenant.Consent = 'ManagePermissionGrantsForSelf.microsoft-user-default-low'
        $script:tenant.Sharing = 'externalUserSharingOnly'
        $script:tenant.Policies[1].state = 'enabled'
        $script:tenant.Apps = @($script:tenant.Apps[1])
        $script:tenant.Devices += [pscustomobject]@{ id = 'd4'; deviceName = 'PC-04'; operatingSystem = 'Windows'; osVersion = '10.0.26100.1'; complianceState = 'compliant'; lastSyncDateTime = $recent; managedDeviceOwnerType = 'company'; serialNumber = 'SN4'; userPrincipalName = 'anna@contoso.example' }
        Start-Sleep -Milliseconds 1100
        $second = Invoke-TestAssessment
        $second.id | Should -Not -Be $first.id
        $comparison = $second.comparison
        $comparison.previousId | Should -Be $first.id
        $first.startedAt | Should -Match 'Z$'
        $comparison.previousAt | Should -Be $first.startedAt
        @($comparison.resolved.id) | Should -Contain 'APP-04'
        @($comparison.resolved.id) | Should -Contain 'SPO-01'
        @($comparison.resolved.id) | Should -Contain 'CA-03'
        @($comparison.resolved.id) | Should -Contain 'APP-01'
        @($comparison.unchanged.id) | Should -Contain 'ID-02'
        @($comparison.new.id) | Should -BeNullOrEmpty
        (@($comparison.unchanged) | Where-Object id -EQ 'INT-04').affectedDelta | Should -Be 1
        $list = @(Get-JorAssessment -Tenant contoso-test)
        $list.id | Should -Be @($second.id, $first.id)
        $list[0].comparison.resolved | Should -Be @($comparison.resolved).Count
    }

    It 'writes a self-contained HTML report with the tenant data encoded' {
        $assessment = Invoke-TestAssessment
        $html = Get-Content -LiteralPath $assessment.files.'rapport.html' -Raw
        $html | Should -Match '^<!DOCTYPE html>'
        $html | Should -Match 'Contoso &lt;Test&gt;'
        $html | Should -Match '&lt;b&gt;Oud&lt;/b&gt;'
        $html | Should -Not -Match '<b>Oud'
        $html | Should -Not -Match '<script|<link|src='
        $html | Should -Match 'Top 10 risico'
        $html | Should -Match 'id="ID-02"'
        # Only links to Microsoft documentation.
        @([regex]::Matches($html, 'href="(https?://[^"]+)"') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -notlike 'https://learn.microsoft.com/*' }) | Should -BeNullOrEmpty
    }

    It 'writes an Excel workbook with a sheet per category' {
        $assessment = Invoke-TestAssessment
        Import-Module ImportExcel
        $sheets = @(Get-ExcelSheetInfo -Path $assessment.files.'rapport.xlsx' | ForEach-Object Name)
        $sheets | Should -Be @('Samenvatting', 'Identiteit', 'Conditional Access', 'Apps', 'Licenties', 'Exchange', 'Intune', 'SharePoint', 'Overig')
        $rows = @(Import-Excel -Path $assessment.files.'rapport.xlsx' -WorksheetName 'Identiteit')
        ($rows | Where-Object Id -EQ 'ID-02').Status | Should -Be 'Niet in orde'
    }

    It 'runs headless through the action, with its sign-in, run record and audit' {
        Mock Invoke-JorAction -ModuleName JorShell.Core {
            $null = Invoke-JorAssessment -JorContext (Get-TestContext) -Category $Parameters.Category
            [pscustomobject]@{ runId = '20261210-120000-abcdef'; status = 'success' }
        }
        $target = Join-Path $TestDrive 'headless'
        $assessment = Invoke-JorAssessment -Tenant contoso-test -Category sharepoint -OutputPath $target
        @($assessment.findings.id) | Should -Be @('SPO-01', 'SPO-02', 'SPO-03')
        Join-Path $target "contoso-test-assessment-$($assessment.id).html" | Should -Exist
        Should -Invoke Invoke-JorAction -ModuleName JorShell.Core -ParameterFilter { $Tenant -eq 'contoso-test' -and $Action -eq 'assessment.tenant.run' -and $Parameters.Category -eq 'sharepoint' } -Times 1 -Exactly
        { Invoke-JorAssessment -Tenant contoso-test -Category sharepoint, apps } | Should -Throw '*één categorie*'
    }

    It 'copies the reports to -OutputPath' {
        $target = Join-Path $TestDrive 'export'
        $assessment = Invoke-TestAssessment -Parameters @{ OutputPath = $target }
        foreach ($extension in '.html', '.xlsx', '.json') {
            Join-Path $target "contoso-test-assessment-$($assessment.id)$extension" | Should -Exist
        }
    }
}

Describe 'Assessment model' {
    It 'creates findings with the fields of the findings model' {
        $finding = New-JorFinding -Id 'ID-99' -Category 'Identiteit' -Title 'Test' -Severity High -Status Fail -Detail 'd' -Recommendation 'r' -AffectedObjects @('a', $null, '', 'b') -Reference 'https://learn.microsoft.com/x'
        @($finding.PSObject.Properties.Name) | Should -Be @('id', 'category', 'title', 'severity', 'status', 'detail', 'recommendation', 'affectedObjects', 'affectedCount', 'reference')
        $finding.affectedObjects | Should -Be @('a', 'b')
        $finding.affectedCount | Should -Be 2
        { New-JorFinding -Id 'x' -Category 'c' -Title 't' -Severity High -Status Fail } | Should -Throw
        { New-JorFinding -Id 'ID-99' -Category 'c' -Title 't' -Severity Severe -Status Fail } | Should -Throw
        { New-JorFinding -Id 'ID-99' -Category 'c' -Title 't' -Severity High -Status Fail -Reference 'http://example.com' } | Should -Throw '*https*'
    }

    It 'keeps at most maxAffectedObjects objects but counts all' {
        Set-Content -Path (Join-Path $env:JORSHELL_CONFIG_PATH 'assessment.json') -Value '{ "maxAffectedObjects": 3 }'
        try {
            $finding = New-JorFinding -Id 'ID-99' -Category 'c' -Title 't' -Severity Low -Status Warning -AffectedObjects (1..10)
            $finding.affectedObjects | Should -Be @('1', '2', '3')
            $finding.affectedCount | Should -Be 10
        }
        finally {
            Remove-Item (Join-Path $env:JORSHELL_CONFIG_PATH 'assessment.json')
        }
    }

    It 'scores by severity: Pass counts fully, Warning half, NotApplicable and Error not' {
        InModuleScope JorShell.Core {
            $findings = @(
                [pscustomobject]@{ category = 'Identiteit'; severity = 'Critical'; status = 'Pass' }
                [pscustomobject]@{ category = 'Identiteit'; severity = 'High'; status = 'Fail' }
                [pscustomobject]@{ category = 'Identiteit'; severity = 'Low'; status = 'Warning' }
                [pscustomobject]@{ category = 'Identiteit'; severity = 'Info'; status = 'Fail' }
                [pscustomobject]@{ category = 'Apps'; severity = 'High'; status = 'NotApplicable' }
                [pscustomobject]@{ category = 'Apps'; severity = 'High'; status = 'Error' }
            )
            $summary = Measure-JorAssessmentScore -Findings $findings
            # (10 + 0.5) / (10 + 5 + 1) = 65.6%
            $summary.score | Should -Be 66
            $summary.categories[0].name | Should -Be 'Identiteit'
            $summary.categories[1].score | Should -BeNullOrEmpty
            $summary.counts.Fail | Should -Be 2
        }
    }

    It 'gives a category with only NotApplicable checks no score, and leaves it out of the total' {
        InModuleScope JorShell.Core {
            $findings = @(
                [pscustomobject]@{ category = 'Identiteit'; severity = 'High'; status = 'Pass' }
                [pscustomobject]@{ category = 'Identiteit'; severity = 'High'; status = 'Fail' }
                [pscustomobject]@{ category = 'Intune'; severity = 'Critical'; status = 'NotApplicable' }
                [pscustomobject]@{ category = 'Intune'; severity = 'High'; status = 'NotApplicable' }
            )
            $summary = Measure-JorAssessmentScore -Findings $findings
            $intune = $summary.categories | Where-Object name -EQ 'Intune'
            $null -eq $intune.score | Should -BeTrue -Because 'no score, not 0'
            $intune.counts.NotApplicable | Should -Be 2
            $summary.score | Should -Be 50
            ($summary | ConvertTo-Json -Depth 5 | ConvertFrom-Json).categories[1].score | Should -BeNullOrEmpty
        }
    }

    It 'rejects unknown settings and bad ids' {
        { Get-JorAssessment -Tenant contoso-test -Id '../x' } | Should -Throw
        Set-Content -Path (Join-Path $env:JORSHELL_CONFIG_PATH 'assessment.json') -Value '{ "inactiveDays": 30, "onbekend": 1, "_note": "x" }'
        try {
            InModuleScope JorShell.Core {
                $settings = Get-JorAssessmentSetting -WarningVariable warnings -WarningAction SilentlyContinue
                $settings.inactiveDays | Should -Be 30
                @($warnings).Count | Should -Be 1
            }
        }
        finally {
            Remove-Item (Join-Path $env:JORSHELL_CONFIG_PATH 'assessment.json')
        }
    }
}
