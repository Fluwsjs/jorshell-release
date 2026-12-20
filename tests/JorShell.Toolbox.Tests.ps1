[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helpers that build objects in memory.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Mock bodies cannot see the variables of this file.')]
param()

# The Toolbox (fase 2, levering 2.1): the helpers of JorShell.Toolbox and the tools IP-calculator,
# DNS lookup, TCP-poortdiagnose and HTTP-diagnose. No real network: every answer is mocked.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'support' 'JorTestServer.ps1')
    Remove-Module JorShell.Toolbox -ErrorAction SilentlyContinue
    $environment = Initialize-JorTestEnvironment -Path (Join-Path $TestDrive 'env') -Seed
    $saved = @{}
    foreach ($name in 'JORSHELL_CONFIG_PATH', 'JORSHELL_DATA_PATH', 'JORSHELL_ACTIONS_PATH') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
    $env:JORSHELL_CONFIG_PATH = $environment.ConfigPath
    $env:JORSHELL_DATA_PATH = $environment.DataPath
    $env:JORSHELL_ACTIONS_PATH = $environment.ActionsPath
    foreach ($tool in Get-ChildItem (Join-Path $repoRoot 'actions') -Directory -Filter 'tool.*') { Copy-Item -LiteralPath $tool.FullName -Destination $environment.ActionsPath -Recurse }
    ConvertTo-Json -InputObject @{ features = @{ toolbox = $true } } | Set-Content -LiteralPath (Join-Path $environment.ConfigPath 'jorshell.json')
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force
    $toolboxLoadedAtStart = [bool](Get-Module JorShell.Toolbox)

    function New-Context([string[]]$Targets) {
        [pscustomobject]@{ PSTypeName = 'JorShell.Context'; Kind = 'tool'; Destinations = 'target'; Targets = $Targets }
    }
    function Invoke-Tool([string]$Id, [hashtable]$Parameters, [string[]]$Targets) {
        @(& (Join-Path $repoRoot 'actions' $Id 'action.ps1') -JorContext (New-Context $Targets) @Parameters)
    }
    function New-DnsRecord([string]$Name, [string]$Type, [hashtable]$Data, [long]$Ttl = 300, [string]$Section = 'Answer') {
        $record = [ordered]@{ Name = $Name; Type = $Type; TTL = $Ttl; Section = $Section }
        foreach ($key in $Data.Keys) { $record[$key] = $Data[$key] }
        [pscustomobject]$record
    }
    $injections = @('contoso.nl; Remove-Item C:\', 'contoso.nl && calc', '$(Start-Process calc)', "contoso.nl`nevil", '<script>alert(1)</script>', "contoso.nl' OR '1'='1", '..\..\windows', 'contoso.nl|whoami')
}

AfterAll {
    foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
}

Describe 'Tools of the Toolbox in JorShell' {
    It 'loads the Toolbox module only for a tool run' {
        $toolboxLoadedAtStart | Should -BeFalse
        $run = Invoke-JorAction -Tenant '_local' -Action 'tool.network.ipcalc' -Parameters @{ Subnet = '192.168.1.10/24' }
        $run.status | Should -Be 'success'
        Get-Module JorShell.Toolbox | Should -Not -BeNullOrEmpty
    }

    It 'lists the tools with their sources' {
        $tools = (Invoke-JorApiHandler -Name ToolList).Body.tools
        foreach ($id in 'tool.network.ipcalc', 'tool.dns.lookup', 'tool.network.ports', 'tool.web.http', 'tool.network.ping', 'tool.network.traceroute', 'tool.dns.mx', 'tool.cert.ssl', 'tool.network.local', 'tool.network.wifi', 'tool.network.publicip', 'tool.dns.rdap', 'tool.mail.blocklist', 'tool.util.errorcode') {
            $tool = $tools | Where-Object id -EQ $id
            $tool | Should -Not -BeNullOrEmpty -Because $id
            $tool.output.type | Should -Be 'checks'
            @($tool.references).Count | Should -BeGreaterThan 0
            @($tool.references.url | Where-Object { $_ -notmatch '^https://' }) | Should -BeNullOrEmpty
        }
        @((Invoke-JorApiHandler -Name ToolList).Body.errors) | Should -BeNullOrEmpty
    }

    It 'refuses a manifest with a source that is not https' {
        $folder = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'bad.refs') -Force
        $manifest = Get-Content (Join-Path $repoRoot 'actions' 'tool.network.ipcalc' 'action.json') -Raw | ConvertFrom-Json -AsHashtable
        $manifest.id = 'bad.refs'
        $manifest.references = @(@{ title = 'Bron'; url = 'http://example.com' })
        ConvertTo-Json $manifest -Depth 6 | Set-Content (Join-Path $folder 'action.json')
        Copy-Item (Join-Path $repoRoot 'actions' 'tool.network.ipcalc' 'action.ps1') $folder
        $load = & (Get-Module JorShell.Core) { param($Path) Read-JorActionManifest -Path $Path } $folder.FullName
        $load.Valid | Should -BeFalse
        $load.Problems -join ' ' | Should -Match 'references'
    }

    It 'refuses injection strings in <Action> before the tool runs' -ForEach @(
        @{ Action = 'tool.dns.lookup'; Field = 'Name' }
        @{ Action = 'tool.network.ports'; Field = 'Target' }
        @{ Action = 'tool.web.http'; Field = 'Url' }
        @{ Action = 'tool.network.ipcalc'; Field = 'CheckAddress' }
    ) {
        foreach ($value in $injections) {
            $parameters = @{ $Field = $value; Subnet = '10.0.0.0/8'; Authorized = $true }
            { Invoke-JorAction -Tenant '_local' -Action $Action -Parameters $parameters } | Should -Throw -Because $value
        }
    }
}

Describe 'Toolbox helpers' {
    BeforeAll {
        Import-Module (Join-Path $repoRoot 'src' 'JorShell.Toolbox' 'JorShell.Toolbox.psd1') -Force
    }

    Context 'Resolve-JorDns' {
        It 'refuses a name that is not a target of the run' {
            Mock -ModuleName JorShell.Toolbox Invoke-JorDnsQuery { throw 'no network' }
            { Resolve-JorDns -JorContext (New-Context 'contoso.nl') -Name 'fabrikam.com' -Type A } | Should -Throw '*geen verbinding maken*'
            Should -Invoke -ModuleName JorShell.Toolbox Invoke-JorDnsQuery -Times 0
        }

        It 'returns the answer records with their TTL' {
            Mock -ModuleName JorShell.Toolbox Invoke-JorDnsQuery {
                @{ Records = @(
                        New-DnsRecord 'Contoso.nl' 'MX' @{ Preference = 10; NameExchange = 'contoso-nl.mail.protection.outlook.com' } 3600
                        New-DnsRecord 'contoso.nl' 'SOA' @{ PrimaryServer = 'ns1.contoso.nl' } 60 'Authority'
                    ); Error = $null }
            }
            $answer = Resolve-JorDns -JorContext (New-Context 'contoso.nl') -Name 'contoso.nl' -Type MX -Resolver '1.1.1.1'
            $answer.status | Should -Be 'ok'
            $answer.server | Should -Be '1.1.1.1'
            @($answer.records).Count | Should -Be 1
            $answer.records[0].data | Should -Be '10 contoso-nl.mail.protection.outlook.com'
            $answer.records[0].ttl | Should -Be 3600
            Should -Invoke -ModuleName JorShell.Toolbox Invoke-JorDnsQuery -ParameterFilter { $Server -eq '1.1.1.1' -and $Type -eq 'MX' }
        }

        It 'reports <Status> for <Problem>' -ForEach @(
            @{ Problem = 'timeout'; Status = 'timeout' }
            @{ Problem = 'DNS_ERROR_RCODE_NAME_ERROR,Microsoft.DnsClient.Commands.ResolveDnsName'; Status = 'nxdomain' }
            @{ Problem = 'DNS_INFO_NO_RECORDS'; Status = 'nodata' }
            @{ Problem = 'Server failure'; Status = 'error' }
        ) {
            Mock -ModuleName JorShell.Toolbox Invoke-JorDnsQuery { @{ Records = @(); Error = $Problem } }
            (Resolve-JorDns -JorContext (New-Context 'contoso.nl') -Name 'contoso.nl' -Type A).status | Should -Be $Status
        }

        It 'asks a name server of the zone itself for authoritative' {
            Mock -ModuleName JorShell.Toolbox Invoke-JorDnsQuery -ParameterFilter { $Type -eq 'NS' -and $Name -eq 'www.contoso.nl' } { @{ Records = @(); Error = $null } }
            Mock -ModuleName JorShell.Toolbox Invoke-JorDnsQuery -ParameterFilter { $Type -eq 'NS' -and $Name -eq 'contoso.nl' } {
                @{ Records = @((New-DnsRecord 'contoso.nl' 'NS' @{ NameHost = 'ns2.contoso.nl' }), (New-DnsRecord 'contoso.nl' 'NS' @{ NameHost = 'ns1.contoso.nl' })); Error = $null }
            }
            Mock -ModuleName JorShell.Toolbox Invoke-JorDnsQuery -ParameterFilter { $Type -eq 'A' } { @{ Records = @(New-DnsRecord 'www.contoso.nl' 'A' @{ IP4Address = '203.0.113.10' }); Error = $null } }
            $answer = Resolve-JorDns -JorContext (New-Context 'www.contoso.nl') -Name 'www.contoso.nl' -Type A -Resolver authoritative
            $answer.server | Should -Be 'ns1.contoso.nl'
            $answer.resolver | Should -Be 'Autoritatief (ns1.contoso.nl)'
            $answer.records[0].data | Should -Be '203.0.113.10'
        }

        It 'reads CAA records from a DNS answer' {
            $name = [byte[]]@(7) + [Text.Encoding]::ASCII.GetBytes('example') + [byte[]]@(3) + [Text.Encoding]::ASCII.GetBytes('com') + [byte[]]@(0)
            $rdata = [byte[]]@(0, 5) + [Text.Encoding]::ASCII.GetBytes('issue') + [Text.Encoding]::ASCII.GetBytes('letsencrypt.org')
            $bytes = [byte[]](@(0x12, 0x34, 0x81, 0x80, 0, 1, 0, 1, 0, 0, 0, 0) + $name + @(1, 1, 0, 1) + @(0xC0, 0x0C, 1, 1, 0, 1, 0, 0, 1, 0x2C, 0, $rdata.Length) + $rdata)
            $answer = & (Get-Module JorShell.Toolbox) { param($Bytes) ConvertFrom-JorCaaAnswer -Answer $Bytes -Id 0x1234 -Name 'example.com' } $bytes
            $answer.Error | Should -BeNullOrEmpty
            $answer.Records[0].TTL | Should -Be 300
            $answer.Records[0].Tag | Should -Be 'issue'
            $answer.Records[0].Value | Should -Be 'letsencrypt.org'
            # Another id, or NXDOMAIN, is no answer.
            (& (Get-Module JorShell.Toolbox) { param($Bytes) ConvertFrom-JorCaaAnswer -Answer $Bytes -Id 1 -Name 'example.com' } $bytes).Error | Should -Be 'invalid'
            $bytes[3] = 0x83
            (& (Get-Module JorShell.Toolbox) { param($Bytes) ConvertFrom-JorCaaAnswer -Answer $Bytes -Id 0x1234 -Name 'example.com' } $bytes).Error | Should -Be 'nxdomain'
        }
    }

    Context 'Test-JorTcpPort' {
        It 'refuses more than 10 ports and other hosts' {
            Mock -ModuleName JorShell.Toolbox Connect-JorTcpSocket { throw 'no network' }
            { Test-JorTcpPort -JorContext (New-Context 'contoso.nl') -HostName 'contoso.nl' -Port (1..11) } | Should -Throw
            { Test-JorTcpPort -JorContext (New-Context 'contoso.nl') -HostName 'fabrikam.com' -Port 443 } | Should -Throw '*geen verbinding maken*'
        }

        It 'reads a banner only where the server speaks first' {
            Mock -ModuleName JorShell.Toolbox Start-Sleep {}
            Mock -ModuleName JorShell.Toolbox Connect-JorTcpSocket { @{ State = 'open'; Address = '203.0.113.5:25'; Banner = $null; Message = $null; DurationMs = 3 } }
            $answers = @(Test-JorTcpPort -JorContext (New-Context 'mail.contoso.nl') -HostName 'mail.contoso.nl' -Port 25, 443 -Banner)
            $answers.Count | Should -Be 2
            Should -Invoke -ModuleName JorShell.Toolbox Connect-JorTcpSocket -Times 1 -Exactly -ParameterFilter { $Port -eq 25 -and $ReadBanner }
            Should -Invoke -ModuleName JorShell.Toolbox Connect-JorTcpSocket -Times 1 -Exactly -ParameterFilter { $Port -eq 443 -and -not $ReadBanner }
        }
    }

    Context 'Invoke-JorHttpProbe' {
        BeforeAll {
            function New-HttpAnswer([int]$Status, [hashtable]$Headers = @{}, [string]$Problem) {
                $ordered = [ordered]@{}
                foreach ($key in $Headers.Keys) { $ordered[$key] = $Headers[$key] }
                @{ Status = $Status; Reason = 'x'; Version = '1.1'; RemoteAddress = '203.0.113.7:443'; TlsProtocol = 'Tls13'; Headers = $ordered
                    Timings = [ordered]@{ dnsMs = 1; connectMs = 2; tlsMs = 3; ttfbMs = 4; totalMs = 10 }; Error = $Problem }
            }
        }

        It 'follows redirects within the domain, step by step' {
            Mock -ModuleName JorShell.Toolbox Send-JorHttpRequest -ParameterFilter { $Url -eq 'http://contoso.nl/' } { New-HttpAnswer 301 @{ location = 'https://www.contoso.nl/' } }
            Mock -ModuleName JorShell.Toolbox Send-JorHttpRequest -ParameterFilter { $Url -eq 'https://www.contoso.nl/' } { New-HttpAnswer 302 @{ location = '/start' } }
            Mock -ModuleName JorShell.Toolbox Send-JorHttpRequest -ParameterFilter { $Url -eq 'https://www.contoso.nl/start' } { New-HttpAnswer 200 }
            $probe = Invoke-JorHttpProbe -JorContext (New-Context 'http://contoso.nl') -Url 'http://contoso.nl'
            @($probe.hops.url) | Should -Be @('http://contoso.nl/', 'https://www.contoso.nl/', 'https://www.contoso.nl/start')
            $probe.stoppedReason | Should -BeNullOrEmpty
        }

        It 'stops at a redirect to another domain, and at a loop' {
            Mock -ModuleName JorShell.Toolbox Send-JorHttpRequest -ParameterFilter { $Url -eq 'https://contoso.nl/' } { New-HttpAnswer 302 @{ location = 'https://login.fabrikam.com/' } }
            $probe = Invoke-JorHttpProbe -JorContext (New-Context 'https://contoso.nl') -Url 'https://contoso.nl'
            @($probe.hops).Count | Should -Be 1
            $probe.stoppedReason | Should -Match 'ander domein \(login.fabrikam.com\)'
            Mock -ModuleName JorShell.Toolbox Send-JorHttpRequest -ParameterFilter { $Url -eq 'https://loop.contoso.nl/' } { New-HttpAnswer 302 @{ location = 'https://loop.contoso.nl/' } }
            (Invoke-JorHttpProbe -JorContext (New-Context 'https://loop.contoso.nl') -Url 'https://loop.contoso.nl').stoppedReason | Should -Match 'lus'
            Should -Invoke -ModuleName JorShell.Toolbox Send-JorHttpRequest -Times 0 -ParameterFilter { $Url -like '*fabrikam*' }
        }

        It 'refuses a URL of another host' {
            { Invoke-JorHttpProbe -JorContext (New-Context 'https://contoso.nl') -Url 'https://fabrikam.com' } | Should -Throw '*geen verbinding maken*'
        }
    }
}

Describe 'The tool scripts' {
    BeforeAll {
        Import-Module (Join-Path $repoRoot 'src' 'JorShell.Toolbox' 'JorShell.Toolbox.psd1') -Force
    }

    Context 'IP-calculator' {
        It 'calculates <Subnet>' -ForEach @(
            @{ Subnet = '192.168.1.10/24'; Network = '192.168.1.0'; Usable = '254'; First = '192.168.1.1'; Last = '192.168.1.254'; Mask = '255.255.255.0'; Wildcard = '0.0.0.255'; Broadcast = '192.168.1.255' }
            @{ Subnet = '10.1.2.3/255.255.240.0'; Network = '10.1.0.0'; Usable = '4094'; First = '10.1.0.1'; Last = '10.1.15.254'; Mask = '255.255.240.0'; Wildcard = '0.0.15.255'; Broadcast = '10.1.15.255' }
            # RFC 3021: a /31 has two usable addresses and no broadcast.
            @{ Subnet = '192.0.2.1/31'; Network = '192.0.2.0'; Usable = '2'; First = '192.0.2.0'; Last = '192.0.2.1'; Mask = '255.255.255.254'; Wildcard = '0.0.0.1'; Broadcast = $null }
            @{ Subnet = '192.0.2.7/32'; Network = '192.0.2.7'; Usable = '1'; First = '192.0.2.7'; Last = '192.0.2.7'; Mask = '255.255.255.255'; Wildcard = '0.0.0.0'; Broadcast = $null }
        ) {
            $check = (Invoke-Tool 'tool.network.ipcalc' @{ Subnet = $Subnet })[0]
            $check.evidence.network | Should -Be $Network
            $check.evidence.usableHosts | Should -Be $Usable
            $check.evidence.firstHost | Should -Be $First
            $check.evidence.lastHost | Should -Be $Last
            $check.evidence.mask | Should -Be $Mask
            $check.evidence.wildcard | Should -Be $Wildcard
            $check.evidence.broadcast | Should -Be $Broadcast
        }

        It 'calculates an IPv6 prefix (RFC 4291 documentation range)' {
            $check = (Invoke-Tool 'tool.network.ipcalc' @{ Subnet = '2001:db8:abcd:12::1/64' })[0]
            $check.evidence.network | Should -Be '2001:db8:abcd:12::'
            $check.evidence.lastAddress | Should -Be '2001:db8:abcd:12:ffff:ffff:ffff:ffff'
            $check.evidence.totalAddresses | Should -Be '18446744073709551616'
        }

        It 'checks whether an address fits and splits with VLSM' {
            $checks = Invoke-Tool 'tool.network.ipcalc' @{ Subnet = '192.168.10.0/24'; CheckAddress = '192.168.11.1'; Vlsm = '10, 100, 50' }
            ($checks | Where-Object check -EQ 'ipcalc.contains').status | Should -Be 'Fail'
            @($checks | Where-Object check -EQ 'ipcalc.vlsm' | ForEach-Object target) | Should -Be @('192.168.10.0/25', '192.168.10.128/26', '192.168.10.192/28')
            (Invoke-Tool 'tool.network.ipcalc' @{ Subnet = '192.168.10.0/24'; CheckAddress = '192.168.10.77' } | Where-Object check -EQ 'ipcalc.contains').status | Should -Be 'Pass'
            (Invoke-Tool 'tool.network.ipcalc' @{ Subnet = '192.168.10.0/26'; Vlsm = '50, 50' } | Where-Object check -EQ 'ipcalc.vlsm')[-1].status | Should -Be 'Fail'
        }

        It 'refuses an invalid subnet or mask' -ForEach @(
            @{ Subnet = '192.168.1.0' }, @{ Subnet = '192.168.1.0/33' }, @{ Subnet = '192.168.1.0/255.0.255.0' }, @{ Subnet = '300.1.1.1/24' }, @{ Subnet = '$(calc)/24' }, @{ Subnet = '10.0.0.0/8; rm -rf' }
        ) {
            { Invoke-Tool 'tool.network.ipcalc' @{ Subnet = $Subnet } } | Should -Throw
        }
    }

    Context 'DNS lookup' {
        It 'turns each answer into a check' {
            Mock Resolve-JorDns -ParameterFilter { $Type -eq 'A' } { [pscustomobject]@{ name = 'contoso.nl'; type = 'A'; resolver = 'Systeem'; status = 'ok'; message = $null; records = @([pscustomobject]@{ name = 'contoso.nl'; type = 'A'; ttl = 300; data = '203.0.113.1' }); durationMs = 4 } }
            Mock Resolve-JorDns -ParameterFilter { $Type -ne 'A' } { [pscustomobject]@{ name = 'contoso.nl'; type = $Type; resolver = 'Systeem'; status = 'nodata'; message = 'x'; records = @(); durationMs = 2 } }
            $checks = Invoke-Tool 'tool.dns.lookup' @{ Name = 'contoso.nl' } 'contoso.nl'
            @($checks.check) | Should -Be @('dns.a', 'dns.aaaa', 'dns.cname', 'dns.mx', 'dns.txt', 'dns.ns', 'dns.soa', 'dns.caa')
            $checks[0].status | Should -Be 'Pass'
            $checks[0].summary | Should -Match '203.0.113.1 \(TTL 300\)'
            $checks[1].status | Should -Be 'Info'
        }

        It 'looks up the PTR of an IP address and reports a missing name' {
            Mock Resolve-JorDns { [pscustomobject]@{ name = '203.0.113.1'; type = $Type; resolver = 'Systeem'; status = 'nxdomain'; message = 'x'; records = @(); durationMs = 2 } }
            $checks = Invoke-Tool 'tool.dns.lookup' @{ Name = '203.0.113.1' } '203.0.113.1'
            @($checks.check) | Should -Be @('dns.ptr')
            $checks[0].status | Should -Be 'Fail'
        }

        It 'warns when the resolvers disagree' {
            Mock Resolve-JorDns {
                $data = if ($Resolver -eq '8.8.8.8') { '203.0.113.9' } else { '203.0.113.1' }
                [pscustomobject]@{ name = 'contoso.nl'; type = 'A'; resolver = $Resolver; status = 'ok'; message = $null; records = @([pscustomobject]@{ name = 'contoso.nl'; type = 'A'; ttl = 60; data = $data }); durationMs = 1 }
            }
            $checks = Invoke-Tool 'tool.dns.lookup' @{ Name = 'contoso.nl'; RecordType = 'A'; Compare = $true } 'contoso.nl'
            ($checks | Where-Object check -EQ 'dns.compare.a').status | Should -Be 'Warning'
            ($checks | Where-Object check -EQ 'dns.compare.a').summary | Should -Match '8.8.8.8 wijkt af'
        }
    }

    Context 'TCP-poortdiagnose' {
        It 'needs the confirmation "Ik ben gemachtigd"' {
            Mock Test-JorTcpPort { throw 'no network' }
            { Invoke-Tool 'tool.network.ports' @{ Target = 'contoso.nl' } 'contoso.nl' } | Should -Throw '*gemachtigd*'
            Should -Invoke Test-JorTcpPort -Times 0
        }

        It 'refuses more than 10 ports and invalid ports' -ForEach @(
            @{ Ports = '1,2,3,4,5,6,7,8,9,10' }, @{ Ports = '0' }, @{ Ports = '70000' }, @{ Ports = '443; calc' }, @{ Ports = '22-25' }
        ) {
            Mock Test-JorTcpPort { throw 'no network' }
            { Invoke-Tool 'tool.network.ports' @{ Target = 'contoso.nl'; Ports = $Ports; Authorized = $true } 'contoso.nl' } | Should -Throw
            Should -Invoke Test-JorTcpPort -Times 0
        }

        It 'explains open, closed and filtered' {
            Mock Test-JorTcpPort {
                [pscustomobject]@{ host = 'mail.contoso.nl'; port = 25; state = 'open'; address = '203.0.113.5:25'; banner = '220 mail.contoso.nl ESMTP'; message = $null; durationMs = 5 }
                [pscustomobject]@{ host = 'mail.contoso.nl'; port = 465; state = 'closed'; address = $null; banner = $null; message = $null; durationMs = 5 }
                [pscustomobject]@{ host = 'mail.contoso.nl'; port = 587; state = 'filtered'; address = $null; banner = $null; message = $null; durationMs = 3000 }
            }
            $checks = Invoke-Tool 'tool.network.ports' @{ Target = 'mail.contoso.nl'; Preset = 'smtp'; Authorized = $true } 'mail.contoso.nl'
            @($checks.status) | Should -Be @('Pass', 'Fail', 'Warning')
            $checks[0].summary | Should -Match '220 mail.contoso.nl ESMTP'
            $checks[2].summary | Should -Match 'gefilterd'
            Should -Invoke Test-JorTcpPort -ParameterFilter { "$Port" -eq '25 465 587' }
        }
    }

    Context 'HTTP-diagnose' {
        It 'gives advice for missing security headers and keeps cookies out' {
            Mock Invoke-JorHttpProbe {
                $headers = [ordered]@{ 'set-cookie' = 'session=geheim'; 'server' = 'Apache/2.4.1'; 'x-content-type-options' = 'nosniff' }
                [pscustomobject]@{ url = 'http://contoso.nl/'; stoppedReason = $null; hops = @(
                        [pscustomobject]@{ url = 'http://contoso.nl/'; status = 301; reason = 'Moved'; httpVersion = '1.1'; remoteAddress = 'a'; tlsProtocol = $null; headers = [ordered]@{ location = 'https://contoso.nl/' }; timings = [ordered]@{ dnsMs = 1; connectMs = 1; tlsMs = 0; ttfbMs = 1; totalMs = 3 }; location = 'https://contoso.nl/'; error = $null }
                        [pscustomobject]@{ url = 'https://contoso.nl/'; status = 200; reason = 'OK'; httpVersion = '1.1'; remoteAddress = 'a'; tlsProtocol = 'Tls12'; headers = $headers; timings = [ordered]@{ dnsMs = 1; connectMs = 1; tlsMs = 5; ttfbMs = 9; totalMs = 16 }; location = $null; error = $null }
                    )
                }
            }
            $checks = Invoke-Tool 'tool.web.http' @{ Url = 'http://contoso.nl/' } 'http://contoso.nl/'
            ($checks | Where-Object check -EQ 'http.redirects').status | Should -Be 'Pass'
            ($checks | Where-Object check -EQ 'http.tls').summary | Should -Match 'TLS 1.2'
            ($checks | Where-Object check -EQ 'http.header.hsts').status | Should -Be 'Warning'
            ($checks | Where-Object check -EQ 'http.header.hsts').summary | Should -Match 'max-age=31536000'
            ($checks | Where-Object check -EQ 'http.header.x-content-type-options').status | Should -Be 'Pass'
            ($checks | Where-Object check -EQ 'http.header.server').summary | Should -Match 'Apache/2.4.1'
            ConvertTo-Json $checks -Depth 10 | Should -Not -Match 'geheim'
        }

        It 'reports a site that does not answer' {
            Mock Invoke-JorHttpProbe {
                [pscustomobject]@{ url = 'https://contoso.nl/'; stoppedReason = $null; hops = @([pscustomobject]@{ url = 'https://contoso.nl/'; status = 0; reason = $null; httpVersion = $null; remoteAddress = $null; tlsProtocol = $null; headers = [ordered]@{}; timings = $null; location = $null; error = 'Geen antwoord binnen 10 seconden.' }) }
            }
            $checks = Invoke-Tool 'tool.web.http' @{ Url = 'https://contoso.nl/' } 'https://contoso.nl/'
            @($checks).Count | Should -Be 1
            $checks[0].status | Should -Be 'Error'
            $checks[0].summary | Should -Match 'Geen antwoord'
        }
    }


    Context 'Ping' {
        It 'reports loss, times and jitter: <Name>' -ForEach @(
            @{ Name = 'all answered'; Times = @(10, 12, 14); Status = 'Pass'; Summary = 'Alle 3 pakketten beantwoord. Tijd 10/12/14 ms (min/gem/max), jitter 2 ms.' }
            @{ Name = 'one lost'; Times = @(10, $null, 14); Status = 'Warning'; Summary = '1 van de 3 pakketten verloren (33.3%)*' }
            @{ Name = 'none answered'; Times = @($null, $null); Status = 'Fail'; Summary = '*gaf op geen van de 2 pakketten antwoord*' }
        ) {
            $global:JorTestTimes = $Times
            Mock Send-JorPing { for ($i = 0; $i -lt $global:JorTestTimes.Count; $i++) { [pscustomobject]@{ sequence = $i + 1; status = $(if ($null -ne $global:JorTestTimes[$i]) { 'Success' } else { 'TimedOut' }); address = '203.0.113.1'; rttMs = $global:JorTestTimes[$i]; elapsedMs = 1; message = $null } } }
            Mock Write-JorLog { }
            $check = @(Invoke-Tool 'tool.network.ping' @{ Target = 'contoso.nl'; Count = $Times.Count; IntervalMs = 100 } 'contoso.nl')[0]
            $check.status | Should -Be $Status
            $check.summary | Should -BeLike $Summary
            Remove-Variable -Name JorTestTimes -Scope Global
        }
    }

    Context 'Traceroute' {
        It 'lists the hops until the host answers, with silent routers as *' {
            Mock Send-JorPing {
                switch ($Ttl) {
                    1 { [pscustomobject]@{ sequence = 1; status = 'TtlExpired'; address = '192.168.1.1'; rttMs = $null; elapsedMs = 1; message = $null } }
                    2 { [pscustomobject]@{ sequence = 1; status = 'TimedOut'; address = $null; rttMs = $null; elapsedMs = 1500; message = $null } }
                    default { [pscustomobject]@{ sequence = 1; status = 'Success'; address = '203.0.113.1'; rttMs = 9; elapsedMs = 9; message = $null } }
                }
            }
            Mock Write-JorLog { }
            $check = @(Invoke-Tool 'tool.network.traceroute' @{ Target = 'contoso.nl' } 'contoso.nl')[0]
            $check.status | Should -Be 'Pass'
            $check.summary | Should -BeLike '*bereikt in 3 hops; 1 router(s) gaven geen antwoord*'
            @($check.evidence.hops | ForEach-Object { $_['address'] }) | Should -Be @('192.168.1.1', $null, '203.0.113.1')
            Should -Invoke Send-JorPing -Times 3 -Exactly
        }

        It 'warns when the host is not reached within the hops' {
            Mock Send-JorPing { [pscustomobject]@{ sequence = 1; status = 'TimedOut'; address = $null; rttMs = $null; elapsedMs = 1500; message = $null } }
            Mock Write-JorLog { }
            $check = @(Invoke-Tool 'tool.network.traceroute' @{ Target = 'contoso.nl'; MaxHops = 3 } 'contoso.nl')[0]
            $check.status | Should -Be 'Warning'
            Should -Invoke Send-JorPing -Times 3 -Exactly
        }
    }

    Context 'MX lookup' {
        It 'orders the mail servers and recognises the provider' {
            Mock Resolve-JorDns { [pscustomobject]@{ name = 'contoso.nl'; type = 'MX'; resolver = 'Systeem'; status = 'ok'; message = $null; durationMs = 3; records = @(
                        [pscustomobject]@{ name = 'contoso.nl'; type = 'MX'; ttl = 300; data = '20 backup.contoso.nl' }
                        [pscustomobject]@{ name = 'contoso.nl'; type = 'MX'; ttl = 300; data = '10 contoso-nl.mail.protection.outlook.com' }) } }
            Mock Write-JorLog { }
            $checks = Invoke-Tool 'tool.dns.mx' @{ Domain = 'contoso.nl' } 'contoso.nl'
            $checks[0].summary | Should -Be '2 mailserver(s): 10 contoso-nl.mail.protection.outlook.com; 20 backup.contoso.nl.'
            $checks[1].summary | Should -BeLike 'Mail komt binnen bij Exchange Online (Microsoft 365).*'
        }

        It 'fails a domain without MX records' {
            Mock Resolve-JorDns { [pscustomobject]@{ name = 'contoso.nl'; type = 'MX'; resolver = 'Systeem'; status = 'nodata'; message = 'x'; durationMs = 3; records = @() } }
            $checks = @(Invoke-Tool 'tool.dns.mx' @{ Domain = 'contoso.nl' } 'contoso.nl')
            $checks.Count | Should -Be 1
            $checks[0].status | Should -Be 'Fail'
        }
    }

    Context 'SSL-certificaatcheck' {
        BeforeAll {
            function New-TlsAnswer([int]$DaysLeft = 200, [bool]$Match = $true, [string[]]$Chain = @(), [hashtable]$Protocols = @{ 'TLS 1.0' = $false; 'TLS 1.1' = $false; 'TLS 1.2' = $true; 'TLS 1.3' = $true }) {
                $ordered = [ordered]@{}
                foreach ($name in 'TLS 1.0', 'TLS 1.1', 'TLS 1.2', 'TLS 1.3') { $ordered[$name] = $Protocols[$name] }
                [pscustomobject]@{ host = 'contoso.nl'; port = 443; ok = $true; message = $null; subject = 'CN=contoso.nl'; issuer = 'CN=CA'
                    notBefore = [datetime]::UtcNow.AddDays(-10).ToString('o'); notAfter = [datetime]::UtcNow.AddDays($DaysLeft).ToString('o'); daysLeft = $DaysLeft
                    names = @('contoso.nl'); hostnameMatch = $Match; chainOk = $Chain.Count -eq 0; chainStatus = $Chain; chain = @('CN=contoso.nl', 'CN=CA'); protocols = $ordered; durationMs = 20 }
            }
        }

        It 'passes a good certificate' {
            Mock Get-JorTlsCertificate { New-TlsAnswer }
            Mock Write-JorLog { }
            $checks = Invoke-Tool 'tool.cert.ssl' @{ Target = 'contoso.nl' } 'contoso.nl'
            @($checks.check) | Should -Be @('tls.validity', 'tls.hostname', 'tls.chain', 'tls.protocols')
            @($checks.status) | Should -Be @('Pass', 'Pass', 'Pass', 'Pass')
        }

        It 'reports an expiring certificate, a wrong name, a missing intermediate and old TLS' {
            Mock Get-JorTlsCertificate { New-TlsAnswer -DaysLeft 12 -Match $false -Chain 'PartialChain' -Protocols @{ 'TLS 1.0' = $true; 'TLS 1.1' = $false; 'TLS 1.2' = $true; 'TLS 1.3' = $false } }
            Mock Write-JorLog { }
            $checks = Invoke-Tool 'tool.cert.ssl' @{ Target = 'contoso.nl' } 'contoso.nl'
            @($checks.status) | Should -Be @('Warning', 'Fail', 'Fail', 'Warning')
            $checks[2].summary | Should -Match 'tussencertificaat'
        }

        It 'warns when revocation could not be checked, and reports a host without TLS' {
            Mock Get-JorTlsCertificate { New-TlsAnswer -Chain 'RevocationStatusUnknown', 'OfflineRevocation' }
            Mock Write-JorLog { }
            (Invoke-Tool 'tool.cert.ssl' @{ Target = 'contoso.nl' } 'contoso.nl')[2].status | Should -Be 'Warning'
            Mock Get-JorTlsCertificate { [pscustomobject]@{ host = 'contoso.nl'; port = 443; ok = $false; message = 'Geen antwoord binnen de tijdslimiet.'; durationMs = 8000 } }
            $checks = @(Invoke-Tool 'tool.cert.ssl' @{ Target = 'contoso.nl' } 'contoso.nl')
            $checks.Count | Should -Be 1
            $checks[0].status | Should -Be 'Error'
        }
    }

    Context 'Lokale netwerkdiagnose' {
        It 'checks adapters, gateway, DNS, proxy, VPN and MTU' {
            Mock Get-JorLocalNetwork {
                [pscustomobject]@{
                    adapters = @([pscustomobject]@{ name = 'Wi-Fi'; type = 'Wireless80211'; speedMbps = 300; addresses = @('192.168.1.20/24'); gateways = @('192.168.1.1'); dns = @('192.168.1.1'); mtu = 1400; vpn = $false })
                    gateways = @([pscustomobject]@{ address = '192.168.1.1'; reachable = $false; rttMs = $null })
                    dns      = [pscustomobject]@{ ok = $true; message = 'ok' }
                    proxy    = 'http://proxy.contoso.nl:8080/'
                }
            }
            $checks = Invoke-Tool 'tool.network.local' @{} @()
            @($checks.check) | Should -Be @('net.adapters', 'net.gateway', 'net.dns', 'net.proxy', 'net.vpn', 'net.mtu')
            @($checks.status) | Should -Be @('Info', 'Fail', 'Pass', 'Info', 'Info', 'Warning')
            $checks[3].summary | Should -Match 'proxy.contoso.nl'
        }
    }

    Context 'Wi-Fi-diagnose' {
        It 'judges signal, security and a busy 2,4 GHz channel' {
            Mock Get-JorWifiStatus { [pscustomobject]@{ adapter = 'Wi-Fi'; state = 'verbonden'; ssid = 'Kantoor'; bssid = 'aa:bb'; signalQuality = 60; rssi = -72; channel = 6; band = '2,4 GHz'; standard = '802.11n (Wi-Fi 4)'; receiveMbps = 72; transmitMbps = 72; authentication = 'WPA-PSK'; cipher = 'TKIP'; networksOnChannel = 9 } }
            $checks = Invoke-Tool 'tool.network.wifi' @{} @()
            @($checks.check) | Should -Be @('wifi.connection', 'wifi.signal', 'wifi.security', 'wifi.channel')
            @($checks.status) | Should -Be @('Pass', 'Warning', 'Fail', 'Warning')
        }

        It 'says so when Wi-Fi is not connected' {
            Mock Get-JorWifiStatus { [pscustomobject]@{ adapter = 'Wi-Fi'; state = 'niet verbonden'; ssid = $null } }
            $checks = @(Invoke-Tool 'tool.network.wifi' @{} @())
            $checks.Count | Should -Be 1
            $checks[0].summary | Should -Match 'niet verbonden'
        }
    }
}

Describe 'Toolbox helpers 2.2' {
    BeforeAll {
        Import-Module (Join-Path $repoRoot 'src' 'JorShell.Toolbox' 'JorShell.Toolbox.psd1') -Force
    }

    It 'pings only a target of the run, with the TTL, and measures the time' {
        Mock -ModuleName JorShell.Toolbox Invoke-JorPingProbe { @{ Status = 'TtlExpired'; Address = '192.168.1.1'; RoundtripMs = 0 } }
        { Send-JorPing -JorContext (New-Context 'contoso.nl') -HostName 'fabrikam.com' } | Should -Throw '*geen verbinding maken*'
        $reply = @(Send-JorPing -JorContext (New-Context 'contoso.nl') -HostName 'contoso.nl' -Count 1 -Ttl 3)[0]
        $reply.status | Should -Be 'TtlExpired'
        $reply.rttMs | Should -BeNullOrEmpty
        $reply.elapsedMs | Should -BeGreaterOrEqual 0
        Should -Invoke -ModuleName JorShell.Toolbox Invoke-JorPingProbe -ParameterFilter { $Ttl -eq 3 -and $HostName -eq 'contoso.nl' } -Times 1 -Exactly
    }

    It 'refuses a certificate check of another host' {
        Mock -ModuleName JorShell.Toolbox Invoke-JorTlsHandshake { throw 'no network' }
        { Get-JorTlsCertificate -JorContext (New-Context 'contoso.nl') -HostName 'fabrikam.com' } | Should -Throw '*geen verbinding maken*'
        Should -Invoke -ModuleName JorShell.Toolbox Invoke-JorTlsHandshake -Times 0
    }
}
