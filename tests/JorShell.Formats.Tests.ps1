[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# Data written by JorShell 0.26 stays readable (ADR 0002). The golden files in tests/fixtures/0.26
# are real files of that version; the tests read a copy, so the golden files never change.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $golden = Join-Path $PSScriptRoot 'fixtures' '0.26'
    Copy-Item -LiteralPath (Join-Path $golden 'config'), (Join-Path $golden 'data') -Destination $TestDrive -Recurse
    $env:JORSHELL_CONFIG_PATH = Join-Path $TestDrive 'config'
    $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'data'
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
}

AfterAll {
    Remove-Item Env:\JORSHELL_CONFIG_PATH, Env:\JORSHELL_DATA_PATH -ErrorAction SilentlyContinue
}

Describe 'Files of JorShell 0.26' {
    It 'still has the golden files exactly as 0.26 wrote them' {
        foreach ($line in Get-Content -LiteralPath (Join-Path $golden 'SHA256SUMS')) {
            $hash, $file = $line -split '  ', 2
            (Get-FileHash -LiteralPath (Join-Path $golden $file) -Algorithm SHA256).Hash.ToLowerInvariant() | Should -Be $hash -Because "$file is een gouden bestand en mag niet veranderen"
        }
    }

    It 'reads jorshell.json' {
        $config = Get-JorConfig
        $config.Server.Port | Should -Be 8765
        $config.Retention.RunDays | Should -Be 120
        $config.Retention.OffboardingDays | Should -Be 730
        $config.Updates.Channel | Should -Be 'stable'
    }

    It 'reads the tenant profiles' {
        $tenants = @(Get-JorTenant)
        $tenants.id | Should -Be @('contoso-test', 'fabrikam-test')
        $tenants[0].displayName | Should -Be 'Contoso (test)'
        $tenants[0].authMode | Should -Be 'delegated'
    }

    It 'reads the job profiles' {
        $templates = Get-JorRoleTemplate -Tenant 'contoso-test'
        @($templates.Profiles).id | Should -Contain 'verkoop'
    }

    It 'reads the runs, their results and their log' {
        $runs = @(Get-JorRun -Tenant 'contoso-test')
        $runs.Count | Should -Be 3
        $runs.action | Sort-Object -Unique | Should -Be @('test.demo.rows', 'test.files.wipe')
        $rows = Get-JorRun -Tenant 'contoso-test' -RunId '20261213-144402-0e8a55' -IncludeLog
        $rows.status | Should -Be 'success'
        $rows.rowCount | Should -Be 2
        (Get-JorRunResult -Tenant 'contoso-test' -RunId '20261213-144402-0e8a55').rows.Count | Should -Be 2
        $preview = Get-JorRun -Tenant 'contoso-test' -RunId '20261213-144405-fa735f'
        $preview.whatIf | Should -BeTrue
        $preview.changes.planned | Should -Be 1
        (Get-JorRun -Tenant 'contoso-test' -RunId '20261213-144407-71367f').previewRunId | Should -Be '20261213-144405-fa735f'
    }

    It 'reads the audit log with every kind of entry' {
        $entries = @(Get-JorAuditEntry)
        $entries.Count | Should -BeGreaterThan 5
        $entries.action | Should -Contain 'jorshell.tenant.add'
        $entries.action | Should -Contain 'test.files.wipe'
        @(Get-JorAuditEntry -Tenant 'contoso-test' -Kind Preview).Count | Should -BeGreaterThan 0
    }

    It 'reads the assessment' {
        $assessment = Get-JorAssessment -Tenant 'contoso-test' -Id '2026-12-13_154453'
        $assessment.summary.score | Should -BeOfType [ValueType]
        @($assessment.findings).Count | Should -BeGreaterThan 20
        @(Get-JorAssessment -Tenant 'contoso-test').id | Should -Be @('2026-12-13_154453')
    }

    It 'reads the on- and offboarding dossiers' {
        $dossiers = @(Get-JorDossier -Tenant 'contoso-test')
        $dossiers.kind | Sort-Object | Should -Be @('offboarding', 'onboarding')
        (Get-JorDossier -Tenant 'contoso-test' -Id '20261213-144409-057e54').tasks[0].text | Should -Be 'Laptop innemen'
    }
}
