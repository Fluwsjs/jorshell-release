[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CONFIG_PATH = Join-Path $TestDrive 'config'
    $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'data'
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force -Global
    Import-Module Microsoft.Graph.Authentication -Global
    Import-Module (Join-Path $repoRoot 'setup' 'JorShell.Setup.psm1') -Force

    function Get-TestCertificate([string]$Subject = 'CN=JorShell-Test', [int]$Months = 12) {
        $rsa = [System.Security.Cryptography.RSA]::Create(2048)
        $request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
            $Subject, $rsa, [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $request.CreateSelfSigned([datetimeoffset]::UtcNow.AddMinutes(-5), [datetimeoffset]::UtcNow.AddMonths($Months))
    }
}

AfterAll {
    Remove-Item Env:\JORSHELL_CONFIG_PATH, Env:\JORSHELL_DATA_PATH -ErrorAction SilentlyContinue
}

Describe 'Resolve-JorAppRole' {
    It 'maps names to application roles and reports unknown names' {
        $sp = [pscustomobject]@{
            appRoles = @(
                [pscustomobject]@{ id = 'r1'; value = 'User.Read.All'; allowedMemberTypes = @('Application') }
                [pscustomobject]@{ id = 'r2'; value = 'Delegated.Only'; allowedMemberTypes = @('User') }
            )
        }
        $result = Resolve-JorAppRole -ServicePrincipal $sp -Name 'User.Read.All', 'Delegated.Only', 'Does.Not.Exist'
        $result.Resolved.name | Should -Be @('User.Read.All')
        $result.Resolved.id | Should -Be @('r1')
        $result.Unknown | Should -Be @('Delegated.Only', 'Does.Not.Exist')
    }
}

Describe 'Get-JorDesiredKeyCredential' {
    BeforeAll {
        $certificate = Get-TestCertificate
        $thumbprintId = [Convert]::ToBase64String([Convert]::FromHexString($certificate.Thumbprint))
    }

    It 'adds the certificate to an app without keys' {
        $plan = Get-JorDesiredKeyCredential -Existing @() -Certificate $certificate
        $plan.Added | Should -BeTrue
        @($plan.KeyCredentials).Count | Should -Be 1
        $plan.KeyCredentials[0].key | Should -Be ([Convert]::ToBase64String($certificate.RawData))
        $plan.KeyCredentials[0].type | Should -Be 'AsymmetricX509Cert'
    }

    It 'keeps valid keys by keyId, drops expired keys and does not add the certificate twice' {
        $existing = @(
            [pscustomobject]@{ keyId = 'k1'; type = 'AsymmetricX509Cert'; usage = 'Verify'; displayName = 'old'; customKeyIdentifier = 'xx'; startDateTime = '2020-01-01T00:00:00Z'; endDateTime = '2021-01-01T00:00:00Z'; key = $null }
            [pscustomobject]@{ keyId = 'k2'; type = 'AsymmetricX509Cert'; usage = 'Verify'; displayName = 'current'; customKeyIdentifier = $thumbprintId; startDateTime = '2026-01-01T00:00:00Z'; endDateTime = '2099-01-01T00:00:00Z'; key = $null }
        )
        $plan = Get-JorDesiredKeyCredential -Existing $existing -Certificate $certificate
        $plan.Added | Should -BeFalse
        $plan.Removed | Should -Be 1
        @($plan.KeyCredentials).keyId | Should -Be @('k2')
    }
}

Describe 'Compare-JorAppRoleAssignment' {
    It 'adds missing and removes extra assignments on managed resources only' {
        $existing = @(
            [pscustomobject]@{ id = 'a1'; resourceId = 'graph'; appRoleId = 'keep' }
            [pscustomobject]@{ id = 'a2'; resourceId = 'graph'; appRoleId = 'extra' }
            [pscustomobject]@{ id = 'a3'; resourceId = 'other-api'; appRoleId = 'foreign' }
        )
        $desired = @(
            [pscustomobject]@{ resourceId = 'graph'; appRoleId = 'keep'; name = 'Keep' }
            [pscustomobject]@{ resourceId = 'graph'; appRoleId = 'new'; name = 'New' }
        )
        $result = Compare-JorAppRoleAssignment -Existing $existing -Desired $desired -ManagedResourceId 'graph'
        @($result.ToAdd).name | Should -Be @('New')
        @($result.ToRemove).id | Should -Be @('a2')
    }
}

Describe 'Invoke-JorTenantAppSetup (mocked Graph)' {
    BeforeAll {
        $tenantGuid = '11111111-2222-3333-4444-555555555555'
        $allNames = @((Get-JorAppPermission -Role Reader).Graph) + @((Get-JorAppPermission -Role Operator).Graph) | Select-Object -Unique
        # Domain.Read.All is left out on purpose: the setup must warn and continue.
        $graphRoles = @($allNames | Where-Object { $_ -ne 'Domain.Read.All' } | ForEach-Object {
                [pscustomobject]@{ id = [guid]::NewGuid().ToString(); value = $_; allowedMemberTypes = @('Application') }
            })
        $readerExpected = @((Get-JorAppPermission -Role Reader).Graph | Where-Object { $_ -ne 'Domain.Read.All' }).Count + 1
        $operatorExpected = @((Get-JorAppPermission -Role Operator).Graph | Where-Object { $_ -ne 'Domain.Read.All' }).Count + 1

        Mock -ModuleName JorShell.Setup Connect-MgGraph { }
        Mock -ModuleName JorShell.Setup Disconnect-MgGraph { }
        Mock -ModuleName JorShell.Setup Get-MgContext { [pscustomobject]@{ TenantId = $tenantGuid; Account = 'admin@contosotest.onmicrosoft.com' } }
        Mock -ModuleName JorShell.Setup New-SelfSignedCertificate { Get-TestCertificate -Subject $Subject }
        Mock -ModuleName JorShell.Setup Write-Host { }
        Mock -ModuleName JorShell.Setup Start-Sleep { }
        Mock -ModuleName JorShell.Setup Invoke-MgGraphRequest {
            $path = [uri]::UnescapeDataString(([uri]$Uri).PathAndQuery)
            switch -Regex ("$Method $path") {
                '^GET /v1\.0/organization' {
                    return [pscustomobject]@{ value = @([pscustomobject]@{
                                id = $tenantGuid; displayName = 'Contoso (test)'
                                verifiedDomains = @(
                                    [pscustomobject]@{ name = 'contosotest.onmicrosoft.com'; isInitial = $true; isDefault = $false }
                                    [pscustomobject]@{ name = 'contoso.example'; isInitial = $false; isDefault = $true }
                                )
                            }) }
                }
                "^GET /v1\.0/servicePrincipals\(appId='00000003" { return [pscustomobject]@{ id = 'graph-sp'; appId = '00000003-0000-0000-c000-000000000000'; appRoles = $graphRoles } }
                "^GET /v1\.0/servicePrincipals\(appId='00000002" {
                    return [pscustomobject]@{ id = 'exo-sp'; appId = '00000002-0000-0ff1-ce00-000000000000'; appRoles = @(
                            [pscustomobject]@{ id = 'dc50a0fb-09a3-484d-be87-e023b12c6440'; value = 'Exchange.ManageAsApp'; allowedMemberTypes = @('Application') }) }
                }
                '^GET /v1\.0/applications\?' { return [pscustomobject]@{ value = @() } }
                '^POST /v1\.0/applications$' { return [pscustomobject]@{ id = [guid]::NewGuid().ToString(); appId = [guid]::NewGuid().ToString() } }
                '^GET /v1\.0/servicePrincipals\?' { return [pscustomobject]@{ value = @() } }
                '^POST /v1\.0/servicePrincipals$' { return [pscustomobject]@{ id = [guid]::NewGuid().ToString() } }
                '^GET /v1\.0/servicePrincipals/.+/appRoleAssignments' { return [pscustomobject]@{ value = @() } }
                '^POST /v1\.0/servicePrincipals/.+/appRoleAssignedTo' { return [pscustomobject]@{ id = 'assignment' } }
                '^GET /v1\.0/roleManagement/directory/roleAssignments' { return [pscustomobject]@{ value = @() } }
                "^GET /v1\.0/roleManagement/directory/roleDefinitions.*displayName eq '([^']+)'" {
                    return [pscustomobject]@{ value = @([pscustomobject]@{ id = "def-$($Matches[1])"; displayName = $Matches[1] }) }
                }
                '^POST /v1\.0/roleManagement/directory/roleAssignments' { return [pscustomobject]@{ id = 'role-assignment' } }
                default { throw "Onverwachte Graph-aanroep in test: $Method $path" }
            }
        }
    }

    It 'changes nothing with -WhatIf' {
        $result = Invoke-JorTenantAppSetup -TenantId $tenantGuid -Id 'contoso-test' -WhatIf -Confirm:$false
        $result.WhatIf | Should -BeTrue
        Should -Invoke -ModuleName JorShell.Setup Invoke-MgGraphRequest -Times 0 -ParameterFilter { $Method -ne 'GET' }
        Should -Invoke -ModuleName JorShell.Setup New-SelfSignedCertificate -Times 0
        Test-Path (Join-Path $env:JORSHELL_CONFIG_PATH 'tenants.json') | Should -BeFalse
    }

    It 'creates both apps, grants consent and directory roles, and stores the profile' {
        $result = Invoke-JorTenantAppSetup -TenantId $tenantGuid -Id 'contoso-test' -AccentColor '#14b8a6' -Force -Confirm:$false
        $result.ConsentNeeded | Should -BeFalse
        @($result.Apps).Count | Should -Be 2
        $result.Apps[0].unknown | Should -Be @('Domain.Read.All')

        Should -Invoke -ModuleName JorShell.Setup New-SelfSignedCertificate -Times 2 -Exactly
        Should -Invoke -ModuleName JorShell.Setup Invoke-MgGraphRequest -Times 2 -Exactly -ParameterFilter { $Method -eq 'POST' -and $Uri -match '/applications$' }
        Should -Invoke -ModuleName JorShell.Setup Invoke-MgGraphRequest -Times ($readerExpected + $operatorExpected) -Exactly -ParameterFilter { $Method -eq 'POST' -and $Uri -match 'appRoleAssignedTo$' }
        Should -Invoke -ModuleName JorShell.Setup Invoke-MgGraphRequest -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' -and $Uri -match 'roleAssignments$' -and $Body -match 'def-Global Reader' }
        Should -Invoke -ModuleName JorShell.Setup Invoke-MgGraphRequest -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' -and $Uri -match 'roleAssignments$' -and $Body -match 'def-Exchange Recipient Administrator' }
        # The new certificate's public key is uploaded with the app; the private key never leaves the store.
        Should -Invoke -ModuleName JorShell.Setup Invoke-MgGraphRequest -Times 2 -Exactly -ParameterFilter { $Method -eq 'POST' -and $Uri -match '/applications$' -and $Body -match '"keyCredentials":\[\{' -and $Body -match 'AzureADMyOrg' }

        $tenant = Get-JorTenant -Id 'contoso-test'
        $tenant.tenantId | Should -Be $tenantGuid
        $tenant.initialDomain | Should -Be 'contosotest.onmicrosoft.com'
        $tenant.primaryDomain | Should -Be 'contoso.example'
        $tenant.accentColor | Should -Be '#14B8A6'
        $tenant.apps.reader.certThumbprint | Should -Match '^[0-9A-F]{40}$'
        $tenant.authMode | Should -Be 'app'
        $tenant.apps.operator.appId | Should -Not -Be $tenant.apps.reader.appId

        $audit = Get-JorAuditEntry -Action 'jorshell.setup.tenantapp' -Last 1
        $audit.result | Should -Be 'Success'
    }

    It 'is idempotent: a second run creates nothing and revokes nothing without -RemoveExtra' {
        $certs = @{ Reader = Get-TestCertificate -Subject 'CN=JorShell-Reader-reuse'; Operator = Get-TestCertificate -Subject 'CN=JorShell-Operator-reuse' }
        $readerThumbprint = (Get-JorTenant -Id 'contoso-test').apps.reader.certThumbprint
        $appIds = @{ Reader = 'aaaaaaaa-0000-0000-0000-000000000001'; Operator = 'aaaaaaaa-0000-0000-0000-000000000002' }
        $assigned = @($graphRoles | ForEach-Object { [pscustomobject]@{ id = "as-$($_.id)"; resourceId = 'graph-sp'; appRoleId = $_.id } }) +
            [pscustomobject]@{ id = 'as-exo'; resourceId = 'exo-sp'; appRoleId = 'dc50a0fb-09a3-484d-be87-e023b12c6440' }
        Mock -ModuleName JorShell.Setup Get-JorUsableCertificate { if ($Thumbprint -eq $readerThumbprint) { $certs.Reader } else { $certs.Operator } }
        Mock -ModuleName JorShell.Setup Invoke-MgGraphRequest {
            $path = [uri]::UnescapeDataString(([uri]$Uri).PathAndQuery)
            switch -Regex ("$Method $path") {
                '^GET /v1\.0/organization' {
                    return [pscustomobject]@{ value = @([pscustomobject]@{ id = $tenantGuid; displayName = 'Contoso (test)'; verifiedDomains = @(
                                    [pscustomobject]@{ name = 'contosotest.onmicrosoft.com'; isInitial = $true; isDefault = $true }) }) }
                }
                "^GET /v1\.0/servicePrincipals\(appId='00000003" { return [pscustomobject]@{ id = 'graph-sp'; appRoles = $graphRoles } }
                "^GET /v1\.0/servicePrincipals\(appId='00000002" {
                    return [pscustomobject]@{ id = 'exo-sp'; appRoles = @([pscustomobject]@{ id = 'dc50a0fb-09a3-484d-be87-e023b12c6440'; value = 'Exchange.ManageAsApp'; allowedMemberTypes = @('Application') }) }
                }
                "^GET /v1\.0/applications\?.*JorShell-(Reader|Operator)" {
                    $role = $Matches[1]
                    $keyId = [Convert]::ToBase64String([Convert]::FromHexString($certs[$role].Thumbprint))
                    return [pscustomobject]@{ value = @([pscustomobject]@{ id = "app-$role"; appId = $appIds[$role]; displayName = "JorShell-$role"; keyCredentials = @(
                                    [pscustomobject]@{ keyId = "k-$role"; type = 'AsymmetricX509Cert'; usage = 'Verify'; displayName = $certs[$role].Subject; customKeyIdentifier = $keyId; startDateTime = '2026-01-01T00:00:00Z'; endDateTime = '2099-01-01T00:00:00Z'; key = $null }) }) }
                }
                '^PATCH /v1\.0/applications/app-(Reader|Operator)$' { return $null }
                "^GET /v1\.0/servicePrincipals\?.*appId eq '(aaaaaaaa-[0-9a-f-]+)'" { return [pscustomobject]@{ value = @([pscustomobject]@{ id = "sp-$($Matches[1])" }) } }
                '^GET /v1\.0/servicePrincipals/sp-[^/]+/appRoleAssignments' { return [pscustomobject]@{ value = $assigned } }
                '^GET /v1\.0/roleManagement/directory/roleAssignments' {
                    return [pscustomobject]@{ value = @(
                            [pscustomobject]@{ id = 'ra1'; roleDefinitionId = 'def-Global Reader'; directoryScopeId = '/' }
                            [pscustomobject]@{ id = 'ra2'; roleDefinitionId = 'def-Exchange Recipient Administrator'; directoryScopeId = '/' }) }
                }
                "^GET /v1\.0/roleManagement/directory/roleDefinitions.*displayName eq '([^']+)'" {
                    return [pscustomobject]@{ value = @([pscustomobject]@{ id = "def-$($Matches[1])"; displayName = $Matches[1] }) }
                }
                default { throw "Onverwachte Graph-aanroep in test: $Method $path" }
            }
        }

        $result = Invoke-JorTenantAppSetup -TenantId $tenantGuid -Id 'contoso-test' -Force -Confirm:$false
        Should -Invoke -ModuleName JorShell.Setup Invoke-MgGraphRequest -Times 0 -Exactly -ParameterFilter { $Method -in 'POST', 'DELETE' }
        Should -Invoke -ModuleName JorShell.Setup Invoke-MgGraphRequest -Times 2 -Exactly -ParameterFilter { $Method -eq 'PATCH' -and $Body -notmatch 'keyCredentials' }
        Should -Invoke -ModuleName JorShell.Setup New-SelfSignedCertificate -Times 0 -Exactly
        # The Reader has the Operator's permissions and role in this fixture: reported, not silently kept.
        (($result.Apps | Where-Object role -EQ 'Reader').warnings -join ' | ') | Should -Match 'Extra recht: .*ReadWrite'
    }

    It 'stops when the signed-in tenant differs from the requested tenant' {
        Mock -ModuleName JorShell.Setup Get-MgContext { [pscustomobject]@{ TenantId = '99999999-9999-9999-9999-999999999999'; Account = 'x' } }
        { Invoke-JorTenantAppSetup -TenantId $tenantGuid -Id 'contoso-test' -Force -Confirm:$false } | Should -Throw '*Gestopt*'
    }
}
