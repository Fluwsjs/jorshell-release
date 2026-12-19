[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Mock bodies and the fake Exchange cmdlets cannot see the variables of this file.')]
param()

# The morning check (spec 002): the shared functions and the action monitor.morningcheck, with
# Graph and Exchange mocked. No test talks to a tenant.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CHILD = '1'
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    $script = Join-Path $repoRoot 'actions' 'monitor.morningcheck' 'action.ps1'
    $soon = { param([int]$Days) [datetime]::UtcNow.AddDays($Days).ToString('o') }

    function Get-TestContext([switch]$Exchange) {
        $services = [ordered]@{ Graph = @{} }
        if ($Exchange) { $services['Exchange'] = @{} }
        [pscustomobject]@{
            PSTypeName = 'JorShell.Context'; Role = 'Reader'; Services = $services
            Tenant     = [pscustomobject]@{ id = 'contoso-test'; displayName = 'Contoso'; primaryDomain = 'contoso.example' }
        }
    }

    # The Graph answers of a quiet tenant; tests replace one part.
    function Get-TestGraph {
        @{
            risky    = @()
            apps     = @()
            subs     = @()
            devices  = @()
            skus     = @()
            failures = @{}
        }
    }

    function Invoke-TestCheck([switch]$Exchange) {
        @(& $script -JorContext (Get-TestContext -Exchange:$Exchange))
    }

    function Get-EXOMailbox { $global:JorTestMailboxes }
    function Get-AcceptedDomain { [pscustomobject]@{ DomainName = 'contoso.example' } }
    $global:JorTestMailboxes = @()
}

AfterAll {
    Remove-Item Env:\JORSHELL_CHILD -ErrorAction SilentlyContinue
    Remove-Variable -Name JorTestGraph, JorTestMailboxes -Scope Global -ErrorAction SilentlyContinue
}

Describe 'Shared functions' {
    It 'Test-JorExternalAddress compares the domain with the accepted domains' {
        Test-JorExternalAddress -Address 'smtp:piet@Gmail.com' -AcceptedDomain 'contoso.nl' | Should -BeTrue
        Test-JorExternalAddress -Address 'piet@CONTOSO.nl' -AcceptedDomain 'contoso.nl' | Should -BeFalse
        Test-JorExternalAddress -Address 'geen-adres' -AcceptedDomain 'contoso.nl' | Should -BeFalse
    }

    It 'Get-JorSkuDisplayName and Get-JorFreeSku' {
        Get-JorSkuDisplayName -SkuPartNumber 'SPB' | Should -Be 'Microsoft 365 Business Premium'
        Get-JorSkuDisplayName -SkuPartNumber 'ONBEKEND' | Should -Be 'ONBEKEND'
        Get-JorFreeSku | Should -Contain 'FLOW_FREE'
    }

    It 'Get-JorCheckErrorKind tells licence, access and sign-in errors apart' {
        Get-JorCheckErrorKind -Message 'Graph-fout 403 op x (Forbidden): Tenant is not licensed' | Should -Be 'NotLicensed'
        Get-JorCheckErrorKind -Message 'Graph-fout 400 op x (BadRequest): Request not applicable to target tenant.' | Should -Be 'NotLicensed'
        Get-JorCheckErrorKind -Message 'Graph-fout 403 op x (Authorization_RequestDenied): Insufficient privileges' | Should -Be 'NoAccess'
        Get-JorCheckErrorKind -Message 'Graph-fout 401 op x (InvalidAuthenticationToken)' | Should -Be 'SignIn'
        Get-JorCheckErrorKind -Message 'kapot' | Should -Be 'Other'
    }

    It 'Get-JorExpiringData keeps a failing part as a problem, stops on a 401, and names the Graph status' {
        $reader = {
            param($Path)
            if ($Path -like 'applications*') {
                @{ value = @(@{ displayName = 'Boekhouding'; passwordCredentials = @(@{ displayName = 'koppeling'; endDateTime = (& $soon 10) }); keyCredentials = @() }) }
            }
            else {
                $exception = [System.InvalidOperationException]::new('Graph-fout 403')
                $exception.Data['JorStatus'] = 403
                throw $exception
            }
        }
        $data = Get-JorExpiringData -Reader $reader -Days 30
        @($data.items).Count | Should -Be 1
        $data.items[0].kind | Should -Be 'secret'
        @($data.problems) | Should -Be @('Licentie-abonnementen konden niet worden gelezen (Graph-fout 403).')
        { Get-JorExpiringData -Reader { throw 'Graph-fout 401 op applications (InvalidAuthenticationToken)' } } | Should -Throw '*401*'
    }
}

Describe 'monitor.morningcheck' {
    BeforeEach {
        $global:JorTestGraph = Get-TestGraph
        $global:JorTestMailboxes = @()
        Mock Invoke-JorGraph {
            $g = $global:JorTestGraph
            foreach ($key in $g.failures.Keys) { if ($Uri -like "$key*") { throw $g.failures[$key] } }
            switch -Wildcard ($Uri) {
                'identityProtection/riskyUsers*' { return [pscustomobject]@{ value = $g.risky } }
                'applications*' { return [pscustomobject]@{ value = $g.apps } }
                'directory/subscriptions*' { return [pscustomobject]@{ value = $g.subs } }
                'deviceManagement/managedDevices*' { return [pscustomobject]@{ value = $g.devices } }
                'subscribedSkus*' { return [pscustomobject]@{ value = $g.skus } }
            }
        }
    }

    It 'returns the five checks in order; without Exchange forwarding is not checked' {
        $results = Invoke-TestCheck
        @($results.check) | Should -Be @('morning.forwarding', 'morning.riskyusers', 'morning.expiring', 'morning.noncompliant', 'morning.licenses')
        $results[0].status | Should -Be 'Info'
        $results[0].evidence.notChecked | Should -BeTrue
        $results[0].evidence.reason | Should -Be 'Geen verbinding met Exchange Online.'
        @($results[1..4].status) | Should -Be @('Pass', 'Pass', 'Pass', 'Pass')
        $results[1].summary | Should -Be 'Niets gevonden.'
    }

    It 'finds external forwarding: <Count> mailbox(es) gives <Status>' -ForEach @(
        @{ Count = 0; Status = 'Pass' }
        @{ Count = 1; Status = 'Fail' }
    ) {
        $global:JorTestMailboxes = @(
            [pscustomobject]@{ UserPrincipalName = 'anna@contoso.example'; DisplayName = 'Anna'; ForwardingSmtpAddress = 'smtp:collega@contoso.example'; DeliverToMailboxAndForward = $false }
            if ($Count -gt 0) { [pscustomobject]@{ UserPrincipalName = 'piet@contoso.example'; DisplayName = 'Piet'; ForwardingSmtpAddress = 'smtp:piet@gmail.example'; DeliverToMailboxAndForward = $true } }
        )
        $result = (Invoke-TestCheck -Exchange)[0]
        $result.status | Should -Be $Status
        $result.evidence.total | Should -Be $Count
        if ($Count) { $result.evidence.items[0].key | Should -Be 'piet@contoso.example|piet@gmail.example' }
    }

    It 'judges risky users: <Name> gives <Status>' -ForEach @(
        @{ Name = 'none'; Users = @(); Status = 'Pass' }
        @{ Name = 'one medium'; Users = @(@{ id = 'u1'; userPrincipalName = 'a@x'; riskLevel = 'medium'; riskState = 'atRisk' }); Status = 'Warning' }
        @{ Name = 'one high'; Users = @(@{ id = 'u1'; userPrincipalName = 'a@x'; riskLevel = 'high'; riskState = 'atRisk' }); Status = 'Fail' }
        @{ Name = 'one confirmed compromised'; Users = @(@{ id = 'u1'; userPrincipalName = 'a@x'; riskLevel = 'low'; riskState = 'confirmedCompromised' }); Status = 'Fail' }
    ) {
        $global:JorTestGraph.risky = @($Users | ForEach-Object { [pscustomobject]$_ })
        (Invoke-TestCheck)[1].status | Should -Be $Status
    }

    It 'judges what runs out: <Name> gives <Status>' -ForEach @(
        @{ Name = 'nothing'; Days = $null; Status = 'Pass' }
        @{ Name = 'in 20 days'; Days = 20; Status = 'Warning' }
        @{ Name = 'in 5 days'; Days = 5; Status = 'Fail' }
    ) {
        if ($Days) { $global:JorTestGraph.apps = @([pscustomobject]@{ displayName = 'App'; passwordCredentials = @([pscustomobject]@{ displayName = 'geheim'; endDateTime = (& $soon $Days) }); keyCredentials = @() }) }
        (Invoke-TestCheck)[2].status | Should -Be $Status
    }

    It 'gives a subscription the same key whatever its number of licences' {
        $end = & $soon 12
        $global:JorTestGraph.subs = @([pscustomobject]@{ skuPartNumber = 'SPB'; status = 'Enabled'; isTrial = $false; totalLicenses = 10; nextLifecycleDateTime = $end })
        $first = (Invoke-TestCheck)[2].evidence.items[0].key
        $global:JorTestGraph.subs[0].totalLicenses = 25
        (Invoke-TestCheck)[2].evidence.items[0].key | Should -Be $first
    }

    It 'judges non-compliant devices: <Count> gives <Status>' -ForEach @(@{ Count = 0; Status = 'Pass' }, @{ Count = 1; Status = 'Warning' }) {
        $global:JorTestGraph.devices = @(1..$Count | Where-Object { $Count } | ForEach-Object { [pscustomobject]@{ id = "d$_"; deviceName = "PC-$_"; userPrincipalName = 'a@x'; operatingSystem = 'Windows'; lastSyncDateTime = '2026-12-01' } })
        (Invoke-TestCheck)[3].status | Should -Be $Status
    }

    It 'judges licences: <Name> gives <Status>' -ForEach @(
        @{ Name = 'none free'; Part = 'SPB'; Enabled = 10; Consumed = 10; Status = 'Warning' }
        @{ Name = '96 percent used'; Part = 'SPB'; Enabled = 100; Consumed = 96; Status = 'Warning' }
        @{ Name = 'over-assigned'; Part = 'SPB'; Enabled = 10; Consumed = 11; Status = 'Fail' }
        @{ Name = 'exactly 95 percent'; Part = 'SPB'; Enabled = 100; Consumed = 95; Status = 'Pass' }
        @{ Name = 'a free licence that is full'; Part = 'FLOW_FREE'; Enabled = 10; Consumed = 10; Status = 'Pass' }
        @{ Name = 'none enabled and none used'; Part = 'SPB'; Enabled = 0; Consumed = 0; Status = 'Pass' }
    ) {
        $global:JorTestGraph.skus = @([pscustomobject]@{ skuId = 's1'; skuPartNumber = $Part; capabilityStatus = 'Enabled'; consumedUnits = $Consumed; prepaidUnits = [pscustomobject]@{ enabled = $Enabled } })
        (Invoke-TestCheck)[4].status | Should -Be $Status
    }

    It 'keeps 50 of 120 items and marks a 21st page as not all read' {
        $global:JorTestGraph.devices = @(1..120 | ForEach-Object { [pscustomobject]@{ id = "d$_"; deviceName = ('PC-{0:D3}' -f $_); userPrincipalName = 'a@x'; operatingSystem = 'Windows'; lastSyncDateTime = '2026-12-01' } })
        $result = (Invoke-TestCheck)[3]
        @($result.evidence.items).Count | Should -Be 50
        $result.evidence.total | Should -Be 120
        $result.evidence.truncated | Should -BeFalse

        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'deviceManagement/managedDevices*' } {
            [pscustomobject]@{ value = @([pscustomobject]@{ id = [guid]::NewGuid().ToString(); deviceName = 'PC'; userPrincipalName = 'a@x'; operatingSystem = 'Windows'; lastSyncDateTime = '2026-12-01' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?$skiptoken=x' }
        }
        $result = (Invoke-TestCheck)[3]
        $result.evidence.truncated | Should -BeTrue
        $result.summary | Should -BeLike '*(niet alles gelezen)'
        # 1 page for the first run, 20 for the second.
        Should -Invoke Invoke-JorGraph -ParameterFilter { $Uri -like 'deviceManagement/managedDevices*' } -Times 21 -Exactly
    }

    It 'marks a check <Name> as not checked, or as an error, and goes on' -ForEach @(
        @{ Name = 'without Entra ID P2'; Path = 'identityProtection/riskyUsers'; Index = 1; Error = 'Graph-fout 403 op x (Forbidden): Tenant is not licensed for Identity Protection'; Status = 'Info'; Reason = 'Vraagt Entra ID P2.' }
        @{ Name = 'without Intune'; Path = 'deviceManagement/managedDevices'; Index = 3; Error = 'Graph-fout 400 op x (BadRequest): Request not applicable to target tenant.'; Status = 'Info'; Reason = 'Deze tenant heeft geen Intune.' }
        @{ Name = 'without permission'; Path = 'subscribedSkus'; Index = 4; Error = 'Graph-fout 403 op x (Authorization_RequestDenied): Insufficient privileges'; Status = 'Info'; Reason = 'Geen leesrecht: het account of de Reader-app mist een recht of rol.' }
        @{ Name = 'with another error'; Path = 'subscribedSkus'; Index = 4; Error = 'Graph-fout 500 op x (generalException): kapot'; Status = 'Error'; Reason = $null }
    ) {
        $global:JorTestGraph.failures[$Path] = $Error
        $results = Invoke-TestCheck
        $results.Count | Should -Be 5
        $results[$Index].status | Should -Be $Status
        $results[$Index].evidence.reason | Should -Be $Reason
        if ($Status -eq 'Error') { $results[$Index].summary | Should -BeLike 'De controle kon niet worden uitgevoerd: *kapot' }
        @($results | Where-Object { $_.status -eq 'Pass' }).Count | Should -Be 3
    }

    It 'gives the expiring check Error when every part fails, with the problems' {
        $global:JorTestGraph.failures['applications'] = 'Graph-fout 403 op applications (Authorization_RequestDenied): Insufficient privileges'
        $global:JorTestGraph.failures['directory/subscriptions'] = 'Graph-fout 403 op directory/subscriptions (Authorization_RequestDenied): Insufficient privileges'
        $result = (Invoke-TestCheck)[2]
        $result.status | Should -Be 'Error'
        @($result.evidence.problems).Count | Should -Be 2
    }

    It 'stops the run on a refused sign-in' {
        $global:JorTestGraph.failures['subscribedSkus'] = 'Graph-fout 401 op subscribedSkus (InvalidAuthenticationToken): Access token has expired'
        { Invoke-TestCheck } | Should -Throw 'Microsoft Graph weigerde de aanmelding voor Contoso (401). Meld je opnieuw aan.'
    }
}
