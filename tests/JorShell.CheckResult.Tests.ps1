[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# The result model of diagnoses (New-JorCheckResult, output.type 'checks').
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
}

Describe 'New-JorCheckResult' {
    It 'makes a result with a plain-language summary and raw evidence' {
        $result = New-JorCheckResult -Check 'dns.resolve' -Target 'mail.contoso.nl' -Status pass -Summary 'mail.contoso.nl verwijst naar 1 adres.' -Evidence @{ addresses = @('52.1.2.3') } -DurationMs 12
        $result.PSObject.TypeNames | Should -Contain 'JorShell.CheckResult'
        $result.status | Should -Be 'Pass'
        $result.evidence.addresses | Should -Be @('52.1.2.3')
        $result.durationMs | Should -Be 12
    }

    It 'masks secrets in the evidence and replaces evidence that is too large' {
        $masked = New-JorCheckResult -Check 'http.get' -Target 'https://contoso.nl/' -Status Info -Summary 'x' -Evidence @{ password = 'Geheim-123!'; header = 'ok' }
        (ConvertTo-Json $masked.evidence -Compress) | Should -Not -Match 'Geheim-123!'
        $masked.evidence.header | Should -Be 'ok'
        $large = New-JorCheckResult -Check 'http.get' -Target 'https://contoso.nl/' -Status Info -Summary 'x' -Evidence @{ body = 'a' * 40KB }
        $large.evidence.ingekort | Should -BeTrue
    }

    It 'refuses <Name>' -ForEach @(
        @{ Name = 'an unknown status'; Splat = @{ Check = 'dns.resolve'; Target = 'x'; Status = 'Ok'; Summary = 'x' } }
        @{ Name = 'an empty summary'; Splat = @{ Check = 'dns.resolve'; Target = 'x'; Status = 'Pass'; Summary = '' } }
        @{ Name = 'an invalid check id'; Splat = @{ Check = 'DNS resolve'; Target = 'x'; Status = 'Pass'; Summary = 'x' } }
    ) {
        { New-JorCheckResult @Splat } | Should -Throw
    }
}

Describe 'Check results as a run result' {
    It 'keeps the checks and shows them as rows, skipping other output' {
        Mock Write-JorLog { } -ModuleName JorShell.Core
        $output = @(
            New-JorCheckResult -Check 'dns.resolve' -Target 'contoso.nl' -Status Pass -Summary 'Gevonden.'
            New-JorCheckResult -Check 'tcp.port' -Target 'contoso.nl:443' -Status Fail -Summary 'Poort 443 is dicht.'
            'losse tekst'
        )
        $table = InModuleScope JorShell.Core -Parameters @{ Output = $output } { param($Output) ConvertTo-JorCheckTable -InputObject $Output }
        $table.columns | Should -Be @('Status', 'Check', 'Samenvatting', 'Doel')
        $table.rowCount | Should -Be 2
        $table.rows[1].Samenvatting | Should -Be 'Poort 443 is dicht.'
        @($table.checks).Count | Should -Be 2
        $table.checks[0].check | Should -Be 'dns.resolve'
        Should -Invoke Write-JorLog -ModuleName JorShell.Core -Times 1 -ParameterFilter { $Level -eq 'Warn' }
    }
}
