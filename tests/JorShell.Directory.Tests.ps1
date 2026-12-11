[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# Find-JorDirectoryObject (user and group pickers). Graph requests and tokens are mocked: no
# test ever talks to a tenant or signs in.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CONFIG_PATH = Join-Path $TestDrive 'config'
    $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'data'
    $env:JORSHELL_CHILD = '1'
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force

    $base = @{ primaryDomain = 'contoso.example'; initialDomain = 'contoso.onmicrosoft.com'; accentColor = '#3B82F6'; isHybrid = $false }
    $null = Add-JorTenant -InputObject ($base + @{ id = 'klant-d'; displayName = 'Klant D'; tenantId = '44444444-2222-3333-4444-555555555555'; authMode = 'delegated' })
    $null = Add-JorTenant -InputObject ($base + @{
            id = 'klant-app'; displayName = 'Klant App'; tenantId = '55555555-2222-3333-4444-555555555555'; authMode = 'app'
            apps = @{
                reader   = @{ appId = '55555555-0000-0000-0000-000000000001'; certThumbprint = ('a' * 40) }
                operator = @{ appId = '55555555-0000-0000-0000-000000000002'; certThumbprint = ('b' * 40) }
            }
        })

    function Get-TestUser([string]$Id, [string]$Name, [string]$Upn, [bool]$Enabled = $true, [string]$Type = 'Member') {
        [pscustomobject]@{ id = $Id; displayName = $Name; userPrincipalName = $Upn; mail = $Upn; accountEnabled = $Enabled; userType = $Type }
    }
    function Get-TestGroup([string]$Id, [string]$Name, [string[]]$Types = @(), [bool]$Mail = $false, [bool]$Security = $true, $Synced = $null) {
        [pscustomobject]@{ id = $Id; displayName = $Name; mail = $(if ($Mail) { "$Id@contoso.example" } else { $null }); groupTypes = $Types; mailEnabled = $Mail; securityEnabled = $Security; onPremisesSyncEnabled = $Synced }
    }
}

AfterAll {
    Remove-Item Env:\JORSHELL_CONFIG_PATH, Env:\JORSHELL_DATA_PATH, Env:\JORSHELL_CHILD -ErrorAction SilentlyContinue
}

Describe 'Find-JorDirectoryObject' {
    Context 'with a sign-in' {
        BeforeEach {
            Mock -ModuleName JorShell.Core Get-JorSessionAccessToken { [pscustomobject]@{ Tokens = @{ Graph = 'graph-token' } } }
            Mock -ModuleName JorShell.Core Get-JorAppAccessToken { 'app-token' }
        }

        It 'searches users by name, UPN and e-mail address, names that start with the text first' {
            Mock -ModuleName JorShell.Core Invoke-JorDirectoryRequest {
                [pscustomobject]@{ Status = 200; Body = [pscustomobject]@{ value = @(
                            Get-TestUser 'u1' 'Piet Jansen' 'piet@contoso.example'
                            Get-TestUser 'u2' 'Jan de Vries' 'jan@contoso.example'
                            Get-TestUser 'u3' 'Jan Gast' 'jan_ext#EXT#@contoso.example' -Type Guest -Enabled $false
                        ) }
                }
            }
            $items = @(Find-JorDirectoryObject -Tenant 'klant-d' -Kind User -Query 'jan')
            $items.displayName | Should -Be @('Jan de Vries', 'Jan Gast', 'Piet Jansen')
            $items[0].value | Should -Be 'jan@contoso.example'
            $items[0].kind | Should -Be 'user'
            $items[1].tags | Should -Be @('Gast', 'Uitgeschakeld')
            @($items[0].tags).Count | Should -Be 0
            Should -Invoke -ModuleName JorShell.Core Get-JorSessionAccessToken -ParameterFilter { $Tenant -eq 'klant-d' -and $Service -eq 'Graph' } -Times 1 -Exactly
            Should -Invoke -ModuleName JorShell.Core Invoke-JorDirectoryRequest -Times 1 -Exactly -ParameterFilter {
                $path = [uri]::UnescapeDataString($Path)
                $Advanced -and $Token -eq 'graph-token' -and $path.StartsWith('users?$search=') -and
                $path.Contains('"displayName:jan" OR "userPrincipalName:jan" OR "mail:jan"') -and $path.EndsWith('&$top=15')
            }
        }

        It 'labels groups and says which ones JorShell cannot change the members of' {
            Mock -ModuleName JorShell.Core Invoke-JorDirectoryRequest {
                [pscustomobject]@{ Status = 200; Body = [pscustomobject]@{ value = @(
                            Get-TestGroup 'g-m365' 'Sales Team' -Types 'Unified' -Mail $true -Security $false
                            Get-TestGroup 'g-sec' 'Sales Beveiliging'
                            Get-TestGroup 'g-dyn' 'Sales Dynamisch' -Types 'DynamicMembership'
                            Get-TestGroup 'g-ad' 'Sales AD' -Synced $true
                            Get-TestGroup 'g-dl' 'Sales Lijst' -Mail $true -Security $false
                            Get-TestGroup 'g-mailsec' 'Sales Mail' -Mail $true
                        ) }
                }
            }
            $items = @(Find-JorDirectoryObject -Tenant 'klant-d' -Kind Group -Query 'sales')
            $byId = @{}
            foreach ($item in $items) { $byId[$item.id] = $item }
            $byId['g-m365'].value | Should -Be 'g-m365'
            $byId['g-m365'].secondary | Should -Be 'g-m365@contoso.example'
            $byId['g-m365'].tags | Should -Be @('Microsoft 365')
            $byId['g-m365'].membersEditable | Should -BeTrue
            $byId['g-sec'].tags | Should -Be @('Beveiliging')
            $byId['g-sec'].membersEditable | Should -BeTrue
            $byId['g-dyn'].tags | Should -Be @('Beveiliging', 'Dynamisch')
            $byId['g-dyn'].reason | Should -Match 'Dynamisch'
            $byId['g-ad'].reason | Should -Match 'on-prem AD'
            $byId['g-dl'].tags | Should -Be @('Distributielijst')
            $byId['g-dl'].reason | Should -Match 'Exchange Online'
            $byId['g-mailsec'].tags | Should -Be @('Beveiliging met e-mail')
            @($items | Where-Object membersEditable).id | Should -Be @('g-sec', 'g-m365')
            Should -Invoke -ModuleName JorShell.Core Invoke-JorDirectoryRequest -Times 1 -Exactly -ParameterFilter {
                [uri]::UnescapeDataString($Path).Contains('groups?$search="displayName:sales" OR "mail:sales"&$select=id,displayName,mail,groupTypes')
            }
        }

        It 'looks up an object ID directly, and finds nothing for an unknown one' {
            $id = 'AAAAAAAA-1111-2222-3333-444444444444'
            Mock -ModuleName JorShell.Core Invoke-JorDirectoryRequest { [pscustomobject]@{ Status = 200; Body = (Get-TestGroup 'aaaaaaaa-1111-2222-3333-444444444444' 'Sales') } }
            $items = @(Find-JorDirectoryObject -Tenant 'klant-d' -Kind Group -Query $id)
            $items.displayName | Should -Be 'Sales'
            Should -Invoke -ModuleName JorShell.Core Invoke-JorDirectoryRequest -Times 1 -Exactly -ParameterFilter { -not $Advanced -and $Path -like 'groups/aaaaaaaa-1111-2222-3333-444444444444?$select=*' }

            Mock -ModuleName JorShell.Core Invoke-JorDirectoryRequest { [pscustomobject]@{ Status = 404; Body = $null } }
            @(Find-JorDirectoryObject -Tenant 'klant-d' -Kind User -Query $id).Count | Should -Be 0
        }

        It 'falls back to names that start with the text when Graph refuses the search' {
            Mock -ModuleName JorShell.Core Invoke-JorDirectoryRequest { [pscustomobject]@{ Status = 400; Body = [pscustomobject]@{ error = [pscustomobject]@{ message = 'Unsupported query.' } } } } -ParameterFilter { $Advanced }
            Mock -ModuleName JorShell.Core Invoke-JorDirectoryRequest { [pscustomobject]@{ Status = 200; Body = [pscustomobject]@{ value = @(Get-TestUser 'u1' "Sean O'Brien" 'sean@contoso.example') } } } -ParameterFilter { -not $Advanced }
            $items = @(Find-JorDirectoryObject -Tenant 'klant-d' -Kind User -Query "o'brien")
            $items.displayName | Should -Be "Sean O'Brien"
            Should -Invoke -ModuleName JorShell.Core Invoke-JorDirectoryRequest -Times 1 -Exactly -ParameterFilter {
                -not $Advanced -and [uri]::UnescapeDataString($Path).Contains("`$filter=startswith(displayName,'o''brien') or startswith(userPrincipalName,'o''brien') or startswith(mail,'o''brien')")
            }
        }

        It 'leaves quotes and backslashes out of the search phrase' {
            Mock -ModuleName JorShell.Core Invoke-JorDirectoryRequest { [pscustomobject]@{ Status = 200; Body = [pscustomobject]@{ value = @() } } }
            @(Find-JorDirectoryObject -Tenant 'klant-d' -Kind Group -Query 'sa"les\ x').Count | Should -Be 0
            Should -Invoke -ModuleName JorShell.Core Invoke-JorDirectoryRequest -Times 1 -Exactly -ParameterFilter { [uri]::UnescapeDataString($Path).Contains('"displayName:sa les x"') }
            @(Find-JorDirectoryObject -Tenant 'klant-d' -Kind Group -Query '""').Count | Should -Be 0
            Should -Invoke -ModuleName JorShell.Core Invoke-JorDirectoryRequest -Times 1 -Exactly
            { Find-JorDirectoryObject -Tenant 'klant-d' -Kind Group -Query 's' } | Should -Throw
        }

        It 'uses the Reader app for a tenant with app registrations, never the Operator app' {
            Mock -ModuleName JorShell.Core Invoke-JorDirectoryRequest { [pscustomobject]@{ Status = 200; Body = [pscustomobject]@{ value = @() } } }
            $null = Find-JorDirectoryObject -Tenant 'klant-app' -Kind User -Query 'jan'
            Should -Invoke -ModuleName JorShell.Core Get-JorAppAccessToken -Times 1 -Exactly -ParameterFilter { $Role -eq 'Reader' -and $TenantProfile.id -eq 'klant-app' }
            Should -Invoke -ModuleName JorShell.Core Get-JorSessionAccessToken -Times 0 -Exactly
            Should -Invoke -ModuleName JorShell.Core Invoke-JorDirectoryRequest -Times 1 -Exactly -ParameterFilter { $Token -eq 'app-token' }
        }

        It 'explains a <Status> from Graph' -ForEach @(
            @{ Status = 401; Pattern = '*Meld je opnieuw aan*' }
            @{ Status = 403; Pattern = '*geen leesrechten*Insufficient privileges*' }
            @{ Status = 429; Pattern = '*even te wachten*' }
            @{ Status = 500; Pattern = '*mislukte (500)*' }
        ) {
            Mock -ModuleName JorShell.Core Invoke-JorDirectoryRequest { [pscustomobject]@{ Status = $Status; Body = [pscustomobject]@{ error = [pscustomobject]@{ message = 'Insufficient privileges.' } } } }
            { Find-JorDirectoryObject -Tenant 'klant-d' -Kind User -Query 'jan' } | Should -Throw $Pattern
        }
    }

    It 'needs a sign-in for a tenant with your own account' {
        { Find-JorDirectoryObject -Tenant 'klant-d' -Kind User -Query 'jan' } | Should -Throw '*niet aangemeld*'
    }

    It 'needs the certificate of the Reader app' {
        { Find-JorDirectoryObject -Tenant 'klant-app' -Kind User -Query 'jan' } | Should -Throw '*staat niet in Cert*'
    }
}

Describe 'Get-JorExpiringItem' {
    BeforeEach {
        Mock -ModuleName JorShell.Core Get-JorSessionAccessToken { [pscustomobject]@{ Tokens = @{ Graph = 'graph-token' } } }
        $soon = { param([double]$Days) [datetime]::UtcNow.AddDays($Days).ToString('yyyy-MM-ddTHH:mm:ssZ') }
        $script:apps1 = [pscustomobject]@{
            value             = @(
                [pscustomobject]@{
                    displayName         = 'Boekhouding'
                    passwordCredentials = @(
                        [pscustomobject]@{ displayName = 'prod'; endDateTime = (& $soon 10.5) }
                        [pscustomobject]@{ displayName = 'oud'; endDateTime = (& $soon -1) }
                    )
                    keyCredentials      = @([pscustomobject]@{ displayName = 'CN=Ver weg'; endDateTime = (& $soon 40) })
                }
            )
            '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/applications?$skiptoken=page2'
        }
        $script:apps2 = [pscustomobject]@{
            value = @([pscustomobject]@{
                    displayName         = 'Koppeling'
                    passwordCredentials = @()
                    keyCredentials      = @([pscustomobject]@{ displayName = $null; endDateTime = [datetime]::SpecifyKind([datetime]::UtcNow.AddDays(3.5), 'Utc') })
                })
        }
        $script:subscriptions = [pscustomobject]@{
            value = @(
                [pscustomobject]@{ skuPartNumber = 'SPE_E5'; status = 'Enabled'; isTrial = $true; totalLicenses = 25; nextLifecycleDateTime = (& $soon 20.5) }
                [pscustomobject]@{ skuPartNumber = 'EMS'; status = 'Enabled'; isTrial = $false; totalLicenses = 5; nextLifecycleDateTime = (& $soon 100) }
                [pscustomobject]@{ skuPartNumber = 'VISIOCLIENT'; status = 'Warning'; isTrial = $false; totalLicenses = 2; nextLifecycleDateTime = (& $soon 5.5) }
            )
        }
        $script:subscriptionStatus = 200
    }

    It 'lists secrets, certificates and subscriptions that run out within 30 days, soonest first' {
        Mock -ModuleName JorShell.Core Invoke-JorDirectoryRequest {
            switch -Wildcard ($Path) {
                'applications?$select=*' { [pscustomobject]@{ Status = 200; Body = $script:apps1 } }
                'applications?$skiptoken=page2' { [pscustomobject]@{ Status = 200; Body = $script:apps2 } }
                'directory/subscriptions' { [pscustomobject]@{ Status = $script:subscriptionStatus; Body = $script:subscriptions } }
            }
        }
        $result = Get-JorExpiringItem -Tenant 'klant-d'
        @($result.problems).Count | Should -Be 0
        $result.items.kind | Should -Be @('certificate', 'subscription', 'secret', 'subscription')
        $result.items.name[0] | Should -Be 'Koppeling'
        $result.items.detail | Should -Be @('Certificaat', 'Verlopen, nog in de respijtperiode · 2 licenties', "Clientgeheim 'prod'", 'Proefabonnement loopt af · 25 licenties')
        $result.items.daysLeft | Should -Be @(3, 5, 10, 20)
        $result.items[0].expiresAt | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$'
        Should -Invoke -ModuleName JorShell.Core Invoke-JorDirectoryRequest -Times 3 -Exactly -ParameterFilter { $Token -eq 'graph-token' }
    }

    It 'still lists the app registrations when the subscriptions cannot be read' {
        $script:subscriptionStatus = 403
        $script:subscriptions = [pscustomobject]@{ error = [pscustomobject]@{ message = 'Insufficient privileges' } }
        Mock -ModuleName JorShell.Core Invoke-JorDirectoryRequest {
            if ($Path -like 'directory/*') { [pscustomobject]@{ Status = 403; Body = $script:subscriptions } }
            else { [pscustomobject]@{ Status = 200; Body = $script:apps2 } }
        }
        $result = Get-JorExpiringItem -Tenant 'klant-d'
        $result.items.name | Should -Be @('Koppeling')
        $result.problems | Should -Be @('Licentie-abonnementen konden niet worden gelezen (Graph-fout 403): Insufficient privileges')
    }

    It 'stops when Graph refuses the sign-in' {
        Mock -ModuleName JorShell.Core Invoke-JorDirectoryRequest { [pscustomobject]@{ Status = 401; Body = $null } }
        { Get-JorExpiringItem -Tenant 'klant-d' } | Should -Throw '*Meld je opnieuw aan*'
    }
}
