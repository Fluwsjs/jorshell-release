[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CONFIG_PATH = Join-Path $TestDrive 'config'
    $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'data'
    # Behave like a run process: no test may ever open a browser sign-in.
    $env:JORSHELL_CHILD = '1'
    Import-Module Microsoft.Graph.Authentication -Global
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force

    function ConvertTo-TestBase64Url([string]$Text) {
        [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Text)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    }
    function Get-TestToken([string]$TenantId, [string]$Audience = 'https://graph.microsoft.com', [int]$ExpiresInMinutes = 60) {
        $claims = @{ aud = $Audience; tid = $TenantId; upn = 'jordy.admin@contoso.example'; scp = 'User.Read.All'; exp = [DateTimeOffset]::UtcNow.AddMinutes($ExpiresInMinutes).ToUnixTimeSeconds() }
        (ConvertTo-TestBase64Url '{"alg":"none","typ":"JWT"}') + '.' + (ConvertTo-TestBase64Url ($claims | ConvertTo-Json -Compress)) + '.c2ln'
    }

    function Get-TestProfile([string]$Id = 'contoso-test', [string]$TenantId = '11111111-2222-3333-4444-555555555555') {
        @{
            id            = $Id
            displayName   = "Profiel $Id"
            tenantId      = $TenantId
            primaryDomain = 'contoso.example'
            initialDomain = 'contosotest.onmicrosoft.com'
            accentColor   = '#3b82f6'
            isHybrid      = $false
            apps          = @{
                reader   = @{ appId = 'AAAAAAAA-0000-0000-0000-000000000001'; certThumbprint = ('a' * 40) }
                operator = @{ appId = 'aaaaaaaa-0000-0000-0000-000000000002'; certThumbprint = ('b' * 40) }
            }
        }
    }
}

AfterAll {
    Remove-Item Env:\JORSHELL_CONFIG_PATH, Env:\JORSHELL_DATA_PATH, Env:\JORSHELL_CHILD -ErrorAction SilentlyContinue
}

Describe 'Test-JorTenantProfile' {
    It 'accepts a valid profile' {
        @(Test-JorTenantProfile -InputObject (Get-TestProfile)).Count | Should -Be 0
    }

    It 'refuses anything that looks like a secret, nested keys included, but allows a secret name' {
        $tenantProfile = Get-TestProfile
        $tenantProfile.clientSecret = 'abc'
        $tenantProfile.apps.reader.password = 'x'
        $tenantProfile.isHybrid = $true
        $tenantProfile.adServer = 'dc01.contoso.local'
        $tenantProfile.adCredentialSecretName = 'jorshell-contoso-ad'
        $fields = @(Test-JorTenantProfile -InputObject $tenantProfile).Field
        $fields | Should -Contain 'clientSecret'
        $fields | Should -Contain 'apps.reader.password'
        $fields | Should -Not -Contain 'adCredentialSecretName'
    }

    It 'requires separate Reader and Operator app registrations and certificates' {
        $tenantProfile = Get-TestProfile
        $tenantProfile.apps.operator = $tenantProfile.apps.reader.Clone()
        $fields = @(Test-JorTenantProfile -InputObject $tenantProfile).Field
        $fields | Should -Contain 'apps.operator.appId'
        $fields | Should -Contain 'apps.operator.certThumbprint'
    }

    It 'checks the hybrid settings' {
        $tenantProfile = Get-TestProfile
        $tenantProfile.exchangeHybrid = $true
        $fields = @(Test-JorTenantProfile -InputObject $tenantProfile).Field
        $fields | Should -Contain 'isHybrid'
        $fields | Should -Contain 'exchangeServer'
    }

    It 'defaults to your own account, and keeps app sign-in for profiles that already have apps' {
        $own = Get-TestProfile
        $own.Remove('apps')
        InModuleScope JorShell.Core -Parameters @{ P = $own } { param($P) (ConvertTo-JorTenantProfile -InputObject $P).authMode } | Should -Be 'delegated'
        InModuleScope JorShell.Core -Parameters @{ P = (Get-TestProfile) } { param($P) (ConvertTo-JorTenantProfile -InputObject $P).authMode } | Should -Be 'app'
    }

    It 'requires a Reader app for app sign-in and a UPN as sign-in account' {
        $tenantProfile = Get-TestProfile
        $tenantProfile.Remove('apps')
        $tenantProfile.authMode = 'app'
        $tenantProfile.signInAccount = 'not an account'
        $fields = @(Test-JorTenantProfile -InputObject $tenantProfile).Field
        $fields | Should -Contain 'apps.reader.appId'
        $fields | Should -Contain 'signInAccount'
        $tenantProfile.authMode = 'delegated'
        $tenantProfile.signInAccount = 'Jordy.Admin@Klant-A.nl'
        @(Test-JorTenantProfile -InputObject $tenantProfile).Count | Should -Be 0
    }

    It 'checks formats' {
        $problems = Test-JorTenantProfile -InputObject @{ id = '-bad'; displayName = ''; tenantId = 'x'; primaryDomain = 'nodot'; initialDomain = 'contoso.com'; accentColor = 'red' }
        @($problems).Field | Should -Be @('id', 'displayName', 'tenantId', 'primaryDomain', 'initialDomain', 'accentColor')
    }
}

Describe 'Tenant profile storage' {
    BeforeEach {
        Remove-Item (Join-Path $env:JORSHELL_CONFIG_PATH 'tenants.json') -ErrorAction SilentlyContinue
    }

    It 'adds, normalizes and reads a profile' {
        $null = Add-JorTenant -InputObject (Get-TestProfile) -Confirm:$false
        $tenant = Get-JorTenant -Id 'contoso-test'
        $tenant.PSObject.TypeNames | Should -Contain 'JorShell.TenantProfile'
        $tenant.accentColor | Should -Be '#3B82F6'
        $tenant.apps.reader.appId | Should -Be 'aaaaaaaa-0000-0000-0000-000000000001'
        $tenant.apps.reader.certThumbprint | Should -Be ('A' * 40)
    }

    It 'writes nothing with -WhatIf' {
        $null = Add-JorTenant -InputObject (Get-TestProfile) -WhatIf
        Test-Path (Join-Path $env:JORSHELL_CONFIG_PATH 'tenants.json') | Should -BeFalse
    }

    It 'refuses a duplicate id or tenant GUID' {
        $null = Add-JorTenant -InputObject (Get-TestProfile) -Confirm:$false
        { Add-JorTenant -InputObject (Get-TestProfile) -Confirm:$false } | Should -Throw '*al een tenant*'
        { Add-JorTenant -InputObject (Get-TestProfile -Id 'other') -Confirm:$false } | Should -Throw '*al in gebruik*'
    }

    It 'updates a profile but never its id' {
        $null = Add-JorTenant -InputObject (Get-TestProfile) -Confirm:$false
        $changed = Get-TestProfile
        $changed.accentColor = '#22c55e'
        (Set-JorTenant -Id 'contoso-test' -InputObject $changed -Confirm:$false).accentColor | Should -Be '#22C55E'
        $changed.id = 'renamed'
        { Set-JorTenant -Id 'contoso-test' -InputObject $changed -Confirm:$false } | Should -Throw '*niet worden gewijzigd*'
    }

    It 'removes a profile and audits every change' {
        $null = Add-JorTenant -InputObject (Get-TestProfile) -Confirm:$false
        Remove-JorTenant -Id 'contoso-test' -Confirm:$false
        @(Get-JorTenant).Count | Should -Be 0
        (Get-JorAuditEntry -Tenant 'contoso-test' -Last 2).action | Should -Be @('jorshell.tenant.add', 'jorshell.tenant.remove')
    }

    It 'skips an invalid profile in the file with a warning and keeps the others' {
        $file = Join-Path $env:JORSHELL_CONFIG_PATH 'tenants.json'
        $null = New-Item -ItemType Directory -Path $env:JORSHELL_CONFIG_PATH -Force
        @{ tenants = @((Get-TestProfile), @{ id = 'broken'; displayName = 'Kapot'; tenantId = 'nope' }) } | ConvertTo-Json -Depth 5 | Set-Content $file
        $warnings = $null
        $tenants = @(Get-JorTenant -WarningVariable warnings -WarningAction SilentlyContinue)
        $tenants.id | Should -Be @('contoso-test')
        "$warnings" | Should -Match 'broken'
    }

    It 'reports invalid JSON clearly' {
        $null = New-Item -ItemType Directory -Path $env:JORSHELL_CONFIG_PATH -Force
        Set-Content (Join-Path $env:JORSHELL_CONFIG_PATH 'tenants.json') '{ kapot'
        { Get-JorTenant } | Should -Throw '*geen geldige JSON*'
    }
}

Describe 'Get-JorAppPermission' {
    It 'gives the Operator the Reader permissions too, without duplicates' {
        $reader = Get-JorAppPermission -Role Reader
        $operator = Get-JorAppPermission -Role Operator
        $reader.Graph | ForEach-Object { $operator.Graph | Should -Contain $_ }
        @($operator.Graph | Select-Object -Unique).Count | Should -Be $operator.Graph.Count
        $reader.Graph | Where-Object { $_ -match 'ReadWrite' } | Should -BeNullOrEmpty
        $reader.DirectoryRoles | Should -Be @('Global Reader')
    }
}

Describe 'Get-JorTenantConnectionStatus' {
    It 'reports untested services without a stored test' {
        $status = Get-JorTenantConnectionStatus -Tenant 'never-tested'
        $status.overall | Should -Be 'untested'
        $status.services.graph.status | Should -Be 'untested'
    }

    It 'summarizes the worst result per service and lets a certificate problem explain Graph' {
        $path = Get-JorTenantDataPath -Tenant 'summary-test' -Create
        @{
            tenant = 'summary-test'; testedAt = '2026-12-09T10:00:00Z'; interactive = $false; overall = 'error'
            roles = @(
                @{ role = 'Reader'; certificate = @{ status = 'ok'; message = 'Geldig' }; services = @{ graph = @{ status = 'ok'; message = 'Verbonden' }; exchange = @{ status = 'ok'; message = 'Verbonden' } } }
                @{ role = 'Operator'; certificate = @{ status = 'error'; message = 'Certificaat ontbreekt' }; services = @{ graph = @{ status = 'error'; message = 'Niet getest' }; exchange = @{ status = 'warning'; message = 'Traag' } } }
            )
            ad = $null
        } | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $path 'connection.json')
        $status = Get-JorTenantConnectionStatus -Tenant 'summary-test'
        $status.services.graph.status | Should -Be 'error'
        $status.services.graph.message | Should -Be 'Certificaat ontbreekt'
        $status.services.exchange.status | Should -Be 'warning'
        $status.services.teams.status | Should -Be 'untested'
        $status.testedAt | Should -Be '2026-12-09T10:00:00Z'
    }
}

Describe 'Invoke-JorGraph' {
    BeforeAll {
        $tenantGuid = '11111111-2222-3333-4444-555555555555'
        $tenantProfile = [pscustomobject]@{
            id = 'contoso-test'; displayName = 'Contoso (test)'; tenantId = $tenantGuid
            apps = [pscustomobject]@{ reader = [pscustomobject]@{ appId = 'r' }; operator = [pscustomobject]@{ appId = 'o' } }
        }
        $reader = InModuleScope JorShell.Core -Parameters @{ P = $tenantProfile } { param($P) New-JorContextObject -TenantProfile $P -Role Reader }
        $operator = InModuleScope JorShell.Core -Parameters @{ P = $tenantProfile } { param($P) New-JorContextObject -TenantProfile $P -Role Operator }
    }

    BeforeEach {
        Mock -ModuleName JorShell.Core Get-MgContext { [pscustomobject]@{ TenantId = $tenantGuid } }
        Mock -ModuleName JorShell.Core Start-Sleep { }
    }

    It 'follows nextLink with -All and unwraps the values' {
        Mock -ModuleName JorShell.Core Invoke-JorGraphRequestRaw {
            if ($Uri -match 'skiptoken') {
                [pscustomobject]@{ StatusCode = 200; Headers = @{}; Body = [pscustomobject]@{ value = @([pscustomobject]@{ id = 3 }) } }
            }
            else {
                [pscustomobject]@{ StatusCode = 200; Headers = @{}; Body = [pscustomobject]@{ value = @([pscustomobject]@{ id = 1 }, [pscustomobject]@{ id = 2 }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users?$skiptoken=abc' } }
            }
        }
        (Invoke-JorGraph -JorContext $reader -Uri 'users' -All).id | Should -Be @(1, 2, 3)
        Should -Invoke -ModuleName JorShell.Core Invoke-JorGraphRequestRaw -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://graph.microsoft.com/v1.0/users' }
    }

    It 'reads only the first page without -All' {
        Mock -ModuleName JorShell.Core Invoke-JorGraphRequestRaw {
            [pscustomobject]@{ StatusCode = 200; Headers = @{}; Body = [pscustomobject]@{ value = @([pscustomobject]@{ id = 1 }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users?$skiptoken=abc' } }
        }
        @(Invoke-JorGraph -JorContext $reader -Uri 'users').Count | Should -Be 1
        Should -Invoke -ModuleName JorShell.Core Invoke-JorGraphRequestRaw -Times 1 -Exactly
    }

    It 'refuses writes from a Reader context before any request is sent' {
        Mock -ModuleName JorShell.Core Invoke-JorGraphRequestRaw { throw 'mag niet worden aangeroepen' }
        { Invoke-JorGraph -JorContext $reader -Uri 'users/x' -Method PATCH -Body @{ accountEnabled = $false } } | Should -Throw '*Reader*'
        { Invoke-JorGraph -JorContext $reader -Uri 'users/x/revokeSignInSessions' -Method POST } | Should -Throw '*Reader*'
        Should -Invoke -ModuleName JorShell.Core Invoke-JorGraphRequestRaw -Times 0
    }

    It 'allows a declared read-only POST for a Reader and any write for an Operator' {
        Mock -ModuleName JorShell.Core Invoke-JorGraphRequestRaw { [pscustomobject]@{ StatusCode = 200; Headers = @{}; Body = [pscustomobject]@{ ok = $true } } }
        (Invoke-JorGraph -JorContext $reader -Uri 'directoryObjects/getByIds' -Method POST -Body @{ ids = @('a') } -ReadOnlyPost).ok | Should -BeTrue
        $null = Invoke-JorGraph -JorContext $operator -Uri 'users/x' -Method PATCH -Body @{ accountEnabled = $false }
        Should -Invoke -ModuleName JorShell.Core Invoke-JorGraphRequestRaw -Times 2 -Exactly
    }

    It 'refuses to call Graph when the session belongs to another tenant' {
        Mock -ModuleName JorShell.Core Get-MgContext { [pscustomobject]@{ TenantId = '99999999-9999-9999-9999-999999999999' } }
        Mock -ModuleName JorShell.Core Invoke-JorGraphRequestRaw { throw 'mag niet worden aangeroepen' }
        { Invoke-JorGraph -JorContext $reader -Uri 'users' } | Should -Throw '*Geweigerd*'
        Should -Invoke -ModuleName JorShell.Core Invoke-JorGraphRequestRaw -Times 0
    }

    It 'retries throttling with Retry-After and then succeeds' {
        $script:calls = 0
        Mock -ModuleName JorShell.Core Invoke-JorGraphRequestRaw {
            $script:calls++
            if ($script:calls -le 2) {
                [pscustomobject]@{ StatusCode = 429; Headers = @{ 'Retry-After' = @('7') }; Body = $null }
            }
            else {
                [pscustomobject]@{ StatusCode = 200; Headers = @{}; Body = [pscustomobject]@{ id = 'org' } }
            }
        }
        (Invoke-JorGraph -JorContext $reader -Uri 'organization/x').id | Should -Be 'org'
        Should -Invoke -ModuleName JorShell.Core Start-Sleep -Times 2 -Exactly -ParameterFilter { $Seconds -eq 7 }
    }

    It 'gives a readable error for a failed request' {
        Mock -ModuleName JorShell.Core Invoke-JorGraphRequestRaw {
            [pscustomobject]@{ StatusCode = 403; Headers = @{}; Body = [pscustomobject]@{ error = [pscustomobject]@{ code = 'Authorization_RequestDenied'; message = 'Insufficient privileges' } } }
        }
        { Invoke-JorGraph -JorContext $reader -Uri 'users' } | Should -Throw '*403*Authorization_RequestDenied*verbindingstest*'
    }

    It 'only talks to graph.microsoft.com' {
        { Invoke-JorGraph -JorContext $reader -Uri 'https://evil.example/v1.0/users' } | Should -Throw '*graph.microsoft.com*'
        InModuleScope JorShell.Core {
            Resolve-JorGraphUri -Uri 'beta/users' | Should -Be 'https://graph.microsoft.com/beta/users'
            Resolve-JorGraphUri -Uri '/users' -ApiVersion beta | Should -Be 'https://graph.microsoft.com/beta/users'
        }
    }
}

Describe 'Invoke-JorChildProcess' {
    BeforeAll {
        $null = Add-JorTenant -InputObject (@{ id = 'child-test'; displayName = 'Child'; tenantId = '44444444-2222-3333-4444-555555555555'; primaryDomain = 'child.example'; accentColor = '#3B82F6' }) -Confirm:$false
    }

    It 'never opens a browser sign-in in a run: an own-account tenant needs the session' {
        $run = Invoke-JorChildProcess -Operation Test-JorTenantConnection -Parameters @{ Tenant = 'child-test' } -TimeoutSeconds 60
        $run.Success | Should -BeFalse
        $run.TimedOut | Should -BeFalse
        $run.ExitCode | Should -Be 1
        $run.Error | Should -Match 'niet aangemeld'
    }

    It 'runs an app-registration test in a separate process and streams its log' {
        $appTenant = Get-TestProfile -Id 'child-app' -TenantId '55555555-2222-3333-4444-555555555555'
        $appTenant.authMode = 'app'
        $null = Add-JorTenant -InputObject $appTenant -Confirm:$false
        $logs = [System.Collections.Generic.List[object]]::new()
        $run = Invoke-JorChildProcess -Operation Test-JorTenantConnection -Parameters @{ Tenant = 'child-app'; Role = 'Reader' } -TimeoutSeconds 60 -OnLog { param($Entry) $logs.Add($Entry) }.GetNewClosure()
        $run.Success | Should -BeTrue
        $run.Result.authMode | Should -Be 'app'
        $run.Result.roles[0].certificate.message | Should -Match 'staat niet in Cert'
        $logs.Count | Should -BeGreaterThan 0
    }

    It 'hands session tokens to the run over stdin, and the run checks their tenant' {
        $foreignToken = Get-TestToken -TenantId '99999999-9999-9999-9999-999999999999'
        Mock -ModuleName JorShell.Core Get-JorSessionAccessToken {
            [pscustomobject]@{ Account = 'jordy.admin@contoso.example'; Access = 'Read'; Tokens = @{ Graph = $foreignToken } }
        }.GetNewClosure()
        $run = Invoke-JorChildProcess -Operation Test-JorTenantConnection -Parameters @{ Tenant = 'child-test'; SkipService = @('Teams') } -UseSession -TimeoutSeconds 60
        $run.Success | Should -BeTrue
        $run.Result.authMode | Should -Be 'delegated'
        $run.Result.roles[0].services.graph.status | Should -Be 'error'
        $run.Result.roles[0].services.graph.message | Should -Match 'Geweigerd.*99999999'
        $run.Result.roles[0].services.exchange.status | Should -Be 'skipped'
        ($run.Output + @($run.Logs | ForEach-Object { $_.message })) -join "`n" | Should -Not -Match ([regex]::Escape($foreignToken.Split('.')[1]))
    }

    It 'refuses parameters that are not whitelisted' {
        $run = Invoke-JorChildProcess -Operation Test-JorTenantConnection -Parameters @{ Tenant = 'child-test'; Command = 'Remove-Item' } -TimeoutSeconds 60
        $run.Success | Should -BeFalse
        $run.Error | Should -Match 'niet toegestaan'
    }
}

Describe 'Access tokens' {
    It 'accepts a token for the right tenant and service and refuses anything else' {
        $tenant = '11111111-2222-3333-4444-555555555555'
        InModuleScope JorShell.Core -Parameters @{ T = $tenant; Good = (Get-TestToken -TenantId $tenant); Foreign = (Get-TestToken -TenantId '99999999-9999-9999-9999-999999999999'); Exo = (Get-TestToken -TenantId $tenant -Audience 'https://outlook.office365.com'); Old = (Get-TestToken -TenantId $tenant -ExpiresInMinutes -5) } {
            param($T, $Good, $Foreign, $Exo, $Old)
            $foreignToken = $Foreign; $expiredToken = $Old
            (Assert-JorAccessToken -Token $Good -TenantId $T -Service Graph)['upn'] | Should -Be 'jordy.admin@contoso.example'
            { Assert-JorAccessToken -Token $foreignToken -TenantId $T -Service Graph } | Should -Throw '*Geweigerd*99999999*'
            { Assert-JorAccessToken -Token $Exo -TenantId $T -Service Graph } | Should -Throw '*niet voor Microsoft Graph*'
            $null = Assert-JorAccessToken -Token $Exo -TenantId $T -Service Exchange
            { Assert-JorAccessToken -Token $expiredToken -TenantId $T -Service Graph } | Should -Throw '*verlopen*'
            { Get-JorTokenClaim -Token 'geen-token' } | Should -Throw '*Ongeldig*'
        }
    }
}

Describe 'Own-account sign-in session' {
    BeforeAll {
        $tenantGuid = '66666666-2222-3333-4444-555555555555'
        $null = Add-JorTenant -InputObject @{ id = 'klant-a'; displayName = 'Klant A'; tenantId = $tenantGuid; primaryDomain = 'klant-a.example'; accentColor = '#22C55E'; signInAccount = 'jordy.admin@klant-a.example' } -Confirm:$false
    }

    BeforeEach {
        InModuleScope JorShell.Core { $store = Get-JorSessionStore; $store.Sessions.Clear(); $store.Pending.Clear() }
        Mock -ModuleName JorShell.Core Import-JorMsal { }
        Mock -ModuleName JorShell.Core New-JorMsalClient { [pscustomobject]@{ Service = $Service } }
        Mock -ModuleName JorShell.Core Clear-JorMsalAccount { }
        Mock -ModuleName JorShell.Core Invoke-JorMsalInteractive {
            [pscustomobject]@{ TenantId = '66666666-2222-3333-4444-555555555555'; Account = [pscustomobject]@{ Username = 'jordy.admin@klant-a.example' }; ExpiresOn = [DateTimeOffset]::UtcNow.AddHours(1); AccessToken = "token-$($Client.Service)" }
        }
    }

    It 'signs in to Graph and Exchange with the hinted account and keeps only a summary visible' {
        $summary = Connect-JorTenantSession -Tenant 'klant-a'
        $summary.state | Should -Be 'signed-in'
        $summary.account | Should -Be 'jordy.admin@klant-a.example'
        $summary.services | Should -Be @('graph', 'exchange')
        $summary.access | Should -Be 'read'
        ($summary | ConvertTo-Json -Depth 5) | Should -Not -Match 'token-'
        Should -Invoke -ModuleName JorShell.Core Invoke-JorMsalInteractive -Times 1 -Exactly -ParameterFilter { $LoginHint -eq 'jordy.admin@klant-a.example' -and $Scopes -contains 'https://graph.microsoft.com/User.Read.All' -and -not ($Scopes -match 'ReadWrite') }
        Should -Invoke -ModuleName JorShell.Core Invoke-JorMsalInteractive -Times 1 -Exactly -ParameterFilter { $Scopes -contains 'https://outlook.office365.com/.default' }
        (Get-JorTenantSession -Tenant 'klant-a').account | Should -Be 'jordy.admin@klant-a.example'
        (Get-JorAuditEntry -Tenant 'klant-a' -Last 1).action | Should -Be 'jorshell.session.signin'
    }

    It 'asks for write permissions only with -Access Change' {
        $null = Connect-JorTenantSession -Tenant 'klant-a' -Service Graph -Access Change
        Should -Invoke -ModuleName JorShell.Core Invoke-JorMsalInteractive -Times 1 -Exactly -ParameterFilter { $Scopes -contains 'https://graph.microsoft.com/User.ReadWrite.All' }
        (Get-JorTenantSession -Tenant 'klant-a').access | Should -Be 'change'
    }
    It 'asks only for the write permissions of one action with -Scope, and keeps what the token allows' {
        Mock -ModuleName JorShell.Core Invoke-JorMsalInteractive {
            $payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('{"scp":"User.Read.All GroupMember.ReadWrite.All openid profile"}')).TrimEnd('=').Replace('+', '-').Replace('/', '_')
            [pscustomobject]@{ TenantId = '66666666-2222-3333-4444-555555555555'; Account = [pscustomobject]@{ Username = 'jordy.admin@klant-a.example' }; ExpiresOn = [DateTimeOffset]::UtcNow.AddHours(1); AccessToken = "eyJhbGciOiJub25lIn0.$payload.x" }
        }
        $summary = Connect-JorTenantSession -Tenant 'klant-a' -Service Graph -Access Change -Scope 'GroupMember.ReadWrite.All'
        Should -Invoke -ModuleName JorShell.Core Invoke-JorMsalInteractive -Times 1 -Exactly -ParameterFilter {
            $Scopes -contains 'https://graph.microsoft.com/GroupMember.ReadWrite.All' -and $Scopes -contains 'https://graph.microsoft.com/User.Read.All' -and
            $Scopes -notcontains 'https://graph.microsoft.com/User.ReadWrite.All'
        }
        $summary.scopes | Should -Be @('GroupMember.ReadWrite.All', 'User.Read.All')
        (Get-JorTenantSession -Tenant 'klant-a').scopes | Should -Be @('GroupMember.ReadWrite.All', 'User.Read.All')
        { Connect-JorTenantSession -Tenant 'klant-a' -Access Change -Scope 'https://evil' } | Should -Throw
    }

    It 'refuses a sign-in that ends up in another tenant' {
        Mock -ModuleName JorShell.Core Invoke-JorMsalInteractive {
            [pscustomobject]@{ TenantId = '99999999-9999-9999-9999-999999999999'; Account = [pscustomobject]@{ Username = 'someone@other.example' }; ExpiresOn = [DateTimeOffset]::UtcNow.AddHours(1); AccessToken = 'x' }
        }
        { Connect-JorTenantSession -Tenant 'klant-a' } | Should -Throw '*Geweigerd*99999999*'
        Get-JorTenantSession -Tenant 'klant-a' | Should -BeNullOrEmpty
        (Get-JorAuditEntry -Tenant 'klant-a' -Last 1).result | Should -Be 'Failed'
    }

    It 'refuses a different account for Exchange than for Graph' {
        Mock -ModuleName JorShell.Core Invoke-JorMsalInteractive {
            $user = if ($Scopes -match 'outlook') { 'someone.else@klant-a.example' } else { 'jordy.admin@klant-a.example' }
            [pscustomobject]@{ TenantId = '66666666-2222-3333-4444-555555555555'; Account = [pscustomobject]@{ Username = $user }; ExpiresOn = [DateTimeOffset]::UtcNow.AddHours(1); AccessToken = 'x' }
        }
        { Connect-JorTenantSession -Tenant 'klant-a' } | Should -Throw '*hetzelfde account*'
        Get-JorTenantSession -Tenant 'klant-a' | Should -BeNullOrEmpty
    }

    It 'refuses a second sign-in while one is waiting, and can cancel the waiting one' {
        Mock -ModuleName JorShell.Core Invoke-JorMsalInteractive {
            (Get-JorTenantSession -Tenant 'klant-a').state | Should -Be 'signing-in'
            { Connect-JorTenantSession -Tenant 'klant-a' } | Should -Throw '*loopt al een aanmelding*'
            Disconnect-JorTenantSession -Tenant 'klant-a'
            throw [System.OperationCanceledException]::new()
        }
        { Connect-JorTenantSession -Tenant 'klant-a' } | Should -Throw 'Aanmelden is geannuleerd.'
        Get-JorTenantSession -Tenant 'klant-a' | Should -BeNullOrEmpty
        (Get-JorAuditEntry -Tenant 'klant-a' -Last 1).result | Should -Be 'Cancelled'
    }

    It 'gives a run fresh tokens, and drops the session when Entra ID wants a new sign-in' {
        $null = Connect-JorTenantSession -Tenant 'klant-a'
        Mock -ModuleName JorShell.Core Invoke-JorMsalSilent {
            [pscustomobject]@{ TenantId = '66666666-2222-3333-4444-555555555555'; ExpiresOn = [DateTimeOffset]::UtcNow.AddHours(1); AccessToken = $(if ($Scopes -match 'outlook') { 'fresh-Exchange' } else { 'fresh-Graph' }) }
        }
        $tokens = InModuleScope JorShell.Core { Get-JorSessionAccessToken -Tenant 'klant-a' }
        $tokens.Tokens.Graph | Should -Be 'fresh-Graph'
        $tokens.Tokens.Exchange | Should -Be 'fresh-Exchange'

        Mock -ModuleName JorShell.Core Invoke-JorMsalSilent { $null }
        { InModuleScope JorShell.Core { Get-JorSessionAccessToken -Tenant 'klant-a' } } | Should -Throw '*verlopen*'
        Get-JorTenantSession -Tenant 'klant-a' | Should -BeNullOrEmpty
    }

    It 'gives only the tokens of the services asked for' {
        $null = Connect-JorTenantSession -Tenant 'klant-a'
        Mock -ModuleName JorShell.Core Invoke-JorMsalSilent {
            [pscustomobject]@{ TenantId = '66666666-2222-3333-4444-555555555555'; ExpiresOn = [DateTimeOffset]::UtcNow.AddHours(1); AccessToken = 'fresh' }
        }
        $tokens = InModuleScope JorShell.Core { Get-JorSessionAccessToken -Tenant 'klant-a' -Service Graph }
        @($tokens.Tokens.Keys) | Should -Be @('Graph')
        Should -Invoke -ModuleName JorShell.Core Invoke-JorMsalSilent -Times 1 -Exactly
    }

    It 'signs out and clears the token cache' {
        $null = Connect-JorTenantSession -Tenant 'klant-a'
        Disconnect-JorTenantSession -Tenant 'klant-a'
        Get-JorTenantSession -Tenant 'klant-a' | Should -BeNullOrEmpty
        Should -Invoke -ModuleName JorShell.Core Clear-JorMsalAccount -Times 2 -Exactly
        (Get-JorAuditEntry -Tenant 'klant-a' -Last 1).action | Should -Be 'jorshell.session.signout'
        { InModuleScope JorShell.Core { Get-JorSessionAccessToken -Tenant 'klant-a' } } | Should -Throw '*niet aangemeld*'
    }

    It 'drops the sign-in when the tenant profile changes its tenant or way of connecting' {
        $base = @{ id = 'klant-a'; displayName = 'Klant A'; tenantId = '66666666-2222-3333-4444-555555555555'; primaryDomain = 'klant-a.example'; accentColor = '#22C55E'; signInAccount = 'jordy.admin@klant-a.example' }
        $null = Connect-JorTenantSession -Tenant 'klant-a'

        # A change that keeps tenant and mode keeps the sign-in.
        $null = Set-JorTenant -Id 'klant-a' -InputObject ($base.Clone() + @{ notes = 'Alleen een notitie' }) -Confirm:$false
        Get-JorTenantSession -Tenant 'klant-a' | Should -Not -BeNullOrEmpty

        $other = $base.Clone(); $other.tenantId = '66666666-2222-3333-4444-000000000000'
        $null = Set-JorTenant -Id 'klant-a' -InputObject $other -Confirm:$false
        Get-JorTenantSession -Tenant 'klant-a' | Should -BeNullOrEmpty

        $null = Set-JorTenant -Id 'klant-a' -InputObject $base -Confirm:$false
        $null = Connect-JorTenantSession -Tenant 'klant-a'
        $app = $base.Clone(); $app.authMode = 'app'; $app.apps = @{ reader = @{ appId = '66666666-0000-0000-0000-000000000001'; certThumbprint = ('D' * 40) } }
        $null = Set-JorTenant -Id 'klant-a' -InputObject $app -Confirm:$false
        Get-JorTenantSession -Tenant 'klant-a' | Should -BeNullOrEmpty

        $null = Set-JorTenant -Id 'klant-a' -InputObject $base -Confirm:$false
    }

    It 'turns Entra ID errors into readable advice' {
        InModuleScope JorShell.Core {
            Format-JorSignInError -Exception ([System.Exception]::new('AADSTS90094: Admin consent required.')) -ServiceLabel 'Microsoft Graph' | Should -Match 'Global Administrator'
            Format-JorSignInError -Exception ([System.Exception]::new('AADSTS53003: Blocked.')) -ServiceLabel 'Microsoft Graph' | Should -Match 'Conditional Access'
            Format-JorSignInError -Exception ([System.Exception]::new('x')) -ServiceLabel 'Exchange Online' -TimedOut -TimeoutSeconds 300 | Should -Match '300 seconden'
        }
    }
}

Describe 'Own-account connection test' {
    BeforeAll {
        $tenantGuid = '77777777-2222-3333-4444-555555555555'
        $null = Add-JorTenant -InputObject @{ id = 'klant-b'; displayName = 'Klant B'; tenantId = $tenantGuid; primaryDomain = 'klant-b.example'; accentColor = '#22C55E' } -Confirm:$false
    }

    BeforeEach {
        Mock -ModuleName JorShell.Core Disconnect-JorTenant { }
        Mock -ModuleName JorShell.Core Connect-JorGraphService {
            $JorContext.Services['Graph'] = [pscustomobject]@{ Connected = $true; Scopes = @('User.Read.All', 'Group.Read.All') }
        }
        Mock -ModuleName JorShell.Core Invoke-JorGraph {
            switch -Regex ($Uri) {
                '^organization' { [pscustomobject]@{ displayName = 'Klant B'; onPremisesSyncEnabled = $false; verifiedDomains = @([pscustomobject]@{ name = 'klantb.onmicrosoft.com'; isInitial = $true }) } }
                '^me\?' { [pscustomobject]@{ userPrincipalName = 'jordy.admin@klant-b.example' } }
                '^me/transitiveMemberOf' { @([pscustomobject]@{ displayName = 'Global Reader' }, [pscustomobject]@{ displayName = 'Exchange Administrator' }) }
            }
        }
    }

    It 'reports the account, the active roles and permissions that still need consent' {
        $result = Test-JorTenantConnection -Tenant 'klant-b' -SkipService Exchange, Teams -AccessToken @{ Graph = [Net.NetworkCredential]::new('', 'x').SecurePassword } -Account 'jordy.admin@klant-b.example'
        $result.authMode | Should -Be 'delegated'
        $result.account | Should -Be 'jordy.admin@klant-b.example'
        $graph = $result.roles[0].services.graph
        $graph.status | Should -Be 'warning'
        $graph.message | Should -Match 'Actieve rollen: Exchange Administrator, Global Reader'
        $graph.detail.missingPermissions | Should -Contain 'AuditLog.Read.All'
        (Get-JorTenantConnectionStatus -Tenant 'klant-b').authMode | Should -Be 'delegated'
    }

    It 'warns when no admin role is active (PIM not activated)' {
        Mock -ModuleName JorShell.Core Invoke-JorGraph {
            switch -Regex ($Uri) {
                '^organization' { [pscustomobject]@{ displayName = 'Klant B'; onPremisesSyncEnabled = $false; verifiedDomains = @() } }
                '^me\?' { [pscustomobject]@{ userPrincipalName = 'jordy.admin@klant-b.example' } }
                default { @() }
            }
        }
        $result = Test-JorTenantConnection -Tenant 'klant-b' -SkipService Exchange, Teams -AccessToken @{ Graph = [Net.NetworkCredential]::new('', 'x').SecurePassword }
        $result.roles[0].services.graph.message | Should -Match 'geen actieve beheerdersrol'
    }

    It 'refuses a console-free sign-in without session tokens' {
        { Test-JorTenantConnection -Tenant 'klant-b' } | Should -Throw '*niet aangemeld*'
    }
}
Describe 'Adding a tenant by signing in first' {
    BeforeEach {
        InModuleScope JorShell.Core { $store = Get-JorSessionStore; $store.Sessions.Clear(); $store.Pending.Clear(); $store.Discovered.Clear() }
        Mock -ModuleName JorShell.Core Import-JorMsal { }
        Mock -ModuleName JorShell.Core New-JorMsalClient { [pscustomobject]@{ Authority = $TenantId } }
        Mock -ModuleName JorShell.Core Clear-JorMsalAccount { }
        Mock -ModuleName JorShell.Core Invoke-JorMsalInteractive {
            [pscustomobject]@{ TenantId = 'aaaaaaaa-2222-3333-4444-555555555555'; Account = [pscustomobject]@{ Username = 'beheer@klant-n.nl' }; ExpiresOn = [DateTimeOffset]::UtcNow.AddHours(1); AccessToken = 'secret-token-value' }
        }
        Mock -ModuleName JorShell.Core Invoke-JorMsalSilent {
            [pscustomobject]@{ TenantId = 'aaaaaaaa-2222-3333-4444-555555555555'; ExpiresOn = [DateTimeOffset]::UtcNow.AddHours(1); AccessToken = 'secret-token-value' }
        }
        Mock -ModuleName JorShell.Core Get-JorOrganizationInfo {
            [pscustomobject]@{ id = 'aaaaaaaa-2222-3333-4444-555555555555'; displayName = 'Klant N B.V.'; defaultDomain = 'klant-n.nl'; initialDomain = 'klantn.onmicrosoft.com'; onPremisesSyncEnabled = $true }
        }
        $newProfile = @{ id = 'klant-n'; displayName = 'Klant N B.V.'; tenantId = 'aaaaaaaa-2222-3333-4444-555555555555'; primaryDomain = 'klant-n.nl'; accentColor = '#14B8A6'; signInAccount = 'beheer@klant-n.nl' }
    }

    AfterEach {
        if (Get-JorTenant -WarningAction SilentlyContinue | Where-Object id -EQ 'klant-n') {
            Remove-JorTenant -Id 'klant-n' -Confirm:$false
        }
    }

    It 'signs in to the tenant of the chosen account and reads its details, without tokens' {
        $found = Find-JorTenant
        $found.tenantId | Should -Be 'aaaaaaaa-2222-3333-4444-555555555555'
        $found.displayName | Should -Be 'Klant N B.V.'
        $found.primaryDomain | Should -Be 'klant-n.nl'
        $found.initialDomain | Should -Be 'klantn.onmicrosoft.com'
        $found.onPremisesSyncEnabled | Should -BeTrue
        $found.account | Should -Be 'beheer@klant-n.nl'
        $found.services | Should -Be @('graph', 'exchange')
        $found.existingTenant | Should -BeNullOrEmpty
        ($found | ConvertTo-Json -Depth 5) | Should -Not -Match 'secret-token'
        # Graph at 'organizations' (the account's own tenant), Exchange at the tenant that was found.
        Should -Invoke -ModuleName JorShell.Core New-JorMsalClient -Times 1 -Exactly -ParameterFilter { $Service -eq 'Graph' -and $TenantId -eq 'organizations' }
        Should -Invoke -ModuleName JorShell.Core New-JorMsalClient -Times 1 -Exactly -ParameterFilter { $Service -eq 'Exchange' -and $TenantId -eq 'aaaaaaaa-2222-3333-4444-555555555555' }
        Should -Invoke -ModuleName JorShell.Core Invoke-JorMsalInteractive -Times 1 -Exactly -ParameterFilter { $Scopes -contains 'https://outlook.office365.com/.default' -and $LoginHint -eq 'beheer@klant-n.nl' }
        # Not a tenant session yet: there is no profile.
        Get-JorTenantSession | Should -BeNullOrEmpty
    }

    It 'signs in at the tenant of a domain for partner and guest accounts' {
        $null = Find-JorTenant -Domain 'Klant-N.nl' -Service Graph
        Should -Invoke -ModuleName JorShell.Core New-JorMsalClient -Times 1 -Exactly -ParameterFilter { $Service -eq 'Graph' -and $TenantId -eq 'klant-n.nl' }
        Should -Invoke -ModuleName JorShell.Core New-JorMsalClient -Times 0 -Exactly -ParameterFilter { $Service -eq 'Exchange' }
        { Find-JorTenant -Domain 'geen domein' } | Should -Throw
    }

    It 'hands the sign-in to the profile that is added for that tenant' {
        $null = Find-JorTenant
        $null = Add-JorTenant -InputObject $newProfile -Confirm:$false
        $session = Get-JorTenantSession -Tenant 'klant-n'
        $session.state | Should -Be 'signed-in'
        $session.account | Should -Be 'beheer@klant-n.nl'
        $session.services | Should -Be @('graph', 'exchange')
        (Get-JorAuditEntry -Tenant 'klant-n' -Last 1).action | Should -Be 'jorshell.session.signin'
        (InModuleScope JorShell.Core { Get-JorSessionAccessToken -Tenant 'klant-n' }).Tokens.Graph | Should -Be 'secret-token-value'
    }

    It 'does not hand the sign-in to a profile with app registrations or another tenant ID' {
        $null = Find-JorTenant
        $other = $newProfile.Clone(); $other.tenantId = 'bbbbbbbb-2222-3333-4444-555555555555'
        $null = Add-JorTenant -InputObject $other -Confirm:$false
        Get-JorTenantSession -Tenant 'klant-n' | Should -BeNullOrEmpty
        Remove-JorTenant -Id 'klant-n' -Confirm:$false

        $app = $newProfile.Clone(); $app.authMode = 'app'; $app.apps = @{ reader = @{ appId = 'aaaaaaaa-0000-0000-0000-000000000001'; certThumbprint = ('E' * 40) } }
        $null = Add-JorTenant -InputObject $app -Confirm:$false
        Get-JorTenantSession -Tenant 'klant-n' | Should -BeNullOrEmpty
        InModuleScope JorShell.Core { (Get-JorSessionStore).Discovered.Count } | Should -Be 0
    }

    It 'forgets a found tenant that is cancelled, and expires it after 30 minutes' {
        $null = Find-JorTenant
        Disconnect-JorTenantSession -NewTenant
        $null = Add-JorTenant -InputObject $newProfile -Confirm:$false
        Get-JorTenantSession -Tenant 'klant-n' | Should -BeNullOrEmpty
        Remove-JorTenant -Id 'klant-n' -Confirm:$false

        $null = Find-JorTenant
        InModuleScope JorShell.Core { (Get-JorSessionStore).Discovered['aaaaaaaa-2222-3333-4444-555555555555'].FoundAt = [datetime]::UtcNow.AddMinutes(-31) }
        $null = Add-JorTenant -InputObject $newProfile -Confirm:$false
        Get-JorTenantSession -Tenant 'klant-n' | Should -BeNullOrEmpty
    }

    It 'signs in to a tenant that is already in JorShell instead of adding it twice' {
        $null = Add-JorTenant -InputObject $newProfile -Confirm:$false
        $found = Find-JorTenant
        $found.existingTenant | Should -Be 'klant-n'
        $found.existingAuthMode | Should -Be 'delegated'
        (Get-JorTenantSession -Tenant 'klant-n').account | Should -Be 'beheer@klant-n.nl'
    }

    It 'refuses details of another tenant than the one signed in to' {
        Mock -ModuleName JorShell.Core Get-JorOrganizationInfo {
            [pscustomobject]@{ id = '99999999-9999-9999-9999-999999999999'; displayName = 'Iemand anders'; defaultDomain = 'x.nl'; initialDomain = $null; onPremisesSyncEnabled = $false }
        }
        { Find-JorTenant } | Should -Throw '*Geweigerd*99999999*'
        InModuleScope JorShell.Core { (Get-JorSessionStore).Discovered.Count } | Should -Be 0
        (Get-JorAuditEntry -Last 1).result | Should -Be 'Failed'
    }

    It 'allows one sign-in for a new tenant at a time and can cancel it' {
        $pending = InModuleScope JorShell.Core {
            $entry = [pscustomobject]@{ Tenant = $script:JorDiscoveryKey; Access = 'Read'; Services = @('Graph'); StartedAt = [datetime]::UtcNow.ToString('o'); Cancellation = [System.Threading.CancellationTokenSource]::new(); UserCancelled = $false }
            $null = (Get-JorSessionStore).Pending.TryAdd($script:JorDiscoveryKey, $entry)
            $entry
        }
        { Find-JorTenant } | Should -Throw '*loopt al een aanmelding voor een nieuwe tenant*'
        Get-JorTenantSession | Should -BeNullOrEmpty
        Disconnect-JorTenantSession -NewTenant
        $pending.UserCancelled | Should -BeTrue
        $pending.Cancellation.IsCancellationRequested | Should -BeTrue
    }
}

Describe 'Connect-JorTenant with optional services' {
    BeforeAll {
        $null = Add-JorTenant -InputObject @{ id = 'klant-opt'; displayName = 'Klant Opt'; tenantId = '77777777-2222-3333-4444-555555555555'; primaryDomain = 'klant-opt.example'; accentColor = '#22C55E' } -Confirm:$false
    }

    BeforeEach {
        Mock -ModuleName JorShell.Core Connect-JorGraphService { $JorContext.Services['Graph'] = @{ Connected = $true } }
        Mock -ModuleName JorShell.Core Disconnect-JorTenant { }
        Mock -ModuleName JorShell.Core Write-JorLog { }
    }

    It 'goes on without an optional service that fails to connect' {
        Mock -ModuleName JorShell.Core Connect-JorExchangeService { throw 'Exchange is onbereikbaar' }
        $context = Connect-JorTenant -Tenant 'klant-opt' -Role Reader -Service Graph -OptionalService Exchange -AccessToken @{ Graph = (New-Object securestring); Exchange = (New-Object securestring) } -Account 'a@klant-opt.example'
        @($context.Services.Keys) | Should -Be @('Graph')
        Should -Invoke -ModuleName JorShell.Core Write-JorLog -ParameterFilter { $Level -eq 'Warn' -and $Message -match 'verder zonder Exchange: Exchange is onbereikbaar' } -Times 1 -Exactly
    }

    It 'still fails when a required service fails' {
        Mock -ModuleName JorShell.Core Connect-JorExchangeService { throw 'Exchange is onbereikbaar' }
        { Connect-JorTenant -Tenant 'klant-opt' -Role Reader -Service Graph, Exchange -AccessToken @{ Graph = (New-Object securestring); Exchange = (New-Object securestring) } -Account 'a@klant-opt.example' } |
            Should -Throw '*onbereikbaar*'
    }

    It 'skips an optional service the own-account sign-in does not include' {
        Mock -ModuleName JorShell.Core Connect-JorTenant { [pscustomobject]@{ PSTypeName = 'JorShell.Context'; Role = 'Reader'; Services = [ordered]@{ Graph = @{} } } }
        Mock -ModuleName JorShell.Core Resolve-JorActionRequest {
            [pscustomobject]@{
                TenantProfile = [pscustomobject]@{ id = 'klant-opt'; displayName = 'Klant Opt'; primaryDomain = 'klant-opt.example'; authMode = 'delegated' }
                Action        = [pscustomobject]@{ name = 'Test'; risk = 'read'; services = @('Graph'); optionalServices = @('Exchange'); ScriptPath = 'TestDrive:\none.ps1'; output = [pscustomobject]@{ defaultColumns = @() } }
                Values        = [ordered]@{}
            }
        }
        Set-Content -Path 'TestDrive:\none.ps1' -Value 'param($JorContext)'
        $null = InModuleScope JorShell.Core { Invoke-JorActionCore -Tenant 'klant-opt' -Action 'x.y.z' -AccessToken @{ Graph = (New-Object securestring) } -Account 'a@klant-opt.example' }
        Should -Invoke -ModuleName JorShell.Core Connect-JorTenant -ParameterFilter { @($OptionalService).Count -eq 0 } -Times 1 -Exactly
        Should -Invoke -ModuleName JorShell.Core Write-JorLog -ParameterFilter { $Level -eq 'Warn' -and $Message -match 'Exchange wordt overgeslagen' } -Times 1 -Exactly
    }
}

Describe 'Sign-in library' {
    It 'loads the newest MSAL libraries of Graph and Exchange, so Exchange still connects after a console sign-in' {
        $modules = @(foreach ($name in 'Microsoft.Graph.Authentication', 'ExchangeOnlineManagement') { Get-Module -ListAvailable -Name $name | Sort-Object -Property Version -Descending | Select-Object -First 1 })
        if ($modules.Count -lt 2) { Set-ItResult -Skipped -Because 'Microsoft.Graph.Authentication en ExchangeOnlineManagement zijn niet allebei aanwezig.' }
        # A fresh process: this one already holds the Graph module's libraries (BeforeAll).
        $core = Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1'
        $loaded = & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -Command "Import-Module '$core'; & (Get-Module JorShell.Core) { Import-JorMsal }; [AppDomain]::CurrentDomain.GetAssemblies().GetName() | Where-Object Name -Like 'Microsoft.Identity*' | ForEach-Object { `$_.Name + '=' + `$_.Version }"
        $LASTEXITCODE | Should -Be 0
        foreach ($name in 'Microsoft.Identity.Client', 'Microsoft.IdentityModel.Abstractions') {
            $newest = Get-ChildItem -LiteralPath $modules.ModuleBase -Recurse -Filter "$name.dll" -File | Where-Object FullName -NotMatch '[\\/](Desktop|netFramework)[\\/]' |
                ForEach-Object { [System.Reflection.AssemblyName]::GetAssemblyName($_.FullName).Version } | Sort-Object -Descending | Select-Object -First 1
            $loaded | Should -Contain "$name=$newest"
        }
    }
}
