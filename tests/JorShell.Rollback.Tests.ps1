[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# Rollback: JorShell.ps1 -Rollback starts the previous version on the same config and data
# (docs/adr/0002-migratiebeleid.md). This test writes data with the current code and reads it with
# JorShell.Core of v0.26.0, taken from git, in its own pwsh process.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'support' 'JorTestServer.ps1')
    $null = & git -C $repoRoot rev-parse --verify --quiet 'v0.26.0^{commit}'
    if ($LASTEXITCODE -ne 0) {
        throw 'Tag v0.26.0 ontbreekt. Haal hem op met git fetch --tags (CI: fetch-depth 0).'
    }
    $oldRoot = Join-Path $TestDrive 'v0.26.0'
    $zip = Join-Path $TestDrive 'v0.26.0.zip'
    & git -C $repoRoot archive --format=zip -o $zip v0.26.0 src
    Expand-Archive -LiteralPath $zip -DestinationPath $oldRoot

    # Data as the current version writes it.
    $environment = Initialize-JorTestEnvironment -Path (Join-Path $TestDrive 'env') -Seed
    $saved = @{}
    foreach ($name in 'JORSHELL_CONFIG_PATH', 'JORSHELL_DATA_PATH', 'JORSHELL_ACTIONS_PATH') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
    $env:JORSHELL_CONFIG_PATH = $environment.ConfigPath
    $env:JORSHELL_DATA_PATH = $environment.DataPath
    $env:JORSHELL_ACTIONS_PATH = $environment.ActionsPath
    @{ server = @{ port = 8765 }; updates = @{ channel = 'beta' }; features = @{ toolbox = $true } } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $environment.ConfigPath 'jorshell.json')
    $null = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.rows' -Parameters @{ Count = 2 }

    $expected = [ordered]@{
        tenants     = @(Get-JorTenant).Count
        runs        = @(Get-JorRun -Tenant 'contoso-test').Count
        audit       = @(Get-JorAuditEntry).Count
        assessments = @(Get-JorAssessment -Tenant 'contoso-test').Count
        dossiers    = @(Get-JorDossier -Tenant 'contoso-test').Count
    }

    # The same reads with the Core of 0.26.0.
    $script = Join-Path $TestDrive 'read-with-0.26.ps1'
    Set-Content -LiteralPath $script -Value @"
`$ErrorActionPreference = 'Stop'
Import-Module '$(Join-Path $oldRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1')'
`$config = Get-JorConfig
[ordered]@{
    version     = `$config.Version
    port        = `$config.Server.Port
    tenants     = @(Get-JorTenant).Count
    runs        = @(Get-JorRun -Tenant 'contoso-test').Count
    audit       = @(Get-JorAuditEntry).Count
    assessments = @(Get-JorAssessment -Tenant 'contoso-test').Count
    dossiers    = @(Get-JorDossier -Tenant 'contoso-test').Count
    lastRun     = (Get-JorRun -Tenant 'contoso-test' -First 1).status
} | ConvertTo-Json -Compress
"@
    $output = & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $script 2>&1
    $exitCode = $LASTEXITCODE
    $read = $output | Where-Object { "$_".StartsWith('{') } | Select-Object -Last 1 | ConvertFrom-Json -AsHashtable
}

AfterAll {
    foreach ($entry in $saved.GetEnumerator()) { [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value) }
}

Describe 'Rollback to 0.26.0' {
    It 'reads the configuration and data of this version with JorShell 0.26.0' {
        $exitCode | Should -Be 0 -Because ($output -join "`n")
        $read.version | Should -Be '0.26.0'
        $read.port | Should -Be 8765
        foreach ($key in $expected.Keys) {
            $read[$key] | Should -Be $expected[$key] -Because "0.26 moet evenveel $key lezen als deze versie"
        }
        $expected.runs | Should -BeGreaterThan 0
        $expected.audit | Should -BeGreaterThan 0
        $read.lastRun | Should -Be 'success'
        $output | Where-Object { "$_" -match 'onleesbaar|Beschadigde regel|WARNING' } | Should -BeNullOrEmpty
    }
}
