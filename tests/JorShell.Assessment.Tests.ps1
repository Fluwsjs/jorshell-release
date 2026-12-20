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
            # Assessment 2.0: the weak settings; the tests of the new checks also make them good.
            CreateTenants   = $true
            InvitesFrom     = 'everyone'
            GuestRole       = '10dae51f-b6af-4016-8d66-8c2a99b929b3'
            Sspr            = @()
            Methods         = @([pscustomobject]@{ id = 'Sms'; state = 'enabled' }, [pscustomobject]@{ id = 'Fido2'; state = 'disabled' })
            GroupSettings   = @()
            PasswordDays    = 90
            ConfigPolicies  = @([pscustomobject]@{ id = 'c1'; name = 'BitLocker'; templateReference = [pscustomobject]@{ templateFamily = 'endpointSecurityDiskEncryption' }; isAssigned = $true })
            Ios             = @()
            Android         = @()
            SecureByDefault = $false
            Enrollment      = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.deviceEnrollmentPlatformRestrictionsConfiguration'; windowsRestriction = [pscustomobject]@{ platformBlocked = $false; personalDeviceEnrollmentBlocked = $false } }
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
                return @($t.Users | ForEach-Object { $methods = @(if ($t.Mfa.ContainsKey($_.id)) { $t.Mfa[$_.id] }); [pscustomobject]@{ id = $_.id; isMfaRegistered = $methods.Count -gt 0; isSsprRegistered = $t.Sspr -contains $_.id; methodsRegistered = $methods } })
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
            '^policies/authorizationPolicy' { return [pscustomobject]@{ defaultUserRolePermissions = [pscustomobject]@{ permissionGrantPoliciesAssigned = @($t.Consent); allowedToCreateApps = $true; allowedToCreateTenants = $t.CreateTenants }; allowInvitesFrom = $t.InvitesFrom; guestUserRoleId = $t.GuestRole } }
            '^policies/authenticationMethodsPolicy' { return [pscustomobject]@{ authenticationMethodConfigurations = $t.Methods } }
            '^groupSettings' { return $t.GroupSettings }
            '^domains' { return @([pscustomobject]@{ id = 'contoso.example'; isVerified = $true; supportedServices = @('Email'); authenticationType = 'Managed'; passwordValidityPeriodInDays = $t.PasswordDays }, [pscustomobject]@{ id = 'contoso.onmicrosoft.com'; isVerified = $true; supportedServices = @('Email'); authenticationType = 'Managed'; passwordValidityPeriodInDays = $null }) }
            '^deviceManagement/managedDevices' { return $t.Devices }
            '^deviceManagement/configurationPolicies' { return $t.ConfigPolicies }
            '^deviceManagement/deviceEnrollmentConfigurations' { return @($t.Enrollment) }
            '^deviceManagement\?' { return [pscustomobject]@{ settings = [pscustomobject]@{ secureByDefault = $t.SecureByDefault } } }
            '^deviceAppManagement/iosManagedAppProtections' { return $t.Ios }
            '^deviceAppManagement/androidManagedAppProtections' { return $t.Android }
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
    $script:exchangeFakes = @(
        'Get-EXOMailbox', 'Get-AcceptedDomain', 'Get-TransportRule', 'Get-HostedOutboundSpamFilterPolicy', 'Get-OrganizationConfig', 'Get-DkimSigningConfig',
        'Get-EOPProtectionPolicyRule', 'Get-AntiPhishPolicy', 'Get-SafeLinksPolicy', 'Get-SafeLinksRule', 'Get-SafeAttachmentPolicy',
        'Get-SafeAttachmentRule', 'Get-MalwareFilterPolicy', 'Get-ExternalInOutlook', 'Get-AdminAuditLogConfig', 'Get-TransportConfig'
    )
    foreach ($name in $script:exchangeFakes) {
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
    foreach ($name in @('Invoke-JorGraph', 'Resolve-DnsName', 'Get-ATPProtectionPolicyRule') + $script:exchangeFakes) {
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
            'ID-05'  = 'NotLicensed'    # no Entra ID P2
            'ID-06'  = 'Pass'           # break-glass found
            'ID-07'  = 'Warning'        # Oud never signed in
            'ID-10'  = 'Pass'
            'CA-02'  = 'Pass'
            'CA-03'  = 'Warning'        # report-only
            'CA-04'  = 'Pass'           # all users covers admins
            'CA-05'  = 'NotLicensed'
            'CA-06'  = 'Warning'
            'APP-01' = 'Warning'
            'APP-02' = 'Warning'
            'APP-03' = 'Warning'
            'APP-04' = 'Fail'
            'LIC-01' = 'Warning'
            'LIC-02' = 'Warning'
            'EXO-01' = 'Skipped'        # Exchange not connected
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

    It 'keeps the score of 0.35.0: the new statuses do not change what counts' {
        # Scores of this fake tenant measured with 0.35.0 (before the status model of 0.36.0).
        $golden = { param($Assessment) "$($Assessment.summary.score)|$(@($Assessment.summary.categories | ForEach-Object { "$($_.key)=$($_.score)" }) -join ',')" }
        & $golden (Invoke-TestAssessment) | Should -Be '51|identity=48,conditional-access=74,apps=38,licenses=50,exchange=62,intune=31,sharepoint=57,other=0'
        & $golden (Invoke-TestAssessment -Exchange) | Should -Be '52|identity=48,conditional-access=74,apps=38,licenses=50,exchange=58,intune=31,sharepoint=57,other=0'
        $script:tenant.Skus = @([pscustomobject]@{ skuId = 's2'; skuPartNumber = 'O365_BUSINESS_ESSENTIALS'; capabilityStatus = 'Enabled'; consumedUnits = 1; prepaidUnits = [pscustomobject]@{ enabled = 1 }; servicePlans = @() })
        $assessment = Invoke-TestAssessment
        & $golden $assessment | Should -Be '45|identity=43,conditional-access=,apps=38,licenses=62,exchange=62,intune=,sharepoint=57,other=0'
        # The old telling: every new status back to NotApplicable or Error gives the same score.
        InModuleScope JorShell.Core -Parameters @{ Findings = @($assessment.findings) } {
            param($Findings)
            $old = @($Findings | ForEach-Object {
                    $item = $_.PSObject.Copy()
                    $item.status = switch ($_.status) { { $_ -in 'NotLicensed', 'Skipped', 'Unsupported' } { 'NotApplicable' } 'PermissionDenied' { 'Error' } default { $_ } }
                    $item
                })
            $before = Measure-JorAssessmentScore -Findings $old
            $after = Measure-JorAssessmentScore -Findings $Findings
            $after.score | Should -Be $before.score
            @($after.categories.score) | Should -Be @($before.categories.score)
        }
    }

    It 'records the coverage per category and in total' {
        $assessment = Invoke-TestAssessment
        $coverage = $assessment.coverage
        $all = @($assessment.findings)
        $gaps = @($all | Where-Object { $_.status -in 'NotLicensed', 'PermissionDenied', 'Skipped', 'Unsupported', 'Error' })
        $coverage.total | Should -Be $all.Count
        $coverage.assessed | Should -Be ($all.Count - $gaps.Count)
        $coverage.percent | Should -Be ([Math]::Floor(100 * $coverage.assessed / $coverage.total))
        $coverage.notAssessed.Skipped | Should -Be @($all | Where-Object status -EQ 'Skipped').Count
        $exchange = $coverage.categories | Where-Object key -EQ 'exchange'
        $exoAll = @($all | Where-Object category -EQ 'Exchange')
        $exchange.total | Should -Be $exoAll.Count
        $exchange.notAssessed.Skipped | Should -Be @($exoAll | Where-Object status -EQ 'Skipped').Count
        $exchange.notAssessed.Skipped | Should -BeGreaterThan 0
        $exchange.assessed + $exchange.notAssessed.Skipped + $exchange.notAssessed.NotLicensed + $exchange.notAssessed.PermissionDenied + $exchange.notAssessed.Error | Should -Be $exchange.total
        ($assessment.summary.counts.PSObject.Properties.Name) | Should -Be @('Pass', 'Fail', 'Warning', 'Partial', 'NotApplicable', 'NotLicensed', 'PermissionDenied', 'Skipped', 'Unsupported', 'Error')
    }

    It 'writes the snapshot manifest, and the raw datasets only with keepRawData' {
        $assessment = Invoke-TestAssessment
        $assessment.snapshotId | Should -Be $assessment.id
        $folder = Join-Path $env:JORSHELL_DATA_PATH 'contoso-test' 'snapshots' $assessment.id
        $manifest = Get-Content -LiteralPath (Join-Path $folder 'snapshot.json') -Raw | ConvertFrom-Json
        $manifest.schemaVersion | Should -Be 1
        $manifest.snapshotId | Should -Be $assessment.id
        $manifest.tenantGuid | Should -Be '22222222-2222-2222-2222-222222222222'
        $manifest.scope | Should -Contain 'identity'
        $manifest.services | Should -Be @('Graph')
        $manifest.licences.EntraP1 | Should -BeTrue
        $users = $manifest.datasets | Where-Object name -EQ 'users'
        $users.status | Should -Be 'Success'
        $users.source | Should -Be 'users'
        $users.durationMs | Should -BeGreaterOrEqual 0
        @(Get-ChildItem -LiteralPath $folder -File).Name | Should -Be @('snapshot.json')

        Set-Content -Path (Join-Path $env:JORSHELL_CONFIG_PATH 'assessment.json') -Value '{ "keepRawData": true }'
        try { $raw = Invoke-TestAssessment -Parameters @{ Category = 'apps' } }
        finally { Remove-Item (Join-Path $env:JORSHELL_CONFIG_PATH 'assessment.json') }
        $rawFolder = Join-Path $env:JORSHELL_DATA_PATH 'contoso-test' 'snapshots' $raw.id
        (Get-Content -LiteralPath (Join-Path $rawFolder 'snapshot.json') -Raw | ConvertFrom-Json).rawData | Should -BeTrue
        Join-Path $rawFolder 'skus.json' | Should -Exist
    }

    It 'records a failing dataset with its status in the manifest' {
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'identity/conditionalAccess/policies*' } { throw 'Graph-fout 403 op identity/conditionalAccess/policies (Authorization_RequestDenied): Insufficient privileges' }
        $assessment = Invoke-TestAssessment -Parameters @{ Category = 'conditional-access' }
        $manifest = Get-Content -LiteralPath (Join-Path $env:JORSHELL_DATA_PATH 'contoso-test' 'snapshots' $assessment.id 'snapshot.json') -Raw | ConvertFrom-Json
        $policies = $manifest.datasets | Where-Object name -EQ 'ca-policies'
        $policies.status | Should -Be 'PermissionDenied'
        $policies.reason | Should -Match 'Insufficient privileges'
        (Get-TestFinding $assessment 'CA-02').status | Should -Be 'PermissionDenied'
        $assessment.coverage.notAssessed.PermissionDenied | Should -BeGreaterThan 0
    }

    It 'gives PermissionDenied when sign-in activity is refused, and evidence for the identity checks' {
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'users?*signInActivity*' } { throw 'Graph-fout 403 op users (Authorization_RequestDenied): Insufficient privileges' }
        $assessment = Invoke-TestAssessment -Parameters @{ Category = 'identity' }
        foreach ($id in 'ID-07', 'ID-09') { "${id}: $((Get-TestFinding $assessment $id).status)" | Should -Be "${id}: PermissionDenied" }
        $evidence = (Get-TestFinding $assessment 'ID-04').evidence
        $evidence.observed | Should -Be '2 Global Administrator(s)'
        $evidence.expected | Should -Be '2 tot 4'
        foreach ($id in 'ID-11', 'ID-12', 'ID-13', 'ID-18') { (Get-TestFinding $assessment $id).evidence.expected | Should -Not -BeNullOrEmpty -Because $id }
        (Get-TestFinding $assessment 'ID-01').evidence | Should -BeNullOrEmpty
    }

    It 'recognises a synced break-glass account (ID-06) and a synced admin (ID-19)' {
        ($script:tenant.Users | Where-Object id -EQ '0b0b0b0b-0000-4000-8000-00000000b0b0') | Add-Member -NotePropertyName onPremisesSyncEnabled -NotePropertyValue $true -Force
        $assessment = Invoke-TestAssessment -Parameters @{ Category = 'identity' }
        (Get-TestFinding $assessment 'ID-06').status | Should -Be 'Warning'
        (Get-TestFinding $assessment 'ID-06').detail | Should -Match 'waarvan 1 gesynchroniseerd'
        (Get-TestFinding $assessment 'ID-19').status | Should -Be 'Fail'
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
            "${id}: $($finding.status)" | Should -Be "${id}: NotLicensed"
            $finding.detail | Should -Match 'Vereist Microsoft (Entra ID P1|Intune)'
        }
        Should -Invoke Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'identity/conditionalAccess*' } -Times 0 -Exactly
        # Admins without the registration report: their own methods are read.
        Should -Invoke Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'users/u-admin/authentication/methods' } -Times 1 -Exactly
        (Get-TestFinding $assessment 'ID-10').status | Should -Be 'Fail'
    }

    It 'turns errors into Error, PermissionDenied or NotLicensed findings and goes on' {
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'admin/sharepoint/settings*' } { throw 'Graph-fout 403 op admin/sharepoint/settings (accessDenied): Access denied.' }
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'security/secureScores*' } { throw 'Graph-fout 500 op security/secureScores (generalException): kapot' }
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'deviceManagement/windowsAutopilot*' } { throw 'Graph-fout 400 op x (BadRequest): Tenant is not licensed for this feature' }
        $assessment = Invoke-TestAssessment
        (Get-TestFinding $assessment 'SPO-01').status | Should -Be 'PermissionDenied'
        (Get-TestFinding $assessment 'SPO-01').detail | Should -Match '^Geen toegang'
        (Get-TestFinding $assessment 'OTH-01').status | Should -Be 'Error'
        (Get-TestFinding $assessment 'OTH-02').detail | Should -Match 'kapot'
        (Get-TestFinding $assessment 'INT-04').status | Should -Be 'NotLicensed'
        (Get-TestFinding $assessment 'OTH-03').status | Should -Be 'NotApplicable'
    }

    It 'records a collector that stops as one Error finding' {
        $collectors = Join-Path $TestDrive 'collectors'
        $null = New-Item -ItemType Directory -Path $collectors -Force
        Set-Content -Path (Join-Path $collectors 'apps.ps1') -Value @'
param($JorContext, $Assessment)
Invoke-JorCheck -Assessment $Assessment -Id 'APP-01' -Title 'Eerste' -Severity Low -Effort QuickWin -Impact 'Test.' -ScriptBlock { @{ Status = 'Pass' } }
Invoke-JorCheck -Assessment $Assessment -Id 'APP-01' -Title 'Dubbel' -Severity Low -Effort QuickWin -Impact 'Test.' -ScriptBlock { @{ Status = 'Pass' } }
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
        # Self-contained: the mark and the font are embedded as data URIs, nothing is fetched.
        $html | Should -Not -Match '<script|<link|src="(?!data:)|url\((?!data:)'
        $html | Should -Match 'Managementsamenvatting'
        $html | Should -Match 'id="ID-02"'
        $html | Should -Match 'Dekking en beperkingen'
        $html | Should -Match 'Gemeten(</span><span class="val">|: )2 Global Administrator'
        $html | Should -Match 'Exchange Online</dt><dd>niet verbonden'
        # Only links to Microsoft documentation.
        @([regex]::Matches($html, 'href="(https?://[^"]+)"') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -notlike 'https://learn.microsoft.com/*' }) | Should -BeNullOrEmpty
    }

    It 'writes an Excel workbook with the seven sheets of the report' {
        $assessment = Invoke-TestAssessment
        Import-Module ImportExcel
        $sheets = @(Get-ExcelSheetInfo -Path $assessment.files.'rapport.xlsx' | ForEach-Object Name)
        $sheets | Should -Be @('Samenvatting', 'Actieplan', 'Bevindingen', 'Getroffen objecten', 'Vergelijking', 'Uitzonderingen', 'Dekking')
        $rows = @(Import-Excel -Path $assessment.files.'rapport.xlsx' -WorksheetName 'Bevindingen')
        ($rows | Where-Object Id -EQ 'ID-02').Status | Should -Be 'Niet in orde'
        ($rows | Where-Object Id -EQ 'ID-04').Verwacht | Should -Be '2 tot 4'
        $coverage = @(Import-Excel -Path $assessment.files.'rapport.xlsx' -WorksheetName 'Dekking')
        ($coverage | Where-Object Categorie -EQ 'Totaal').Beoordeeld | Should -Be $assessment.coverage.assessed
        ($coverage | Where-Object Controle -Like 'EXO-01 *').'Niet beoordeeld' | Should -BeLike 'Overgeslagen: Exchange Online*'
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
        @($finding.PSObject.Properties.Name) | Should -Be @('id', 'category', 'title', 'severity', 'status', 'detail', 'recommendation', 'affectedObjects', 'affectedCount', 'reference', 'tags', 'effort', 'impact', 'evidence')
        $finding.evidence | Should -BeNullOrEmpty
        (New-JorFinding -Id 'ID-99' -Category 'c' -Title 't' -Severity Low -Status Pass -Evidence @{ observed = 'a'; expected = 'b' }).evidence.expected | Should -Be 'b'
        foreach ($status in 'Partial', 'NotLicensed', 'PermissionDenied', 'Skipped', 'Unsupported') { (New-JorFinding -Id 'ID-99' -Category 'c' -Title 't' -Severity Low -Status $status).status | Should -Be $status }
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
                [pscustomobject]@{ category = 'Apps'; severity = 'High'; status = 'NotLicensed' }
                [pscustomobject]@{ category = 'Apps'; severity = 'High'; status = 'PermissionDenied' }
            )
            $summary = Measure-JorAssessmentScore -Findings $findings
            # (10 + 0.5) / (10 + 5 + 1) = 65.6%
            $summary.score | Should -Be 66
            # Partial counts as Warning: half.
            (Measure-JorAssessmentScore -Findings @([pscustomobject]@{ category = 'Apps'; severity = 'High'; status = 'Partial' })).score | Should -Be 50
            $coverage = Measure-JorAssessmentCoverage -Findings $findings
            $coverage.total | Should -Be 8
            $coverage.assessed | Should -Be 5
            $coverage.percent | Should -Be 62
            ($coverage.categories | Where-Object key -EQ 'apps').notAssessed.NotLicensed | Should -Be 1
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

Describe 'Assessment 2.0: checks and metadata' {
    BeforeAll {
        $GlobalAdminRoleId = '62e90394-69f5-4237-9190-012177145e10'
        $BreakGlassId = '0b0b0b0b-0000-4000-8000-00000000b0b0'
        $newIds = @(
            'CA-07', 'CA-08', 'CA-09', 'CA-10', 'CA-11', 'CA-12', 'CA-13', 'CA-14', 'CA-15',
            'EXO-09', 'EXO-10', 'EXO-11', 'EXO-12', 'EXO-13', 'EXO-14', 'EXO-15', 'EXO-16',
            'ID-11', 'ID-12', 'ID-13', 'ID-14', 'ID-15', 'ID-16', 'ID-17', 'ID-18', 'ID-19',
            'INT-08', 'INT-09', 'INT-10', 'INT-11'
        )

        function Get-TestPolicy([string]$Id, [hashtable]$Users = @{ includeUsers = @('All') }, [string[]]$Apps = @('All'), [string[]]$Controls = @('mfa'), [hashtable]$Extra = @{}) {
            $conditions = [ordered]@{ users = [pscustomobject]$Users; applications = [pscustomobject]@{ includeApplications = $Apps; includeUserActions = @($Extra.UserActions) }; clientAppTypes = @('all') }
            if ($Extra.Flows) { $conditions.authenticationFlows = [pscustomobject]@{ transferMethods = $Extra.Flows } }
            [pscustomobject]@{
                id = $Id; displayName = $Id; state = 'enabled'
                conditions = [pscustomobject]$conditions
                grantControls = [pscustomobject]@{ operator = 'OR'; builtInControls = $Controls }
                sessionControls = if ($Extra.Frequency) { [pscustomobject]@{ signInFrequency = [pscustomobject]@{ isEnabled = $true; value = 4; type = 'hours' } } } else { $null }
            }
        }

        function Initialize-TestExchange([switch]$Good) {
            $global:JorTestExchange['Get-AcceptedDomain'] = @([pscustomobject]@{ DomainName = 'contoso.example' })
            $global:JorTestExchange['Get-EXOMailbox'] = @()
            $global:JorTestExchange['Get-EOPProtectionPolicyRule'] = @(if ($Good) { [pscustomobject]@{ Name = 'Standard Preset Security Policy'; Identity = 'Standard Preset Security Policy'; State = 'Enabled' } })
            $global:JorTestExchange['Get-AntiPhishPolicy'] = @([pscustomobject]@{ Name = 'Office365 AntiPhish Default'; EnableSpoofIntelligence = [bool]$Good; EnableTargetedUserProtection = [bool]$Good; EnableTargetedDomainsProtection = $false; EnableOrganizationDomainsProtection = $false })
            $global:JorTestExchange['Get-SafeLinksPolicy'] = @(if ($Good) { [pscustomobject]@{ Name = 'Built-In Protection Policy'; IsBuiltInProtection = $true; EnableSafeLinksForEmail = $true } })
            $global:JorTestExchange['Get-SafeLinksRule'] = @()
            $global:JorTestExchange['Get-SafeAttachmentPolicy'] = @([pscustomobject]@{ Name = 'Bijlagen'; IsBuiltInProtection = $false; Enable = $true; Action = 'Block' })
            $global:JorTestExchange['Get-SafeAttachmentRule'] = @([pscustomobject]@{ Name = 'Bijlagen'; SafeAttachmentPolicy = 'Bijlagen'; State = $(if ($Good) { 'Enabled' } else { 'Disabled' }) })
            $global:JorTestExchange['Get-MalwareFilterPolicy'] = @([pscustomobject]@{ Name = 'Default'; IsDefault = $true; EnableFileFilter = [bool]$Good })
            $global:JorTestExchange['Get-ExternalInOutlook'] = [pscustomobject]@{ Identity = 'contoso'; Enabled = [bool]$Good }
            $global:JorTestExchange['Get-AdminAuditLogConfig'] = [pscustomobject]@{ UnifiedAuditLogIngestionEnabled = [bool]$Good }
            $global:JorTestExchange['Get-TransportConfig'] = [pscustomobject]@{ SmtpClientAuthenticationDisabled = [bool]$Good }
        }

        function Add-TestDefender {
            $script:tenant.Skus[0].servicePlans += [pscustomobject]@{ servicePlanName = 'ATP_ENTERPRISE'; provisioningStatus = 'Success' }
        }

        function Assert-TestStatus($Assessment, [hashtable]$Expect) {
            foreach ($id in $Expect.Keys) {
                $finding = Get-TestFinding $Assessment $id
                "${id}: $($finding.status)" | Should -Be "${id}: $($Expect[$id])" -Because $finding.detail
            }
        }
    }

    BeforeEach {
        $script:tenant = Get-TestTenant
        Remove-Item (Join-Path $env:JORSHELL_DATA_PATH 'contoso-test') -Recurse -Force -ErrorAction SilentlyContinue
        Mock Invoke-JorGraph $graph -ModuleName JorShell.Core
        Mock Write-JorLog { } -ModuleName JorShell.Core
    }

    AfterEach {
        $global:JorTestExchange.Clear()
        Remove-Item function:global:Get-ATPProtectionPolicyRule -ErrorAction SilentlyContinue
    }

    It 'runs the existing and the new checks, each with a unique id, effort, impact and documented tags' {
        Initialize-TestExchange
        $assessment = Invoke-TestAssessment -Exchange
        $ids = @($assessment.findings.id)
        $ids.Count | Should -Be 75
        @($ids | Select-Object -Unique).Count | Should -Be $ids.Count
        $ids | Should -Not -Match '^[A-Z]{2,4}-00$'
        foreach ($id in $newIds) { $ids | Should -Contain $id }
        $documented = Get-Content -LiteralPath (Join-Path $repoRoot 'docs' 'assessment-frameworks.md') -Raw
        foreach ($finding in $assessment.findings) {
            $finding.id | Should -Match '^[A-Z]{2,4}-\d{2,3}$'
            if ($finding.severity -ne 'Info') {
                $finding.effort | Should -BeIn @('QuickWin', 'ShortTerm', 'Project') -Because $finding.id
                $finding.impact | Should -Not -BeNullOrEmpty -Because $finding.id
                $finding.impact.Length | Should -BeLessOrEqual 200
            }
            foreach ($tag in @($finding.tags)) {
                $tag | Should -Match '^SCuBA:[A-Za-z0-9.]+$'
                $documented | Should -Match ('\|\s*{0}\s*\|\s*{1}\s*\|' -f [regex]::Escape($finding.id), [regex]::Escape($tag)) -Because "$($finding.id) heeft label $tag"
            }
        }
        (Get-TestFinding $assessment 'CA-02').tags | Should -Be @('SCuBA:MS.AAD.3.2v2')
        (Get-TestFinding $assessment 'CA-01').effort | Should -BeNullOrEmpty
        $summary = Get-Content -LiteralPath (Join-Path $assessment.path 'summary.json') -Raw | ConvertFrom-Json
        $summary.version | Should -Be (Get-JorConfig).Version
    }

    It 'gives Fail or Warning on a weak tenant' {
        $script:tenant.Policies = @(
            Get-TestPolicy 'Niemand' -Users @{ includeUsers = @('None') }
            Get-TestPolicy 'MFA met gaten' -Users @{ includeUsers = @('All'); excludeUsers = @('u-old'); excludeRoles = @($GlobalAdminRoleId); excludeGuestsOrExternalUsers = [pscustomobject]@{ guestOrExternalUserTypes = 'b2bCollaborationGuest' } } -Apps @('Office365')
        )
        $script:tenant.Users[0] | Add-Member -NotePropertyName onPremisesSyncEnabled -NotePropertyValue $true
        Initialize-TestExchange
        $assessment = Invoke-TestAssessment -Exchange
        Assert-TestStatus $assessment @{
            'CA-07' = 'Warning'; 'CA-08' = 'Warning'; 'CA-09' = 'Fail'; 'CA-10' = 'Fail'; 'CA-11' = 'Fail'; 'CA-12' = 'Warning'; 'CA-13' = 'Fail'; 'CA-14' = 'Fail'; 'CA-15' = 'Fail'
            'EXO-09' = 'Warning'; 'EXO-10' = 'Fail'; 'EXO-11' = 'NotLicensed'; 'EXO-12' = 'NotLicensed'; 'EXO-13' = 'Fail'; 'EXO-14' = 'Warning'; 'EXO-15' = 'Fail'; 'EXO-16' = 'Fail'
            'ID-11' = 'Fail'; 'ID-12' = 'Fail'; 'ID-13' = 'Warning'; 'ID-14' = 'Fail'; 'ID-15' = 'Warning'; 'ID-16' = 'Warning'; 'ID-17' = 'Warning'; 'ID-18' = 'Warning'; 'ID-19' = 'Fail'
            'INT-08' = 'Fail'; 'INT-09' = 'Fail'; 'INT-10' = 'Fail'; 'INT-11' = 'Warning'
        }
        (Get-TestFinding $assessment 'CA-09').affectedObjects | Should -Be @('u-old (uitgesloten in MFA met gaten)')
        (Get-TestFinding $assessment 'EXO-11').detail | Should -Match 'Vereist Microsoft Defender for Office 365'
        # Without the Defender licence and the ATP cmdlet, EXO-09 judges only EOP.
        (Get-TestFinding $assessment 'EXO-09').affectedObjects | Should -Be @('Exchange Online Protection: uit')
        (Get-TestFinding $assessment 'ID-15').affectedObjects | Should -Be @('Sms')
        (Get-TestFinding $assessment 'ID-18').affectedObjects | Should -Be @('contoso.example: na 90 dagen')
        (Get-TestFinding $assessment 'ID-19').affectedObjects | Should -BeLike 'Anna Admin*'
    }

    It 'gives Pass on a well configured tenant' {
        $script:tenant.Policies = @(
            Get-TestPolicy 'MFA iedereen' -Users @{ includeUsers = @('All'); excludeUsers = @($BreakGlassId) }
            Get-TestPolicy 'Beheerders' -Users @{ includeRoles = @($GlobalAdminRoleId) } -Controls @('compliantDevice') -Extra @{ Frequency = $true }
            Get-TestPolicy 'Device code' -Controls @('block') -Extra @{ Flows = 'deviceCodeFlow,authenticationTransfer' }
            Get-TestPolicy 'Registratie' -Apps @() -Extra @{ UserActions = 'urn:user:registersecurityinfo' }
        )
        Add-TestDefender
        $script:tenant.CreateTenants = $false
        $script:tenant.InvitesFrom = 'adminsAndGuestInviters'
        $script:tenant.GuestRole = '2af84b1e-32c8-42b7-82bc-daa82404023b'
        $script:tenant.Sspr = @('u-admin', $BreakGlassId, 'u-old')
        $script:tenant.Methods = @([pscustomobject]@{ id = 'Sms'; state = 'disabled' }, [pscustomobject]@{ id = 'Fido2'; state = 'enabled' })
        $script:tenant.GroupSettings = @([pscustomobject]@{ displayName = 'Password Rule Settings'; templateId = '5cf42378-d67d-4f36-ba46-e8b86229381d'; values = @([pscustomobject]@{ name = 'EnableBannedPasswordCheck'; value = 'True' }, [pscustomobject]@{ name = 'BannedPasswordList'; value = "contoso`tjorshell" }) })
        $script:tenant.PasswordDays = $null
        $script:tenant.ConfigPolicies += [pscustomobject]@{ id = 'c2'; name = 'LAPS'; templateReference = [pscustomobject]@{ templateFamily = 'endpointSecurityAccountProtection'; templateId = 'adc46e5a-f4aa-4ff6-aeff-4f27bc525796_1' }; isAssigned = $true }
        $script:tenant.Ios = @([pscustomobject]@{ id = 'i1'; displayName = 'iOS MAM'; isAssigned = $true })
        $script:tenant.Android = @([pscustomobject]@{ id = 'a1'; displayName = 'Android MAM'; isAssigned = $true })
        $script:tenant.SecureByDefault = $true
        $script:tenant.Enrollment.windowsRestriction.personalDeviceEnrollmentBlocked = $true
        Initialize-TestExchange -Good
        $null = New-Item -Path function:global:Get-ATPProtectionPolicyRule -Value { [pscustomobject]@{ Name = 'Strict Preset Security Policy'; Identity = 'Strict Preset Security Policy'; State = 'Enabled' } } -Force
        $assessment = Invoke-TestAssessment -Exchange
        $expect = @{}
        foreach ($id in $newIds) { $expect[$id] = 'Pass' }
        Assert-TestStatus $assessment $expect
        (Get-TestFinding $assessment 'EXO-09').affectedObjects | Should -Be @('Exchange Online Protection: Standard', 'Defender for Office 365: Strict')
    }

    It 'fails Safe Links and Safe Attachments with Defender but without an active policy, and warns without impersonation' {
        Add-TestDefender
        Initialize-TestExchange -Good
        $global:JorTestExchange['Get-SafeLinksPolicy'] = @([pscustomobject]@{ Name = 'Eigen'; IsBuiltInProtection = $false; EnableSafeLinksForEmail = $true })
        $global:JorTestExchange['Get-SafeAttachmentRule'] = @()
        $global:JorTestExchange['Get-AntiPhishPolicy'] = @([pscustomobject]@{ Name = 'Default'; EnableSpoofIntelligence = $true; EnableTargetedUserProtection = $false; EnableTargetedDomainsProtection = $false; EnableOrganizationDomainsProtection = $false })
        $assessment = Invoke-TestAssessment -Parameters @{ Category = 'exchange' } -Exchange
        Assert-TestStatus $assessment @{ 'EXO-11' = 'Fail'; 'EXO-12' = 'Fail'; 'EXO-10' = 'Warning' }
    }

    It 'applies the exceptions of the tenant and stores frameworks and a trend' {
        $folder = Get-JorTenantDataPath -Tenant 'contoso-test' -Create
        @{ exceptions = @{
                'ID-02' = @{ accepted = $true; until = [datetime]::Today.AddMonths(1).ToString('yyyy-MM-dd'); reason = 'Account wordt opgeheven' }
                'ID-04' = @{ severity = 'Low'; reason = 'Klein bedrijf' }
            }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $folder 'assessment-exceptions.json')
        $first = Invoke-TestAssessment
        @($first.trend).Count | Should -Be 1
        Start-Sleep -Milliseconds 1100
        $assessment = Invoke-TestAssessment
        (Get-TestFinding $assessment 'ID-02').status | Should -Be 'Fail'
        (Get-TestFinding $assessment 'ID-02').exception.expired | Should -BeFalse
        (Get-TestFinding $assessment 'ID-04').severity | Should -Be 'Low'
        (Get-TestFinding $assessment 'ID-04').defaultSeverity | Should -Be 'High'
        (Get-TestFinding $assessment 'ID-01').exception | Should -BeNullOrEmpty
        $assessment.summary.accepted | Should -Be 1
        $assessment.summary.acceptedByStatus.Fail | Should -Be 1
        @($assessment.frameworks.key) | Should -Be @('SCuBA')
        @($assessment.trend.id) | Should -Be @($first.id, $assessment.id)
        (@($assessment.comparison.unchanged) | Where-Object id -EQ 'ID-02').accepted | Should -BeTrue
        $partial = Invoke-TestAssessment -Parameters @{ Category = 'sharepoint' }
        @($partial.trend).Count | Should -Be 0
    }

    It 'gives ID-14 Error when the registration report is missing' {
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like 'reports/authenticationMethods*' } { throw 'Graph-fout 500 op reports (generalException): kapot' }
        $assessment = Invoke-TestAssessment -Parameters @{ Category = 'identity' }
        (Get-TestFinding $assessment 'ID-14').status | Should -Be 'Error'
    }
}

Describe 'Invoke-JorCheck and New-JorFinding metadata' {
    BeforeAll {
        $assessment = [pscustomobject]@{
            PSTypeName = 'JorShell.Assessment'; Category = 'Test'; Findings = [System.Collections.Generic.List[object]]::new()
            Features = @{}; Context = [pscustomobject]@{ Services = [ordered]@{ Graph = @{} } }
        }
    }

    It 'throws for a check that is not Info without -Effort or -Impact' {
        Mock Write-JorLog { } -ModuleName JorShell.Core
        { Invoke-JorCheck -Assessment $assessment -Id 'TST-01' -Title 'Zonder' -Severity Low -Impact 'Iets.' -ScriptBlock { @{ Status = 'Pass' } } } | Should -Throw '*Effort*'
        { Invoke-JorCheck -Assessment $assessment -Id 'TST-02' -Title 'Zonder' -Severity Low -Effort QuickWin -ScriptBlock { @{ Status = 'Pass' } } } | Should -Throw '*Impact*'
        { Invoke-JorCheck -Assessment $assessment -Id 'TST-03' -Title 'Label' -Severity Low -Effort QuickWin -Impact 'Iets.' -Tags 'NIST:1' -ScriptBlock { @{ Status = 'Pass' } } } | Should -Throw
        Invoke-JorCheck -Assessment $assessment -Id 'TST-04' -Title 'Info' -Severity Info -ScriptBlock { @{ Status = 'Pass' } }
        Invoke-JorCheck -Assessment $assessment -Id 'TST-05' -Title 'Met' -Severity High -Effort Project -Impact 'Iets.' -Tags 'SCuBA:MS.AAD.1.1v1' -ScriptBlock { @{ Status = 'Fail' } }
        $finding = $assessment.Findings | Where-Object id -EQ 'TST-05'
        $finding.tags | Should -Be @('SCuBA:MS.AAD.1.1v1')
        $finding.effort | Should -Be 'Project'
        $finding.impact | Should -Be 'Iets.'
        @($assessment.Findings.id) | Should -Be @('TST-04', 'TST-05')
    }

    It 'creates a finding without the new fields, as the collector error finding does' {
        $finding = New-JorFinding -Id 'XX-00' -Category 'Test' -Title 'Collector gestopt' -Severity High -Status Error -Detail 'kapot'
        @($finding.tags).Count | Should -Be 0
        $finding.effort | Should -BeNullOrEmpty
        $finding.impact | Should -BeNullOrEmpty
    }
}
