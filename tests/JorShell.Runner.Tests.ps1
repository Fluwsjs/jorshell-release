[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# The protocol between the server and a run process (src/JorShell.Core/Runner/JorShell.Runner.ps1):
# one JSON request on stdin, '##JOR:<KIND> <json>' lines on stdout, exit code 0 or 1. Recorded
# from the raw lines, so a change on either side of the pipe shows. The shapes are in
# tests/contracts/runner.json (update as for api.json: JORSHELL_UPDATE_CONTRACTS=1).
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force
    . (Join-Path $PSScriptRoot 'support' 'JorTestServer.ps1')
    . (Join-Path $PSScriptRoot 'support' 'JorContract.ps1')
    $environment = Initialize-JorTestEnvironment -Path $TestDrive -Seed
    $runner = Join-Path $repoRoot 'src' 'JorShell.Core' 'Runner' 'JorShell.Runner.ps1'
    $contractFile = Join-Path $PSScriptRoot 'contracts' 'runner.json'

    function Invoke-Runner([hashtable]$Request) {
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new([System.Environment]::ProcessPath)
        foreach ($argument in '-NoLogo', '-NoProfile', '-NonInteractive', '-File', $runner) { $startInfo.ArgumentList.Add($argument) }
        $startInfo.RedirectStandardInput = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.UseShellExecute = $false
        $startInfo.StandardInputEncoding = [System.Text.UTF8Encoding]::new($false)
        $startInfo.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)
        $startInfo.Environment['JORSHELL_CHILD'] = '1'
        $startInfo.Environment['JORSHELL_CONFIG_PATH'] = $environment.ConfigPath
        $startInfo.Environment['JORSHELL_DATA_PATH'] = $environment.DataPath
        $startInfo.Environment['JORSHELL_ACTIONS_PATH'] = $environment.ActionsPath
        $process = [System.Diagnostics.Process]::Start($startInfo)
        try {
            $process.StandardInput.WriteLine((ConvertTo-Json -InputObject $Request -Depth 10 -Compress))
            $process.StandardInput.Close()
            $errorText = $process.StandardError.ReadToEndAsync()
            $output = $process.StandardOutput.ReadToEnd()
            if (-not $process.WaitForExit(120000)) { throw 'De runner stopte niet binnen 2 minuten.' }
            $lines = @($output -split "`r?`n" | Where-Object { $_ })
            [pscustomobject]@{
                ExitCode = $process.ExitCode
                Output   = $output
                Error    = $errorText.GetAwaiter().GetResult()
                Lines    = $lines
                # PowerShell itself writes 'What if:' lines of a WhatIf preview to stdout; the server skips them.
                Kinds    = @($lines | ForEach-Object { if ($_ -match '^##JOR:(\w+) ') { $Matches[1] } elseif ($_ -match '^What if: ') { 'WHATIF' } else { 'OTHER' } })
                Messages = @($lines | Where-Object { $_ -match '^##JOR:\w+ ' } | ForEach-Object {
                        $kind, $json = ($_ -replace '^##JOR:', '') -split ' ', 2
                        [pscustomobject]@{ Kind = $kind; Json = $json }
                    })
            }
        }
        finally {
            $process.Dispose()
        }
    }

    $graphToken = 'eyJ0b2tlbi12YW4tZGUtdGVzdA.niet-loggen'
    $secretRun = Invoke-Runner @{
        operation  = 'Invoke-JorActionCore'
        parameters = @{ Tenant = 'contoso-test'; Action = 'test.demo.secret'; Parameters = @{} }
        session    = @{ account = 'anna@contoso.example'; tokens = @{ Graph = $graphToken } }
    }
    $previewRun = Invoke-Runner @{
        operation  = 'Invoke-JorActionCore'
        parameters = @{ Tenant = 'contoso-test'; Action = 'test.files.wipe'; Parameters = @{ Names = 'a.txt'; Box = $environment.Box }; Preview = $true }
    }
    $refused = Invoke-Runner @{ operation = 'Remove-JorTenant'; parameters = @{ Id = 'contoso-test' } }
    $badParameter = Invoke-Runner @{ operation = 'Invoke-JorActionCore'; parameters = @{ Tenant = 'contoso-test'; Action = 'test.demo.rows'; Command = 'calc' } }

    # Kind -> merged shape of its JSON, per scenario.
    $actual = [ordered]@{}
    foreach ($scenario in @(
            @{ Name = 'actie met geheim en bestand'; Run = $secretRun }
            @{ Name = 'preview'; Run = $previewRun }
            @{ Name = 'geweigerde bewerking'; Run = $refused }
            @{ Name = 'geweigerde parameter'; Run = $badParameter }
        )) {
        $kinds = [ordered]@{}
        foreach ($message in $scenario.Run.Messages) {
            $kinds[$message.Kind] = Merge-JorShape $(if ($kinds.Contains($message.Kind)) { $kinds[$message.Kind] }) (ConvertFrom-JorJsonShape $message.Json) -Optional
        }
        $actual[$scenario.Name] = [ordered]@{ exitCode = [string]$scenario.Run.ExitCode; order = (@($scenario.Run.Kinds | Select-Object -Unique) -join ' '); messages = $kinds }
    }
    $actual = ConvertTo-JorOrderedShape $actual
    if ($env:JORSHELL_UPDATE_CONTRACTS -eq '1') {
        ConvertTo-Json -InputObject $actual -Depth 64 | Set-Content -LiteralPath $contractFile -Encoding utf8
    }
    $expected = if (Test-Path -LiteralPath $contractFile) { ConvertFrom-JorShapeFile $contractFile } else { [ordered]@{} }
}

Describe 'Run process protocol' {
    It 'writes only protocol lines on stdout, and the WhatIf lines of PowerShell in a preview' {
        foreach ($run in $secretRun, $previewRun, $refused, $badParameter) {
            $run.Kinds | Should -Not -Contain 'OTHER'
        }
    }

    It 'sends LOG while running, SECRET and FILE for the action, RESULT at the end, and exits with 0' {
        $secretRun.ExitCode | Should -Be 0
        $secretRun.Kinds[-1] | Should -Be 'RESULT'
        $secretRun.Kinds | Should -Contain 'LOG'
        $secretRun.Kinds | Should -Contain 'SECRET'
        $secretRun.Kinds | Should -Contain 'FILE'
        ($secretRun.Messages | Where-Object Kind -EQ 'SECRET').Json | ConvertFrom-Json | Select-Object -ExpandProperty value | Should -Be $environment.SecretValue
    }

    It 'never writes the access token of the sign-in, and the secret only in its SECRET line' {
        $secretRun.Output.Contains($graphToken) | Should -BeFalse
        $secretRun.Error.Contains($graphToken) | Should -BeFalse
        @($secretRun.Lines | Where-Object { $_.Contains($environment.SecretValue) }).Count | Should -Be 1
        ($secretRun.Lines | Where-Object { $_.Contains($environment.SecretValue) }) | Should -BeLike '##JOR:SECRET *'
    }

    It 'plans in a preview and changes nothing' {
        $previewRun.ExitCode | Should -Be 0
        $previewRun.Kinds | Should -Contain 'WHATIF'
        @(Get-ChildItem -LiteralPath $environment.Box).Count | Should -Be 0
    }

    It 'refuses an operation or a parameter that is not on its list, with ERROR and exit code 1' {
        $refused.ExitCode | Should -Be 1
        $refused.Kinds | Should -Be @('ERROR')
        ($refused.Messages[0].Json | ConvertFrom-Json).message | Should -Match 'niet-toegestane bewerking'
        $badParameter.ExitCode | Should -Be 1
        ($badParameter.Messages[-1].Json | ConvertFrom-Json).message | Should -Match "Parameter 'Command' is niet toegestaan"
    }

    It 'keeps the message shapes in tests/contracts/runner.json' {
        $problems = foreach ($scenario in $actual.Keys) {
            if (-not $expected.Contains($scenario)) { "scenario '$scenario' staat niet in runner.json"; continue }
            if ($expected[$scenario].exitCode -ne $actual[$scenario].exitCode) { "${scenario}: exitcode was $($expected[$scenario].exitCode), is nu $($actual[$scenario].exitCode)" }
            if ($expected[$scenario].order -ne $actual[$scenario].order) { "${scenario}: volgorde was '$($expected[$scenario].order)', is nu '$($actual[$scenario].order)'" }
            $was = $expected[$scenario].messages
            $now = $actual[$scenario].messages
            foreach ($kind in @(@($was.Keys) + @($now.Keys) | Sort-Object -Unique)) {
                if (-not $now.Contains($kind)) { "${scenario}: $kind wordt niet meer gestuurd"; continue }
                if (-not $was.Contains($kind)) { "${scenario}: $kind is nieuw"; continue }
                Compare-JorShape $was[$kind] $now[$kind] "$scenario $kind"
            }
        }
        $problems | Should -BeNullOrEmpty
    }
}
