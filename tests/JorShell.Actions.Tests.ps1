[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CONFIG_PATH = Join-Path $TestDrive 'config'
    $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'data'
    $env:JORSHELL_ACTIONS_PATH = Join-Path $TestDrive 'actions'
    # Behave like a run process: no test may ever open a browser sign-in.
    $env:JORSHELL_CHILD = '1'
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force

    function Add-TestAction {
        param(
            [string]$Id,
            [hashtable]$Manifest = @{},
            [string]$Script,
            [string]$Root = $env:JORSHELL_ACTIONS_PATH
        )
        $folder = Join-Path $Root $Id
        $null = New-Item -ItemType Directory -Path $folder -Force
        $definition = [ordered]@{
            id = $Id; name = "Test $Id"; description = 'Test'; product = 'Entra ID'; category = 'Test'
            risk = 'read'; supportsWhatIf = $false; services = @(); parameters = @()
        }
        foreach ($key in $Manifest.Keys) { $definition[$key] = $Manifest[$key] }
        ConvertTo-Json -InputObject $definition -Depth 10 | Set-Content -LiteralPath (Join-Path $folder 'action.json')
        if (-not $Script) {
            $Script = "[CmdletBinding()]`nparam([Parameter(Mandatory)]`$JorContext)`n'ok'"
        }
        Set-Content -LiteralPath (Join-Path $folder 'action.ps1') -Value $Script
    }

    Add-TestAction -Id 'test.demo.rows' -Manifest @{
        name       = 'Demo'
        parameters = @(
            @{ name = 'Count'; type = 'int'; label = 'Aantal'; default = 3; min = 0; max = 1000 }
            @{ name = 'Fail'; type = 'bool'; label = 'Faal'; default = $false }
            @{ name = 'SleepSeconds'; type = 'int'; label = 'Wacht'; default = 0; min = 0; max = 60 }
        )
        output     = @{ type = 'table'; defaultColumns = @('Name', 'Number') }
    } -Script @'
[CmdletBinding()]
param([Parameter(Mandatory)][PSTypeName('JorShell.Context')]$JorContext, [int]$Count = 3, [bool]$Fail = $false, [int]$SleepSeconds = 0)
Write-JorLog -Message "Maak $Count rijen"
if ($Fail) { throw 'Bewust mislukt' }
if ($SleepSeconds) { Write-JorLog -Level Warn -Message 'Even wachten'; Start-Sleep -Seconds $SleepSeconds }
for ($i = 1; $i -le $Count; $i++) {
    [pscustomobject]@{ Formula = '=1+1'; Name = "Rij $i"; Number = $i; When = [datetime]::new(2026, 1, 2, 3, 4, 5, [DateTimeKind]::Utc); Tags = @('a', 'b'); Quote = 'a"b' }
}
'@
    Add-TestAction -Id 'test.demo.isolated' -Script @'
[CmdletBinding()]
param([Parameter(Mandatory)]$JorContext)
Write-JorLog -Message 'Log uit een actie'
[pscustomobject]@{
    SeesPrivate = [bool](Get-Command -Name 'New-JorRunId' -ErrorAction SilentlyContinue)
    SeesPublic  = [bool](Get-Command -Name 'Invoke-JorGraph' -ErrorAction SilentlyContinue)
    Tenant      = $JorContext.Tenant.tenantId
}
'@
    Add-TestAction -Id 'test.demo.change' -Manifest @{ risk = 'change'; supportsWhatIf = $true } -Script @'
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)]$JorContext)
'@
    Add-TestAction -Id 'test.demo.graph' -Manifest @{ services = @('Graph') }
    # A workflow (phase 6): shows a value once, publishes a file and fails in step 2.
    Add-TestAction -Id 'test.demo.workflow' -Manifest @{
        product    = 'Workflows'
        parameters = @(@{ name = 'Box'; type = 'string'; label = 'Map'; required = $true }, @{ name = 'Fail'; type = 'bool'; label = 'Faal'; default = $true })
        output     = @{ type = 'table'; defaultColumns = @('Stap', 'Onderdeel', 'Status', 'Details') }
    } -Script @'
[CmdletBinding()]
param([Parameter(Mandatory)]$JorContext, [Parameter(Mandatory)][string]$Box, [bool]$Fail = $true)
$workflow = New-JorWorkflow -JorContext $JorContext -Name 'Test' -Subject 'jan@contoso.example'
Invoke-JorWorkflowStep -Workflow $workflow -Name 'Eerste' -ScriptBlock {
    Write-JorSecret -Target 'jan@contoso.example' -Name 'Tijdelijk wachtwoord' -Value 'Geheim-Wachtwoord-123'
    $report = Join-Path $Box 'rapport.html'
    Set-Content -LiteralPath $report -Value '<p>rapport</p>'
    Publish-JorRunFile -Path $report -Name 'rapport van jan.html'
    @{ Status = 'Done'; Detail = 'klaar' }
}
Invoke-JorWorkflowStep -Workflow $workflow -Name 'Tweede' -ScriptBlock { if ($Fail) { throw 'Bewust mislukt' } }
Invoke-JorWorkflowStep -Workflow $workflow -Name 'Derde' -ScriptBlock { 'derde gedaan' }
Complete-JorWorkflow -Workflow $workflow
'@

    $null = Add-JorTenant -InputObject @{
        id = 'contoso-test'; displayName = 'Contoso'; tenantId = '11111111-2222-3333-4444-555555555555'; primaryDomain = 'contoso.example'; accentColor = '#3b82f6'
    } -Confirm:$false
}

AfterAll {
    Remove-Item Env:\JORSHELL_CONFIG_PATH, Env:\JORSHELL_DATA_PATH, Env:\JORSHELL_ACTIONS_PATH, Env:\JORSHELL_CHILD -ErrorAction SilentlyContinue
}

Describe 'Action manifests' {
    BeforeAll {
        $loaderRoot = Join-Path $TestDrive 'loader'
        Add-TestAction -Root $loaderRoot -Id 'good.users.list' -Manifest @{
            parameters = @(
                @{ name = 'Kind'; type = 'choice'; label = 'Soort'; choices = @('A', @{ value = 'B'; label = 'Bee' }); default = 'A' }
                @{ name = 'Days'; type = 'int'; label = 'Dagen'; min = 1; max = 10; help = 'Uitleg' }
            )
            graphScopes = @('User.Read.All', 'User.ReadWrite.All')
            _comment    = 'Velden met _ worden genegeerd.'
        } -Script "[CmdletBinding()]`nparam([Parameter(Mandatory)]`$JorContext, [string]`$Kind, [int]`$Days)"
        Add-TestAction -Root $loaderRoot -Id 'bad.folder.name' -Manifest @{ id = 'other.id.name' }
        Add-TestAction -Root $loaderRoot -Id 'bad.unknown.key' -Manifest @{ colour = 'red' }
        Add-TestAction -Root $loaderRoot -Id 'good.with.icon' -Manifest @{ icon = 'key' }
        Add-TestAction -Root $loaderRoot -Id 'bad.icon.name' -Manifest @{ icon = 'Key Icon!' }
        Add-TestAction -Root $loaderRoot -Id 'bad.change.nowhatif' -Manifest @{ risk = 'change' } -Script "[CmdletBinding(SupportsShouldProcess)]`nparam([Parameter(Mandatory)]`$JorContext)"
        Add-TestAction -Root $loaderRoot -Id 'bad.change.noshould' -Manifest @{ risk = 'change'; supportsWhatIf = $true }
        Add-TestAction -Root $loaderRoot -Id 'bad.no.context' -Script "[CmdletBinding()]`nparam()"
        Add-TestAction -Root $loaderRoot -Id 'bad.missing.param' -Manifest @{ parameters = @(@{ name = 'Days'; type = 'int'; label = 'Dagen' }) }
        Add-TestAction -Root $loaderRoot -Id 'good.groups.pick' -Manifest @{
            parameters = @(
                @{ name = 'Group'; type = 'group-picker'; label = 'Groep'; filter = 'members-editable' }
                @{ name = 'Users'; type = 'user-list'; label = 'Gebruikers' }
            )
        } -Script "[CmdletBinding()]`nparam([Parameter(Mandatory)]`$JorContext, [string]`$Group, [string]`$Users)"
        Add-TestAction -Root $loaderRoot -Id 'bad.filter.type' -Manifest @{ parameters = @(@{ name = 'Name'; type = 'string'; filter = 'members-editable' }) } -Script "[CmdletBinding()]`nparam([Parameter(Mandatory)]`$JorContext, [string]`$Name)"
        Add-TestAction -Root $loaderRoot -Id 'bad.filter.value' -Manifest @{ parameters = @(@{ name = 'Group'; type = 'group-picker'; filter = 'alles' }) } -Script "[CmdletBinding()]`nparam([Parameter(Mandatory)]`$JorContext, [string]`$Group)"
        Add-TestAction -Root $loaderRoot -Id 'good.optional.exchange' -Manifest @{ services = @('Graph'); optionalServices = @('Exchange') }
        Add-TestAction -Root $loaderRoot -Id 'bad.optional.teams' -Manifest @{ services = @('Graph'); optionalServices = @('Teams') }
        Add-TestAction -Root $loaderRoot -Id 'bad.optional.twice' -Manifest @{ services = @('Graph', 'Exchange'); optionalServices = @('Exchange') }
        Add-TestAction -Root $loaderRoot -Id 'bad.optional.change' -Manifest @{ risk = 'change'; supportsWhatIf = $true; services = @('Graph'); optionalServices = @('Exchange') } -Script "[CmdletBinding(SupportsShouldProcess)]`nparam([Parameter(Mandatory)]`$JorContext)"
        $null = New-Item -ItemType Directory -Path (Join-Path $loaderRoot '_template') -Force
        $savedPath = $env:JORSHELL_ACTIONS_PATH
        $env:JORSHELL_ACTIONS_PATH = $loaderRoot
        $loaded = @(Get-JorAction -IncludeInvalid -WarningAction SilentlyContinue)
        $byId = @{}
        foreach ($item in $loaded) { $byId[$item.id] = $item }
    }

    AfterAll {
        $env:JORSHELL_ACTIONS_PATH = $savedPath
    }

    It 'loads a valid action with normalized fields' {
        $action = $byId['good.users.list']
        $action.Valid | Should -BeTrue
        $action.timeoutMinutes | Should -Be 30
        $action.parameters[0].choices[0].value | Should -Be 'A'
        $action.parameters[0].choices[0].label | Should -Be 'A'
        $action.parameters[0].choices[1].label | Should -Be 'Bee'
        $action.parameters[1].required | Should -BeFalse
        $action.parameters[1].help | Should -Be 'Uitleg'
        $action.ScriptPath | Should -Exist
    }

    It 'warns when a read action asks for a Graph permission outside the Reader role' {
        $byId['good.users.list'].Warnings -join ' ' | Should -Match 'User.ReadWrite.All'
    }

    It 'loads pickers with their filter, and keeps a user list line by line' {
        $action = $byId['good.groups.pick']
        $action.Valid | Should -BeTrue
        $action.parameters[0].filter | Should -Be 'members-editable'
        $action.parameters[1].type | Should -Be 'user-list'
        $result = InModuleScope JorShell.Core -Parameters @{ A = $action } {
            param($A)
            ConvertTo-JorActionParameterSet -Action $A -InputObject @{ Group = '  g1  '; Users = "a@contoso.example`n  b@contoso.example  `n" }
        }
        $result.Problems.Count | Should -Be 0
        $result.Values['Group'] | Should -Be 'g1'
        $result.Values['Users'] | Should -Be "a@contoso.example`n  b@contoso.example  `n"
    }

    It 'takes an optional icon name for the start screen' {
        $byId['good.with.icon'].Valid | Should -BeTrue
        $byId['good.with.icon'].icon | Should -Be 'key'
        $byId['good.users.list'].icon | Should -BeNullOrEmpty
        $byId['bad.icon.name'].Valid | Should -BeFalse
        $byId['bad.icon.name'].Problems -join ' ' | Should -Match "'icon'"
    }

    It 'keeps optional services apart from the required ones' {
        $byId['good.optional.exchange'].Valid | Should -BeTrue
        $byId['good.optional.exchange'].services | Should -Be @('Graph')
        $byId['good.optional.exchange'].optionalServices | Should -Be @('Exchange')
        $byId['good.users.list'].optionalServices | Should -BeNullOrEmpty
    }

    It 'skips folders that start with an underscore' {
        $byId.ContainsKey('_template') | Should -BeFalse
    }

    It 'rejects <Id>' -ForEach @(
        @{ Id = 'bad.folder.name'; Pattern = 'mapnaam' }
        @{ Id = 'bad.unknown.key'; Pattern = "Onbekend veld 'colour'" }
        @{ Id = 'bad.change.nowhatif'; Pattern = 'supportsWhatIf' }
        @{ Id = 'bad.change.noshould'; Pattern = 'SupportsShouldProcess' }
        @{ Id = 'bad.no.context'; Pattern = 'JorContext' }
        @{ Id = 'bad.missing.param'; Pattern = '-Days' }
        @{ Id = 'bad.filter.type'; Pattern = "'filter' hoort alleen bij type 'group-picker'" }
        @{ Id = 'bad.filter.value'; Pattern = "'filter' moet een van deze zijn: members-editable" }
        @{ Id = 'bad.optional.teams'; Pattern = "'optionalServices' mag alleen bevatten: Exchange" }
        @{ Id = 'bad.optional.twice'; Pattern = "'Exchange' staat al in 'services'" }
        @{ Id = 'bad.optional.change'; Pattern = "'optionalServices' kan alleen bij een leesactie" }
    ) {
        $action = $loaded | Where-Object { $_.Path -like "*$Id*" } | Select-Object -First 1
        $action.Valid | Should -BeFalse
        $action.Problems -join ' ' | Should -Match $Pattern
    }

    It 'skips invalid actions with a warning by default' {
        $valid = @(Get-JorAction -WarningVariable warnings -WarningAction SilentlyContinue)
        @($valid.id | Sort-Object) | Should -Be @('good.groups.pick', 'good.optional.exchange', 'good.users.list', 'good.with.icon')
        $warnings.Count | Should -BeGreaterThan 0
    }

    It 'loads the actions that ship with JorShell' {
        $env:JORSHELL_ACTIONS_PATH = Join-Path $repoRoot 'actions'
        try {
            $shipped = @(Get-JorAction -IncludeInvalid)
        }
        finally {
            $env:JORSHELL_ACTIONS_PATH = $loaderRoot
        }
        $shipped | Where-Object { -not $_.Valid } | ForEach-Object { "$($_.id): $($_.Problems -join ' ')" } | Should -BeNullOrEmpty
        $shipped.id | Should -Contain 'entra.users.list'
        $shipped.id | Should -Contain 'entra.groups.list'
        $shipped.id | Should -Contain 'entra.licenses.summary'
        $assessment = $shipped | Where-Object id -EQ 'assessment.tenant.run'
        $assessment.assessment | Should -BeTrue
        $assessment.optionalServices | Should -Be @('Exchange')
        $shipped.id | Should -Contain 'exo.mailboxes.list'
        $shipped.id | Should -Contain 'intune.devices.list'
        ($shipped | Where-Object id -EQ 'entra.groups.members.add').risk | Should -Be 'change'
        ($shipped | Where-Object id -EQ 'entra.users.delete').risk | Should -Be 'destructive'
        $shipped | Where-Object risk -NE 'read' | ForEach-Object { $_.supportsWhatIf | Should -BeTrue }
        $shipped | ForEach-Object { $_.Warnings | Should -BeNullOrEmpty }
    }
}

# Manifest v2 (docs/adr/0004-manifest-v2.md): target, kind, network and elevation.
Describe 'Manifest v2' {
    BeforeAll {
        $v2Root = Join-Path $TestDrive 'actions-v2'
        $tool = @{ product = 'Toolbox'; category = 'Netwerk'; kind = 'tool' }
        $toolWith = { param([hashtable]$Extra) $merged = $tool.Clone(); foreach ($key in $Extra.Keys) { $merged[$key] = $Extra[$key] }; $merged }
        $changing = "[CmdletBinding(SupportsShouldProcess)]`nparam([Parameter(Mandatory)]`$JorContext)"
        Add-TestAction -Root $v2Root -Id 'v1.plain.read'
        Add-TestAction -Root $v2Root -Id 'tool.dns.lookup' -Manifest (& $toolWith @{ target = @('network'); network = @{ destinations = 'target' }; output = @{ type = 'checks' } })
        Add-TestAction -Root $v2Root -Id 'tool.ip.calc' -Manifest (& $toolWith @{ category = 'Hulpmiddelen'; target = @('local') })
        Add-TestAction -Root $v2Root -Id 'tool.one.dest' -Manifest (& $toolWith @{ target = @('network'); network = @{ destinations = @('outlook.office365.com') } })
        Add-TestAction -Root $v2Root -Id 'tool.m365.reach' -Manifest (& $toolWith @{ target = @('local', 'network'); network = @{ destinations = @('outlook.office365.com', 'login.microsoftonline.com') } })
        Add-TestAction -Root $v2Root -Id 'tool.net.reset' -Manifest (& $toolWith @{ target = @('local'); elevation = 'required'; risk = 'change'; supportsWhatIf = $true }) -Script $changing
        Add-TestAction -Root $v2Root -Id 'check.mailbox.size' -Manifest @{ kind = 'check'; services = @('Exchange') }
        Add-TestAction -Root $v2Root -Id 'bad.tool.tenant' -Manifest (& $toolWith @{ target = @('tenant', 'local') })
        Add-TestAction -Root $v2Root -Id 'bad.tool.services' -Manifest (& $toolWith @{ target = @('local'); services = @('Graph') })
        Add-TestAction -Root $v2Root -Id 'bad.tool.product' -Manifest @{ kind = 'tool'; target = @('local') }
        Add-TestAction -Root $v2Root -Id 'bad.tool.category' -Manifest (& $toolWith @{ category = 'Overig'; target = @('local') })
        Add-TestAction -Root $v2Root -Id 'bad.action.toolbox' -Manifest @{ product = 'Toolbox'; category = 'Netwerk' }
        Add-TestAction -Root $v2Root -Id 'bad.tool.nodest' -Manifest (& $toolWith @{ target = @('network') })
        Add-TestAction -Root $v2Root -Id 'bad.tool.dest' -Manifest (& $toolWith @{ target = @('network'); network = @{ destinations = @('Evil.example; calc') } })
        Add-TestAction -Root $v2Root -Id 'bad.target.value' -Manifest @{ target = @('cloud') }
        Add-TestAction -Root $v2Root -Id 'bad.kind.value' -Manifest @{ kind = 'plugin' }
        Add-TestAction -Root $v2Root -Id 'bad.elevation.network' -Manifest (& $toolWith @{ target = @('network'); network = @{ destinations = 'target' }; elevation = 'required'; risk = 'change'; supportsWhatIf = $true }) -Script $changing
        Add-TestAction -Root $v2Root -Id 'bad.elevation.read' -Manifest (& $toolWith @{ target = @('local'); elevation = 'required' })
        Add-TestAction -Root $v2Root -Id 'bad.output.type' -Manifest @{ output = @{ type = 'chart' } }
        $savedPath = $env:JORSHELL_ACTIONS_PATH
        $env:JORSHELL_ACTIONS_PATH = $v2Root
        $all = @(Get-JorAction -Kind all -IncludeInvalid -WarningAction SilentlyContinue)
        $byId = @{}
        foreach ($item in $all) { $byId[$item.id] = $item }
    }

    AfterAll {
        $env:JORSHELL_ACTIONS_PATH = $savedPath
    }

    It 'gives a manifest without v2 fields version 1 and the behaviour of before' {
        $action = $byId['v1.plain.read']
        $action.manifestVersion | Should -Be 1
        $action.target | Should -Be @('tenant')
        $action.kind | Should -Be 'action'
        $action.network | Should -BeNullOrEmpty
        $action.elevation | Should -Be 'none'
    }

    It 'loads tools for local and network targets, with their destinations' {
        $byId['tool.dns.lookup'].manifestVersion | Should -Be 2
        $byId['tool.dns.lookup'].network.destinations | Should -Be 'target'
        $byId['tool.dns.lookup'].output.type | Should -Be 'checks'
        $byId['tool.m365.reach'].network.destinations | Should -Be @('outlook.office365.com', 'login.microsoftonline.com')
        $byId['tool.one.dest'].network.destinations | Should -Be @('outlook.office365.com')
        $byId['tool.net.reset'].elevation | Should -Be 'required'
        $byId['check.mailbox.size'].kind | Should -Be 'check'
        foreach ($id in 'tool.dns.lookup', 'tool.ip.calc', 'tool.m365.reach', 'tool.net.reset', 'check.mailbox.size') {
            $byId[$id].Valid | Should -BeTrue -Because ($byId[$id].Problems -join ' ')
        }
    }

    It 'rejects <Id>' -ForEach @(
        @{ Id = 'bad.tool.tenant'; Pattern = "Een tool werkt zonder tenant" }
        @{ Id = 'bad.tool.services'; Pattern = "'services' en 'graphScopes' leeg" }
        @{ Id = 'bad.tool.product'; Pattern = "'product' Toolbox" }
        @{ Id = 'bad.tool.category'; Pattern = "'category' van een tool" }
        @{ Id = 'bad.action.toolbox'; Pattern = 'Product Toolbox is voor tools' }
        @{ Id = 'bad.tool.nodest'; Pattern = "'network.destinations' verplicht" }
        @{ Id = 'bad.tool.dest'; Pattern = "'network.destinations' moet" }
        @{ Id = 'bad.target.value'; Pattern = "'target' moet een lijst" }
        @{ Id = 'bad.kind.value'; Pattern = "'kind' moet een van deze" }
        @{ Id = 'bad.elevation.network'; Pattern = "als enige target 'local'" }
        @{ Id = 'bad.elevation.read'; Pattern = "'risk' is dan 'change'" }
        @{ Id = 'bad.output.type'; Pattern = "'output.type' moet 'table' of 'checks'" }
    ) {
        $byId[$Id].Valid | Should -BeFalse
        $byId[$Id].Problems -join ' ' | Should -Match ([regex]::Escape($Pattern))
    }

    It 'lists only actions by default, and tools or checks on request' {
        @(Get-JorAction -WarningAction SilentlyContinue).id | Should -Be @('v1.plain.read')
        @(Get-JorAction -Kind tool -WarningAction SilentlyContinue).id | Sort-Object | Should -Be @('tool.dns.lookup', 'tool.ip.calc', 'tool.m365.reach', 'tool.net.reset', 'tool.one.dest')
        @(Get-JorAction -Kind check -WarningAction SilentlyContinue).id | Should -Be @('check.mailbox.size')
        { Get-JorAction -Id 'tool.ip.calc' } | Should -Throw '*bestaat niet*'
    }
}

Describe 'Action parameters' {
    It 'applies defaults and converts text to the declared types' {
        InModuleScope JorShell.Core {
            $action = Get-JorAction -Id 'test.demo.rows'
            $result = ConvertTo-JorActionParameterSet -Action $action -InputObject @{ Count = '5'; Fail = 'false' }
            $result.Problems.Count | Should -Be 0
            $result.Values['Count'] | Should -Be 5
            $result.Values['Count'] | Should -BeOfType [int]
            $result.Values['Fail'] | Should -BeFalse
            $result.Values['SleepSeconds'] | Should -Be 0
        }
    }

    It 'reports unknown, invalid and out-of-range values per field' {
        InModuleScope JorShell.Core {
            $action = Get-JorAction -Id 'test.demo.rows'
            $result = ConvertTo-JorActionParameterSet -Action $action -InputObject ([pscustomobject]@{ Count = 5000; Fail = 'misschien'; Bogus = 1 })
            $result.Problems.field | Should -Contain 'Count'
            $result.Problems.field | Should -Contain 'Fail'
            $result.Problems.field | Should -Contain 'Bogus'
        }
    }
}

Describe 'Result table' {
    It 'puts the default columns first and gives every row every column' {
        InModuleScope JorShell.Core {
            $table = ConvertTo-JorRunTable -InputObject @(
                [pscustomobject]@{ B = 1; A = 'x' }
                [pscustomobject]@{ C = $true; A = 'y' }
            ) -DefaultColumns @('A', 'Missing')
            $table.columns | Should -Be @('A', 'Missing', 'B', 'C')
            $table.rowCount | Should -Be 2
            $table.rows[1].Contains('B') | Should -BeTrue
            $table.rows[1]['B'] | Should -BeNullOrEmpty
            $table.rows[1]['C'] | Should -BeTrue
        }
    }

    It 'turns dates, lists and objects into plain values' {
        InModuleScope JorShell.Core {
            $row = [pscustomobject]@{
                When    = [datetime]::new(2026, 3, 4, 5, 6, 7, [DateTimeKind]::Utc)
                Offset  = [datetimeoffset]::new(2026, 3, 4, 7, 6, 7, [timespan]::FromHours(2))
                Tags    = @('a', 'b')
                Nested  = [pscustomobject]@{ x = 1 }
                Id      = [guid]'11111111-2222-3333-4444-555555555555'
                Kind    = [System.DayOfWeek]::Monday
                Decimal = 1.5
            }
            $cells = (ConvertTo-JorRunTable -InputObject @($row)).rows[0]
            $cells['When'] | Should -Be '2026-03-04T05:06:07Z'
            $cells['Offset'] | Should -Be '2026-03-04T05:06:07Z'
            $cells['Tags'] | Should -Be 'a, b'
            $cells['Nested'] | Should -Be '{"x":1}'
            $cells['Id'] | Should -Be '11111111-2222-3333-4444-555555555555'
            $cells['Kind'] | Should -Be 'Monday'
            $cells['Decimal'] | Should -Be 1.5
        }
    }

    It 'gives simple values a Value column and cuts off very large results' {
        InModuleScope JorShell.Core {
            $saved = $script:JorMaxRows
            $script:JorMaxRows = 3
            try {
                $table = ConvertTo-JorRunTable -InputObject @(1..5)
            }
            finally {
                $script:JorMaxRows = $saved
            }
            $table.columns | Should -Be @('Value')
            $table.rowCount | Should -Be 3
            $table.truncated | Should -BeTrue
        }
    }
}

Describe 'Invoke-JorAction (console)' {
    It 'runs an action and stores the run, its log, its result and one audit record' {
        $run = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.rows' -Parameters @{ Count = 4 }
        $run.status | Should -Be 'success'
        $run.source | Should -Be 'console'
        $run.rowCount | Should -Be 4
        $run.columns[0..1] | Should -Be @('Name', 'Number')
        @($run.Rows).Count | Should -Be 4
        $run.Rows[0].When | Should -Be '2026-01-02T03:04:05Z'

        $folder = Get-JorTenantDataPath -Tenant 'contoso-test' -ChildPath "runs/$($run.runId)"
        Join-Path $folder 'run.json' | Should -Exist
        Join-Path $folder 'result.json' | Should -Exist
        Get-Content -LiteralPath (Join-Path $folder 'events.jsonl') -Raw | Should -Match 'Maak 4 rijen'
        @(Get-ChildItem -LiteralPath (Get-JorConfig).ActiveRunsPath -Filter '*.json' -ErrorAction SilentlyContinue).Count | Should -Be 0

        $audit = @(Get-JorAuditEntry | Where-Object runId -EQ $run.runId)
        $audit.Count | Should -Be 1
        $audit[0].result | Should -Be 'Success'
        $audit[0].action | Should -Be 'test.demo.rows'
    }

    It 'runs the action script outside the module (no private functions, own script scope)' {
        $run = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.isolated'
        $run.status | Should -Be 'success'
        $run.Rows[0].SeesPrivate | Should -BeFalse
        $run.Rows[0].SeesPublic | Should -BeTrue
        $run.Rows[0].Tenant | Should -Be '11111111-2222-3333-4444-555555555555'
        (Get-JorRun -Tenant 'contoso-test' -RunId $run.runId -IncludeLog).events.message | Should -Contain 'Log uit een actie'
    }

    It 'reports a failing action as an error and a failed run' {
        $run = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.rows' -Parameters @{ Fail = $true } -ErrorAction SilentlyContinue -ErrorVariable failure
        $failure | Should -Not -BeNullOrEmpty
        $run.status | Should -Be 'failed'
        $run.error | Should -Match 'Bewust mislukt'
        (Get-JorAuditEntry | Where-Object runId -EQ $run.runId).result | Should -Be 'Failed'
    }

    It 'refuses <Name> before anything runs' -ForEach @(
        @{ Name = 'an unknown tenant'; Tenant = 'missing'; Action = 'test.demo.rows'; Parameters = @{}; Kind = 'NotFound'; Extra = @{} }
        @{ Name = 'an unknown action'; Tenant = 'contoso-test'; Action = 'test.demo.none'; Parameters = @{}; Kind = 'NotFound'; Extra = @{} }
        @{ Name = 'a preview id for a read action'; Tenant = 'contoso-test'; Action = 'test.demo.rows'; Parameters = @{}; Kind = 'Invalid'; Extra = @{ PreviewRunId = '20260101-000000-abcdef' } }
        @{ Name = 'invalid parameters'; Tenant = 'contoso-test'; Action = 'test.demo.rows'; Parameters = @{ Count = 'veel' }; Kind = 'Invalid'; Extra = @{} }
    ) {
        $before = @(Get-JorRun -Tenant 'contoso-test').Count
        $caught = $null
        try { Invoke-JorAction -Tenant $Tenant -Action $Action -Parameters $Parameters @Extra } catch { $caught = $_.Exception }
        $caught | Should -Not -BeNullOrEmpty
        $caught.Data['jorKind'] | Should -Be $Kind
        @(Get-JorRun -Tenant 'contoso-test').Count | Should -Be $before
    }
}

Describe 'Safety flow (phase 4)' {
    BeforeAll {
        # Actions that change files in a folder instead of a tenant: the flow is the same.
        $fileScript = @'
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)]$JorContext, [Parameter(Mandatory)][string]$Names, [Parameter(Mandatory)][string]$Box)
foreach ($name in @($Names -split ',' | Where-Object { $_ })) {
    if (Test-Path -LiteralPath (Join-Path $Box $name)) { [pscustomobject]@{ Name = $name; Result = 'Bestaat al' }; continue }
    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $name -Operation 'Bestand maken' -PassThru -ScriptBlock {
        if ($name -eq 'fout.txt') { throw 'Schijf vol' }
        Set-Content -LiteralPath (Join-Path $Box $name) -Value 'x'
    }
    [pscustomobject]@{ Name = $name; Result = $change.Label }
}
'@
        $fileParameters = @(
            @{ name = 'Names'; type = 'string'; label = 'Namen'; required = $true }
            @{ name = 'Box'; type = 'string'; label = 'Map'; required = $true }
        )
        Add-TestAction -Id 'test.files.add' -Manifest @{ name = 'Bestanden maken'; risk = 'change'; supportsWhatIf = $true; parameters = $fileParameters } -Script $fileScript
        Add-TestAction -Id 'test.files.wipe' -Manifest @{ name = 'Bestanden wissen'; risk = 'destructive'; supportsWhatIf = $true; parameters = $fileParameters } -Script $fileScript
        Add-TestAction -Id 'test.env.token' -Manifest @{ name = 'Token lezen'; risk = 'read'; parameters = @() } -Script @'
param([Parameter(Mandatory)]$JorContext)
Write-JorLog -Message "token=[$env:JORSHELL_SESSION_TOKEN]"
'@
        Add-TestAction -Id 'test.graph.change' -Manifest @{ risk = 'change'; supportsWhatIf = $true; services = @('Graph'); graphScopes = @('GroupMember.ReadWrite.All'); parameters = $fileParameters } -Script $fileScript
        $null = Add-JorTenant -InputObject @{
            id = 'fabrikam-app'; displayName = 'Fabrikam'; tenantId = '22222222-2222-3333-4444-555555555555'; primaryDomain = 'fabrikam.example'; accentColor = '#22c55e'
            authMode = 'app'; apps = @{ reader = @{ appId = '22222222-0000-0000-0000-000000000001'; certThumbprint = ('A' * 40) } }
        } -Confirm:$false

        # A preview of test.files.add for a.txt whose run.json the -Change script block adjusts.
        function Get-TestPreview([string]$Box, [scriptblock]$Change) {
            $id = (Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters @{ Names = 'a.txt'; Box = $Box } -WhatIf).runId
            $file = Join-Path (Get-JorTenantDataPath -Tenant 'contoso-test' -ChildPath "runs/$id") 'run.json'
            $json = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
            & $Change $json
            ConvertTo-Json -InputObject $json -Depth 10 | Set-Content -LiteralPath $file
            $id
        }

        function Add-TestBox {
            $path = Join-Path $TestDrive ('box-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
            (New-Item -ItemType Directory -Path $path).FullName
        }

        function Invoke-TestChange {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Invoke-JorChange calls ShouldProcess on this PSCmdlet.')]
            [CmdletBinding(SupportsShouldProcess)]
            param($Context, [string]$Target, [scriptblock]$Do = {})
            Invoke-JorChange -JorContext $Context -Cmdlet $PSCmdlet -Target $Target -Operation 'Testen' -ScriptBlock $Do -PassThru
        }

        function Get-TestContext {
            param([string]$Role = 'Operator')
            InModuleScope JorShell.Core -Parameters @{ Role = $Role } {
                param($Role)
                New-JorContextObject -TenantProfile (Get-JorTenant -Id 'contoso-test') -Role $Role -AuthMode None
            }
        }
    }

    It 'plans the changes in a WhatIf preview without changing anything' {
        $box = Add-TestBox
        $preview = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters @{ Names = 'a.txt,b.txt'; Box = $box } -WhatIf
        $preview.status | Should -Be 'success'
        $preview.whatIf | Should -BeTrue
        $preview.changes.planned | Should -Be 2
        $preview.ChangeList.status | Should -Be @('planned', 'planned')
        $preview.Rows.Result | Should -Be @('Gepland', 'Gepland')
        @(Get-ChildItem -LiteralPath $box).Count | Should -Be 0

        $audit = @(Get-JorAuditEntry | Where-Object runId -EQ $preview.runId)
        $audit.Count | Should -Be 1
        $audit[0].kind | Should -Be 'Preview'
        $audit[0].whatIf | Should -BeTrue
        $audit[0].risk | Should -Be 'change'
        $audit[0].detail | Should -Match '2 wijziging\(en\) gepland'
    }

    It 'executes only the changes of the preview, and only once' {
        $box = Add-TestBox
        $parameters = @{ Names = 'a.txt,b.txt'; Box = $box }
        $preview = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters $parameters -WhatIf
        Set-Content -LiteralPath (Join-Path $box 'b.txt') -Value 'met de hand'

        $run = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters $parameters -PreviewRunId $preview.runId -Confirm:$false
        $run.status | Should -Be 'success'
        $run.whatIf | Should -BeFalse
        $run.previewRunId | Should -Be $preview.runId
        $run.changes.done | Should -Be 1
        $run.Rows.Result | Should -Be @('Uitgevoerd', 'Bestaat al')
        (Get-ChildItem -LiteralPath $box).Name | Should -Be @('a.txt', 'b.txt')
        (Get-JorAuditEntry | Where-Object runId -EQ $run.runId).kind | Should -Be 'Change'

        $caught = $null
        try { Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters $parameters -PreviewRunId $preview.runId -Confirm:$false } catch { $caught = $_.Exception }
        $caught.Data['code'] | Should -Be 'preview-used'
    }

    It 'skips a change that was not in the preview' {
        $box = Add-TestBox
        Set-Content -LiteralPath (Join-Path $box 'b.txt') -Value 'x'
        $parameters = @{ Names = 'a.txt,b.txt'; Box = $box }
        $preview = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters $parameters -WhatIf
        $preview.changes.planned | Should -Be 1
        Remove-Item -LiteralPath (Join-Path $box 'b.txt')

        $run = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters $parameters -PreviewRunId $preview.runId -Confirm:$false
        $run.changes.done | Should -Be 1
        $run.changes.skipped | Should -Be 1
        $run.Rows.Result | Should -Be @('Uitgevoerd', 'Overgeslagen: stond niet in de preview')
        (Get-ChildItem -LiteralPath $box).Name | Should -Be @('a.txt')
        (Get-JorAuditEntry | Where-Object runId -EQ $run.runId).detail | Should -Match '1 overgeslagen'
    }

    It 'runs directly in the console after confirmation (-Confirm:$false) and stops at a failing change' {
        $box = Add-TestBox
        $run = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters @{ Names = 'a.txt,fout.txt,c.txt'; Box = $box } -Confirm:$false -ErrorAction SilentlyContinue
        $run.status | Should -Be 'failed'
        $run.error | Should -Match 'Schijf vol'
        $run.changes.done | Should -Be 1
        $run.changes.failed | Should -Be 1
        (Get-ChildItem -LiteralPath $box).Name | Should -Be @('a.txt')
        (Get-JorAuditEntry | Where-Object runId -EQ $run.runId).detail | Should -Match '1 wijziging\(en\) al uitgevoerd'
    }

    It 'executes over the web after a preview and the typed tenant name, with change events' {
        $box = Add-TestBox
        $parameters = @{ Names = 'd.txt,e.txt'; Box = $box }
        $preview = Invoke-JorRun -Run (Register-JorRun -Tenant 'contoso-test' -Action 'test.files.wipe' -Parameters $parameters -Preview)
        $preview.status | Should -Be 'success'
        $preview.changes.planned | Should -Be 2

        $run = Register-JorRun -Tenant 'contoso-test' -Action 'test.files.wipe' -Parameters $parameters -PreviewRunId $preview.runId -Confirmation '  contoso '
        $run.ApprovedChanges.Count | Should -Be 2
        $events = [System.Collections.Generic.List[object]]::new()
        $record = Invoke-JorRun -Run $run -OnEvent { param($RunEvent) $events.Add($RunEvent) }
        $record.status | Should -Be 'success'
        $record.changes.done | Should -Be 2
        @($events | Where-Object { $_['change'] } | ForEach-Object { $_['change'].status }) | Should -Be @('done', 'done')
        (Get-ChildItem -LiteralPath $box).Name | Should -Be @('d.txt', 'e.txt')
        Join-Path (Get-JorTenantDataPath -Tenant 'contoso-test' -ChildPath "runs/$($preview.runId)") 'executed.json' | Should -Exist
    }

    It 'refuses an execution <Name>, and audits the refusal' -ForEach @(
        @{ Name = 'without a preview'; Code = 'preview-required'; Setup = { param($Box) $null = $Box; '' }; Action = 'test.files.add'; Confirmation = '' }
        @{ Name = 'with other parameters than the preview'; Code = 'preview-invalid'; Action = 'test.files.add'; Confirmation = ''
            Setup = { param($Box) (Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters @{ Names = 'x.txt'; Box = $Box } -WhatIf).runId } }
        @{ Name = 'with a preview of another tenant'; Code = 'preview-invalid'; Action = 'test.files.add'; Confirmation = ''
            Setup = { param($Box) (Invoke-JorAction -Tenant 'fabrikam-app' -Action 'test.files.add' -Parameters @{ Names = 'a.txt'; Box = $Box } -WhatIf).runId } }
        @{ Name = 'with a preview of another action'; Code = 'preview-invalid'; Action = 'test.files.wipe'; Confirmation = 'Contoso'
            Setup = { param($Box) (Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters @{ Names = 'a.txt'; Box = $Box } -WhatIf).runId } }
        @{ Name = 'with a preview of more than 30 minutes ago'; Code = 'preview-expired'; Action = 'test.files.add'; Confirmation = ''
            Setup = {
                param($Box)
                $id = (Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters @{ Names = 'a.txt'; Box = $Box } -WhatIf).runId
                $file = Join-Path (Get-JorTenantDataPath -Tenant 'contoso-test' -ChildPath "runs/$id") 'run.json'
                $json = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
                $json['finishedAt'] = [datetime]::UtcNow.AddMinutes(-31).ToString('o')
                ConvertTo-Json -InputObject $json -Depth 10 | Set-Content -LiteralPath $file
                $id
            } }
        @{ Name = 'after the tenant ID of the profile changed'; Code = 'preview-invalid'; Action = 'test.files.add'; Confirmation = ''
            Setup = { param($Box) Get-TestPreview $Box { param($Run) $Run['tenantGuid'] = '99999999-2222-3333-4444-555555555555' } } }
        @{ Name = 'with another authentication mode than the preview'; Code = 'preview-invalid'; Action = 'test.files.add'; Confirmation = ''
            Setup = { param($Box) Get-TestPreview $Box { param($Run) $Run['authMode'] = 'app' } } }
        @{ Name = 'with a preview record without tenantGuid'; Code = 'preview-invalid'; Action = 'test.files.add'; Confirmation = ''
            Setup = { param($Box) Get-TestPreview $Box { param($Run) $Run.Remove('tenantGuid') } } }
        @{ Name = 'of a preview without changes'; Code = 'preview-empty'; Action = 'test.files.add'; Confirmation = ''
            Setup = {
                param($Box)
                Set-Content -LiteralPath (Join-Path $Box 'a.txt') -Value 'x'
                (Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters @{ Names = 'a.txt'; Box = $Box } -WhatIf).runId
            } }
        @{ Name = 'of a destructive action without the tenant name'; Code = 'confirmation'; Action = 'test.files.wipe'; Confirmation = 'contoso-test'
            Setup = { param($Box) (Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.wipe' -Parameters @{ Names = 'a.txt'; Box = $Box } -WhatIf).runId } }
    ) {
        $box = Add-TestBox
        $previewRunId = & $Setup $box
        $before = @(Get-JorRun -Tenant 'contoso-test').Count
        $caught = $null
        try {
            Register-JorRun -Tenant 'contoso-test' -Action $Action -Parameters @{ Names = 'a.txt'; Box = $box } -PreviewRunId $previewRunId -Confirmation $Confirmation
        }
        catch { $caught = $_.Exception }
        $caught | Should -Not -BeNullOrEmpty
        $caught.Data['code'] | Should -Be $Code
        @(Get-JorRun -Tenant 'contoso-test').Count | Should -Be $before
        @(Get-ChildItem -LiteralPath $box -Filter 'a.txt').Count | Should -Be $(if ($Code -eq 'preview-empty') { 1 } else { 0 })
        $blocked = Get-JorAuditEntry -Tenant 'contoso-test' -Action $Action -Result Blocked -Last 1
        $blocked.kind | Should -Be 'Change'
        $blocked.detail | Should -Be $caught.Message
    }

    It 'never passes the session token of the web app to a run process' {
        $env:JORSHELL_SESSION_TOKEN = 'geheim-sessietoken'
        try {
            $run = Invoke-JorRun -Run (Register-JorRun -Tenant 'contoso-test' -Action 'test.env.token' -Parameters @{})
        }
        finally {
            Remove-Item Env:\JORSHELL_SESSION_TOKEN -ErrorAction SilentlyContinue
        }
        $run.status | Should -Be 'success' -Because $run.error
        $messages = @((Get-JorRun -Tenant 'contoso-test' -RunId $run.runId -IncludeLog).events.message)
        $messages | Should -Contain 'token=[]'
        $messages | Should -Not -Match 'geheim-sessietoken'
    }

    It 'refuses a console execution after the tenant ID of the profile changed' {
        $box = Add-TestBox
        $previewRunId = Get-TestPreview $box { param($Run) $Run['tenantGuid'] = '99999999-2222-3333-4444-555555555555' }
        $caught = $null
        try { Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters @{ Names = 'a.txt'; Box = $box } -PreviewRunId $previewRunId -Confirm:$false } catch { $caught = $_.Exception }
        $caught.Data['code'] | Should -Be 'preview-invalid'
        $caught.Message | Should -Match 'tenantprofiel is gewijzigd'
        Join-Path $box 'a.txt' | Should -Not -Exist
        (Get-JorAuditEntry -Tenant 'contoso-test' -Action 'test.files.add' -Result Blocked -Last 1).detail | Should -Be $caught.Message
    }

    It 'starts no run process when the preview expired while the run waited, and fails it once' {
        $box = Add-TestBox
        $preview = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters @{ Names = 'a.txt'; Box = $box } -WhatIf
        $execution = Register-JorRun -Tenant 'contoso-test' -Action 'test.files.add' -Parameters @{ Names = 'a.txt'; Box = $box } -PreviewRunId $preview.runId
        $execution.PreviewFinishedAt | Should -BeOfType [datetime]
        $execution.PreviewFinishedAt = [datetime]::UtcNow.AddMinutes(-31)
        Mock -ModuleName JorShell.Core Invoke-JorChildProcess { throw 'mag niet starten' }
        $run = Invoke-JorRun -Run $execution
        $run.status | Should -Be 'failed'
        $run.error | Should -Match 'ouder dan 30 minuten'
        Should -Invoke -ModuleName JorShell.Core Invoke-JorChildProcess -Times 0 -Exactly
        Join-Path $box 'a.txt' | Should -Not -Exist
        @(Get-JorAuditEntry -Tenant 'contoso-test' -Action 'test.files.add' | Where-Object { $_.runId -eq $run.runId }).Count | Should -Be 1
    }

    It 'judges the age of a preview without throwing' -ForEach @(
        @{ Name = 'just inside the limit'; Value = { [datetime]::UtcNow.AddMinutes(-29.9) }; Fresh = $true }
        @{ Name = 'just outside the limit'; Value = { [datetime]::UtcNow.AddMinutes(-30.1).ToString('o') }; Fresh = $false }
        @{ Name = 'without a time'; Value = { $null }; Fresh = $false }
        @{ Name = 'with an empty time'; Value = { '' }; Fresh = $false }
        @{ Name = 'with an unreadable time'; Value = { 'gisteren' }; Fresh = $false }
    ) {
        InModuleScope JorShell.Core -Parameters @{ Value = (& $Value) } { param($Value) Test-JorPreviewFresh -FinishedAt $Value } | Should -Be $Fresh
    }

    It 'asks for change permissions of the action when the own-account sign-in lacks them' {
        Mock -ModuleName JorShell.Core Get-JorTenantSession {
            [pscustomobject]@{ state = 'signed-in'; account = 'admin@contoso.example'; services = @('graph'); access = 'read'; scopes = @('User.Read.All', 'Group.Read.All') }
        }
        $caught = $null
        try { Register-JorRun -Tenant 'contoso-test' -Action 'test.graph.change' -Parameters @{ Names = 'a'; Box = 'b' } } catch { $caught = $_.Exception }
        $caught.Data['code'] | Should -Be 'change-access'
        @($caught.Data['scopes']) | Should -Be @('GroupMember.ReadWrite.All')

        # A preview only reads: read permissions are enough.
        $preview = Register-JorRun -Tenant 'contoso-test' -Action 'test.graph.change' -Parameters @{ Names = 'a'; Box = 'b' } -Preview
        $preview.Preview | Should -BeTrue
        $preview.UseSession | Should -BeTrue
        # This run is not executed: close it so it does not stay active.
        $null = Repair-JorInterruptedRun -IncludeCurrentProcess
    }

    It 'needs the operator app to execute in a tenant with app registrations' {
        $caught = $null
        try { Register-JorRun -Tenant 'fabrikam-app' -Action 'test.graph.change' -Parameters @{ Names = 'a'; Box = 'b' } } catch { $caught = $_.Exception }
        $caught.Data['code'] | Should -Be 'operator-missing'
    }

    It 'records a change as <Expected> <Name>' -ForEach @(
        @{ Name = 'in a preview'; Expected = 'planned'; Setup = { param($C) $C.WhatIf = $true }; Switches = @{} }
        @{ Name = 'with -WhatIf'; Expected = 'planned'; Setup = { param($C) $null = $C }; Switches = @{ WhatIf = $true } }
        @{ Name = 'when it runs'; Expected = 'done'; Setup = { param($C) $null = $C }; Switches = @{ Confirm = $false } }
        @{ Name = 'outside the approved preview'; Expected = 'skipped'; Switches = @{ Confirm = $false }
            Setup = { param($C) $C.ApprovedChanges = [System.Collections.Generic.HashSet[string]]::new([string[]]@("Testen`nander"), [System.StringComparer]::OrdinalIgnoreCase) } }
    ) {
        $context = Get-TestContext
        & $Setup $context
        $script:ran = $false
        $result = Invoke-TestChange -Context $context -Target 'doel' -Do { $script:ran = $true } @Switches
        $result.Status | Should -Be $Expected
        $script:ran | Should -Be ($Expected -eq 'done')
        $context.Changes[$Expected] | Should -Be 1
        $context.ActiveChange | Should -Be 0
    }

    It 'records a failing change and rethrows its error' {
        $context = Get-TestContext
        { Invoke-TestChange -Context $context -Target 'doel' -Do { throw 'kapot' } -Confirm:$false } | Should -Throw '*kapot*'
        $context.Changes['failed'] | Should -Be 1
        $context.ActiveChange | Should -Be 0
    }

    It 'lets Invoke-JorGraph write only inside Invoke-JorChange of an execution' {
        Mock -ModuleName JorShell.Core Assert-JorGraphTenant { throw 'verzoek bereikt' }
        $reader = Get-TestContext -Role Reader
        { Invoke-JorGraph -JorContext $reader -Method POST -Uri 'groups' -Body @{} } | Should -Throw '*Reader*'

        $preview = Get-TestContext
        $preview.WhatIf = $true
        { Invoke-JorGraph -JorContext $preview -Method DELETE -Uri 'users/x' } | Should -Throw '*WhatIf-preview*'

        $execution = Get-TestContext
        $execution.ChangeGuard = $true
        { Invoke-JorGraph -JorContext $execution -Method PATCH -Uri 'users/x' -Body @{} } | Should -Throw '*Invoke-JorChange*'
        { Invoke-TestChange -Context $execution -Target 'x' -Confirm:$false -Do { Invoke-JorGraph -JorContext $execution -Method PATCH -Uri 'users/x' -Body @{} } } |
            Should -Throw '*verzoek bereikt*'
        # Reading stays allowed everywhere.
        { Invoke-JorGraph -JorContext $preview -Uri 'users' } | Should -Throw '*verzoek bereikt*'
    }

    It 'filters the audit log by kind, result and text' {
        $box = Add-TestBox
        $null = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.files.add' -Parameters @{ Names = 'zoek-mij.txt'; Box = $box } -WhatIf
        $null = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.rows' -Parameters @{ Count = 1 }
        $kinds = @(Get-JorAuditEntry -Tenant 'contoso-test').kind | Sort-Object -Unique
        $kinds | Should -Contain 'Preview'
        $kinds | Should -Contain 'Change'
        $kinds | Should -Contain 'Read'
        Get-JorAuditEntry -Kind Preview | ForEach-Object { $_.whatIf | Should -BeTrue }
        Get-JorAuditEntry -Kind Change, Read | ForEach-Object { $_.whatIf | Should -BeFalse }
        Get-JorAuditEntry -Result Blocked | ForEach-Object { $_.kind | Should -Be 'Change' }
        Get-JorAuditEntry -Kind Admin | ForEach-Object { $_.action | Should -BeLike 'jorshell.*' }
        @(Get-JorAuditEntry -Search 'bestaat-niet-xyz').Count | Should -Be 0
        @(Get-JorAuditEntry -Search 'TEST.FILES.ADD' -Kind Preview).Count | Should -BeGreaterThan 0
        # Parameter values count too: a UPN finds the runs about that user.
        @(Get-JorAuditEntry -Search 'ZOEK-MIJ.TXT' -Kind Preview).action | Should -Contain 'test.files.add'
    }
}

Describe 'Web runs (own process)' {
    It 'runs in a child process and streams numbered log events' {
        $run = Register-JorRun -Tenant 'contoso-test' -Action 'test.demo.rows' -Parameters @{ Count = 2 }
        $run.Values['Count'] | Should -Be 2
        $events = [System.Collections.Generic.List[object]]::new()
        $started = [System.Collections.Generic.List[int]]::new()
        $record = Invoke-JorRun -Run $run -OnEvent { param($RunEvent) $events.Add($RunEvent) } -OnStart { param($ProcessId) $started.Add($ProcessId) }
        $record.status | Should -Be 'success'
        $record.source | Should -Be 'web'
        $record.rowCount | Should -Be 2
        $started.Count | Should -Be 1
        $started[0] | Should -Not -Be $PID
        $events.seq | Should -Be (1..$events.Count)
        $events.message | Should -Contain 'Maak 2 rijen'
        (Get-JorRunResult -Tenant 'contoso-test' -RunId $run.RunId).rows.Count | Should -Be 2
    }

    It 'stops a run when it is cancelled' {
        $run = Register-JorRun -Tenant 'contoso-test' -Action 'test.demo.rows' -Parameters @{ SleepSeconds = 45 }
        $source = [System.Threading.CancellationTokenSource]::new()
        $source.CancelAfter(4000)
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $record = Invoke-JorRun -Run $run -CancellationToken $source.Token
        $watch.Elapsed.TotalSeconds | Should -BeLessThan 30
        $record.status | Should -Be 'cancelled'
        (Get-JorAuditEntry | Where-Object runId -EQ $run.RunId).result | Should -Be 'Cancelled'
        Get-JorRunResult -Tenant 'contoso-test' -RunId $run.RunId | Should -BeNullOrEmpty
    }

    It 'asks to sign in first for an own-account tenant' {
        $caught = $null
        try { Register-JorRun -Tenant 'contoso-test' -Action 'test.demo.graph' } catch { $caught = $_.Exception }
        $caught.Data['jorKind'] | Should -Be 'Conflict'
        $caught.Message | Should -Match 'Meld je eerst aan'
    }
}

Describe 'Workflows in the run engine (phase 6)' {
    BeforeAll {
        $box = Join-Path $TestDrive 'workflow-box'
        $null = New-Item -ItemType Directory -Path $box -Force
    }

    It 'keeps the steps of a failed workflow, its file and never logs the secret (console)' {
        $run = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.workflow' -Parameters @{ Box = $box } -ErrorAction SilentlyContinue -ErrorVariable failure 6>$null
        $failure | Should -Not -BeNullOrEmpty
        $run.status | Should -Be 'failed'
        $run.error | Should -Match 'Stap 2 \(Tweede\) is mislukt: Bewust mislukt'
        $run.rowCount | Should -Be 3
        @($run.Rows.Status) | Should -Be @('Gelukt', 'Mislukt', 'Niet uitgevoerd')
        @($run.files.name) | Should -Be @('rapport-van-jan.html')
        $folder = Get-JorTenantDataPath -Tenant 'contoso-test' -ChildPath "runs/$($run.runId)"
        Join-Path $folder 'files' 'rapport-van-jan.html' | Should -Exist
        foreach ($file in Get-ChildItem -LiteralPath $folder -File -Recurse) {
            Get-Content -LiteralPath $file.FullName -Raw | Should -Not -Match 'Geheim-Wachtwoord-123'
        }
        Get-Content -LiteralPath (Get-JorConfig).AuditPath -Raw -ErrorAction SilentlyContinue | Should -Not -Match 'Geheim-Wachtwoord-123'
    }

    It 'hands the secret to the caller of a web run, never to the log, and keeps the partial result' {
        $run = Register-JorRun -Tenant 'contoso-test' -Action 'test.demo.workflow' -Parameters @{ Box = $box }
        $secrets = [System.Collections.Generic.List[object]]::new()
        $events = [System.Collections.Generic.List[object]]::new()
        $record = Invoke-JorRun -Run $run -OnSecret { param($Item) $secrets.Add($Item) } -OnEvent { param($RunEvent) $events.Add($RunEvent) }
        $record.status | Should -Be 'failed'
        $record.rowCount | Should -Be 3
        @($record.files.name) | Should -Be @('rapport-van-jan.html')
        $secrets.Count | Should -Be 1
        $secrets[0].value | Should -Be 'Geheim-Wachtwoord-123'
        $secrets[0].target | Should -Be 'jan@contoso.example'
        ($events.message -join "`n") | Should -Not -Match 'Geheim-Wachtwoord-123'
        $events.message | Should -Contain 'Tijdelijk wachtwoord voor jan@contoso.example is eenmalig getoond (niet opgeslagen).'
        (Get-JorRunResult -Tenant 'contoso-test' -RunId $run.RunId).rows.Count | Should -Be 3
        $steps = { param($List) @($List | Where-Object { $_['step'] } | ForEach-Object { "$($_['step'].number) $($_['step'].name) $($_['step'].status)" }) }
        $expected = @('1 Eerste Running', '1 Eerste Done', '2 Tweede Running', '2 Tweede Failed', '3 Derde NotRun')
        & $steps $events | Should -Be $expected -Because 'the result panel follows the steps live'
        & $steps (Get-JorRun -Tenant 'contoso-test' -RunId $run.RunId -IncludeLog).events | Should -Be $expected -Because 'an earlier run shows the same steps'
        $folder = Get-JorTenantDataPath -Tenant 'contoso-test' -ChildPath "runs/$($run.RunId)"
        foreach ($file in Get-ChildItem -LiteralPath $folder -File -Recurse) {
            Get-Content -LiteralPath $file.FullName -Raw | Should -Not -Match 'Geheim-Wachtwoord-123'
        }
    }

    It 'succeeds when every step is fine' {
        $run = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.workflow' -Parameters @{ Box = $box; Fail = $false } -ErrorAction Stop 6>$null
        $run.status | Should -Be 'success'
        @($run.Rows.Status) | Should -Be @('Gelukt', 'Overgeslagen', 'Overgeslagen')
    }
}

Describe 'Run history' {
    BeforeAll {
        # TestDrive is cleaned up after every Describe: make runs for this one.
        $null = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.rows'
        $null = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.rows' -Parameters @{ Count = 1 }
        $null = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.isolated'
    }

    It 'lists runs newest first and returns one run with its log' {
        $runs = @(Get-JorRun -Tenant 'contoso-test')
        $runs.Count | Should -BeGreaterThan 2
        $runs[0].startedAt -ge $runs[-1].startedAt | Should -BeTrue
        $one = Get-JorRun -Tenant 'contoso-test' -RunId $runs[0].runId -IncludeLog
        @($one.events).Count | Should -BeGreaterThan 0
        $one.PSObject.Properties.Name | Should -Not -Contain 'ownerPid'
    }

    It 'shows a run whose process died as interrupted and closes it with an audit record' {
        $runId = InModuleScope JorShell.Core {
            $state = Initialize-JorRunRecord -TenantProfile (Get-JorTenant -Id 'contoso-test') -Action (Get-JorAction -Id 'test.demo.rows') -Values ([ordered]@{ Count = 1 }) -Source web -AuthMode none
            $state.Record['ownerPid'] = 2147480000
            Write-JorJsonFile -Path (Join-Path $state.Folder 'run.json') -Value $state.Record
            $state.Record['runId']
        }
        (Get-JorRun -Tenant 'contoso-test' -RunId $runId).status | Should -Be 'interrupted'

        $repaired = @(Repair-JorInterruptedRun | Where-Object runId -EQ $runId)
        $repaired.Count | Should -Be 1
        $repaired[0].status | Should -Be 'failed'
        $repaired[0].error | Should -Match 'Onderbroken'
        (Get-JorAuditEntry | Where-Object runId -EQ $runId).result | Should -Be 'Failed'
        @(Get-ChildItem -LiteralPath (Get-JorConfig).ActiveRunsPath -Filter '*.json' -ErrorAction SilentlyContinue).Count | Should -Be 0
    }

    It 'refuses a malformed run id' {
        { Get-JorRun -Tenant 'contoso-test' -RunId '..\..\config' } | Should -Throw
    }
}

Describe 'Export-JorRunResult' {
    BeforeAll {
        $source = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.rows' -Parameters @{ Count = 2 }
        $failed = Invoke-JorAction -Tenant 'contoso-test' -Action 'test.demo.rows' -Parameters @{ Fail = $true } -ErrorAction SilentlyContinue
        $localWhen = [datetime]::new(2026, 1, 2, 3, 4, 5, [DateTimeKind]::Utc).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss')
    }

    It 'writes CSV for Dutch Excel and neutralizes formulas' {
        $file = Export-JorRunResult -Tenant 'contoso-test' -RunId $source.runId -Format Csv
        $file.FileName | Should -Match '^contoso-test_test\.demo\.rows_\d{8}-\d{4}\.csv$'
        $file.Bytes[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
        $lines = [System.Text.Encoding]::UTF8.GetString($file.Bytes, 3, $file.Bytes.Length - 3) -split "`r?`n"
        $lines[0] | Should -Be '"Name";"Number";"Formula";"When";"Tags";"Quote"'
        $lines[1] | Should -Be ('"Rij 1";"1";"''=1+1";"{0}";"a, b";"a""b"' -f $localWhen)
    }

    It 'writes Excel with text as text, dates as dates and a sheet about the run' {
        $path = Join-Path $TestDrive 'export'
        $null = New-Item -ItemType Directory -Path $path -Force
        $file = Export-JorRunResult -Tenant 'contoso-test' -RunId $source.runId -Format Excel -Path $path
        $file.Name | Should -Match '\.xlsx$'
        Import-Module ImportExcel
        $package = [OfficeOpenXml.ExcelPackage]::new([System.IO.FileInfo]$file.FullName)
        try {
            $sheet = $package.Workbook.Worksheets['Resultaat']
            $sheet.Cells['A1'].Value | Should -Be 'Name'
            $sheet.Cells['C2'].Value | Should -Be '=1+1'
            $sheet.Cells['C2'].Formula | Should -BeNullOrEmpty
            # EPPlus reads dates back as OLE automation numbers with a date format.
            [datetime]::FromOADate([double]$sheet.Cells['D2'].Value).ToString('yyyy-MM-dd HH:mm:ss') | Should -Be $localWhen
            $sheet.Cells['D2'].Style.Numberformat.Format | Should -Be 'yyyy-mm-dd hh:mm'
            $sheet.Cells['B2'].Value | Should -Be 1
            $info = $package.Workbook.Worksheets['Run']
            $info | Should -Not -BeNullOrEmpty
            $info.Cells['B1'].Value | Should -Match 'Contoso'
        }
        finally {
            $package.Dispose()
        }
    }

    It 'writes JSON as an array of rows' {
        $file = Export-JorRunResult -Tenant 'contoso-test' -RunId $source.runId -Format Json
        $rows = [System.Text.Encoding]::UTF8.GetString($file.Bytes) | ConvertFrom-Json -DateKind String
        @($rows).Count | Should -Be 2
        $rows[0].Name | Should -Be 'Rij 1'
        $rows[0].When | Should -Be '2026-01-02T03:04:05Z'
    }

    It 'writes a relative path from the PowerShell location' {
        $folder = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'relative') -Force
        Push-Location -LiteralPath $folder.FullName
        try {
            $file = Export-JorRunResult -Tenant 'contoso-test' -RunId $source.runId -Format Json -Path '.\rows.json'
        }
        finally {
            Pop-Location
        }
        $file.FullName | Should -Be (Join-Path $folder.FullName 'rows.json')
        Test-Path -LiteralPath (Join-Path $folder.FullName 'rows.json') | Should -BeTrue
    }

    It 'refuses a run without a result' {
        { Export-JorRunResult -Tenant 'contoso-test' -RunId $failed.runId -Format Csv } | Should -Throw '*geen resultaat*'
    }
}

Describe 'Invoke-JorGraphBatch' {
    BeforeAll {
        $context = [pscustomobject]@{ PSTypeName = 'JorShell.Context'; TenantId = 'x' }
    }

    It 'sends GET requests in batches of 20' {
        Mock -ModuleName JorShell.Core Invoke-JorGraph {
            [pscustomobject]@{ responses = @($Body.requests | ForEach-Object { [pscustomobject]@{ id = $_.id; status = 200; body = 7 } }) }
        }
        $requests = 1..45 | ForEach-Object { @{ id = "$_"; url = "groups/$_/members/`$count" } }
        $answers = @(Invoke-JorGraphBatch -JorContext $context -Request $requests -Headers @{ ConsistencyLevel = 'eventual' })
        $answers.Count | Should -Be 45
        Should -Invoke -ModuleName JorShell.Core Invoke-JorGraph -Times 3 -Exactly -ParameterFilter { $ReadOnlyPost -and $Method -eq 'POST' -and $Uri -eq 'v1.0/$batch' }
    }

    It 'retries throttled requests' {
        $script:batchCalls = 0
        Mock -ModuleName JorShell.Core Start-Sleep { }
        Mock -ModuleName JorShell.Core Invoke-JorGraph {
            $script:batchCalls++
            $status = if ($script:batchCalls -eq 1) { 429 } else { 200 }
            [pscustomobject]@{ responses = @([pscustomobject]@{ id = '1'; status = $status; headers = [pscustomobject]@{ 'Retry-After' = '2' }; body = 'ok' }) }
        }
        $answer = Invoke-JorGraphBatch -JorContext $context -Request @(@{ id = '1'; url = 'users' })
        $answer.Status | Should -Be 200
        Should -Invoke -ModuleName JorShell.Core Start-Sleep -Times 1 -Exactly
    }

    It 'refuses anything but relative GET requests' {
        { Invoke-JorGraphBatch -JorContext $context -Request @(@{ id = '1'; url = 'users'; method = 'PATCH' }) } | Should -Throw '*alleen GET*'
        { Invoke-JorGraphBatch -JorContext $context -Request @(@{ id = '1'; url = 'https://evil.example/x' }) } | Should -Throw '*alleen GET*'
    }
}
