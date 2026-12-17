[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# Dossiers (module JorShell.Cases, /api/cases, feature flag cases).
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'support' 'JorTestServer.ps1')
    $environment = Initialize-JorTestEnvironment -Path (Join-Path $TestDrive 'env') -Seed
    $saved = @{}
    foreach ($name in 'JORSHELL_CONFIG_PATH', 'JORSHELL_DATA_PATH', 'JORSHELL_ACTIONS_PATH') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
    $env:JORSHELL_CONFIG_PATH = $environment.ConfigPath
    $env:JORSHELL_DATA_PATH = $environment.DataPath
    $env:JORSHELL_ACTIONS_PATH = $environment.ActionsPath
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Cases' 'JorShell.Cases.psd1') -Force
    $settingsFile = Join-Path $environment.ConfigPath 'jorshell.json'
    function Write-CasesSetting([bool]$On) {
        ConvertTo-Json -InputObject @{ features = @{ cases = $On; toolbox = $true } } | Set-Content -LiteralPath $settingsFile
    }
    Write-CasesSetting $true
    $run = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.rows' -Parameters @{ Count = 1 }
    $toolRun = Invoke-JorAction -Tenant '_local' -Action 'tool.demo.reach' -Parameters @{ Target = 'contoso.nl' }
    $dossier = Get-JorDossier -Tenant 'contoso-test' | Select-Object -First 1
}

AfterAll {
    foreach ($entry in $saved.GetEnumerator()) { [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value) }
}

Describe 'Dossiers' {
    BeforeEach {
        Write-CasesSetting $true
    }

    It 'refuses everything while the workspace is off' {
        Write-CasesSetting $false
        { Get-JorCase } | Should -Throw '*Dossiers staat uit*'
        $result = Invoke-JorApiHandler -Name CaseList
        $result.StatusCode | Should -Be 404
        $result.Body.code | Should -Be 'feature-off'
    }

    It 'opens a case, changes it and closes it, with audit records' {
        $case = New-JorCase -Title 'Outlook start niet' -Ticket 'INC-12345' -Tenant 'contoso-test' -User 'anna@contoso.example' -Device 'LAPTOP-01' -Confirm:$false
        $case.id | Should -Match '^\d{8}-\d{6}-[0-9a-f]{6}$'
        $case.status | Should -Be 'open'
        $case.schema | Should -Be 1
        Join-Path $environment.DataPath '_cases' "$($case.id).json" | Should -Exist
        (Set-JorCase -Id $case.id -Status closed -Ticket '' -Confirm:$false).status | Should -Be 'closed'
        $again = Get-JorCase -Id $case.id
        $again.ticket | Should -BeNullOrEmpty
        $again.user | Should -Be 'anna@contoso.example'
        @(Get-JorCase -Status closed | ForEach-Object id) | Should -Contain $case.id
        @(Get-JorCase -Status open | ForEach-Object id) | Should -Not -Contain $case.id
        @(Get-JorAuditEntry -Tenant 'contoso-test' -Action 'jorshell.case.create').Count | Should -BeGreaterThan 0
        @(Get-JorAuditEntry -Tenant 'contoso-test' -Action 'jorshell.case.update').Count | Should -BeGreaterThan 0
    }

    It 'keeps notes, but never their text in the audit log' {
        $case = New-JorCase -Title 'Printer' -Confirm:$false
        $null = Add-JorCaseNote -Id $case.id -Text 'Gebeld met Piet: wachtwoord Zomer2026! werkt niet.' -Confirm:$false
        $notes = @((Get-JorCase -Id $case.id).notes)
        $notes.Count | Should -Be 1
        $notes[0].text | Should -Match 'Gebeld met Piet'
        $audit = Get-JorAuditEntry -Tenant '-' -Action 'jorshell.case.note' -Last 1
        ($audit | ConvertTo-Json -Depth 5) | Should -Not -Match 'Zomer2026'
    }

    It 'links runs, tool runs and on-/offboarding dossiers once, and only when they exist' {
        $case = New-JorCase -Title 'Koppelingen' -Tenant 'contoso-test' -Confirm:$false
        $null = Add-JorCaseLink -Id $case.id -Kind run -Tenant 'contoso-test' -TargetId $run.runId -Confirm:$false
        $null = Add-JorCaseLink -Id $case.id -Kind run -Tenant 'contoso-test' -TargetId $run.runId -Confirm:$false
        $null = Add-JorCaseLink -Id $case.id -Kind toolRun -TargetId $toolRun.runId -Confirm:$false
        $linked = Add-JorCaseLink -Id $case.id -Kind dossier -Tenant 'contoso-test' -TargetId $dossier.id -Confirm:$false
        @($linked.links).Count | Should -Be 3
        @($linked.links | Where-Object kind -EQ 'toolRun').tenant | Should -Be '_local'
        { Add-JorCaseLink -Id $case.id -Kind run -Tenant 'contoso-test' -TargetId '20990101-000000-abcdef' -Confirm:$false } | Should -Throw '*geen run*'
        { Add-JorCaseLink -Id $case.id -Kind run -Tenant 'onbekend' -TargetId $run.runId -Confirm:$false } | Should -Throw
    }

    It 'refuses <Name>' -ForEach @(
        @{ Name = 'an empty title'; Splat = @{ Title = ' ' } }
        @{ Name = 'a title with control characters'; Splat = @{ Title = "a$([char]7)b" } }
        @{ Name = 'an odd ticket number'; Splat = @{ Title = 'x'; Ticket = 'INC;rm -rf' } }
        @{ Name = 'an unknown tenant'; Splat = @{ Title = 'x'; Tenant = 'onbekend' } }
        @{ Name = 'an odd device name'; Splat = @{ Title = 'x'; Device = 'pc 01 & calc' } }
    ) {
        { New-JorCase @Splat -Confirm:$false } | Should -Throw
    }

    It 'answers the API with 201, 400 and 404' {
        $created = Invoke-JorApiHandler -Name CaseCreate -Body @{ title = 'Via de API'; ticket = 'INC-1' }
        $created.StatusCode | Should -Be 201
        $id = $created.Body.case.id
        (Invoke-JorApiHandler -Name CaseCreate -Body @{ title = '' }).StatusCode | Should -Be 400
        (Invoke-JorApiHandler -Name CaseGet -CaseId '20990101-000000-abcdef').StatusCode | Should -Be 404
        (Invoke-JorApiHandler -Name CaseGet -CaseId 'geen-id').StatusCode | Should -Be 400
        (Invoke-JorApiHandler -Name CaseUpdate -CaseId $id -Body @{ status = 'weg' }).StatusCode | Should -Be 400
        (Invoke-JorApiHandler -Name CaseNote -CaseId $id -Body @{ text = 'Notitie' }).StatusCode | Should -Be 201
        (Invoke-JorApiHandler -Name CaseLink -CaseId $id -Body @{ kind = 'toolRun'; id = $toolRun.runId }).Body.case.links.Count | Should -Be 1
        (Invoke-JorApiHandler -Name CaseList -Query @{ status = 'open' }).Body.cases.id | Should -Contain $id
    }

    It 'loses no change when two processes add notes at the same time' {
        $case = New-JorCase -Title 'Parallel' -Confirm:$false
        $script = Join-Path $TestDrive 'add-notes.ps1'
        Set-Content -LiteralPath $script -Value @"
`$env:JORSHELL_CONFIG_PATH = '$($environment.ConfigPath)'
`$env:JORSHELL_DATA_PATH = '$($environment.DataPath)'
Import-Module '$(Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1')'
Import-Module '$(Join-Path $repoRoot 'src' 'JorShell.Cases' 'JorShell.Cases.psd1')'
1..5 | ForEach-Object { `$null = Add-JorCaseNote -Id '$($case.id)' -Text "notitie `$(`$args[0])-`$_" -Confirm:`$false }
"@
        $processes = 1..2 | ForEach-Object { Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList '-NoProfile', '-NonInteractive', '-File', $script, $_ -PassThru -WindowStyle Hidden }
        $processes | ForEach-Object { $_.WaitForExit(120000) | Should -BeTrue }
        @((Get-JorCase -Id $case.id).notes).Count | Should -Be 10
    }
}
