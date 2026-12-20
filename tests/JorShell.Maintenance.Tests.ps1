[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# Phase 7: the action template (New-JorAction), the retention of run history
# (Clear-JorRunHistory), saving job profiles (Set-JorRoleTemplate) and help on every command.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CONFIG_PATH = Join-Path $TestDrive 'config'
    $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'data'
    $env:JORSHELL_ACTIONS_PATH = Join-Path $TestDrive 'actions'
    $null = New-Item -ItemType Directory -Path $env:JORSHELL_CONFIG_PATH, $env:JORSHELL_DATA_PATH, $env:JORSHELL_ACTIONS_PATH -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force

    function Get-AuditRecord {
        Get-ChildItem -LiteralPath (Join-Path $env:JORSHELL_DATA_PATH 'audit') -Filter '*.jsonl' -ErrorAction SilentlyContinue |
            Get-Content | ForEach-Object { $_ | ConvertFrom-Json }
    }
}

AfterAll {
    Remove-Item Env:\JORSHELL_CONFIG_PATH, Env:\JORSHELL_DATA_PATH, Env:\JORSHELL_ACTIONS_PATH -ErrorAction SilentlyContinue
}

Describe 'Help on every command' {
    It 'has a synopsis, a description and an example for every public command' {
        $missing = foreach ($module in 'JorShell.Core', 'JorShell.Server') {
            foreach ($name in (Get-Module $module).ExportedFunctions.Keys) {
                $help = Get-Help $name -Full
                $synopsis = [string]$help.Synopsis
                if (-not $synopsis -or $synopsis.Trim() -eq $name -or $synopsis -match '^\s*\r?\n') { "${name}: synopsis" }
                if (-not $help.description) { "${name}: description" }
                if (-not $help.examples) { "${name}: example" }
            }
        }
        $missing | Should -BeNullOrEmpty
    }
}

Describe 'Remove-JorAssessment' {
    BeforeAll {
        # Complete, complete, partial: the second is the newest complete one and stays.
        foreach ($item in @(@('2026-01-01_100000', $false), @('2026-02-01_100000', $false), @('2026-03-01_100000', $true))) {
            $folder = New-Item -ItemType Directory -Path (Join-Path $env:JORSHELL_DATA_PATH 'acme' 'assessments' $item[0]) -Force
            foreach ($file in 'assessment.json', 'summary.json') { @{ id = $item[0]; partial = $item[1] } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder $file) }
            $null = New-Item -ItemType Directory -Path (Join-Path $env:JORSHELL_DATA_PATH 'acme' 'snapshots' $item[0]) -Force
        }
    }

    It 'keeps everything with -WhatIf' {
        Remove-JorAssessment -Tenant acme -Id 2026-01-01_100000 -WhatIf
        Join-Path $env:JORSHELL_DATA_PATH 'acme' 'assessments' '2026-01-01_100000' | Should -Exist
    }

    It 'refuses the newest complete assessment, also when a newer partial one exists' {
        $failure = { Remove-JorAssessment -Tenant acme -Id 2026-02-01_100000 -Confirm:$false } | Should -Throw -PassThru
        $failure.Exception.Data['JorConflict'] | Should -BeTrue
        Join-Path $env:JORSHELL_DATA_PATH 'acme' 'assessments' '2026-02-01_100000' | Should -Exist
    }

    It 'removes an older and a partial assessment with their snapshots, and audits each' {
        foreach ($id in '2026-01-01_100000', '2026-03-01_100000') {
            Remove-JorAssessment -Tenant acme -Id $id -Confirm:$false
            Join-Path $env:JORSHELL_DATA_PATH 'acme' 'assessments' $id | Should -Not -Exist
            Join-Path $env:JORSHELL_DATA_PATH 'acme' 'snapshots' $id | Should -Not -Exist
        }
        @(Get-AuditRecord | Where-Object action -EQ 'jorshell.assessment.delete').Count | Should -Be 2
    }

    It 'says when the assessment does not exist, and refuses an id that is no assessment id' {
        $failure = { Remove-JorAssessment -Tenant acme -Id 2026-01-01_100000 -Confirm:$false } | Should -Throw -PassThru
        $failure.Exception.Data['JorNotFound'] | Should -BeTrue
        { Remove-JorAssessment -Tenant acme -Id '..\..\config' -Confirm:$false } | Should -Throw
    }
}

Describe 'New-JorAction' {
    It 'creates a read action that the loader accepts and that runs' {
        $created = New-JorAction -Id 'entra.users.demo' -Name 'Demo' -Description 'Lijst met gebruikers.' -Product 'Entra ID' -Category 'Inventarisatie' -Confirm:$false
        $created.Valid | Should -BeTrue
        $action = Get-JorAction -Id 'entra.users.demo'
        $action.risk | Should -Be 'read'
        $action.name | Should -Be 'Demo'
        @($action.parameters.name) | Should -Be @('Search', 'IncludeDisabled')
        $script = Get-Content -LiteralPath (Join-Path $created.Path 'action.ps1') -Raw
        $script | Should -Match 'Lijst met gebruikers\.'
        $script | Should -Not -Match '__DESCRIPTION__'
        Get-Content -LiteralPath (Join-Path $created.Path 'action.json') -Raw | Should -Not -Match '_note'

        Mock Invoke-JorGraph {
            [pscustomobject]@{ id = '1'; displayName = 'Anna'; userPrincipalName = 'anna@contoso.example'; accountEnabled = $true }
            [pscustomobject]@{ id = '2'; displayName = 'Oud'; userPrincipalName = 'oud@contoso.example'; accountEnabled = $false }
        }
        $context = [pscustomobject]@{ PSTypeName = 'JorShell.Context' }
        $rows = @(& (Join-Path $created.Path 'action.ps1') -JorContext $context -Search 'A')
        @($rows.UserPrincipalName) | Should -Be @('anna@contoso.example')
        Should -Invoke Invoke-JorGraph -Times 1 -Exactly -ParameterFilter { [uri]::UnescapeDataString($Uri) -match "startswith\(displayName,'A'\)" }
    }

    It 'creates an action that changes with WhatIf support' {
        $created = New-JorAction -Id 'entra.users.department' -Name 'Afdeling' -Description 'Zet de afdeling.' -Product 'Entra ID' -Category 'Gebruikers' -Risk change -Confirm:$false
        $action = Get-JorAction -Id 'entra.users.department'
        $action.risk | Should -Be 'change'
        $action.supportsWhatIf | Should -BeTrue
        @($action.parameters.name) | Should -Be @('Users', 'Department')
        Get-Content -LiteralPath (Join-Path $created.Path 'action.ps1') -Raw | Should -Match 'Invoke-JorChange'
    }

    It 'refuses an existing id, an unknown product or service, and creates nothing with -WhatIf' {
        { New-JorAction -Id 'entra.users.demo' -Name 'x' -Description 'x' -Product 'Entra ID' -Category 'x' -Confirm:$false } | Should -Throw '*bestaat al*'
        { New-JorAction -Id 'entra.users.other' -Name 'x' -Description 'x' -Product 'Azure' -Category 'x' -Confirm:$false } | Should -Throw "*Product 'Azure' bestaat niet*"
        { New-JorAction -Id 'entra.users.other' -Name 'x' -Description 'x' -Product 'Entra ID' -Category 'x' -Services 'Slack' -Confirm:$false } | Should -Throw "*Service 'Slack'*"
        New-JorAction -Id 'exo.mailboxes.demo' -Name 'x' -Description 'x' -Product 'Exchange' -Category 'x' -Services Exchange -WhatIf
        Join-Path $env:JORSHELL_ACTIONS_PATH 'exo.mailboxes.demo' | Should -Not -Exist
    }

    It 'leaves no Graph permissions in an action without Graph' {
        $created = New-JorAction -Id 'exo.mailboxes.demo' -Name 'Mailboxen' -Description 'Mailboxen.' -Product 'Exchange' -Category 'Mailboxen' -Services Exchange -Confirm:$false
        (Get-Content -LiteralPath (Join-Path $created.Path 'action.json') -Raw | ConvertFrom-Json).PSObject.Properties.Name | Should -Not -Contain 'graphScopes'
    }
}

Describe 'Clear-JorRunHistory' {
    BeforeAll {
        function Add-TestRun([string]$Tenant, [string]$Id, [datetime]$Finished, [string]$Status = 'success') {
            $folder = Join-Path $env:JORSHELL_DATA_PATH $Tenant 'runs' $Id
            $null = New-Item -ItemType Directory -Path $folder -Force
            @{ runId = $Id; status = $Status; startedAt = $Finished.AddMinutes(-1).ToString('o'); finishedAt = $(if ($Status -ne 'running') { $Finished.ToString('o') }) } |
                ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder 'run.json')
        }
    }

    BeforeEach {
        foreach ($name in 'contoso', 'fabrikam', 'logs', 'runs-active', 'audit') {
            Remove-Item -LiteralPath (Join-Path $env:JORSHELL_DATA_PATH $name) -Recurse -Force -ErrorAction SilentlyContinue
        }
        $now = [datetime]::UtcNow
        Add-TestRun contoso '20250101-100000-aaaaaa' $now.AddDays(-200)
        Add-TestRun contoso '20261001-100000-bbbbbb' $now.AddDays(-10)
        Add-TestRun contoso '20250102-100000-cccccc' $now.AddDays(-200) -Status running
        Add-TestRun contoso '20250103-100000-dddddd' $now.AddDays(-200) -Status failed
        Add-TestRun fabrikam '20250104-100000-eeeeee' $now.AddDays(-120)
        # A run another JorShell is still busy with (its marker exists).
        $null = New-Item -ItemType Directory -Path (Join-Path $env:JORSHELL_DATA_PATH 'runs-active') -Force
        Set-Content -LiteralPath (Join-Path $env:JORSHELL_DATA_PATH 'runs-active' '20250103-100000-dddddd.json') -Value '{}'
        foreach ($snapshot in ($now.AddDays(-400).ToLocalTime().ToString('yyyy-MM-dd_HHmmss') + '-piet'), ($now.AddDays(-100).ToLocalTime().ToString('yyyy-MM-dd_HHmmss') + '-kees')) {
            $null = New-Item -ItemType Directory -Path (Join-Path $env:JORSHELL_DATA_PATH 'contoso' 'offboarding' $snapshot) -Force
        }
        # Assessments: two old complete ones (the newest of them stays), an old partial one and a recent one.
        foreach ($item in @(@('2024-01-01_100000', $false), @('2024-06-01_100000', $false), @('2024-07-01_100000', $true), @($now.AddDays(-30).ToLocalTime().ToString('yyyy-MM-dd_HHmmss'), $true))) {
            $folder = Join-Path $env:JORSHELL_DATA_PATH 'contoso' 'assessments' $item[0]
            $null = New-Item -ItemType Directory -Path $folder -Force
            @{ id = $item[0]; partial = $item[1] } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder 'summary.json')
            $null = New-Item -ItemType Directory -Path (Join-Path $env:JORSHELL_DATA_PATH 'contoso' 'snapshots' $item[0]) -Force
        }
        $null = New-Item -ItemType Directory -Path (Join-Path $env:JORSHELL_DATA_PATH 'logs') -Force
        foreach ($day in -200, -5) {
            Set-Content -LiteralPath (Join-Path $env:JORSHELL_DATA_PATH 'logs' "jorshell-$($now.AddDays($day).ToString('yyyy-MM-dd')).jsonl") -Value '{}'
        }
    }

    It 'removes only finished runs, snapshots and logs older than the retention' {
        $removed = @(Clear-JorRunHistory -Confirm:$false)
        @($removed | Where-Object Kind -EQ 'Run' | ForEach-Object Name | Sort-Object) | Should -Be @('20250101-100000-aaaaaa', '20250104-100000-eeeeee')
        @($removed | Where-Object Kind -EQ 'Offboarding').Count | Should -Be 1
        @($removed | Where-Object Kind -EQ 'Log').Count | Should -Be 1
        $data = $env:JORSHELL_DATA_PATH
        Join-Path $data 'contoso' 'runs' '20261001-100000-bbbbbb' | Should -Exist
        Join-Path $data 'contoso' 'runs' '20250102-100000-cccccc' | Should -Exist -Because 'a running run is never removed'
        Join-Path $data 'contoso' 'runs' '20250103-100000-dddddd' | Should -Exist -Because 'a run with an active marker is never removed'
        @(Get-ChildItem (Join-Path $data 'contoso' 'offboarding')).Name | Should -Match '-kees$'
        @($removed | Where-Object Kind -EQ 'Assessment' | ForEach-Object Name) | Should -Be @('2024-01-01_100000', '2024-07-01_100000')
        Join-Path $data 'contoso' 'assessments' '2024-01-01_100000' | Should -Not -Exist
        Join-Path $data 'contoso' 'snapshots' '2024-01-01_100000' | Should -Not -Exist
        Join-Path $data 'contoso' 'assessments' '2024-06-01_100000' | Should -Exist -Because 'the newest complete assessment is always kept'
        Join-Path $data 'contoso' 'snapshots' '2024-06-01_100000' | Should -Exist
        @(Get-ChildItem (Join-Path $data 'contoso' 'assessments')).Count | Should -Be 2
        $assessmentAudit = @(Get-AuditRecord | Where-Object action -EQ 'jorshell.retention.assessment')
        $assessmentAudit.Count | Should -Be 2
        $assessmentAudit[0].detail | Should -BeLike 'Assessment 2024-01-01_100000 van 2024-01-01 opgeruimd (bewaartermijn 12 maanden)*'
        $audit = @(Get-AuditRecord | Where-Object action -EQ 'jorshell.retention.cleanup')
        @($audit.tenant | Sort-Object) | Should -Be @('contoso', 'fabrikam')
        ($audit | Where-Object tenant -EQ 'contoso').detail | Should -Be 'Opgeruimd: 1 run(s) en 1 offboardingsnapshot(s).'
    }

    It 'removes nothing with -WhatIf or with 0 days' {
        @(Clear-JorRunHistory -WhatIf) | Should -BeNullOrEmpty
        @(Clear-JorRunHistory -RunDays 0 -OffboardingDays 0 -AssessmentMonths 0 -Confirm:$false) | Should -BeNullOrEmpty
        Join-Path $env:JORSHELL_DATA_PATH 'contoso' 'runs' '20250101-100000-aaaaaa' | Should -Exist
        Get-AuditRecord | Should -BeNullOrEmpty
    }

    It 'limits itself to one tenant and follows the retention of jorshell.json' {
        Set-Content -LiteralPath (Join-Path $env:JORSHELL_CONFIG_PATH 'jorshell.json') -Value '{ "retention": { "runDays": 150 } }'
        try {
            (Get-JorConfig).Retention.RunDays | Should -Be 150
            (Get-JorConfig).Retention.OffboardingDays | Should -Be 365
            $removed = @(Clear-JorRunHistory -Tenant fabrikam -Confirm:$false)
            $removed | Should -BeNullOrEmpty -Because 'the fabrikam run is 120 days old'
            $removed = @(Clear-JorRunHistory -Tenant contoso -Confirm:$false)
            @($removed.Kind | Select-Object -Unique) | Should -Be @('Run', 'Offboarding', 'Assessment') -Because 'logs are only cleaned without -Tenant'
        }
        finally {
            Remove-Item -LiteralPath (Join-Path $env:JORSHELL_CONFIG_PATH 'jorshell.json')
        }
    }

    It 'follows retentionMonths of the tenant profile and retention.assessmentMonths' {
        Mock Get-JorTenant -ModuleName JorShell.Core { [pscustomobject]@{ id = 'contoso'; retentionMonths = 0 } }
        @(Clear-JorRunHistory -Tenant contoso -Confirm:$false | Where-Object Kind -EQ 'Assessment') | Should -BeNullOrEmpty -Because 'retentionMonths 0 keeps everything'
        Mock Get-JorTenant -ModuleName JorShell.Core { [pscustomobject]@{ id = 'contoso'; retentionMonths = $null } }
        Set-Content -LiteralPath (Join-Path $env:JORSHELL_CONFIG_PATH 'jorshell.json') -Value '{ "retention": { "assessmentMonths": 120 } }'
        try {
            (Get-JorConfig).Retention.AssessmentMonths | Should -Be 120
            @(Clear-JorRunHistory -Tenant contoso -Confirm:$false | Where-Object Kind -EQ 'Assessment') | Should -BeNullOrEmpty
        }
        finally {
            Remove-Item -LiteralPath (Join-Path $env:JORSHELL_CONFIG_PATH 'jorshell.json')
        }
        @(Clear-JorRunHistory -Tenant contoso -AssessmentMonths 12 -WhatIf) | Should -BeNullOrEmpty
        Join-Path $env:JORSHELL_DATA_PATH 'contoso' 'assessments' '2024-01-01_100000' | Should -Exist
        (Test-JorTenantProfile -InputObject @{ id = 'contoso'; retentionMonths = 200 }).Field | Should -Contain 'retentionMonths'
    }

    It 'refuses a wrong retention value' {
        Set-Content -LiteralPath (Join-Path $env:JORSHELL_CONFIG_PATH 'jorshell.json') -Value '{ "retention": { "assessmentMonths": 121 } }'
        try {
            { Get-JorConfig } | Should -Throw '*retention.assessmentMonths*'
        }
        finally {
            Remove-Item -LiteralPath (Join-Path $env:JORSHELL_CONFIG_PATH 'jorshell.json')
        }
        Set-Content -LiteralPath (Join-Path $env:JORSHELL_CONFIG_PATH 'jorshell.json') -Value '{ "retention": { "runDays": -1 } }'
        try {
            { Get-JorConfig } | Should -Throw '*retention.runDays*'
        }
        finally {
            Remove-Item -LiteralPath (Join-Path $env:JORSHELL_CONFIG_PATH 'jorshell.json')
        }
    }
}

Describe 'Set-JorRoleTemplate' {
    BeforeEach {
        $file = Join-Path $env:JORSHELL_CONFIG_PATH 'roletemplates.json'
        @{
            _note   = 'Bewaar mij.'
            tenants = @{
                contoso  = @{ profiles = @(@{ id = 'oud'; name = 'Oud' }) }
                fabrikam = @{ _comment = 'blijft'; profiles = @(@{ id = 'fab'; name = 'Fab'; groups = @('G1') }) }
            }
        } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $file
        Remove-Item -LiteralPath (Join-Path $env:JORSHELL_DATA_PATH 'audit') -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'saves one tenant and leaves the rest of the file alone' {
        $defaults = @{ usageLocation = 'be'; upnFormat = '{v}{achternaam}'; mailboxWaitMinutes = 5; passwordLength = 20; companyName = 'Contoso'; onPrem = @{ ou = $null; syncServer = $null; remoteRoutingDomain = $null } }
        $profiles = @(
            [pscustomobject]@{ id = 'verkoop'; name = ' Verkoop '; description = $null; department = 'Verkoop'; jobTitle = $null; groups = @('SG-Verkoop', 'SG-Verkoop'); adGroups = @(); distributionLists = @(); teams = @('Team'); sharedMailboxes = @([pscustomobject]@{ mailbox = 'info@contoso.example'; sendAs = $true }) }
        )
        $result = Set-JorRoleTemplate -Tenant contoso -Defaults $defaults -Profiles $profiles -Confirm:$false
        @($result.Profiles.id) | Should -Be @('verkoop')
        $result.Defaults.usageLocation | Should -Be 'BE'

        $saved = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
        $saved._note | Should -Be 'Bewaar mij.'
        $saved.tenants.fabrikam._comment | Should -Be 'blijft'
        @($saved.tenants.fabrikam.profiles.id) | Should -Be @('fab')
        $contoso = $saved.tenants.contoso
        $contoso.defaults.upnFormat | Should -Be '{v}{achternaam}'
        $contoso.defaults.Keys | Should -Not -Contain 'onPrem' -Because 'empty on-premises settings are left out'
        $contoso.profiles[0].name | Should -Be 'Verkoop'
        @($contoso.profiles[0].groups) | Should -Be @('SG-Verkoop')
        $contoso.profiles[0].Keys | Should -Not -Contain 'adGroups'
        $contoso.profiles[0].sharedMailboxes[0].sendAs | Should -BeTrue
        (Get-AuditRecord | Where-Object action -EQ 'jorshell.roletemplates.update').detail | Should -Be '1 functieprofiel(en) opgeslagen.'
    }

    It 'writes nothing when a profile is wrong and names every problem' {
        $before = Get-Content -LiteralPath $file -Raw
        $thrown = $null
        try {
            Set-JorRoleTemplate -Tenant contoso -Defaults @{ passwordLength = 8 } -Profiles @(@{ id = 'Fout'; name = 'x' }, @{ id = 'dubbel'; name = 'a' }, @{ id = 'dubbel'; name = 'b' }) -Confirm:$false
        }
        catch {
            $thrown = $_.Exception
        }
        $thrown | Should -Not -BeNullOrEmpty
        $problems = @($thrown.Data['JorProblems'])
        $problems -join ' ' | Should -Match 'passwordLength'
        $problems -join ' ' | Should -Match "'id' is verplicht"
        $problems -join ' ' | Should -Match 'dubbel'
        Get-Content -LiteralPath $file -Raw | Should -Be $before
        Get-AuditRecord | Should -BeNullOrEmpty
    }

    It 'never overwrites a file it cannot read' {
        Set-Content -LiteralPath $file -Value '{ kapot'
        { Set-JorRoleTemplate -Tenant contoso -Profiles @(@{ id = 'a'; name = 'A' }) -Confirm:$false } | Should -Throw '*wordt niet overschreven*'
        Get-Content -LiteralPath $file -Raw | Should -Match 'kapot'
    }

    It 'creates the file when there is none' {
        Remove-Item -LiteralPath $file
        $null = Set-JorRoleTemplate -Tenant contoso -Profiles @(@{ id = 'a'; name = 'A' }) -Confirm:$false
        @((Get-JorRoleTemplate -Tenant contoso).Profiles.id) | Should -Be @('a')
    }

    It 'saves through the API and returns problems as a list' {
        Mock -ModuleName JorShell.Server Find-JorTenantProfile { [pscustomobject]@{ id = $Id } }
        $ok = Invoke-JorApiHandler -Name RoleTemplateSave -Id 'contoso' -Body ([pscustomobject]@{ defaults = [pscustomobject]@{ usageLocation = 'NL' }; profiles = @([pscustomobject]@{ id = 'nieuw'; name = 'Nieuw'; sharedMailboxes = @([pscustomobject]@{ mailbox = 'a@b.example'; sendAs = $false }) }) })
        $ok.StatusCode | Should -Be 200
        @($ok.Body.profiles.id) | Should -Be @('nieuw')
        $ok.Body.profiles[0].sharedMailboxes[0].mailbox | Should -Be 'a@b.example'
        $ok.Body.defaults.usageLocation | Should -Be 'NL'

        $bad = Invoke-JorApiHandler -Name RoleTemplateSave -Id 'contoso' -Body ([pscustomobject]@{ profiles = @([pscustomobject]@{ id = 'x'; name = '' }) })
        $bad.StatusCode | Should -Be 400
        $bad.Body.problems[0].message | Should -Match "'name' is verplicht"
        (Invoke-JorApiHandler -Name RoleTemplateSave -Id 'contoso' -Body ([pscustomobject]@{ profiles = 'geen lijst' })).StatusCode | Should -Be 400
        (Invoke-JorApiHandler -Name RoleTemplateSave -Id 'bad id!' -Body @{}).StatusCode | Should -Be 400
    }
}
