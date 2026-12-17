[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# Tools on this computer (pseudo tenant '_local'): the feature flag, kinds kept apart, the
# destination guard, the script check, preview and execution, audit and cleanup.
BeforeAll {
    . (Join-Path $PSScriptRoot 'support' 'JorTestServer.ps1')
    $environment = Initialize-JorTestEnvironment -Path (Join-Path $TestDrive 'env') -Seed
    $saved = @{}
    foreach ($name in 'JORSHELL_CONFIG_PATH', 'JORSHELL_DATA_PATH', 'JORSHELL_ACTIONS_PATH') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
    $env:JORSHELL_CONFIG_PATH = $environment.ConfigPath
    $env:JORSHELL_DATA_PATH = $environment.DataPath
    $env:JORSHELL_ACTIONS_PATH = $environment.ActionsPath
    Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force
    $settingsFile = Join-Path $environment.ConfigPath 'jorshell.json'

    function Write-ToolboxSetting([bool]$On) {
        ConvertTo-Json -InputObject @{ features = @{ toolbox = $On } } | Set-Content -LiteralPath $settingsFile
    }
    function Add-Tool([string]$Id, [hashtable]$Manifest, [string]$Script) {
        $folder = New-Item -ItemType Directory -Path (Join-Path $environment.ActionsPath $Id) -Force
        $definition = [ordered]@{ id = $Id; name = "Tool $Id"; description = 'Test'; product = 'Toolbox'; category = 'Netwerk'; risk = 'read'; kind = 'tool'; target = @('local') }
        foreach ($key in $Manifest.Keys) { $definition[$key] = $Manifest[$key] }
        ConvertTo-Json -InputObject $definition -Depth 6 | Set-Content -LiteralPath (Join-Path $folder 'action.json')
        Set-Content -LiteralPath (Join-Path $folder 'action.ps1') -Value $Script
    }

    Add-Tool 'tool.demo.marker' @{ risk = 'change'; supportsWhatIf = $true; parameters = @(@{ name = 'Name'; type = 'string'; required = $true }) } @"
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)]`$JorContext, [Parameter(Mandatory)][string]`$Name)
`$change = Invoke-JorChange -JorContext `$JorContext -Cmdlet `$PSCmdlet -Target `$Name -Operation 'Markering maken' -PassThru -ScriptBlock {
    Set-Content -LiteralPath (Join-Path '$($environment.Box)' `$Name) -Value 'x'
}
[pscustomobject]@{ Name = `$Name; Result = `$change.Label }
"@
    Add-Tool 'tool.demo.elsewhere' @{ target = @('network'); network = @{ destinations = @('outlook.office365.com') }; parameters = @(@{ name = 'Target'; type = 'host'; required = $true }) } @'
[CmdletBinding()]
param([Parameter(Mandatory)]$JorContext, [Parameter(Mandatory)][string]$Target)
Assert-JorToolDestination -JorContext $JorContext -Destination 'outlook.office365.com'
Assert-JorToolDestination -JorContext $JorContext -Destination $Target
'@
    Add-Tool 'tool.bad.download' @{ target = @('network'); network = @{ destinations = 'target' } } @'
[CmdletBinding()]
param([Parameter(Mandatory)]$JorContext)
Invoke-WebRequest -Uri 'https://example.com' | Out-Null
$client = [System.Net.WebClient]::new()
'@
}

AfterAll {
    foreach ($entry in $saved.GetEnumerator()) { [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value) }
}

Describe 'Tools on this computer' {
    BeforeEach {
        Write-ToolboxSetting $true
    }

    It 'refuses tool runs while the Toolbox is off, in the console and the API' {
        Write-ToolboxSetting $false
        { Invoke-JorAction -Tenant '_local' -Action 'tool.demo.reach' -Parameters @{ Target = 'contoso.nl' } } | Should -Throw '*Toolbox staat uit*'
        foreach ($name in 'ToolList', 'ToolRunList') {
            $result = Invoke-JorApiHandler -Name $name
            $result.StatusCode | Should -Be 404
            $result.Body.code | Should -Be 'feature-off'
        }
    }

    It 'runs a tool and keeps its checks, record and audit under _local' {
        $run = Invoke-JorAction -Tenant '_local' -Action 'tool.demo.reach' -Parameters @{ Target = 'Mail.Contoso.nl' }
        $run.status | Should -Be 'success'
        $run.tenant | Should -Be '_local'
        $run.tenantName | Should -Be 'Deze computer'
        Join-Path $environment.DataPath '_local' 'runs' $run.runId 'run.json' | Should -Exist
        $result = Get-Content (Join-Path $environment.DataPath '_local' 'runs' $run.runId 'result.json') -Raw | ConvertFrom-Json
        $result.checks[0].target | Should -Be 'mail.contoso.nl'
        $result.checks[0].evidence.host | Should -Be 'mail.contoso.nl'
        $result.rows[0].Status | Should -Be 'Pass'
        (Get-JorAuditEntry -Tenant '_local' -Last 1).action | Should -Be 'tool.demo.reach'
    }

    It 'keeps tools and actions apart' {
        { Invoke-JorAction -Tenant 'contoso-test' -Action 'tool.demo.reach' -Parameters @{ Target = 'contoso.nl' } } | Should -Throw '*bestaat niet*'
        { Invoke-JorAction -Tenant '_local' -Action 'test.demo.rows' } | Should -Throw '*bestaat niet*'
        @(Get-JorAction).id | Should -Not -Contain 'tool.demo.reach'
        (Invoke-JorApiHandler -Name ToolList).Body.tools.id | Should -Contain 'tool.demo.reach'
        # A broken tool never shows up among the M365 actions, also not as a problem.
        @((Invoke-JorApiHandler -Name ActionList).Body.errors.id) | Should -Not -Contain 'tool.bad.download'
        @((Invoke-JorApiHandler -Name ToolList).Body.errors.id) | Should -Contain 'tool.bad.download'
        (Invoke-JorApiHandler -Name RunList -Id '_local').StatusCode | Should -Be 400
    }

    It 'lets a tool connect only to the destinations of its manifest' {
        $run = Invoke-JorAction -Tenant '_local' -Action 'tool.demo.elsewhere' -Parameters @{ Target = 'contoso.nl' } -ErrorAction SilentlyContinue
        $run.status | Should -Be 'failed'
        $run.error | Should -Match "geen verbinding maken met 'contoso.nl'"
    }

    It 'refuses a tool script that downloads or starts processes itself' {
        $tool = Get-JorAction -Kind tool -IncludeInvalid -WarningAction SilentlyContinue | Where-Object id -EQ 'tool.bad.download'
        $tool.Valid | Should -BeFalse
        $tool.Problems -join ' ' | Should -Match 'Invoke-WebRequest'
        $tool.Problems -join ' ' | Should -Match 'System.Net.WebClient'
    }

    It 'plans a change in a preview and executes only that change' {
        $preview = Invoke-JorRun -Run (Register-JorRun -Tenant '_local' -Action 'tool.demo.marker' -Parameters @{ Name = 'm1.txt' } -Preview)
        $preview.status | Should -Be 'success'
        $preview.changes.planned | Should -Be 1
        Join-Path $environment.Box 'm1.txt' | Should -Not -Exist
        $execution = Invoke-JorRun -Run (Register-JorRun -Tenant '_local' -Action 'tool.demo.marker' -Parameters @{ Name = 'm1.txt' } -PreviewRunId $preview.runId)
        $execution.status | Should -Be 'success'
        $execution.changes.done | Should -Be 1
        Join-Path $environment.Box 'm1.txt' | Should -Exist
    }

    It 'cleans up old tool runs like the runs of a tenant' {
        $run = Invoke-JorAction -Tenant '_local' -Action 'tool.demo.reach' -Parameters @{ Target = 'contoso.nl' }
        $folder = Join-Path $environment.DataPath '_local' 'runs' $run.runId
        (Get-Item $folder).LastWriteTime = (Get-Date).AddDays(-400)
        $file = Join-Path $folder 'run.json'
        $json = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $json['startedAt'] = (Get-Date).ToUniversalTime().AddDays(-400).ToString('o')
        $json['finishedAt'] = $json['startedAt']
        ConvertTo-Json $json -Depth 10 | Set-Content $file
        $removed = @(Clear-JorRunHistory -RunDays 90 -Confirm:$false)
        $removed.Name | Should -Contain $run.runId
        $folder | Should -Not -Exist
    }
}
