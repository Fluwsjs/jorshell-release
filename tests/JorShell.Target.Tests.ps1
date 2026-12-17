[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# Targets of tools: host names, IP addresses, subnets, URLs and ports (ConvertTo-JorTargetValue).
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    function Get-Target([string]$Type, [string]$Value) {
        InModuleScope JorShell.Core -Parameters @{ Type = $Type; Value = $Value } { param($Type, $Value) ConvertTo-JorTargetValue -Type $Type -Value $Value }
    }
}

Describe 'Target values' {
    It 'accepts and normalizes <Type> <Value>' -ForEach @(
        @{ Type = 'host'; Value = 'Mail.Contoso.NL'; Expected = 'mail.contoso.nl' }
        @{ Type = 'host'; Value = ' mail.contoso.nl. '; Expected = 'mail.contoso.nl' }
        @{ Type = 'host'; Value = 'server01'; Expected = 'server01' }
        @{ Type = 'host'; Value = 'bücher.example'; Expected = 'xn--bcher-kva.example' }
        @{ Type = 'host'; Value = '10.0.0.1'; Expected = '10.0.0.1' }
        @{ Type = 'host'; Value = '2001:DB8::1'; Expected = '2001:db8::1' }
        @{ Type = 'ip'; Value = '192.168.1.10'; Expected = '192.168.1.10' }
        @{ Type = 'ip'; Value = 'fe80::1'; Expected = 'fe80::1' }
        @{ Type = 'cidr'; Value = '192.168.1.77/24'; Expected = '192.168.1.77/24' }
        @{ Type = 'cidr'; Value = '2001:db8::/48'; Expected = '2001:db8::/48' }
        @{ Type = 'url'; Value = 'https://Contoso.nl/pad?x=1'; Expected = 'https://contoso.nl/pad?x=1' }
        @{ Type = 'url'; Value = 'http://10.0.0.5:8080/'; Expected = 'http://10.0.0.5:8080/' }
        @{ Type = 'port'; Value = '443'; Expected = 443 }
    ) {
        $result = Get-Target $Type $Value
        $result.Problem | Should -BeNullOrEmpty
        $result.Value | Should -Be $Expected
    }

    It 'refuses <Type> <Name>' -ForEach @(
        @{ Type = 'host'; Name = 'with a command'; Value = 'contoso.nl;calc' }
        @{ Type = 'host'; Name = 'with a subexpression'; Value = '$(calc)' }
        @{ Type = 'host'; Name = 'with a pipe'; Value = 'contoso.nl|whoami' }
        @{ Type = 'host'; Name = 'with a space'; Value = 'contoso.nl && calc' }
        @{ Type = 'host'; Name = 'with a backtick'; Value = 'a`ncalc' }
        @{ Type = 'host'; Name = 'with a right-to-left mark'; Value = "contoso$([char]0x202E)ln.exe" }
        @{ Type = 'host'; Name = 'with a newline'; Value = "contoso.nl`nrm" }
        @{ Type = 'host'; Name = 'starting with a hyphen'; Value = '-n.contoso.nl' }
        @{ Type = 'host'; Name = 'that is too long'; Value = (('a' * 63) + '.') * 4 + 'nl' }
        @{ Type = 'host'; Name = 'an invalid IP'; Value = '300.1.1.1' }
        @{ Type = 'ip'; Name = 'a short IPv4 form'; Value = '10.1' }
        @{ Type = 'ip'; Name = 'a hexadecimal IPv4 form'; Value = '0x7f.0.0.1' }
        @{ Type = 'ip'; Name = 'an IPv6 zone'; Value = 'fe80::1%12' }
        @{ Type = 'ip'; Name = 'a host name'; Value = 'contoso.nl' }
        @{ Type = 'cidr'; Name = 'without prefix'; Value = '192.168.1.0' }
        @{ Type = 'cidr'; Name = 'with a prefix above 32'; Value = '192.168.1.0/33' }
        @{ Type = 'cidr'; Name = 'with two slashes'; Value = '192.168.1.0/24/8' }
        @{ Type = 'url'; Name = 'with another scheme'; Value = 'file:///C:/Windows' }
        @{ Type = 'url'; Name = 'with javascript'; Value = 'javascript:alert(1)' }
        @{ Type = 'url'; Name = 'with a password'; Value = 'https://jan:geheim@contoso.nl/' }
        @{ Type = 'url'; Name = 'without host'; Value = 'https://' }
        @{ Type = 'port'; Name = 'zero'; Value = '0' }
        @{ Type = 'port'; Name = 'above 65535'; Value = '65536' }
        @{ Type = 'port'; Name = 'a range'; Value = '80-443' }
        @{ Type = 'port'; Name = 'empty'; Value = '   ' }
    ) {
        $result = Get-Target $Type $Value
        $result.Value | Should -BeNullOrEmpty
        $result.Problem | Should -Not -BeNullOrEmpty
    }
}

Describe 'Target parameters of an action' {
    BeforeAll {
        $env:JORSHELL_ACTIONS_PATH = Join-Path $TestDrive 'actions'
        $folder = New-Item -ItemType Directory -Path (Join-Path $env:JORSHELL_ACTIONS_PATH 'tool.port.check') -Force
        [ordered]@{
            id = 'tool.port.check'; name = 'Poorttest'; description = 'Test'; product = 'Toolbox'; category = 'Netwerk'; risk = 'read'
            kind = 'tool'; target = @('network'); network = @{ destinations = 'target' }
            parameters = @(@{ name = 'Target'; type = 'host'; label = 'Doel'; required = $true }, @{ name = 'Port'; type = 'port'; label = 'Poort'; default = 443 })
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $folder 'action.json')
        Set-Content -LiteralPath (Join-Path $folder 'action.ps1') -Value "[CmdletBinding()]`nparam([Parameter(Mandatory)]`$JorContext, [string]`$Target, [int]`$Port)"
        $tool = Get-JorAction -Id 'tool.port.check' -Kind tool
    }

    AfterAll {
        Remove-Item Env:\JORSHELL_ACTIONS_PATH -ErrorAction SilentlyContinue
    }

    It 'converts valid targets and reports invalid ones per field' {
        InModuleScope JorShell.Core -Parameters @{ Tool = $tool } {
            param($Tool)
            $ok = ConvertTo-JorActionParameterSet -Action $Tool -InputObject @{ Target = 'Mail.Contoso.nl' }
            $ok.Problems | Should -BeNullOrEmpty
            $ok.Values['Target'] | Should -Be 'mail.contoso.nl'
            $ok.Values['Port'] | Should -Be 443
            $bad = ConvertTo-JorActionParameterSet -Action $Tool -InputObject @{ Target = 'contoso.nl; calc'; Port = '99999' }
            @($bad.Problems.field) | Sort-Object | Should -Be @('Port', 'Target')
        }
    }
}
