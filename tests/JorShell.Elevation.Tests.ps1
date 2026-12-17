[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# Elevated runs of tools (docs/adr/0005-elevation.md). UAC itself cannot run in a test, so these
# tests use JORSHELL_ELEVATION_TEST=1: the same relay (JorShell.Elevated.ps1) and named pipe, only
# started without UAC. UAC is in the manual test list.
# -Skip is evaluated at discovery, before BeforeAll: an elevated runner (CI) skips the console test.
BeforeDiscovery {
    $isAdmin = [System.Security.Principal.WindowsPrincipal]::new([System.Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

BeforeAll {
    . (Join-Path $PSScriptRoot 'support' 'JorTestServer.ps1')
    $environment = Initialize-JorTestEnvironment -Path (Join-Path $TestDrive 'env') -Seed -Features @{ toolbox = $true }
    $saved = @{}
    foreach ($name in 'JORSHELL_CONFIG_PATH', 'JORSHELL_DATA_PATH', 'JORSHELL_ACTIONS_PATH', 'JORSHELL_ELEVATION_TEST') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
    $env:JORSHELL_CONFIG_PATH = $environment.ConfigPath
    $env:JORSHELL_DATA_PATH = $environment.DataPath
    $env:JORSHELL_ACTIONS_PATH = $environment.ActionsPath
    $box = $environment.Box

    function Add-AdminTool([string]$Id, [int]$SleepSeconds) {
        $folder = New-Item -ItemType Directory -Path (Join-Path $environment.ActionsPath $Id) -Force
        [ordered]@{
            id = $Id; name = "Beheer $Id"; description = 'Test'; product = 'Toolbox'; category = 'Netwerk'; risk = 'change'; supportsWhatIf = $true
            kind = 'tool'; target = @('local'); elevation = 'required'; parameters = @(@{ name = 'Name'; type = 'string'; required = $true })
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $folder 'action.json')
        Set-Content -LiteralPath (Join-Path $folder 'action.ps1') -Value @"
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)]`$JorContext, [Parameter(Mandatory)][string]`$Name)
Write-JorLog -Message 'Met adminrechten'
`$change = Invoke-JorChange -JorContext `$JorContext -Cmdlet `$PSCmdlet -Target `$Name -Operation 'Instelling wijzigen' -PassThru -ScriptBlock {
    Start-Sleep -Seconds $SleepSeconds
    Set-Content -LiteralPath (Join-Path '$box' `$Name) -Value 'x'
}
[pscustomobject]@{ Name = `$Name; Result = `$change.Label }
"@
    }
    Add-AdminTool 'tool.demo.admin' 0
    Add-AdminTool 'tool.demo.slow' 8
}

AfterAll {
    foreach ($entry in $saved.GetEnumerator()) { [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value) }
}

Describe 'Elevated runs' {
    BeforeEach {
        $env:JORSHELL_ELEVATION_TEST = '1'
    }
    AfterEach {
        Remove-Item Env:\JORSHELL_ELEVATION_TEST -ErrorAction SilentlyContinue
    }

    It 'previews without elevation and executes through the relay and its pipe' {
        $preview = Register-JorRun -Tenant '_local' -Action 'tool.demo.admin' -Parameters @{ Name = 'admin.txt' } -Preview
        $preview.Elevated | Should -BeFalse
        $previewRun = Invoke-JorRun -Run $preview
        $previewRun.changes.planned | Should -Be 1
        $execution = Register-JorRun -Tenant '_local' -Action 'tool.demo.admin' -Parameters @{ Name = 'admin.txt' } -PreviewRunId $previewRun.runId
        $execution.Elevated | Should -BeTrue
        $run = Invoke-JorRun -Run $execution
        $run.status | Should -Be 'success' -Because $run.error
        $run.changes.done | Should -Be 1
        Join-Path $box 'admin.txt' | Should -Exist
        @((Get-JorRun -Tenant '_local' -RunId $run.runId -IncludeLog).events.message) | Should -Contain 'Met adminrechten'
    }

    It 'stops the run on cancel: the relay ends the runner' {
        $preview = Invoke-JorRun -Run (Register-JorRun -Tenant '_local' -Action 'tool.demo.slow' -Parameters @{ Name = 'slow.txt' } -Preview)
        $execution = Register-JorRun -Tenant '_local' -Action 'tool.demo.slow' -Parameters @{ Name = 'slow.txt' } -PreviewRunId $preview.runId
        $source = [System.Threading.CancellationTokenSource]::new()
        $source.CancelAfter(3000)
        $run = Invoke-JorRun -Run $execution -CancellationToken $source.Token
        $run.status | Should -Be 'cancelled'
        Start-Sleep -Seconds 9
        Join-Path $box 'slow.txt' | Should -Not -Exist -Because 'de runner hoort gestopt te zijn voordat de wijziging klaar was'
    }

    It 'stops the run at its time limit' {
        $request = @{ Tenant = '_local'; Action = 'tool.demo.slow'; Parameters = @{ Name = 'late.txt' } }
        $child = InModuleScope JorShell.Core -Parameters @{ Request = $request } {
            param($Request)
            Invoke-JorChildProcess -Operation 'Invoke-JorActionCore' -Parameters $Request -Elevated -TimeoutSeconds 5
        }
        $child.TimedOut | Should -BeTrue
        $child.Success | Should -BeFalse
    }

    It 'never sends a sign-in session to an elevated run' {
        { InModuleScope JorShell.Core { Invoke-JorChildProcess -Operation 'Invoke-JorActionCore' -Parameters @{ Tenant = '_local' } -Elevated -UseSession } } |
            Should -Throw '*geen aanmeldsessie*'
    }

    It 'accepts only the started process on the other end of the pipe' {
        InModuleScope JorShell.Core {
            $name = 'JorShell-' + [guid]::NewGuid().ToString('N')
            $server = [System.IO.Pipes.NamedPipeServerStream]::new($name, [System.IO.Pipes.PipeDirection]::InOut, 1, [System.IO.Pipes.PipeTransmissionMode]::Byte, [System.IO.Pipes.PipeOptions]::Asynchronous)
            $client = [System.IO.Pipes.NamedPipeClientStream]::new('.', $name, [System.IO.Pipes.PipeDirection]::InOut)
            try {
                $wait = $server.WaitForConnectionAsync()
                $client.Connect(5000)
                $null = $wait.Wait(5000)
                Test-JorPipeClient -Pipe $server -ProcessId $PID | Should -BeTrue
                Test-JorPipeClient -Pipe $server -ProcessId ($PID + 1) | Should -BeFalse
            }
            finally {
                $client.Dispose()
                $server.Dispose()
            }
        }
    }

    It 'refuses the execution in a console without admin rights, with a clear message' -Skip:$isAdmin {
        Remove-Item Env:\JORSHELL_ELEVATION_TEST -ErrorAction SilentlyContinue
        $run = Invoke-JorAction -Tenant '_local' -Action 'tool.demo.admin' -Parameters @{ Name = 'console.txt' } -Confirm:$false -ErrorAction SilentlyContinue
        $run.status | Should -Be 'failed'
        $run.error | Should -Match 'adminrechten nodig'
        Join-Path $box 'console.txt' | Should -Not -Exist
    }
}
