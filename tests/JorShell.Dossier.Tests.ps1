[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# On- and offboarding dossiers: planning, the update after a workflow run, tasks, and the API.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CONFIG_PATH = Join-Path $TestDrive 'config'
    $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'data'
    $null = New-Item -ItemType Directory -Path $env:JORSHELL_CONFIG_PATH -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force
    $module = Get-Module JorShell.Core

    [ordered]@{
        tenants = [ordered]@{
            'contoso-test' = [ordered]@{
                defaults = [ordered]@{ onboardingChecklist = @('Laptop klaarzetten', 'Toegangspas regelen'); offboardingChecklist = @('Laptop innemen') }
                profiles = @([ordered]@{ id = 'verkoop'; name = 'Verkoop'; checklist = @('CRM-account aanvragen', 'Laptop klaarzetten') })
            }
        }
    } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $env:JORSHELL_CONFIG_PATH 'roletemplates.json')

    function Complete-TestRun([string]$Action, [hashtable]$Parameters, [object[]]$Rows = @(), [switch]$Preview, [string]$Status = 'success') {
        $record = [ordered]@{
            runId = '20270104-080000-{0}' -f [System.Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(3)).ToLowerInvariant()
            tenant = 'contoso-test'; action = $Action; parameters = $Parameters; whatIf = [bool]$Preview; status = $Status; finishedAt = [datetime]::UtcNow.ToString('o')
        }
        & $module { param($Record, $Rows) Add-JorDossierRun -Record $Record -Rows $Rows } $record $Rows
    }
    function Get-AuditRecord {
        Get-ChildItem -LiteralPath (Join-Path $env:JORSHELL_DATA_PATH 'audit') -Filter '*.jsonl' -ErrorAction SilentlyContinue | Get-Content | ForEach-Object { $_ | ConvertFrom-Json }
    }
    $onboardingRows = @(
        [pscustomobject]@{ Stap = 1; Onderdeel = 'Gegevens en UPN controleren'; Status = 'Gelukt'; Details = 'UPN jan.jansen@contoso.example, profiel Verkoop.' }
        [pscustomobject]@{ Stap = 9; Onderdeel = 'Wachten op mailbox'; Status = 'Overgeslagen'; Details = 'Mailbox nog niet klaar. Start later Onboarding afronden.' }
    )
}

AfterAll {
    Remove-Item Env:\JORSHELL_CONFIG_PATH, Env:\JORSHELL_DATA_PATH -ErrorAction SilentlyContinue
}

Describe 'Dossiers' {
    BeforeEach {
        Remove-Item -LiteralPath (Join-Path $env:JORSHELL_DATA_PATH 'contoso-test' 'dossiers') -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'plans an onboarding with the checklist of the tenant and the job profile' {
        $dossier = New-JorDossier -Tenant 'contoso-test' -Kind onboarding -Values @{ FirstName = 'Jan'; LastName = 'Jansen'; StartDate = '2027-01-04'; RoleTemplate = 'verkoop'; Ticket = 'INC-7'; Manager = '' } -Confirm:$false
        $dossier.status | Should -Be 'planned'
        $dossier.name | Should -Be 'Jan Jansen'
        $dossier.date | Should -Be '2027-01-04'
        $dossier.ticket | Should -Be 'INC-7'
        @($dossier.tasks.text) | Should -Be @('Laptop klaarzetten', 'Toegangspas regelen', 'CRM-account aanvragen')
        @($dossier.values.Keys) | Should -Not -Contain 'Manager' -Because 'empty values are not kept'
        $read = Get-JorDossier -Tenant 'contoso-test' -Id $dossier.id
        $read.values.RoleTemplate | Should -Be 'verkoop'
        (Get-AuditRecord | Where-Object action -EQ 'jorshell.dossier.create').detail | Should -Match 'Onboarding van Jan Jansen ingepland op 2027-01-04'
    }

    It 'refuses a plan without a date or with values that are not plain' {
        { New-JorDossier -Tenant 'contoso-test' -Kind offboarding -Values @{ User = 'piet@contoso.example' } -Confirm:$false } | Should -Throw '*laatste werkdag*'
        { New-JorDossier -Tenant 'contoso-test' -Kind onboarding -Values @{ FirstName = 'Jan'; LastName = 'J'; StartDate = '2027-01-04'; X = @{ a = 1 } } -Confirm:$false } | Should -Throw '*alleen tekst*'
        Get-JorDossier -Tenant 'contoso-test' | Should -BeNullOrEmpty
        $null = New-JorDossier -Tenant 'contoso-test' -Kind offboarding -Values @{ User = 'piet@contoso.example'; LastWorkingDay = '2027-01-31' } -Confirm:$false
        { New-JorDossier -Tenant 'contoso-test' -Kind offboarding -Values @{ User = 'piet@contoso.example'; LastWorkingDay = '2027-02-28' } -Confirm:$false } | Should -Throw '*al een open offboarding voor piet@contoso.example (2027-01-31)*'
    }

    It 'links the onboarding run to the planned dossier and adds the follow-ups' {
        $planned = New-JorDossier -Tenant 'contoso-test' -Kind onboarding -Values @{ FirstName = 'Jan'; LastName = 'Jansen'; StartDate = '2027-01-04'; RoleTemplate = 'verkoop' } -Confirm:$false
        Complete-TestRun 'workflow.onboarding' @{ FirstName = 'Jan'; LastName = 'Jansen'; StartDate = '2027-01-04'; RoleTemplate = 'verkoop' } -Preview -Rows $onboardingRows
        (Get-JorDossier -Tenant 'contoso-test' -Id $planned.id).status | Should -Be 'planned' -Because 'a preview changes nothing'

        Complete-TestRun 'workflow.onboarding' @{ FirstName = 'Jan'; LastName = 'Jansen'; StartDate = '2027-01-04'; RoleTemplate = 'verkoop' } -Rows $onboardingRows
        @(Get-JorDossier -Tenant 'contoso-test').Count | Should -Be 1
        $dossier = Get-JorDossier -Tenant 'contoso-test' -Id $planned.id
        $dossier.status | Should -Be 'active'
        $dossier.user | Should -Be 'jan.jansen@contoso.example'
        @($dossier.runs).Count | Should -Be 1
        $finish = @($dossier.tasks) | Where-Object { $_.action -eq 'workflow.onboarding.complete' }
        $finish.values.User | Should -Be 'jan.jansen@contoso.example'
        $finish.values.RoleTemplate | Should -Be 'verkoop'
        $mfa = @($dossier.tasks) | Where-Object { $_.action -eq 'entra.users.authmethods.list' }
        $mfa.due | Should -Be '2027-01-05'
        @($mfa.values.Users) | Should -Be @('jan.jansen@contoso.example')

        # A second run adds no second follow-up; 'Onboarding afronden' ticks its own task off.
        Complete-TestRun 'workflow.onboarding' @{ FirstName = 'Jan'; LastName = 'Jansen'; RoleTemplate = 'verkoop' } -Rows $onboardingRows
        Complete-TestRun 'workflow.onboarding.complete' @{ User = 'jan.jansen@contoso.example'; RoleTemplate = 'verkoop' }
        $dossier = Get-JorDossier -Tenant 'contoso-test' -Id $planned.id
        @($dossier.runs.action) | Should -Be @('workflow.onboarding', 'workflow.onboarding', 'workflow.onboarding.complete')
        @(@($dossier.tasks) | Where-Object { $_.action -eq 'workflow.onboarding.complete' }).Count | Should -Be 1
        (@($dossier.tasks) | Where-Object { $_.action -eq 'workflow.onboarding.complete' }).done | Should -BeTrue
        $dossier.date | Should -Be '2027-01-04'
    }

    It 'starts a dossier for an offboarding that was not planned, and ignores failed runs' {
        Complete-TestRun 'workflow.offboarding' @{ User = 'piet@contoso.example' } -Status failed
        Complete-TestRun 'workflow.onboarding.complete' @{ User = 'niemand@contoso.example'; RoleTemplate = 'verkoop' }
        Get-JorDossier -Tenant 'contoso-test' | Should -BeNullOrEmpty

        Complete-TestRun 'workflow.offboarding' @{ User = 'piet@contoso.example'; LastWorkingDay = '2027-01-31'; RequestedBy = 'HR' }
        $dossier = Get-JorDossier -Tenant 'contoso-test'
        $dossier.kind | Should -Be 'offboarding'
        $dossier.user | Should -Be 'piet@contoso.example'
        $dossier.date | Should -Be '2027-01-31'
        $dossier.requestedBy | Should -Be 'HR'
        @($dossier.tasks.text) | Should -Be @('Laptop innemen')
        $dossier.status | Should -Be 'active'
    }

    It 'loses no change when two requests change the same dossier at the same time' {
        Complete-TestRun 'workflow.offboarding' @{ User = 'piet@contoso.example' }
        $id = (Get-JorDossier -Tenant 'contoso-test').id
        $core = Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1'
        $jobs = foreach ($thread in 1, 2) {
            Start-ThreadJob -ScriptBlock {
                Import-Module $using:core -Force
                1..5 | ForEach-Object { $null = Set-JorDossierTask -Tenant 'contoso-test' -Id $using:id -Text "Taak $($using:thread)-$_" -Confirm:$false }
            }
        }
        $jobs | Receive-Job -Wait -AutoRemoveJob -ErrorAction Stop
        @((Get-JorDossier -Tenant 'contoso-test' -Id $id).tasks).Count | Should -Be 11
    }

    It 'ticks tasks off and on, adds tasks and removes a dossier' {
        Complete-TestRun 'workflow.offboarding' @{ User = 'piet@contoso.example' }
        $dossier = Get-JorDossier -Tenant 'contoso-test'
        $dossier.date | Should -Be ([datetime]::Now.ToString('yyyy-MM-dd'))
        $task = @($dossier.tasks)[0]
        (Set-JorDossierTask -Tenant 'contoso-test' -Id $dossier.id -TaskId $task.id -Done $true -Confirm:$false).status | Should -Be 'done'
        $added = Set-JorDossierTask -Tenant 'contoso-test' -Id $dossier.id -Text ' Toegang gebouw intrekken ' -Due '2027-02-01' -Confirm:$false
        $added.status | Should -Be 'active'
        (@($added.tasks)[-1]).text | Should -Be 'Toegang gebouw intrekken'
        (Set-JorDossierTask -Tenant 'contoso-test' -Id $dossier.id -TaskId $task.id -Done $false -Confirm:$false).tasks[0].doneAt | Should -BeNullOrEmpty
        { Set-JorDossierTask -Tenant 'contoso-test' -Id $dossier.id -TaskId 'abcdef12' -Done $true -Confirm:$false } | Should -Throw '*staat niet in dit dossier*'

        Remove-JorDossier -Tenant 'contoso-test' -Id $dossier.id -Confirm:$false
        Get-JorDossier -Tenant 'contoso-test' | Should -BeNullOrEmpty
        { Remove-JorDossier -Tenant 'contoso-test' -Id $dossier.id -Confirm:$false } | Should -Throw '*bestaat niet*'
        @(Get-AuditRecord | Where-Object action -Like 'jorshell.dossier.*').action | Should -Contain 'jorshell.dossier.remove'
    }
}

Describe 'Dossier API handlers' {
    BeforeEach {
        Remove-Item -LiteralPath (Join-Path $env:JORSHELL_DATA_PATH 'contoso-test' 'dossiers') -Recurse -Force -ErrorAction SilentlyContinue
        Mock -ModuleName JorShell.Server Find-JorTenantProfile { if ($Id -eq 'contoso-test') { [pscustomobject]@{ id = 'contoso-test' } } }
    }

    It 'plans, lists, updates and removes' {
        $created = Invoke-JorApiHandler -Name DossierCreate -Id 'contoso-test' -Body ([pscustomobject]@{ kind = 'offboarding'; values = [pscustomobject]@{ User = 'piet@contoso.example'; LastWorkingDay = '2027-01-31' } })
        $created.StatusCode | Should -Be 200
        $id = $created.Body.dossier.id
        $list = Invoke-JorApiHandler -Name DossierList -Id 'contoso-test'
        @($list.Body.dossiers.id) | Should -Be @($id)

        $task = @($created.Body.dossier.tasks)[0].id
        $ticked = Invoke-JorApiHandler -Name DossierUpdate -Id 'contoso-test' -DossierId $id -Body @{ taskId = $task; done = $true }
        $ticked.StatusCode | Should -Be 200
        @($ticked.Body.dossier.tasks)[0].done | Should -BeTrue
        (Invoke-JorApiHandler -Name DossierUpdate -Id 'contoso-test' -DossierId $id -Body @{ text = 'Bellen met HR'; due = '' }).Body.dossier.tasks.Count | Should -Be 2

        (Invoke-JorApiHandler -Name DossierRemove -Id 'contoso-test' -DossierId $id).Body.removed | Should -Be $id
        (Invoke-JorApiHandler -Name DossierRemove -Id 'contoso-test' -DossierId $id).StatusCode | Should -Be 404
    }

    It 'refuses wrong input with a readable message' {
        (Invoke-JorApiHandler -Name DossierCreate -Id 'contoso-test' -Body @{ kind = 'rolechange'; values = @{} }).StatusCode | Should -Be 400
        $noDate = Invoke-JorApiHandler -Name DossierCreate -Id 'contoso-test' -Body @{ kind = 'onboarding'; values = @{ FirstName = 'Jan'; LastName = 'Jansen' } }
        $noDate.StatusCode | Should -Be 400
        $noDate.Body.error | Should -Match 'startdatum'
        (Invoke-JorApiHandler -Name DossierUpdate -Id 'contoso-test' -DossierId '../x' -Body @{ text = 'x' }).StatusCode | Should -Be 400
        (Invoke-JorApiHandler -Name DossierUpdate -Id 'contoso-test' -DossierId '20270104-080000-abcdef' -Body @{ taskId = 'abcdef12'; done = 'ja' }).StatusCode | Should -Be 400
        (Invoke-JorApiHandler -Name DossierUpdate -Id 'contoso-test' -DossierId '20270104-080000-abcdef' -Body @{ text = 'x' }).StatusCode | Should -Be 404
        (Invoke-JorApiHandler -Name DossierList -Id 'fabrikam').StatusCode | Should -Be 404
    }
}
