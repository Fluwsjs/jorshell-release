[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# The hash chain of the audit log (Write-JorAudit, Test-JorAuditChain).
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $saved = @{}
    foreach ($name in 'JORSHELL_CONFIG_PATH', 'JORSHELL_DATA_PATH') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
    $env:JORSHELL_CONFIG_PATH = Join-Path $TestDrive 'config'
    $null = New-Item -ItemType Directory -Path $env:JORSHELL_CONFIG_PATH -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force

    function Select-FreshAuditFolder {
        $env:JORSHELL_DATA_PATH = Join-Path $TestDrive ('data-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        Join-Path $env:JORSHELL_DATA_PATH 'audit'
    }
    function Write-Entry([int]$Number) {
        $null = Write-JorAudit -Tenant 'contoso-test' -Action 'test.chain' -Result Success -Parameters @{ number = $Number } -Detail "regel $Number"
    }
    function Get-AuditFile([string]$Folder) { Get-ChildItem -LiteralPath $Folder -Filter 'audit-*.jsonl' | Sort-Object Name | Select-Object -Last 1 }
}

AfterAll {
    foreach ($entry in $saved.GetEnumerator()) { [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value) }
}

Describe 'Audit hash chain' {
    It 'chains every new line and keeps the hash out of the entries people read' {
        $folder = Select-FreshAuditFolder
        1..5 | ForEach-Object { Write-Entry $_ }
        $check = Test-JorAuditChain
        $check.Valid | Should -BeTrue
        $check.Entries | Should -Be 5
        $check.Legacy | Should -Be 0
        $lines = Get-Content (Get-AuditFile $folder).FullName
        $lines[0] | Should -Match '"prevHash":null'
        $lines[1] | Should -Match '"hash":"[0-9a-f]{64}"\}$'
        $entry = Get-JorAuditEntry -Last 1
        $entry.PSObject.Properties.Name | Should -Not -Contain 'hash'
        $entry.PSObject.Properties.Name | Should -Not -Contain 'prevHash'
        $entry.detail | Should -Be 'regel 5'
    }

    It 'starts the chain after the lines of 0.26 and runs on into the next month' {
        $folder = Select-FreshAuditFolder
        $null = New-Item -ItemType Directory -Path $folder -Force
        Copy-Item (Join-Path $PSScriptRoot 'fixtures' '0.26' 'data' 'audit' 'audit-2026-12.jsonl') (Join-Path $folder 'audit-2020-01.jsonl')
        $legacy = @(Get-Content (Join-Path $folder 'audit-2020-01.jsonl') | Where-Object { $_.Trim() }).Count
        # Two chained lines in the old month, then the current month.
        1..2 | ForEach-Object { Write-Entry $_ }
        $current = Get-AuditFile $folder
        Get-Content $current.FullName | Add-Content (Join-Path $folder 'audit-2020-01.jsonl')
        Remove-Item $current.FullName
        3..4 | ForEach-Object { Write-Entry $_ }
        $check = Test-JorAuditChain
        $check.Valid | Should -BeTrue -Because (($check.Problems | ForEach-Object { "$($_.file):$($_.line) $($_.message)" }) -join '; ')
        $check.Legacy | Should -Be $legacy
        $check.Entries | Should -Be 4
    }

    It 'reports a <Name>' -ForEach @(
        @{ Name = 'changed line'; Pattern = 'gewijzigd'; Tamper = { param($Lines) $Lines[2] = $Lines[2].Replace('regel 3', 'regel 9'); $Lines } }
        @{ Name = 'removed line'; Pattern = 'onderbroken'; Tamper = { param($Lines) @($Lines[0], $Lines[1], $Lines[3], $Lines[4]) } }
        @{ Name = 'moved line'; Pattern = 'onderbroken'; Tamper = { param($Lines) @($Lines[0], $Lines[2], $Lines[1], $Lines[3], $Lines[4]) } }
        @{ Name = 'line added without hash'; Pattern = 'zonder hash'; Tamper = { param($Lines) @($Lines[0], $Lines[1], '{"action":"nep"}', $Lines[2], $Lines[3], $Lines[4]) } }
    ) {
        $folder = Select-FreshAuditFolder
        1..5 | ForEach-Object { Write-Entry $_ }
        $file = (Get-AuditFile $folder).FullName
        $lines = @(Get-Content $file)
        Set-Content -LiteralPath $file -Value (& $Tamper $lines)
        $check = Test-JorAuditChain
        $check.Valid | Should -BeFalse
        ($check.Problems.message -join ' ') | Should -Match $Pattern
    }

    It 'stays one chain with writers in parallel processes' {
        $folder = Select-FreshAuditFolder
        $script = Join-Path $TestDrive 'write-audit.ps1'
        Set-Content -LiteralPath $script -Value @"
`$env:JORSHELL_CONFIG_PATH = '$env:JORSHELL_CONFIG_PATH'
`$env:JORSHELL_DATA_PATH = '$env:JORSHELL_DATA_PATH'
Import-Module '$(Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1')'
1..10 | ForEach-Object { `$null = Write-JorAudit -Tenant 'contoso-test' -Action 'test.parallel' -Result Success -Parameters @{ writer = `$args[0]; number = `$_ } }
"@
        $processes = 1..3 | ForEach-Object { Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList '-NoProfile', '-NonInteractive', '-File', $script, $_ -PassThru -WindowStyle Hidden }
        $processes | ForEach-Object { $_.WaitForExit(120000) | Should -BeTrue }
        $check = Test-JorAuditChain
        $check.Valid | Should -BeTrue -Because (($check.Problems | ForEach-Object { "$($_.line) $($_.message)" }) -join '; ')
        $check.Entries | Should -Be 30
        $null = $folder
    }
}
