# Dossiers: one JSON file per on- or offboarding in data/<tenant>/dossiers. A run of a workflow
# updates its dossier (Add-JorDossierRun); New-JorDossier plans one ahead.

$script:JorDossierActions = 'workflow.onboarding', 'workflow.onboarding.complete', 'workflow.offboarding'

function Enter-JorDossierLock {
    <#
    .SYNOPSIS
        Takes the named mutex of the dossiers of a tenant, so two requests (or a run and a
        request) never read and write the same files at once. Give the result to
        Exit-JorDossierLock in a finally block.
    #>
    [CmdletBinding()]
    [OutputType([System.Threading.Mutex])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant
    )

    # A Mutex is re-entrant for its thread: a locked function may call another locked one.
    $mutex = [System.Threading.Mutex]::new($false, 'Local\JorShell.Dossiers.' + ($Tenant -replace '[^a-z0-9-]', '_'))
    $acquired = $false
    try {
        $acquired = $mutex.WaitOne([timespan]::FromSeconds(15))
    }
    catch [System.Threading.AbandonedMutexException] {
        # The previous holder stopped; each file is written in one go, so they are consistent.
        $acquired = $true
    }
    if (-not $acquired) {
        $mutex.Dispose()
        throw 'De dossiers zijn even bezet (time-out na 15 seconden). Probeer het opnieuw.'
    }
    $mutex
}

function Exit-JorDossierLock {
    <#
    .SYNOPSIS
        Releases what Enter-JorDossierLock took.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Threading.Mutex]
        $Lock
    )

    $Lock.ReleaseMutex()
    $Lock.Dispose()
}

function Read-JorDossierFile {
    <#
    .SYNOPSIS
        Reads every dossier of a tenant; a file that is not valid JSON is skipped with a warning.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant
    )

    $folder = Get-JorTenantDataPath -Tenant $Tenant -ChildPath 'dossiers'
    $lock = Enter-JorDossierLock -Tenant $Tenant
    try {
        if (-not (Test-Path -LiteralPath $folder)) { return }
        foreach ($file in Get-ChildItem -LiteralPath $folder -Filter '*.json' -File) {
            try {
                Get-Content -LiteralPath $file.FullName -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -Depth 20
            }
            catch {
                Write-JorLog -Level Warning -Message "Dossier $($file.Name) is niet leesbaar en wordt overgeslagen: $($_.Exception.Message)"
            }
        }
    }
    finally {
        Exit-JorDossierLock -Lock $lock
    }
}

function Save-JorDossierFile {
    <#
    .SYNOPSIS
        Writes a dossier in one go, with its status: planned (no run yet), active (open tasks) or done.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Dossier
    )

    $Dossier['status'] = if (@($Dossier['runs']).Where({ $_ }).Count -eq 0) { 'planned' }
    elseif (@($Dossier['tasks']).Where({ $_ -and -not $_['done'] }).Count -eq 0) { 'done' }
    else { 'active' }
    $Dossier['updatedAt'] = [datetime]::UtcNow.ToString('o')
    $folder = Get-JorTenantDataPath -Tenant $Tenant -ChildPath 'dossiers' -Create
    $lock = Enter-JorDossierLock -Tenant $Tenant
    try {
        Write-JorJsonFile -Path (Join-Path $folder "$($Dossier['id']).json") -Value $Dossier -Depth 10
    }
    finally {
        Exit-JorDossierLock -Lock $lock
    }
}

function New-JorDossierTask {
    <#
    .SYNOPSIS
        A task of a dossier: a checklist item, or a follow-up with a date and an action to open.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object only.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Text,

        [string]
        $Due,

        [string]
        $Action,

        [System.Collections.IDictionary]
        $Values
    )

    [ordered]@{
        id     = [System.Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(4)).ToLowerInvariant()
        text   = $Text
        due    = if ($Due) { $Due } else { $null }
        action = if ($Action) { $Action } else { $null }
        values = $Values
        done   = $false
        doneAt = $null
        doneBy = $null
    }
}

function Get-JorDossierInfo {
    <#
    .SYNOPSIS
        Who, when and with which profile, from the values of a workflow (its form or its run).
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('onboarding', 'offboarding')]
        [string]
        $Kind,

        $Values
    )

    $text = @{}
    foreach ($name in 'FirstName', 'LastName', 'UserPrincipalName', 'User', 'StartDate', 'LastWorkingDay', 'RoleTemplate', 'Ticket', 'RequestedBy') {
        $value = Get-JorMemberValue -InputObject $Values -Name $name
        if ($value -is [datetime]) { $value = $value.ToString('yyyy-MM-dd') }
        $text[$name] = if ($null -ne $value -and -not [string]::IsNullOrWhiteSpace([string]$value)) { ([string]$value).Trim() } else { $null }
    }
    $date = if ($Kind -eq 'onboarding') { $text.StartDate } else { $text.LastWorkingDay }
    [ordered]@{
        name         = if ($Kind -eq 'onboarding') { ('{0} {1}' -f $text.FirstName, $text.LastName).Trim() } else { $text.User }
        user         = if ($Kind -eq 'onboarding') { $text.UserPrincipalName } else { $text.User }
        date         = if ($date -match '^\d{4}-\d{2}-\d{2}') { $Matches[0] } else { $null }
        roleTemplate = $text.RoleTemplate
        ticket       = $text.Ticket
        requestedBy  = $text.RequestedBy
    }
}

function New-JorDossierRecord {
    <#
    .SYNOPSIS
        A new dossier with the checklist of the tenant (and of the job profile, for an onboarding).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object only; Save-JorDossierFile writes it.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [ValidateSet('onboarding', 'offboarding')]
        [string]
        $Kind,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Info,

        [System.Collections.IDictionary]
        $Values
    )

    $checklist = @()
    try {
        $templates = Get-JorRoleTemplate -Tenant $Tenant
        $checklist = @($templates.Defaults["${Kind}Checklist"])
        if ($Kind -eq 'onboarding' -and $Info.roleTemplate) {
            $checklist += @(@($templates.Profiles).Where({ $_.id -eq $Info.roleTemplate }) | ForEach-Object { $_.checklist })
        }
    }
    catch {
        Write-JorLog -Level Warning -Message "De checklist uit de functieprofielen is niet gelezen: $($_.Exception.Message)"
    }
    $now = [datetime]::UtcNow.ToString('o')
    [ordered]@{
        id           = New-JorRunId
        kind         = $Kind
        name         = $Info.name
        user         = $Info.user
        date         = $Info.date
        roleTemplate = $Info.roleTemplate
        ticket       = $Info.ticket
        requestedBy  = $Info.requestedBy
        values       = $Values
        status       = 'planned'
        runs         = @()
        tasks        = @($checklist | Where-Object { $_ } | Select-Object -Unique | ForEach-Object { New-JorDossierTask -Text $_ })
        createdAt    = $now
        createdBy    = (Get-JorIdentity).User
        updatedAt    = $now
    }
}

function Add-JorDossierRun {
    <#
    .SYNOPSIS
        Adds an executed on- or offboarding run to its dossier, or starts a dossier for it.
    .DESCRIPTION
        Only successful runs that are not a preview count. The dossier is found by account, or
        for a planned onboarding without an account yet by name. An onboarding adds the
        follow-ups 'Onboarding afronden' (when the mailbox was not ready) and a check of the MFA
        registration after the start date; 'Onboarding afronden' ticks its own task off.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Record,

        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]
        $Rows = @()
    )

    $action = [string]$Record['action']
    if ($action -notin $script:JorDossierActions -or $Record['status'] -ne 'success' -or $Record['whatIf'] -eq $true) { return }
    $tenant = [string]$Record['tenant']
    $kind = if ($action -eq 'workflow.offboarding') { 'offboarding' } else { 'onboarding' }
    $info = Get-JorDossierInfo -Kind $kind -Values $Record['parameters']
    $rows = @($Rows | Where-Object { $_ })
    if ($action -eq 'workflow.onboarding.complete') {
        $info.user = [string](Get-JorMemberValue -InputObject $Record['parameters'] -Name 'User')
    }
    elseif ($action -eq 'workflow.onboarding' -and $rows.Count -gt 0 -and [string](Get-JorMemberValue -InputObject $rows[0] -Name 'Details') -match '^UPN (\S+?),') {
        # The first step names the account it made or found: "UPN jan@contoso.nl, profiel ...".
        $info.user = $Matches[1]
    }

    $lock = Enter-JorDossierLock -Tenant $tenant
    try {
        $candidates = @(Read-JorDossierFile -Tenant $tenant | Where-Object { $_['kind'] -eq $kind } | Sort-Object { [string]$_['updatedAt'] } -Descending)
        $dossier = $candidates.Where({ $info.user -and $_['user'] -eq $info.user }, 'First') | Select-Object -First 1
        if (-not $dossier -and $kind -eq 'onboarding' -and $info.name) {
            $dossier = $candidates.Where({ -not $_['user'] -and $_['name'] -eq $info.name }, 'First') | Select-Object -First 1
        }
        if (-not $dossier) {
            if ($action -eq 'workflow.onboarding.complete') { return }
            $dossier = New-JorDossierRecord -Tenant $tenant -Kind $kind -Info $info
        }
        foreach ($key in 'name', 'user', 'date', 'roleTemplate', 'ticket', 'requestedBy') {
            if ($info[$key] -and ($key -ne 'name' -or -not $dossier['name'])) { $dossier[$key] = $info[$key] }
        }
        if (-not $dossier['date']) { $dossier['date'] = [datetime]::Now.ToString('yyyy-MM-dd') }
        $dossier['runs'] = @(@($dossier['runs']).Where({ $_ })) + , ([ordered]@{ runId = $Record['runId']; action = $action; at = $Record['finishedAt'] })

        $tasks = [System.Collections.Generic.List[object]]::new()
        foreach ($task in @($dossier['tasks'])) { if ($task) { $tasks.Add($task) } }
        $finishOpen = $tasks.Where({ $_['action'] -eq 'workflow.onboarding.complete' -and -not $_['done'] }).Count -gt 0
        $mfaCheck = $tasks.Where({ $_['action'] -eq 'entra.users.authmethods.list' }).Count -gt 0
        if ($action -eq 'workflow.onboarding.complete') {
            foreach ($task in $tasks.Where({ $_['action'] -eq $action -and -not $_['done'] })) {
                $task['done'] = $true
                $task['doneAt'] = [datetime]::UtcNow.ToString('o')
                $task['doneBy'] = 'JorShell (run)'
            }
        }
        elseif ($action -eq 'workflow.onboarding' -and $dossier['user']) {
            $waiting = $rows.Where({ (Get-JorMemberValue -InputObject $_ -Name 'Onderdeel') -eq 'Wachten op mailbox' -and [string](Get-JorMemberValue -InputObject $_ -Name 'Details') -match 'Onboarding afronden' })
            if ($waiting.Count -gt 0 -and -not $finishOpen) {
                $tasks.Add((New-JorDossierTask -Text 'Onboarding afronden: distributielijsten en gedeelde mailboxen' -Due ([datetime]::Now.ToString('yyyy-MM-dd')) `
                            -Action 'workflow.onboarding.complete' -Values ([ordered]@{ User = $dossier['user']; RoleTemplate = $dossier['roleTemplate'] })))
            }
            if (-not $mfaCheck) {
                $due = [datetime]::ParseExact($dossier['date'], 'yyyy-MM-dd', [cultureinfo]::InvariantCulture).AddDays(1).ToString('yyyy-MM-dd')
                $tasks.Add((New-JorDossierTask -Text 'Controleren of de medewerker MFA heeft ingesteld' -Due $due `
                            -Action 'entra.users.authmethods.list' -Values ([ordered]@{ Users = $dossier['user'] })))
            }
        }
        $dossier['tasks'] = $tasks.ToArray()
        Save-JorDossierFile -Tenant $tenant -Dossier $dossier
    }
    finally {
        Exit-JorDossierLock -Lock $lock
    }
}
