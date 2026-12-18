[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll/BeforeEach and It blocks.')]
param()

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force

    # Builds a SecureString without a plain-text conversion call.
    function ConvertTo-TestSecureString([string]$Text) {
        $secure = [securestring]::new()
        foreach ($character in $Text.ToCharArray()) {
            $secure.AppendChar($character)
        }
        $secure.MakeReadOnly()
        return $secure
    }
}

Describe 'Get-JorConfig' {
    BeforeEach {
        $env:JORSHELL_CONFIG_PATH = Join-Path $TestDrive 'config'
        $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'data'
        $null = New-Item -ItemType Directory -Path $env:JORSHELL_CONFIG_PATH -Force
        $settingsFile = Join-Path $env:JORSHELL_CONFIG_PATH 'jorshell.json'
        Remove-Item -LiteralPath $settingsFile -ErrorAction SilentlyContinue
    }

    AfterEach {
        Remove-Item Env:JORSHELL_CONFIG_PATH, Env:JORSHELL_DATA_PATH -ErrorAction SilentlyContinue
    }

    It 'uses defaults when there is no config file' {
        $config = Get-JorConfig
        $config.Server.Port | Should -Be 8765
        $config.Server.Address | Should -Be '127.0.0.1'
        $config.AuditPath | Should -Be (Join-Path $env:JORSHELL_DATA_PATH 'audit')
        $config.Version | Should -Match '^\d+\.\d+\.\d+$'
    }

    It 'reads the port from jorshell.json' {
        '{ "server": { "port": 9100 } }' | Set-Content -LiteralPath $settingsFile
        (Get-JorConfig).Server.Port | Should -Be 9100
    }

    It 'rejects a port outside 1024-65535' {
        '{ "server": { "port": 80 } }' | Set-Content -LiteralPath $settingsFile
        { Get-JorConfig } | Should -Throw '*Ongeldige poort*'
    }

    It 'reports invalid JSON clearly' {
        '{ not json' | Set-Content -LiteralPath $settingsFile
        { Get-JorConfig } | Should -Throw '*geen geldige JSON*'
    }
}

Describe 'Write-JorLog' {
    BeforeEach {
        $received = [System.Collections.Generic.List[object]]::new()
        Register-JorLogHandler -Name 'Test' -ScriptBlock { param($Entry) $received.Add($Entry) }.GetNewClosure()
    }

    AfterEach {
        Unregister-JorLogHandler -Name 'Test'
        Unregister-JorLogHandler -Name 'File'
        Unregister-JorLogHandler -Name 'WarnOnly'
        Unregister-JorLogHandler -Name 'Broken'
    }

    It 'passes a structured entry to registered handlers' {
        Write-JorLog -Message 'Hallo' -Level Warn
        $received.Count | Should -Be 1
        $received[0].level | Should -Be 'Warn'
        $received[0].message | Should -Be 'Hallo'
        { [datetime]::Parse($received[0].timestamp) } | Should -Not -Throw
    }

    It 'defaults to level Info' {
        Write-JorLog 'Standaard'
        $received[0].level | Should -Be 'Info'
    }

    It 'masks secret-looking keys in Data' {
        Write-JorLog -Message 'x' -Data @{ password = 'p'; apiToken = 't'; upn = 'a@b.nl' }
        $received[0].data.password | Should -Be '***'
        $received[0].data.apiToken | Should -Be '***'
        $received[0].data.upn | Should -Be 'a@b.nl'
    }

    It 'respects the minimum level of a handler' {
        $warnings = [System.Collections.Generic.List[object]]::new()
        Register-JorLogHandler -Name 'WarnOnly' -MinimumLevel Warn -ScriptBlock { param($Entry) $warnings.Add($Entry) }.GetNewClosure()
        Write-JorLog 'info'
        Write-JorLog 'warn' -Level Warn
        Write-JorLog 'error' -Level Error
        $warnings.message | Should -Be @('warn', 'error')
    }

    It 'keeps logging when a handler throws' {
        Register-JorLogHandler -Name 'Broken' -ScriptBlock { throw 'kapot' }
        { Write-JorLog 'door' -WarningAction SilentlyContinue } | Should -Not -Throw
        $received.message | Should -Contain 'door'
    }

    It 'appends JSON lines to a file handler' {
        $file = Join-Path $TestDrive 'logs' 'app.jsonl'
        Register-JorLogHandler -Name 'File' -Path $file
        Write-JorLog 'een'
        Write-JorLog 'twee' -Level Error
        $lines = Get-Content -LiteralPath $file
        $lines.Count | Should -Be 2
        ($lines[1] | ConvertFrom-Json).level | Should -Be 'Error'
    }

    It 'stops calling a handler after Unregister-JorLogHandler' {
        Unregister-JorLogHandler -Name 'Test'
        Write-JorLog 'weg'
        $received.Count | Should -Be 0
    }

    It 'writes a tagged line to the Information stream' {
        $records = Write-JorLog 'zichtbaar' 6>&1
        $records[0].Tags | Should -Contain 'JorLog'
        $records[0].MessageData | Should -Match 'INFO\s+zichtbaar'
    }
}

Describe 'Write-JorAudit' {
    BeforeEach {
        $env:JORSHELL_DATA_PATH = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $auditFile = Join-Path $env:JORSHELL_DATA_PATH 'audit' ('audit-{0}.jsonl' -f [datetime]::UtcNow.ToString('yyyy-MM'))
    }

    AfterEach {
        Remove-Item Env:JORSHELL_DATA_PATH -ErrorAction SilentlyContinue
    }

    It 'writes one record with all required fields to the monthly file' {
        Write-JorAudit -Tenant 'contoso-test' -Action 'entra.users.stale' -Parameters @{ Days = 90 } -IsWhatIf $true -Result Success -DurationMs 1234 -RunId 'run-1'
        $lines = @(Get-Content -LiteralPath $auditFile)
        $lines.Count | Should -Be 1
        $record = $lines[0] | ConvertFrom-Json
        $record.tenant | Should -Be 'contoso-test'
        $record.action | Should -Be 'entra.users.stale'
        $record.parameters.Days | Should -Be 90
        $record.whatIf | Should -BeTrue
        $record.result | Should -Be 'Success'
        $record.durationMs | Should -Be 1234
        $record.runId | Should -Be 'run-1'
        $record.user | Should -Not -BeNullOrEmpty
        $record.computer | Should -Be ([System.Environment]::MachineName)
        $record.PSObject.Properties.Name | Should -Contain 'timestamp'
    }

    It 'never writes secrets' {
        $secure = ConvertTo-TestSecureString 'Geheim123!'
        $credential = [pscredential]::new('svc', $secure)
        Write-JorAudit -Tenant 't' -Action 'a' -Result Success -Parameters @{
            Password   = 'Geheim123!'
            # Not hex: the record's hash chain could contain 'abc' by chance (a flaky test).
            Nested     = @{ ClientSecret = 'Zwxy-geheim'; Name = 'ok' }
            Secure     = $secure
            Credential = $credential
        }
        $raw = Get-Content -LiteralPath $auditFile -Raw
        $raw | Should -Not -Match 'Geheim123!'
        $raw | Should -Not -Match 'Zwxy-geheim'
        $record = $raw | ConvertFrom-Json
        $record.parameters.Password | Should -Be '***'
        $record.parameters.Nested.ClientSecret | Should -Be '***'
        $record.parameters.Nested.Name | Should -Be 'ok'
        $record.parameters.Secure | Should -Be '***'
        $record.parameters.Credential | Should -Be '***'
    }

    It 'rejects an unknown result value' {
        { Write-JorAudit -Tenant 't' -Action 'a' -Result 'Maybe' } | Should -Throw
    }

    It 'stays valid JSONL when many runs write in parallel' {
        $manifest = (Get-Module JorShell.Core).Path -replace '\.psm1$', '.psd1'
        $dataPath = $env:JORSHELL_DATA_PATH
        1..8 | ForEach-Object -ThrottleLimit 8 -Parallel {
            $env:JORSHELL_DATA_PATH = $using:dataPath
            Import-Module $using:manifest
            foreach ($i in 1..25) {
                Write-JorAudit -Tenant "t$_" -Action 'parallel.test' -Result Success -Parameters @{ i = $i; note = ('x' * 500) }
            }
        }
        $lines = @(Get-Content -LiteralPath $auditFile)
        $lines.Count | Should -Be 200
        foreach ($line in $lines) {
            { $line | ConvertFrom-Json } | Should -Not -Throw
        }
    }
}

Describe 'Get-JorAuditEntry' {
    BeforeAll {
        $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'audit-read'
        Write-JorAudit -Tenant 'alpha' -Action 'x.one' -Result Success
        Write-JorAudit -Tenant 'beta' -Action 'x.one' -Result Failed -Detail 'Fout'
        Write-JorAudit -Tenant 'alpha' -Action 'x.two' -Result Success
    }

    AfterAll {
        Remove-Item Env:JORSHELL_DATA_PATH -ErrorAction SilentlyContinue
    }

    It 'returns all records oldest first' {
        $entries = @(Get-JorAuditEntry)
        $entries.Count | Should -Be 3
        $entries[0].action | Should -Be 'x.one'
    }

    It 'filters on tenant and action' {
        @(Get-JorAuditEntry -Tenant 'alpha').Count | Should -Be 2
        @(Get-JorAuditEntry -Tenant 'alpha' -Action 'x.two').Count | Should -Be 1
    }

    It 'returns only the newest N with -Last' {
        $entries = @(Get-JorAuditEntry -Last 1)
        $entries.Count | Should -Be 1
        $entries[0].action | Should -Be 'x.two'
    }

    It 'skips a damaged line with a warning' {
        $file = Get-ChildItem -LiteralPath (Join-Path $env:JORSHELL_DATA_PATH 'audit') -Filter 'audit-*.jsonl' | Select-Object -First 1
        Add-Content -LiteralPath $file.FullName -Value '{ half regel'
        $entries = @(Get-JorAuditEntry -WarningVariable warnings -WarningAction SilentlyContinue)
        $entries.Count | Should -Be 3
        $warnings.Count | Should -Be 1
    }

    It 'returns nothing when there is no audit log yet' {
        $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'leeg'
        @(Get-JorAuditEntry).Count | Should -Be 0
        $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'audit-read'
    }

    It 'finds records by search text in any case, also text with a quote or backslash' {
        Write-JorAudit -Tenant 'alpha' -Action 'x.three' -Result Success -Detail 'Mailbox "Piet" van C:\data'
        @(Get-JorAuditEntry -Tenant 'ALPHA' -Search 'MAILBOX' -WarningAction SilentlyContinue).action | Should -Be 'x.three'
        @(Get-JorAuditEntry -Search '"Piet"' -WarningAction SilentlyContinue).action | Should -Be 'x.three'
        @(Get-JorAuditEntry -Search 'C:\data' -WarningAction SilentlyContinue).action | Should -Be 'x.three'
        @(Get-JorAuditEntry -Tenant 'beta' -Search 'mailbox' -WarningAction SilentlyContinue).Count | Should -Be 0
    }
}
