[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# Assessment exceptions per tenant (spec 003, phase 2): validation, storage, audit, the API, and
# how they change findings, score, frameworks and trend.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'support' 'JorTestServer.ps1')
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force
    $environment = Initialize-JorTestEnvironment -Path (Join-Path $TestDrive 'env') -Seed
    $saved = @{}
    foreach ($name in 'JORSHELL_CONFIG_PATH', 'JORSHELL_DATA_PATH') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
    $env:JORSHELL_CONFIG_PATH = $environment.ConfigPath
    $env:JORSHELL_DATA_PATH = $environment.DataPath
    $tenant = 'contoso-test'
    $file = Get-JorTenantDataPath -Tenant $tenant -ChildPath 'assessment-exceptions.json'
    $inMonths = { param([int]$Months) [datetime]::Today.AddMonths($Months).ToString('yyyy-MM-dd') }

    function Save-TestException([hashtable]$Body, [string]$CheckId = 'CA-03') {
        Invoke-JorApiHandler -Name AssessmentExceptionSave -Id $tenant -CheckId $CheckId -Body $Body
    }

    function Get-TestFinding([string]$Id, [string]$Status, [string]$Severity = 'High', [string[]]$Tags = @()) {
        [pscustomobject]@{ id = $Id; category = 'Identiteit'; severity = $Severity; status = $Status; tags = $Tags; affectedCount = 0; defaultSeverity = $null; exception = $null }
    }
}

AfterAll {
    foreach ($entry in $saved.GetEnumerator()) { [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value) }
}

Describe 'Assessment exceptions: storage and API' {
    BeforeEach {
        Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue
    }

    It 'refuses <Name> with 400 and the field' -ForEach @(
        @{ Name = 'an unknown severity'; Field = 'severity'; Body = { @{ severity = 'Severe'; reason = 'Een reden' } } }
        @{ Name = 'a reason shorter than 3 characters'; Field = 'reason'; Body = { @{ severity = 'Low'; reason = ' ab ' } } }
        @{ Name = 'a reason longer than 500 characters'; Field = 'reason'; Body = { @{ severity = 'Low'; reason = ('x' * 501) } } }
        @{ Name = 'an end date of today'; Field = 'until'; Body = { @{ accepted = $true; until = [datetime]::Today.ToString('yyyy-MM-dd'); reason = 'Een reden' } } }
        @{ Name = 'an end date more than 12 months ahead'; Field = 'until'; Body = { @{ accepted = $true; until = [datetime]::Today.AddMonths(12).AddDays(1).ToString('yyyy-MM-dd'); reason = 'Een reden' } } }
        @{ Name = 'accepted without an end date'; Field = 'until'; Body = { @{ accepted = $true; reason = 'Een reden' } } }
        @{ Name = 'an end date without accepted'; Field = 'until'; Body = { @{ severity = 'Low'; until = (& $inMonths 1); reason = 'Een reden' } } }
        @{ Name = 'neither a severity nor accepted'; Field = 'severity'; Body = { @{ accepted = $false; reason = 'Een reden' } } }
        @{ Name = 'an unknown field'; Field = 'comment'; Body = { @{ severity = 'Low'; reason = 'Een reden'; comment = 'x' } } }
        @{ Name = 'accepted that is not a boolean'; Field = 'accepted'; Body = { @{ accepted = 'ja'; until = (& $inMonths 1); reason = 'Een reden' } } }
    ) {
        $result = Save-TestException (& $Body)
        $result.StatusCode | Should -Be 400
        @($result.Body.problems.field) | Should -Contain $Field
        $file | Should -Not -Exist
    }

    It 'refuses an invalid check id' {
        $result = Save-TestException @{ severity = 'Low'; reason = 'Een reden' } -CheckId 'ca-3'
        $result.StatusCode | Should -Be 400
        @($result.Body.problems.field) | Should -Contain 'checkId'
    }

    It 'accepts the last day 12 months ahead, replaces the whole item on a second save and audits it with the user' {
        $first = Save-TestException @{ severity = 'Low'; accepted = $true; until = (& $inMonths 12); reason = '  Oude scanner  ' }
        $first.StatusCode | Should -Be 200
        $first.Body.reason | Should -Be 'Oude scanner'
        $first.Body.updatedBy | Should -Be (Get-JorIdentity).User
        $second = Save-TestException @{ severity = 'High'; reason = 'Klant werkt veel met externen' }
        $second.StatusCode | Should -Be 200
        $list = (Invoke-JorApiHandler -Name AssessmentExceptionList -Id $tenant).Body.exceptions
        @($list).Count | Should -Be 1
        $list[0].severity | Should -Be 'High'
        $list[0].accepted | Should -BeFalse
        $list[0].until | Should -BeNullOrEmpty
        $audit = Get-JorAuditEntry -Tenant $tenant -Action 'jorshell.assessment.exception.set' -Last 1
        $audit.result | Should -Be 'Success'
        $audit.user | Should -Be (Get-JorIdentity).User
        $audit.parameters.checkId | Should -Be 'CA-03'
    }

    It 'deletes an exception with 204 and gives 404 for one that does not exist' {
        $null = Save-TestException @{ severity = 'Low'; reason = 'Een reden' }
        (Invoke-JorApiHandler -Name AssessmentExceptionRemove -Id $tenant -CheckId 'CA-03').StatusCode | Should -Be 204
        (Invoke-JorApiHandler -Name AssessmentExceptionRemove -Id $tenant -CheckId 'CA-03').StatusCode | Should -Be 404
        (Get-JorAuditEntry -Tenant $tenant -Action 'jorshell.assessment.exception.delete' -Last 1).parameters.checkId | Should -Be 'CA-03'
    }

    It 'gives 500 on a broken file and leaves it byte for byte as it was' {
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $file) -Force
        Set-Content -LiteralPath $file -Value '{ "exceptions": { kapot' -NoNewline
        $before = [System.IO.File]::ReadAllBytes($file)
        (Invoke-JorApiHandler -Name AssessmentExceptionList -Id $tenant).StatusCode | Should -Be 500
        $result = Save-TestException @{ severity = 'Low'; reason = 'Een reden' }
        $result.StatusCode | Should -Be 500
        $result.Body.error | Should -Match 'beschadigd'
        (Invoke-JorApiHandler -Name AssessmentExceptionRemove -Id $tenant -CheckId 'CA-03').StatusCode | Should -Be 500
        [System.IO.File]::ReadAllBytes($file) | Should -Be $before
    }

    It 'gives the run no exceptions and a warning for a broken file, and none for an empty one' {
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $file) -Force
        Set-Content -LiteralPath $file -Value 'geen json'
        Mock -ModuleName JorShell.Core Write-JorLog { }
        $items = InModuleScope JorShell.Core -Parameters @{ Tenant = $tenant } { param($Tenant) Read-JorAssessmentException -Tenant $Tenant }
        $items.Count | Should -Be 0
        Should -Invoke -ModuleName JorShell.Core Write-JorLog -ParameterFilter { $Level -eq 'Warn' } -Times 1 -Exactly
        Set-Content -LiteralPath $file -Value ''
        (Invoke-JorApiHandler -Name AssessmentExceptionList -Id $tenant).Body.exceptions | Should -BeNullOrEmpty
    }

    It 'gives 404 for an unknown tenant' {
        (Invoke-JorApiHandler -Name AssessmentExceptionList -Id 'bestaat-niet').StatusCode | Should -Be 404
    }
}

Describe 'Assessment exceptions: applied to a run' {
    It 'accepts only Fail and Warning, keeps the status, and expires the day after the end date' {
        $runDate = [datetime]'2027-03-10'
        $findings = @(
            Get-TestFinding 'CA-03' 'Fail'
            Get-TestFinding 'CA-04' 'Pass'
            Get-TestFinding 'CA-05' 'Warning'
            Get-TestFinding 'ID-08' 'Pass' -Severity 'Low'
        )
        $exceptions = [ordered]@{
            'CA-03' = @{ accepted = $true; until = '2027-03-10'; reason = 'Vandaag nog' }
            'CA-04' = @{ accepted = $true; until = '2027-06-30'; reason = 'Op een Pass' }
            'CA-05' = @{ accepted = $true; until = '2027-03-09'; reason = 'Gisteren' }
            'ID-08' = @{ severity = 'High'; reason = 'Veel externen' }
        }
        InModuleScope JorShell.Core -Parameters @{ F = $findings; E = $exceptions; D = $runDate } { param($F, $E, $D) Resolve-JorAssessmentExceptionFinding -Findings $F -Exceptions $E -RunDate $D }
        $findings[0].exception.expired | Should -BeFalse
        $findings[0].status | Should -Be 'Fail'
        $findings[1].exception | Should -BeNullOrEmpty
        $findings[2].exception.expired | Should -BeTrue
        $findings[3].severity | Should -Be 'High'
        $findings[3].defaultSeverity | Should -Be 'Low'
    }

    It 'leaves accepted risks out of the score, counts expired ones, and counts the accepted per status' {
        $findings = @(
            Get-TestFinding 'CA-03' 'Fail'
            Get-TestFinding 'CA-05' 'Warning'
            Get-TestFinding 'CA-06' 'Pass'
        )
        $findings[0].exception = [ordered]@{ reason = 'r'; until = '2099-01-01'; expired = $false }
        $findings[1].exception = [ordered]@{ reason = 'r'; until = '2000-01-01'; expired = $true }
        $summary = InModuleScope JorShell.Core -Parameters @{ F = $findings } { param($F) Measure-JorAssessmentScore -Findings $F }
        # Warning (half of 5) and Pass (5): 7.5 of 10.
        $summary.score | Should -Be 75
        $summary.counts.Fail | Should -Be 1
        $summary.accepted | Should -Be 1
        $summary.acceptedByStatus.Fail | Should -Be 1
        $summary.acceptedByStatus.Warning | Should -Be 0
    }

    It 'changes the score by the new weight of an adjusted severity' {
        $findings = @((Get-TestFinding 'ID-08' 'Fail' -Severity 'Low'), (Get-TestFinding 'CA-06' 'Pass' -Severity 'Low'))
        $before = InModuleScope JorShell.Core -Parameters @{ F = $findings } { param($F) (Measure-JorAssessmentScore -Findings $F).score }
        InModuleScope JorShell.Core -Parameters @{ F = $findings } { param($F) Resolve-JorAssessmentExceptionFinding -Findings $F -Exceptions @{ 'ID-08' = @{ severity = 'High'; reason = 'r' } } -RunDate ([datetime]::Today) }
        $after = InModuleScope JorShell.Core -Parameters @{ F = $findings } { param($F) (Measure-JorAssessmentScore -Findings $F).score }
        $before | Should -Be 50
        $after | Should -Be 17
    }

    It 'counts framework points without accepted risks, and leaves out frameworks without points' {
        $findings = @(
            Get-TestFinding 'CA-02' 'Pass' -Tags 'SCuBA:MS.AAD.3.2v2'
            Get-TestFinding 'CA-03' 'Fail' -Tags 'SCuBA:MS.AAD.1.1v1'
            Get-TestFinding 'CA-13' 'Fail' -Tags 'SCuBA:MS.AAD.3.9v1'
            Get-TestFinding 'ID-15' 'NotApplicable' -Tags 'SCuBA:MS.AAD.3.5v2'
        )
        $findings[2].exception = [ordered]@{ reason = 'r'; until = '2099-01-01'; expired = $false }
        $frameworks = @(InModuleScope JorShell.Core -Parameters @{ F = $findings } { param($F) Measure-JorFrameworkScore -Findings $F })
        $frameworks.Count | Should -Be 1
        $frameworks[0].key | Should -Be 'SCuBA'
        $frameworks[0].label | Should -Be 'CISA SCuBA'
        $frameworks[0].passed | Should -Be 1
        $frameworks[0].total | Should -Be 2
    }

    It 'builds a trend of at most 6 complete assessments, old to new, and none for a partial one' {
        $history = @(1..7 | ForEach-Object { [pscustomobject]@{ id = "a$_"; startedAt = "2026-12-0$_"; partial = ($_ -eq 2); summary = [pscustomobject]@{ score = 50 + $_ } } })
        [array]::Reverse($history)
        $trend = @(InModuleScope JorShell.Core -Parameters @{ H = $history } { param($H) Get-JorAssessmentTrend -History $H -Id 'nu' -StartedAt '2026-12-09' -Score 90 -Partial $false })
        @($trend.id) | Should -Be @('a3', 'a4', 'a5', 'a6', 'a7', 'nu')
        $trend[-1].score | Should -Be 90
        @(InModuleScope JorShell.Core -Parameters @{ H = $history } { param($H) Get-JorAssessmentTrend -History $H -Id 'nu' -StartedAt 'x' -Score 90 -Partial $true }).Count | Should -Be 0
    }
}
