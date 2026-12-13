[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The fake tenant must be visible to the mocks, which run outside the test script scope.')]
param()

# Configuration backup (config.backup.run). Graph is mocked: no test talks to a tenant.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CHILD = '1'
    $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'data'
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force

    $loc = '11111111-1111-4111-8111-111111111111'
    $grp = '22222222-2222-4222-8222-222222222222'
    $usr = '33333333-3333-4333-8333-333333333333'
    $role = '62e90394-69f5-4237-9190-012177145e10'
    $app = '00000002-0000-0ff1-ce00-000000000000'
    $p1 = '44444444-4444-4444-8444-444444444444'
    $p2 = '55555555-5555-4555-8555-555555555555'
    $p3 = '77777777-7777-4777-8777-777777777777'

    function Invoke-Backup([string]$Stamp, [string]$Parts = 'all') {
        $global:JorTestStamp = $Stamp
        Mock Get-Date -ParameterFilter { $Format -eq 'yyyyMMdd-HHmmss' } { $global:JorTestStamp }
        $context = [pscustomobject]@{
            PSTypeName = 'JorShell.Context'; Role = 'Reader'; Account = 'admin@contoso.example'
            Tenant = [pscustomobject]@{ id = 'contoso'; displayName = 'Contoso' }
            WhatIf = $false; ChangeGuard = $false; ActiveChange = 0; ApprovedChanges = $null
        }
        Set-StrictMode -Version 3.0
        @(& (Join-Path $repoRoot 'actions' 'config.backup.run' 'action.ps1') -JorContext $context -Parts $Parts 6>$null)
    }

    function Read-Backup([string]$Stamp) {
        Get-Content -LiteralPath (Join-Path $env:JORSHELL_DATA_PATH 'contoso' 'backups' $Stamp 'backup.json') -Raw | ConvertFrom-Json
    }

    function Read-BackupFile([string]$Stamp, [string]$File) {
        Get-Content -LiteralPath (Join-Path $env:JORSHELL_DATA_PATH 'contoso' 'backups' $Stamp $File) -Raw | ConvertFrom-Json
    }

    # What the fake tenant returns, per Graph path; the tests change it between backups.
    $global:JorTestGraph = @{
        'roleManagement/directory/roleDefinitions?$select=id,templateId,displayName' = @([pscustomobject]@{ id = $role; templateId = $role; displayName = 'Global Administrator' })
        'identity/conditionalAccess/namedLocations'                                    = @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.ipNamedLocation'; id = $loc; displayName = 'Kantoor'; modifiedDateTime = '2026-12-01T10:00:00Z'; isTrusted = $true })
        'policies/authenticationStrengthPolicies'                                      = @(
            [pscustomobject]@{ id = '00000000-0000-0000-0000-000000000002'; displayName = 'Multifactor authentication'; policyType = 'builtIn' }
            [pscustomobject]@{ id = '66666666-6666-4666-8666-666666666666'; displayName = 'Alleen FIDO2'; policyType = 'custom'; allowedCombinations = @('fido2') }
        )
        'identity/conditionalAccess/policies'                                          = @(
            [pscustomobject]@{
                id = $p1; displayName = 'MFA voor iedereen'; state = 'enabled'; '@odata.etag' = 'x'
                conditions = [pscustomobject]@{
                    users        = [pscustomobject]@{ includeUsers = @('All'); excludeUsers = @($usr); includeGroups = @(); excludeGroups = @($grp); includeRoles = @($role) }
                    applications = [pscustomobject]@{ includeApplications = @($app); excludeApplications = @() }
                    locations    = [pscustomobject]@{ includeLocations = @('All'); excludeLocations = @($loc) }
                }
            }
            [pscustomobject]@{ id = $p2; displayName = 'MFA voor iedereen'; state = 'disabled' }
            [pscustomobject]@{ id = $p3; displayName = 'Blok: legacy/auth?'; state = 'enabledForReportingButNotEnforced' }
        )
        'deviceManagement/configurationPolicies'                                       = @([pscustomobject]@{ id = 'sc1'; name = 'Win - BitLocker'; platforms = 'windows10'; lastModifiedDateTime = '2026-12-01T10:00:00Z' })
        'deviceManagement/configurationPolicies/sc1/settings'                          = @([pscustomobject]@{ id = '0'; settingInstance = [pscustomobject]@{ settingDefinitionId = 'device_vendor_msft_bitlocker_requiredeviceencryption'; choiceSettingValue = [pscustomobject]@{ value = 'on' } } })
        'deviceManagement/deviceConfigurations'                                        = @()
        'deviceManagement/deviceCompliancePolicies?$expand=scheduledActionsForRule($expand=scheduledActionConfigurations)' = @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.windows10CompliancePolicy'; id = 'cp1'; displayName = 'Win - Basis'; version = 3 })
        'deviceAppManagement/mobileApps?$select=id,displayName,publisher,isAssigned'   = @(
            [pscustomobject]@{ '@odata.type' = '#microsoft.graph.win32LobApp'; id = 'app1'; displayName = '7-Zip'; publisher = 'Igor Pavlov'; isAssigned = $true }
            [pscustomobject]@{ '@odata.type' = '#microsoft.graph.officeSuiteApp'; id = 'app2'; displayName = 'Office'; publisher = 'Microsoft'; isAssigned = $false }
        )
        'policies/authenticationMethodsPolicy'                                         = [pscustomobject]@{ id = 'authenticationMethodsPolicy'; displayName = 'Authentication Methods Policy'; authenticationMethodConfigurations = @([pscustomobject]@{ id = 'Fido2'; state = 'enabled' }) }
        'policies/authorizationPolicy'                                                 = [pscustomobject]@{ id = 'authorizationPolicy'; allowInvitesFrom = 'adminsAndGuestInviters'; defaultUserRolePermissions = [pscustomobject]@{ allowedToCreateApps = $false } }
        'policies/identitySecurityDefaultsEnforcementPolicy'                           = [pscustomobject]@{ id = '00000000-0000-0000-0000-000000000005'; isEnabled = $false }
        'roleManagement/directory/roleAssignments?$expand=principal'                   = @(
            [pscustomobject]@{ id = 'ra1'; roleDefinitionId = $role; principalId = $usr; directoryScopeId = '/'; principal = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = $usr; displayName = 'Anna'; userPrincipalName = 'anna@contoso.example' } }
        )
    }
    $global:JorTestAssignments = @{
        "deviceManagement/configurationPolicies/sc1/assignments"   = @([pscustomobject]@{ id = 'sc1_a'; target = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = $grp } })
        "deviceAppManagement/mobileApps/app1/assignments"          = @([pscustomobject]@{ id = 'app1_a'; intent = 'required'; target = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = $grp } })
    }
    $global:JorTestDirectory = @{
        $grp = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.group'; id = $grp; displayName = 'BreakGlass' }
        $usr = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = $usr; displayName = 'Anna'; userPrincipalName = 'anna@contoso.example' }
    }
}

AfterAll {
    Remove-Item Env:\JORSHELL_CHILD, Env:\JORSHELL_DATA_PATH -ErrorAction SilentlyContinue
    Remove-Variable -Scope Global -Name JorTestGraph, JorTestAssignments, JorTestDirectory, JorTestStamp -ErrorAction SilentlyContinue
}

Describe 'config.backup.run' {
    BeforeEach {
        Mock Write-JorLog { }
        Mock Publish-JorRunFile { }
        Mock Invoke-JorGraph { throw "Onverwachte aanroep: $Method $Uri" }
        Mock Invoke-JorGraph -ParameterFilter { $global:JorTestGraph.ContainsKey($Uri) } { $global:JorTestGraph[$Uri] }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -eq 'deviceManagement/assignmentFilters' } { throw 'Graph-fout 403 Forbidden: geen Intune-licentie' }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -eq 'directoryObjects/getByIds' -and $Method -eq 'POST' -and $ReadOnlyPost } {
            foreach ($id in $Body.ids) { if ($global:JorTestDirectory.ContainsKey($id)) { $global:JorTestDirectory[$id] } }
        }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -eq "servicePrincipals(appId='00000002-0000-0ff1-ce00-000000000000')?`$select=displayName" } { [pscustomobject]@{ displayName = 'Office 365 Exchange Online' } }
        Mock Invoke-JorGraphBatch {
            foreach ($request in $Request) {
                [pscustomobject]@{ Id = $request.id; Status = 200; Body = [pscustomobject]@{ value = @($global:JorTestAssignments[$request.url] | Where-Object { $_ }) } }
            }
        }
    }

    It 'stores one file per object with the names of what it refers to, and skips a type it cannot read' {
        $rows = Invoke-Backup '20261213-100000'

        $backup = Read-Backup '20261213-100000'
        $backup.schema | Should -Be 1
        $backup.tenant | Should -Be 'contoso'
        ($backup.types | Where-Object type -EQ 'intune-filters').error | Should -Match '403'
        ($backup.types | Where-Object type -EQ 'ca-authstrengths').count | Should -Be 1
        ($backup.types | Where-Object type -EQ 'intune-appassignments').count | Should -Be 1
        $backup.items.file | Should -Contain 'ca-policies/MFA voor iedereen.json'
        $backup.items.file | Should -Contain "ca-policies/MFA voor iedereen-$p2.json"
        $backup.items.file | Should -Contain 'ca-policies/Blok- legacy-auth.json'
        $backup.items.file | Should -Contain 'entra-authorization/Gebruikersinstellingen (authorization policy).json'

        $policy = Read-BackupFile '20261213-100000' 'ca-policies/MFA voor iedereen.json'
        $policy.object.PSObject.Properties.Name | Should -Not -Contain '@odata.etag'
        $policy.names.$grp.name | Should -Be 'BreakGlass'
        $policy.names.$grp.kind | Should -Be 'group'
        $policy.names.$usr.name | Should -Be 'anna@contoso.example'
        $policy.names.$loc.kind | Should -Be 'ca-namedlocations'
        $policy.names.$role.name | Should -Be 'Global Administrator'
        $policy.names.$app.name | Should -Be 'Office 365 Exchange Online'

        $catalog = Read-BackupFile '20261213-100000' 'intune-settingscatalog/Win - BitLocker.json'
        $catalog.object.settings[0].settingInstance.choiceSettingValue.value | Should -Be 'on'
        $catalog.object.assignments[0].target.groupId | Should -Be $grp
        $catalog.names.$grp.name | Should -Be 'BreakGlass'
        (Read-BackupFile '20261213-100000' 'entra-roles/Global Administrator.json').object.members[0].name | Should -Be 'anna@contoso.example'
        (Read-BackupFile '20261213-100000' 'ca-namedlocations/Kantoor.json').object.'@odata.type' | Should -Be '#microsoft.graph.ipNamedLocation'

        ($rows | Where-Object Change -Like 'Overgeslagen*').Type | Should -Be 'Toewijzingsfilter'
        @($rows | Where-Object { $_.Change -and $_.Change -notlike 'Overgeslagen*' }) | Should -BeNullOrEmpty
        Should -Invoke Publish-JorRunFile -ParameterFilter { $Name -eq 'backup-contoso-20261213-100000.zip' -and (Test-Path -LiteralPath $Path) } -Times 1 -Exactly
    }

    It 'shows what is new, changed and removed since the previous backup' {
        $global:JorTestGraph['identity/conditionalAccess/namedLocations'][0].displayName = 'Kantoor Utrecht'
        $global:JorTestGraph['deviceManagement/configurationPolicies'][0].lastModifiedDateTime = '2026-12-13T09:00:00Z'
        $global:JorTestGraph['identity/conditionalAccess/policies'] = @($global:JorTestGraph['identity/conditionalAccess/policies'] | Where-Object id -NE $p3)
        $global:JorTestGraph['deviceManagement/deviceCompliancePolicies?$expand=scheduledActionsForRule($expand=scheduledActionConfigurations)'] += [pscustomobject]@{ id = 'cp2'; displayName = 'iOS - Basis'; version = 1 }

        $rows = Invoke-Backup '20261213-110000'

        ($rows | Where-Object Name -EQ 'Kantoor Utrecht').Change | Should -Be 'Gewijzigd'
        ($rows | Where-Object Name -EQ 'Win - BitLocker').Change | Should -Be 'Gelijk'
        ($rows | Where-Object Name -EQ 'Blok: legacy/auth?').Change | Should -Be 'Verwijderd'
        ($rows | Where-Object Name -EQ 'iOS - Basis').Change | Should -Be 'Nieuw'
        ($rows | Where-Object Name -EQ 'Win - Basis').Change | Should -Be 'Gelijk'
        ($rows | Where-Object Type -EQ 'Toewijzingsfilter').Change | Should -BeLike 'Overgeslagen*'
        Should -Invoke Write-JorLog -ParameterFilter { $Message -like '*20261213-100000: 1 nieuw, 1 gewijzigd, 1 verwijderd.' } -Times 1 -Exactly
    }

    It 'reads only the chosen part and compares only that part' {
        $rows = Invoke-Backup '20261213-120000' 'ca'

        Should -Invoke Invoke-JorGraph -ParameterFilter { $Uri -like 'deviceManagement/*' -or $Uri -like 'deviceAppManagement/*' -or $Uri -like 'policies/authorization*' } -Times 0 -Exactly
        $rows.Type | Select-Object -Unique | Should -Be @('Named location', 'Authentication strength', 'CA-policy')
        $rows | Where-Object Change -NE 'Gelijk' | Should -BeNullOrEmpty
    }
}
