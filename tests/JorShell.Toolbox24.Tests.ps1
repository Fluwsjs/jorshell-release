[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helpers that build objects in memory.')]
param()

# Toolbox levering 2.4: the helpers Get-JorHttpText, Invoke-JorWhois and Test-JorDnsBlocklist, the
# destination rule with "target" in a list, and the tools Mijn publieke IP, WHOIS / RDAP,
# Blacklistcheck and Foutcode-opzoeker. No real network: every answer is mocked.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Toolbox' 'JorShell.Toolbox.psd1') -Force

    function New-Context($Destinations, [string[]]$Targets = @()) {
        [pscustomobject]@{ PSTypeName = 'JorShell.Context'; Kind = 'tool'; Destinations = $Destinations; Targets = $Targets }
    }
    function Get-Destination([string]$Id) {
        (Get-Content (Join-Path $repoRoot 'actions' $Id 'action.json') -Raw | ConvertFrom-Json).network.destinations
    }
    # Runs a tool script with the destinations of its own manifest, as a real run does.
    function Invoke-Tool([string]$Id, [hashtable]$Parameters, [string[]]$Targets = @()) {
        $context = New-Context (Get-Destination $Id) $Targets
        @(& (Join-Path $repoRoot 'actions' $Id 'action.ps1') -JorContext $context @Parameters)
    }
    function New-DnsAnswer([string[]]$Addresses, [string]$Problem) {
        @{ Records = @($Addresses | ForEach-Object { [pscustomobject]@{ Type = 'A'; IP4Address = $_ } }); Error = $Problem }
    }
    function New-HttpAnswer([int]$Status, [string]$Body, [string]$Problem) {
        [pscustomobject]@{ url = 'https://x/'; status = $Status; contentType = 'application/json'; body = $Body; error = $Problem; durationMs = 5 }
    }
}

Describe 'The destination rule with "target" in a list' {
    It 'allows the hosts of the list and the targets of the run' {
        $context = New-Context @('target', 'bl.spamcop.net') 'mail.contoso.nl'
        Assert-JorToolDestination -JorContext $context -Destination 'bl.spamcop.net' | Should -Be 'bl.spamcop.net'
        Assert-JorToolDestination -JorContext $context -Destination 'mail.contoso.nl' | Should -Be 'mail.contoso.nl'
        { Assert-JorToolDestination -JorContext $context -Destination 'fabrikam.com' } | Should -Throw '*geen verbinding maken*'
    }

    It 'keeps a list without "target" to its hosts, and "target" alone to the targets' {
        { Assert-JorToolDestination -JorContext (New-Context @('api4.ipify.org') 'contoso.nl') -Destination 'contoso.nl' } | Should -Throw '*geen verbinding maken*'
        { Assert-JorToolDestination -JorContext (New-Context 'target' 'contoso.nl') -Destination 'api4.ipify.org' } | Should -Throw '*geen verbinding maken*'
    }

    It 'accepts "target" in a manifest list and still refuses other words' {
        foreach ($case in @(@{ Id = 'tool.dest.valid'; List = @('target', 'bl.spamcop.net'); Valid = $true }, @{ Id = 'tool.dest.invalid'; List = @('target', 'Not A Host'); Valid = $false })) {
            $folder = New-Item -ItemType Directory -Path (Join-Path $TestDrive $case.Id) -Force
            $manifest = Get-Content (Join-Path $repoRoot 'actions' 'tool.mail.blocklist' 'action.json') -Raw | ConvertFrom-Json -AsHashtable
            $manifest.id = $folder.Name
            $manifest.network.destinations = $case.List
            ConvertTo-Json $manifest -Depth 6 | Set-Content (Join-Path $folder 'action.json')
            Copy-Item (Join-Path $repoRoot 'actions' 'tool.mail.blocklist' 'action.ps1') $folder
            $load = & (Get-Module JorShell.Core) { param($Path) Read-JorActionManifest -Path $Path } $folder.FullName
            $load.Valid | Should -Be $case.Valid -Because ($load.Problems -join ' ')
        }
    }

    It 'loads the new tools without problems' -ForEach @(
        @{ Id = 'tool.network.publicip' }, @{ Id = 'tool.dns.rdap' }, @{ Id = 'tool.mail.blocklist' }, @{ Id = 'tool.util.errorcode' }
    ) {
        $load = & (Get-Module JorShell.Core) { param($Path) Read-JorActionManifest -Path $Path } (Join-Path $repoRoot 'actions' $Id)
        $load.Problems | Should -BeNullOrEmpty
        $load.Valid | Should -BeTrue
    }
}

Describe 'Toolbox helpers 2.4' {
    Context 'Get-JorHttpText' {
        It 'refuses a URL of a host the manifest does not name' {
            Mock -ModuleName JorShell.Toolbox Send-JorHttpTextRequest { throw 'no network' }
            { Get-JorHttpText -JorContext (New-Context @('api4.ipify.org')) -Url 'https://fabrikam.com/' } | Should -Throw '*geen verbinding maken*'
            Should -Invoke -ModuleName JorShell.Toolbox Send-JorHttpTextRequest -Times 0
        }

        It 'follows a redirect to an allowed host and returns the body' {
            Mock -ModuleName JorShell.Toolbox Send-JorHttpTextRequest -ParameterFilter { $Url -like 'https://rdap.arin.net/*' } { @{ Status = 301; ContentType = $null; Location = 'https://rdap.db.ripe.net/ip/193.0.6.139'; Body = ''; Error = $null } }
            Mock -ModuleName JorShell.Toolbox Send-JorHttpTextRequest -ParameterFilter { $Url -like 'https://rdap.db.ripe.net/*' } { @{ Status = 200; ContentType = 'application/rdap+json'; Location = $null; Body = '{"name":"RIPE"}'; Error = $null } }
            $answer = Get-JorHttpText -JorContext (New-Context @('rdap.arin.net', 'rdap.db.ripe.net')) -Url 'https://rdap.arin.net/registry/ip/193.0.6.139'
            $answer.status | Should -Be 200
            $answer.url | Should -Be 'https://rdap.db.ripe.net/ip/193.0.6.139'
            $answer.body | Should -Be '{"name":"RIPE"}'
        }

        It 'does not follow a redirect to a host outside the manifest' {
            Mock -ModuleName JorShell.Toolbox Send-JorHttpTextRequest { @{ Status = 302; ContentType = $null; Location = 'https://evil.example.com/'; Body = ''; Error = $null } }
            $answer = Get-JorHttpText -JorContext (New-Context @('rdap.sidn.nl')) -Url 'https://rdap.sidn.nl/domain/contoso.nl'
            $answer.error | Should -Match 'niet gevolgd'
            Should -Invoke -ModuleName JorShell.Toolbox Send-JorHttpTextRequest -Times 1 -Exactly
        }
    }

    Context 'Invoke-JorWhois' {
        It 'asks only a listed server, and only a domain name' {
            Mock -ModuleName JorShell.Toolbox Send-JorWhoisQuery { @{ Text = 'Domain: contoso.eu'; Error = $null } }
            { Invoke-JorWhois -JorContext (New-Context @('whois.eu')) -Server 'whois.fabrikam.com' -Query 'contoso.eu' } | Should -Throw '*geen verbinding maken*'
            { Invoke-JorWhois -JorContext (New-Context @('whois.eu')) -Server 'whois.eu' -Query "contoso.eu`r`nhelp" } | Should -Throw
            (Invoke-JorWhois -JorContext (New-Context @('whois.eu')) -Server 'whois.eu' -Query 'contoso.eu').text | Should -Be 'Domain: contoso.eu'
        }

        It 'asks DENIC for the technical fields' {
            Mock -ModuleName JorShell.Toolbox Send-JorWhoisQuery { @{ Text = ''; Error = $null } }
            $null = Invoke-JorWhois -JorContext (New-Context @('whois.denic.de')) -Server 'whois.denic.de' -Query 'contoso.de'
            Should -Invoke -ModuleName JorShell.Toolbox Send-JorWhoisQuery -ParameterFilter { $Query -eq '-T dn,ace contoso.de' } -Times 1 -Exactly
        }
    }

    Context 'Test-JorDnsBlocklist' {
        It 'asks the reversed address in the zone, at the DNS servers of this computer' {
            Mock -ModuleName JorShell.Toolbox Invoke-JorDnsQuery { New-DnsAnswer @() 'DNS_ERROR_RCODE_NAME_ERROR' }
            $answer = Test-JorDnsBlocklist -JorContext (New-Context @('bl.spamcop.net')) -Zone 'bl.spamcop.net' -Address '203.0.113.25'
            $answer.status | Should -Be 'clean'
            Should -Invoke -ModuleName JorShell.Toolbox Invoke-JorDnsQuery -ParameterFilter { $Name -eq '25.113.0.203.bl.spamcop.net' -and -not $Server } -Times 1 -Exactly
        }

        It 'refuses a zone outside the manifest and an IPv6 address' {
            Mock -ModuleName JorShell.Toolbox Invoke-JorDnsQuery { throw 'no network' }
            { Test-JorDnsBlocklist -JorContext (New-Context @('bl.spamcop.net')) -Zone 'zen.spamhaus.org' -Address '203.0.113.25' } | Should -Throw '*geen verbinding maken*'
            { Test-JorDnsBlocklist -JorContext (New-Context @('bl.spamcop.net')) -Zone 'bl.spamcop.net' -Address '2001:db8::1' } | Should -Throw '*IPv4*'
        }

        It 'reports <Expected> for <Codes>' -ForEach @(
            @{ Codes = @('127.0.0.2'); Expected = 'listed' }
            @{ Codes = @('127.255.255.254'); Expected = 'refused' }
            @{ Codes = @('198.51.100.7'); Expected = 'error' }
        ) {
            Mock -ModuleName JorShell.Toolbox Invoke-JorDnsQuery -ParameterFilter { $Type -eq 'A' } { New-DnsAnswer $Codes $null }
            Mock -ModuleName JorShell.Toolbox Invoke-JorDnsQuery -ParameterFilter { $Type -eq 'TXT' } { @{ Records = @([pscustomobject]@{ Type = 'TXT'; Strings = @('Listed, see ', 'https://example.org') }); Error = $null } }
            $answer = Test-JorDnsBlocklist -JorContext (New-Context @('bl.spamcop.net')) -Zone 'bl.spamcop.net' -Address '203.0.113.25'
            $answer.status | Should -Be $Expected
            if ($Expected -eq 'listed') { $answer.reason | Should -Be 'Listed, see https://example.org' }
        }

        It 'reports a timeout' {
            Mock -ModuleName JorShell.Toolbox Invoke-JorDnsQuery { @{ Records = @(); Error = 'timeout' } }
            (Test-JorDnsBlocklist -JorContext (New-Context @('bl.spamcop.net')) -Zone 'bl.spamcop.net' -Address '203.0.113.25').status | Should -Be 'timeout'
        }
    }
}

Describe 'The tool scripts of levering 2.4' {
    Context 'Mijn publieke IP' {
        It 'shows the IPv4 address and says it when there is no IPv6' {
            Mock Get-JorHttpText -ParameterFilter { $Url -like '*api4*' } { New-HttpAnswer 200 "203.0.113.9`n" }
            Mock Get-JorHttpText -ParameterFilter { $Url -like '*api6*' } { New-HttpAnswer 0 $null 'Geen antwoord binnen 5 seconden.' }
            $checks = Invoke-Tool 'tool.network.publicip' @{}
            @($checks.status) | Should -Be @('Pass', 'Info')
            $checks[0].summary | Should -Match '203\.0\.113\.9'
        }

        It 'fails IPv4 when the answer is no IPv4 address' {
            Mock Get-JorHttpText { New-HttpAnswer 200 '<html>proxy login</html>' }
            $checks = Invoke-Tool 'tool.network.publicip' @{}
            $checks[0].status | Should -Be 'Error'
        }
    }

    Context 'WHOIS / RDAP' {
        It 'keeps the RDAP destinations equal to rdap.json' {
            $data = Get-Content (Join-Path $repoRoot 'actions' 'tool.dns.rdap' 'rdap.json') -Raw | ConvertFrom-Json -AsHashtable
            $hosts = @(@($data.domains.Values) + @($data.ipv4.Values) + @($data.ipv6.Values) | ForEach-Object { ([uri]$_).IdnHost.ToLowerInvariant() }) + @($data.whois.Values) | Sort-Object -Unique
            @(Get-Destination 'tool.dns.rdap' | Sort-Object) | Should -Be $hosts -Because 'draai build/Update-JorRdapBootstrap.ps1'
        }

        It 'goes from a subdomain to the registered domain and reports the expiry' {
            $expires = [datetime]::UtcNow.AddDays(20).ToString('yyyy-MM-ddT00:00:00Z')
            Mock Get-JorHttpText -ParameterFilter { $Url -like '*/domain/www.contoso.com' } { New-HttpAnswer 404 '' }
            Mock Get-JorHttpText -ParameterFilter { $Url -like '*/domain/contoso.com' } {
                New-HttpAnswer 200 (ConvertTo-Json -Depth 8 @{
                        ldhName     = 'CONTOSO.COM'; status = @('client transfer prohibited', 'client hold')
                        events      = @(@{ eventAction = 'registration'; eventDate = '1999-01-02T00:00:00Z' }, @{ eventAction = 'expiration'; eventDate = $expires })
                        nameservers = @(@{ ldhName = 'NS1.CONTOSO.COM' })
                        secureDNS   = @{ delegationSigned = $true }
                        entities    = @(@{ roles = @('registrar'); vcardArray = @('vcard', @(@('version', @{}, 'text', '4.0'), @('fn', @{}, 'text', 'Registrar BV'))) }, @{ roles = @('registrant'); vcardArray = @('vcard', @(, @('fn', @{}, 'text', 'Jan Jansen'))) })
                    })
            }
            $checks = Invoke-Tool 'tool.dns.rdap' @{ Name = 'www.contoso.com' } 'www.contoso.com'
            ($checks | Where-Object check -EQ 'rdap.domain').summary | Should -Match 'contoso.com is geregistreerd sinds 1999-01-02, registrar Registrar BV'
            ($checks | Where-Object check -EQ 'rdap.expiry').status | Should -Be 'Warning'
            ($checks | Where-Object check -EQ 'rdap.status').status | Should -Be 'Warning'
            ($checks | Where-Object check -EQ 'rdap.nameservers').summary | Should -Match 'ns1.contoso.com'
            ($checks | Where-Object check -EQ 'rdap.dnssec').status | Should -Be 'Pass'
            ConvertTo-Json $checks -Depth 10 | Should -Not -Match 'Jan Jansen'
        }

        It 'reports a domain the registry does not know, and too many questions' {
            Mock Get-JorHttpText { New-HttpAnswer 404 '' }
            (Invoke-Tool 'tool.dns.rdap' @{ Name = 'vrij.nl' } 'vrij.nl')[0].summary | Should -Match 'niet geregistreerd'
            Mock Get-JorHttpText { New-HttpAnswer 429 '' }
            $check = (Invoke-Tool 'tool.dns.rdap' @{ Name = 'contoso.nl' } 'contoso.nl')[0]
            $check.status | Should -Be 'Error'
            $check.summary | Should -Match 'te vaak'
        }

        It 'reads the WHOIS answer of <Tld>' -ForEach @(
            @{ Tld = 'eu'; Text = "Domain: contoso.eu`nRegistrant:`n        NOT DISCLOSED!`nRegistrar:`n        Name: Registrar NV`n        Website: https://x`nName servers:`n        ns1.contoso.eu (192.0.2.1)`n        ns2.contoso.eu`nKeys:`n        flags:KSK protocol:3"; Registrar = 'Registrar NV'; Servers = 'ns1.contoso.eu, ns2.contoso.eu' }
            @{ Tld = 'be'; Text = "Domain:`tcontoso.be`nStatus:`tNOT AVAILABLE`nRegistered:`tWed Jun 13 2012`nRegistrar:`n`tName:`tDNS BE`nNameservers:`n`tns1.contoso.be (192.0.2.1)`nKeys:`n`tkeyTag:1 flags:KSK`nFlags:`n`tclientTransferProhibited"; Registrar = 'DNS BE'; Servers = 'ns1.contoso.be' }
            @{ Tld = 'de'; Text = "Domain: contoso.de`nNserver: ns1.contoso.de 192.0.2.1`nDnskey: 257 3 8 AwEAA`nStatus: connect"; Registrar = $null; Servers = 'ns1.contoso.de' }
        ) {
            Mock Invoke-JorWhois { [pscustomobject]@{ server = 'whois'; query = 'x'; text = $Text; error = $null; durationMs = 3 } }
            $checks = Invoke-Tool 'tool.dns.rdap' @{ Name = "www.contoso.$Tld" } "www.contoso.$Tld"
            Should -Invoke Invoke-JorWhois -ParameterFilter { $Query -eq "contoso.$Tld" } -Times 1 -Exactly
            $domain = $checks | Where-Object check -EQ 'rdap.domain'
            if ($Registrar) { $domain.summary | Should -Match "registrar $Registrar" } else { $domain.summary | Should -Match 'publiceert de registrar niet' }
            ($checks | Where-Object check -EQ 'rdap.nameservers').summary | Should -Match ([regex]::Escape($Servers))
            ($checks | Where-Object check -EQ 'rdap.dnssec').status | Should -Be 'Pass'
            ConvertTo-Json $checks -Depth 10 | Should -Not -Match 'NOT DISCLOSED'
        }

        It 'says a WHOIS domain is free' {
            Mock Invoke-JorWhois { [pscustomobject]@{ server = 'whois.dns.be'; query = 'x'; text = "Domain:`tvrij.be`nStatus:`tAVAILABLE"; error = $null; durationMs = 3 } }
            $checks = Invoke-Tool 'tool.dns.rdap' @{ Name = 'vrij.be' } 'vrij.be'
            @($checks).Count | Should -Be 1
            $checks[0].summary | Should -Match 'niet geregistreerd'
        }

        It 'finds the register of an IP address by its longest prefix, and knows private addresses' {
            Mock Get-JorHttpText {
                New-HttpAnswer 200 (ConvertTo-Json -Depth 8 @{ name = 'RIPE-NCC'; startAddress = '193.0.0.0'; endAddress = '193.0.7.255'; country = 'NL'
                        entities = @(@{ roles = @('registrant'); vcardArray = @('vcard', @(@('fn', @{}, 'text', 'RIPE NCC'), @('kind', @{}, 'text', 'org'))) }) })
            }
            $check = (Invoke-Tool 'tool.dns.rdap' @{ Name = '193.0.6.139' } '193.0.6.139')[0]
            $check.summary | Should -Match 'RIPE-NCC \(193.0.0.0 - 193.0.7.255\) van RIPE NCC, land NL'
            Should -Invoke Get-JorHttpText -ParameterFilter { $Url -eq 'https://rdap.db.ripe.net/ip/193.0.6.139' } -Times 1 -Exactly
            (Invoke-Tool 'tool.dns.rdap' @{ Name = '192.168.1.1' } '192.168.1.1')[0].summary | Should -Match 'privé'
        }

        It 'reports a TLD without RDAP or WHOIS' {
            $checks = Invoke-Tool 'tool.dns.rdap' @{ Name = 'contoso.zzzz' } 'contoso.zzzz'
            $checks[0].status | Should -Be 'Error'
        }
    }

    Context 'Blacklistcheck' {
        It 'keeps the zones of the script equal to the manifest' {
            $zones = @([regex]::Matches((Get-Content (Join-Path $repoRoot 'actions' 'tool.mail.blocklist' 'action.ps1') -Raw), "Zone = '([^']+)'") | ForEach-Object { $_.Groups[1].Value })
            @(Get-Destination 'tool.mail.blocklist' | Where-Object { $_ -ne 'target' } | Sort-Object) | Should -Be @($zones | Sort-Object)
        }

        It 'fails an address on a list, and does not count a refusal' {
            Mock Test-JorDnsBlocklist {
                $status = switch ($Zone) { 'bl.spamcop.net' { 'listed' } 'psbl.surriel.com' { 'refused' } default { 'clean' } }
                [pscustomobject]@{ zone = $Zone; address = $Address; status = $status; codes = @('127.0.0.2'); reason = 'spam'; message = 'geweigerd'; durationMs = 1 }
            }
            $checks = Invoke-Tool 'tool.mail.blocklist' @{ Target = '203.0.113.25' } '203.0.113.25'
            ($checks | Where-Object check -EQ 'blocklist.spamcop').status | Should -Be 'Fail'
            ($checks | Where-Object check -EQ 'blocklist.psbl').status | Should -Be 'Error'
            $summary = $checks | Where-Object check -EQ 'blocklist.summary'
            $summary.status | Should -Be 'Fail'
            $summary.summary | Should -Match 'op 1 van 8 lijsten: SpamCop'
            Should -Invoke Test-JorDnsBlocklist -ParameterFilter { $Zone -eq 'zen.spamhaus.org' } -Times 0
        }

        It 'asks Spamhaus and Barracuda only when turned on' {
            Mock Test-JorDnsBlocklist { [pscustomobject]@{ zone = $Zone; address = $Address; status = 'clean'; codes = @(); reason = $null; message = $null; durationMs = 1 } }
            $checks = Invoke-Tool 'tool.mail.blocklist' @{ Target = '203.0.113.25'; IncludeRestricted = $true } '203.0.113.25'
            ($checks | Where-Object check -EQ 'blocklist.summary').summary | Should -Match 'geen van de 11 lijsten'
        }

        It 'looks up the IPv4 addresses of a host name, and refuses IPv6' {
            Mock Resolve-JorDns { [pscustomobject]@{ status = 'ok'; records = @([pscustomobject]@{ type = 'A'; data = '203.0.113.5' }, [pscustomobject]@{ type = 'A'; data = '203.0.113.6' }) } }
            Mock Test-JorDnsBlocklist { [pscustomobject]@{ zone = $Zone; address = $Address; status = 'clean'; codes = @(); reason = $null; message = $null; durationMs = 1 } }
            $checks = Invoke-Tool 'tool.mail.blocklist' @{ Target = 'mail.contoso.nl' } 'mail.contoso.nl'
            @($checks | Where-Object check -EQ 'blocklist.summary').Count | Should -Be 2
            { Invoke-Tool 'tool.mail.blocklist' @{ Target = '2001:db8::1' } '2001:db8::1' } | Should -Throw '*IPv4*'
        }
    }

    Context 'Foutcode-opzoeker' {
        It 'explains <Code>' -ForEach @(
            @{ Code = '0x80070005'; Check = 'errorcode.windows'; Hex = '0x80070005' }
            @{ Code = '-2016345060'; Check = 'errorcode.intune'; Hex = '0x87D1041C' }
            @{ Code = 'c000006a'; Check = 'errorcode.logon'; Hex = '0xC000006A' }
            @{ Code = '0x8024402C'; Check = 'errorcode.windowsupdate'; Hex = '0x8024402C' }
            @{ Code = '50126'; Check = 'errorcode.aadsts'; Hex = '0x0000C3CE' }
        ) {
            $checks = Invoke-Tool 'tool.util.errorcode' @{ Code = $Code }
            $checks[0].check | Should -Be 'errorcode.decoded'
            $checks[0].target | Should -Be $Hex
            @($checks.check) | Should -Contain $Check
        }

        It 'finds an AADSTS code and says when it does not know one' {
            (Invoke-Tool 'tool.util.errorcode' @{ Code = 'aadsts53003' })[0].summary | Should -Match 'Conditional Access'
            (Invoke-Tool 'tool.util.errorcode' @{ Code = 'AADSTS1234567' })[0].check | Should -Be 'errorcode.unknown'
            @((Invoke-Tool 'tool.util.errorcode' @{ Code = '0x12345678' }).check) | Should -Contain 'errorcode.unknown'
        }

        It 'refuses text that is no error code: <Code>' -ForEach @(
            @{ Code = 'abc; calc' }, @{ Code = '0x123456789' }, @{ Code = '99999999999' }, @{ Code = '$(calc)' }
        ) {
            { Invoke-Tool 'tool.util.errorcode' @{ Code = $Code } } | Should -Throw
        }

        It 'has a known family and source for every code in the table' {
            $table = Get-Content (Join-Path $repoRoot 'actions' 'tool.util.errorcode' 'errorcodes.json') -Raw | ConvertFrom-Json -AsHashtable
            foreach ($entry in $table.codes) {
                $table.families.Contains($entry.family) | Should -BeTrue -Because $entry.code
                $entry.code | Should -Match '^(0x[0-9A-F]{8}|AADSTS\d{5,7})$'
            }
            @($table.codes.code | Group-Object | Where-Object Count -GT 1) | Should -BeNullOrEmpty
            @($table.families.Values.source | Where-Object { $_ -notmatch '^https://learn\.microsoft\.com/' }) | Should -BeNullOrEmpty
        }
    }
}
