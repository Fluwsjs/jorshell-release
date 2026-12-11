[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The Graph mock reads the test state from a global variable.')]
param()

# User 360: the overview and the sign-in diagnosis. Graph is mocked: no test talks to a tenant.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CHILD = '1'
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force

    function Get-SignIn([int]$Code, [string]$Ip = '203.0.113.1', [string]$Country = 'NL', [string]$Client = 'Browser', [string]$Policy, [int]$HoursAgo = 1) {
        [pscustomobject]@{
            createdDateTime   = (Get-Date).ToUniversalTime().AddHours(-$HoursAgo).ToString('yyyy-MM-ddTHH:mm:ssZ')
            appDisplayName    = 'Office 365'
            clientAppUsed     = $Client
            ipAddress         = $Ip
            location          = [pscustomobject]@{ city = 'Utrecht'; countryOrRegion = $Country }
            deviceDetail      = [pscustomobject]@{ displayName = 'LAPTOP-1'; operatingSystem = 'Windows10'; browser = 'Edge' }
            status            = [pscustomobject]@{ errorCode = $Code; failureReason = "reden $Code" }
            authenticationRequirement = 'multiFactorAuthentication'
            conditionalAccessStatus   = $(if ($Policy) { 'failure' } else { 'success' })
            appliedConditionalAccessPolicies = @(if ($Policy) { [pscustomobject]@{ displayName = $Policy; result = 'failure' } })
        }
    }

    $defaultUser = [pscustomobject]@{
        id = '11111111-1111-1111-1111-111111111111'; displayName = 'Anna'; userPrincipalName = 'anna@contoso.example'; accountEnabled = $true; userType = 'Member'
        onPremisesSyncEnabled = $null; passwordPolicies = 'DisablePasswordExpiration'; proxyAddresses = @('SMTP:anna@contoso.example', 'smtp:a@contoso.example', 'SIP:anna@contoso.example')
        businessPhones = @()
    }
}

AfterAll {
    Remove-Item Env:\JORSHELL_CHILD -ErrorAction SilentlyContinue
}

Describe 'Get-JorUserOverview' {
    BeforeEach {
        Mock Get-JorTenant -ModuleName JorShell.Core { [pscustomobject]@{ id = 'contoso'; displayName = 'Contoso'; authMode = 'delegated' } }
        Mock Get-JorDirectoryToken -ModuleName JorShell.Core { 'token' }
        Mock Write-JorAudit -ModuleName JorShell.Core { }
        Mock Invoke-JorDirectoryBatch -ModuleName JorShell.Core {
            $g = $global:userOverviewGraph
            $result = @{}
            foreach ($key in $Requests.Keys) {
                $result[$key] = switch ($key) {
                    'user' { if ($g.User) { @{ Status = 200; Body = $g.User } } else { @{ Status = 404; Body = $null } } }
                    'activity' { @{ Status = 200; Body = [pscustomobject]@{ signInActivity = [pscustomobject]@{ lastSignInDateTime = '2026-12-01T08:00:00Z'; lastSuccessfulSignInDateTime = '2026-12-01T08:00:00Z' } } } }
                    'manager' { @{ Status = 404; Body = $null } }
                    'groups' { @{ Status = 200; Body = [pscustomobject]@{ value = @([pscustomobject]@{ id = 'g1'; displayName = 'Sales'; groupTypes = @('Unified'); mailEnabled = $true; securityEnabled = $false }) } } }
                    'roles' { @{ Status = 200; Body = [pscustomobject]@{ value = @([pscustomobject]@{ directoryScopeId = '/'; roleDefinition = [pscustomobject]@{ displayName = 'Helpdesk Administrator' } }) } } }
                    'authMethods' { @{ Status = 200; Body = [pscustomobject]@{ value = @($g.Methods) } } }
                    'licenses' { @{ Status = 200; Body = [pscustomobject]@{ value = @($g.Licenses) } } }
                    'devices' { @{ Status = 200; Body = [pscustomobject]@{ value = @($g.Devices) } } }
                    'risk' { if ($g.Risk) { @{ Status = 200; Body = $g.Risk } } else { @{ Status = 404; Body = $null } } }
                    'signIns' {
                        if ($g.SignInStatus -eq 200) { @{ Status = 200; Body = [pscustomobject]@{ value = @($g.SignIns) } } }
                        else { @{ Status = $g.SignInStatus; Body = [pscustomobject]@{ error = [pscustomobject]@{ message = 'Tenant does not have a premium license' } } } }
                    }
                }
            }
            $result
        }
        $global:userOverviewGraph = @{
            User = $defaultUser; SignIns = @(); SignInStatus = 200; Risk = $null; Devices = @()
            Methods = @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.passwordAuthenticationMethod' }, [pscustomobject]@{ '@odata.type' = '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod'; displayName = 'iPhone' })
            Licenses = @([pscustomobject]@{ skuPartNumber = 'SPE_E5' })
        }
    }

    AfterAll {
        Remove-Variable -Name userOverviewGraph -Scope Global -ErrorAction SilentlyContinue
    }

    It 'collects the user, groups, roles, methods and licenses and audits the view' {
        $overview = Get-JorUserOverview -Tenant contoso -User anna@contoso.example
        $overview.user.userPrincipalName | Should -Be 'anna@contoso.example'
        $overview.user.passwordNeverExpires | Should -BeTrue
        @($overview.user.aliases) | Should -Be @('a@contoso.example')
        $overview.groups[0].kind | Should -Be 'Microsoft 365'
        $overview.roles[0].name | Should -Be 'Helpdesk Administrator'
        $overview.roles[0].scope | Should -Be 'Hele tenant'
        @($overview.authMethods.label) | Should -Contain 'Microsoft Authenticator'
        $overview.licenses[0].name | Should -Be 'Microsoft 365 E5'
        $overview.sections.risk.available | Should -BeTrue
        Should -Invoke Write-JorAudit -ModuleName JorShell.Core -Times 1 -ParameterFilter { $Action -eq 'jorshell.users.view' -and $Parameters.user -eq 'anna@contoso.example' }
    }

    It 'throws a clear error for an unknown user' {
        $global:userOverviewGraph.User = $null
        { Get-JorUserOverview -Tenant contoso -User nobody@contoso.example } | Should -Throw '*bestaat niet*'
    }

    It 'refuses a user value that could change the Graph path' {
        { Get-JorUserOverview -Tenant contoso -User '../groups' } | Should -Throw
        { Get-JorUserOverview -Tenant contoso -User 'a@b.example?$select=x' } | Should -Throw
    }

    It 'reports no problems for a healthy user' {
        $global:userOverviewGraph.SignIns = @(Get-SignIn 0; Get-SignIn 50074)
        $overview = Get-JorUserOverview -Tenant contoso -User anna@contoso.example
        $overview.signIns.Count | Should -Be 2
        @($overview.signIns.status) | Should -Contain 'interrupt'
        @($overview.diagnosis).Count | Should -Be 1
        $overview.diagnosis[0].severity | Should -Be 'ok'
    }

    It 'explains a locked account and offers a password reset' {
        $global:userOverviewGraph.SignIns = @(Get-SignIn 50053; Get-SignIn 50053 -HoursAgo 2; Get-SignIn 0 -HoursAgo 30)
        $overview = Get-JorUserOverview -Tenant contoso -User anna@contoso.example
        $finding = $overview.diagnosis[0]
        $finding.severity | Should -Be 'error'
        $finding.title | Should -Be 'Account tijdelijk vergrendeld'
        $finding.detail | Should -BeLike '2x*'
        $finding.action.id | Should -Be 'entra.users.password.reset'
        $finding.action.values.Users | Should -Be 'anna@contoso.example'
    }

    It 'calls many wrong passwords from many countries a likely attack' {
        $global:userOverviewGraph.SignIns = @(1..6 | ForEach-Object { Get-SignIn 50126 -Ip "198.51.100.$_" -Country @('RU', 'CN', 'BR', 'US', 'NG', 'VN')[$_ - 1] })
        $overview = Get-JorUserOverview -Tenant contoso -User anna@contoso.example
        $overview.diagnosis[0].severity | Should -Be 'error'
        $overview.diagnosis[0].advice | Should -BeLike '*wachtwoordaanval*'
    }

    It 'names the Conditional Access policy that blocks' {
        $global:userOverviewGraph.SignIns = @(Get-SignIn 53003 -Policy 'Blokkeer buiten NL')
        $overview = Get-JorUserOverview -Tenant contoso -User anna@contoso.example
        $overview.diagnosis[0].detail | Should -BeLike '*Blokkeer buiten NL*'
        $overview.signIns[0].blockedBy | Should -Be @('Blokkeer buiten NL')
    }

    It 'flags legacy authentication, a disabled account, missing MFA and a risky user' {
        $user = $defaultUser.PSObject.Copy()
        $user.accountEnabled = $false
        $global:userOverviewGraph.User = $user
        $global:userOverviewGraph.Methods = @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.passwordAuthenticationMethod' })
        $global:userOverviewGraph.SignIns = @(Get-SignIn 0 -Client 'IMAP4')
        $global:userOverviewGraph.Risk = [pscustomobject]@{ riskLevel = 'high'; riskState = 'atRisk'; riskDetail = 'none'; riskLastUpdatedDateTime = '2026-12-01T00:00:00Z' }
        $diagnosis = @((Get-JorUserOverview -Tenant contoso -User anna@contoso.example).diagnosis)
        $titles = @($diagnosis.title)
        $titles | Should -Contain 'Account is uitgeschakeld'
        $titles | Should -Contain 'Geen MFA-methode geregistreerd'
        $titles | Should -Contain 'Verouderde aanmeldprotocollen'
        $titles | Should -Contain 'Gebruiker staat op risico (high)'
        $risk = $diagnosis | Where-Object title -EQ 'Gebruiker staat op risico (high)'
        $risk.action.id | Should -Be 'workflow.compromised'
        $risk.action.values.User | Should -Be 'anna@contoso.example'
    }

    It 'offers to sync the devices of the user for a non-compliant device' {
        $global:userOverviewGraph.SignIns = @(Get-SignIn 53000)
        $global:userOverviewGraph.Devices = @([pscustomobject]@{ id = 'd1'; deviceName = 'LAPTOP-1' }, [pscustomobject]@{ id = 'd2'; deviceName = 'LAPTOP-2' })
        $finding = (Get-JorUserOverview -Tenant contoso -User anna@contoso.example).diagnosis[0]
        $finding.action.id | Should -Be 'intune.devices.action'
        $finding.action.values.Devices | Should -Be "LAPTOP-1`nLAPTOP-2"
        $finding.detail | Should -Not -Match 'T\d\d:\d\d:\d\dZ'
    }

    It 'keeps working without sign-in logs and says why' {
        $global:userOverviewGraph.SignInStatus = 403
        $overview = Get-JorUserOverview -Tenant contoso -User anna@contoso.example
        $overview.sections.signIns.available | Should -BeFalse
        $overview.sections.signIns.message | Should -BeLike '*premium license*'
        @($overview.diagnosis.title) | Should -Contain 'Aanmeldingen niet beschikbaar'
        $overview.licenses.Count | Should -Be 1
    }

    It 'does not offer a cloud password reset for an account from on-prem AD' {
        $user = $defaultUser.PSObject.Copy()
        $user.onPremisesSyncEnabled = $true
        $global:userOverviewGraph.User = $user
        $global:userOverviewGraph.SignIns = @(Get-SignIn 50126)
        $finding = (Get-JorUserOverview -Tenant contoso -User anna@contoso.example).diagnosis[0]
        $finding.action | Should -BeNullOrEmpty
        $finding.advice | Should -BeLike '*on-prem AD*'
    }
}

Describe 'Invoke-JorDirectoryBatch' {
    It 'sends only GET requests in one batch to Graph' {
        Mock Invoke-JorDirectoryBatchRaw -ModuleName JorShell.Core { [pscustomobject]@{ Status = 200; Body = [pscustomobject]@{ responses = @([pscustomobject]@{ id = 'a'; status = 200; body = [pscustomobject]@{ ok = 1 } }) } } }
        $result = & (Get-Module JorShell.Core) { Invoke-JorDirectoryBatch -Token t -Requests ([ordered]@{ a = 'users/x' }) }
        $result['a'].Status | Should -Be 200
        Should -Invoke Invoke-JorDirectoryBatchRaw -ModuleName JorShell.Core -Times 1 -ParameterFilter {
            ($Body | ConvertFrom-Json).requests[0].method -eq 'GET' -and ($Body | ConvertFrom-Json).requests[0].url -eq '/users/x'
        }
    }

    It 'refuses more than 20 requests' {
        $many = [ordered]@{}
        1..21 | ForEach-Object { $many["r$_"] = 'users' }
        { & (Get-Module JorShell.Core) { param($R) Invoke-JorDirectoryBatch -Token t -Requests $R } $many } | Should -Throw '*maximaal 20*'
    }
}

Describe 'Get-JorSignInErrorInfo' {
    It 'explains known codes and passes on the reason of unknown ones' {
        $known = & (Get-Module JorShell.Core) { Get-JorSignInErrorInfo -Code 50057 }
        $known.Title | Should -Be 'Account uitgeschakeld'
        $known.Action | Should -Be 'entra.users.signin.set'
        (& (Get-Module JorShell.Core) { Get-JorSignInErrorInfo -Code 50076 }).Kind | Should -Be 'interrupt'
        $unknown = & (Get-Module JorShell.Core) { Get-JorSignInErrorInfo -Code 123456 -FailureReason 'Iets raars' }
        $unknown.Title | Should -Be 'Fout 123456'
        $unknown.Advice | Should -BeLike '*Iets raars*'
    }
}
