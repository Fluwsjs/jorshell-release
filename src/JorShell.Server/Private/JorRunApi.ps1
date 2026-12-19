# Actions, runs and the audit log over the API. A run is registered by the API call, executed by
# a Pode task (Invoke-JorRunWorker) in its own pwsh process, and streamed to the browser with
# Server-Sent Events. Active runs live in a process-wide store shared by all Pode runspaces.
# Actions that change run as a WhatIf preview first; Register-JorRun enforces the rest.

$script:JorSseName = 'JorRun'

function Get-JorRunStore {
    <#
    .SYNOPSIS
        Process-wide store of active runs (run id -> entry), shared by all Pode runspaces.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $domain = [System.AppDomain]::CurrentDomain
    $store = $domain.GetData('JorShell.RunStore')
    if ($null -ne $store) {
        return $store
    }
    [System.Threading.Monitor]::Enter($domain)
    try {
        $store = $domain.GetData('JorShell.RunStore')
        if ($null -eq $store) {
            $store = [pscustomobject]@{
                Active  = [System.Collections.Concurrent.ConcurrentDictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
                # Values runs show once (run id -> queue), in memory only; see JorWorkflowApi.ps1.
                Secrets = [System.Collections.Concurrent.ConcurrentDictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
            }
            $domain.SetData('JorShell.RunStore', $store)
        }
    }
    finally {
        [System.Threading.Monitor]::Exit($domain)
    }
    $store
}

function ConvertTo-JorActionApiModel {
    <#
    .SYNOPSIS
        An action as sent to the web UI: the manifest fields, without local paths.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        $Action
    )

    $model = [ordered]@{}
    foreach ($name in 'id', 'name', 'description', 'product', 'category', 'risk', 'supportsWhatIf', 'services', 'optionalServices', 'graphScopes', 'parameters', 'output', 'assessment', 'hybrid', 'timeoutMinutes', 'icon') {
        $model[$name] = $Action.$name
    }
    $model['services'] = @($Action.services)
    $model['optionalServices'] = @($Action.optionalServices)
    $model['graphScopes'] = @($Action.graphScopes)
    $model['parameters'] = @($Action.parameters)
    $model['warnings'] = @($Action.Warnings)
    $model
}

function ConvertTo-JorRunApiModel {
    <#
    .SYNOPSIS
        A run record as sent to the web UI, with 'active' when this server is executing it.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        $Record
    )

    $model = [ordered]@{}
    $properties = if ($Record -is [System.Collections.IDictionary]) { $Record.Keys } else { $Record.PSObject.Properties.Name }
    foreach ($name in $properties) {
        if ($name -in 'ownerPid', 'ownerStartTicks', 'schema', 'events', 'PSTypeName') { continue }
        $model[$name] = if ($Record -is [System.Collections.IDictionary]) { $Record[$name] } else { $Record.$name }
    }
    $model['columns'] = @($model['columns'])
    $model['defaultColumns'] = @($model['defaultColumns'])
    $model['files'] = @($model['files'] | Where-Object { $_ })
    $model['secrets'] = Get-JorRunSecretCount -RunId ([string]$model['runId'])
    $entry = $null
    $model['active'] = (Get-JorRunStore).Active.TryGetValue([string]$model['runId'], [ref]$entry) -and $null -eq $entry.Final
    $model
}

function ConvertTo-JorRunSummary {
    <#
    .SYNOPSIS
        The payload of the 'end' event of a run.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        $Record
    )

    # Records arrive as run.json dictionaries or as JorShell.RunRecord objects.
    $read = {
        param($Source, [string]$Name)
        if ($Source -is [System.Collections.IDictionary]) { return $Source[$Name] }
        $property = $Source.PSObject.Properties[$Name]
        if ($property) { $property.Value } else { $null }
    }
    [ordered]@{
        runId      = [string](& $read $Record 'runId')
        status     = [string](& $read $Record 'status')
        rowCount   = & $read $Record 'rowCount'
        durationMs = & $read $Record 'durationMs'
        error      = & $read $Record 'error'
        whatIf     = [bool](& $read $Record 'whatIf')
        changes    = & $read $Record 'changes'
    }
}

function Send-JorRunSseEvent {
    <#
    .SYNOPSIS
        Sends an event to every browser that follows a run. Silently does nothing outside Pode.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $RunId,

        [Parameter(Mandatory)]
        [ValidateSet('log', 'end')]
        [string]
        $Type,

        [Parameter(Mandatory)]
        $Data
    )

    if (-not (Get-Command -Name 'Send-PodeSseEvent' -ErrorAction Ignore)) {
        return
    }
    try {
        $id = if ($Type -eq 'log') { [string]$Data.seq } else { '' }
        Send-PodeSseEvent -Name $script:JorSseName -Group $RunId -EventType $Type -Data (ConvertTo-Json -InputObject $Data -Compress -Depth 5) -Id $id
    }
    catch {
        Write-Verbose "SSE-event voor run $RunId niet verstuurd: $($_.Exception.Message)"
    }
}

function Resolve-JorRunErrorResult {
    <#
    .SYNOPSIS
        Maps an exception of Register-JorRun / Resolve-JorActionRequest to an API result.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [System.Exception]
        $Exception
    )

    $kind = [string]$Exception.Data['jorKind']
    $status = switch ($kind) { 'Invalid' { 400 } 'NotFound' { 404 } 'Conflict' { 409 } default { 500 } }
    $body = [ordered]@{ error = $Exception.Message }
    $problems = @($Exception.Data['problems'])
    if ($problems.Count -gt 0 -and $null -ne $problems[0]) {
        $body['problems'] = $problems
    }
    # 'change-access' (with the missing Graph permissions), 'preview-required', 'confirmation', ...
    if ($Exception.Data['code']) {
        $body['code'] = [string]$Exception.Data['code']
    }
    $scopes = @($Exception.Data['scopes'] | Where-Object { $_ })
    if ($scopes.Count -gt 0) {
        $body['scopes'] = $scopes
    }
    New-JorApiResult -StatusCode $status -Body $body
}

function Invoke-JorActionListHandler {
    [CmdletBinding()]
    param()

    $actions = [System.Collections.Generic.List[object]]::new()
    $errors = [System.Collections.Generic.List[object]]::new()
    foreach ($action in @(Get-JorAction -IncludeInvalid -WarningAction SilentlyContinue)) {
        if ($action.Valid) {
            $actions.Add((ConvertTo-JorActionApiModel -Action $action))
        }
        else {
            $errors.Add([ordered]@{ id = $action.id; problems = @($action.Problems) })
        }
    }
    New-JorApiResult -Body ([ordered]@{ actions = $actions.ToArray(); errors = $errors.ToArray() })
}

function Invoke-JorToolListHandler {
    <#
    .SYNOPSIS
        GET /api/tools: the tools of the Toolbox, with where they work and may connect.
    #>
    [CmdletBinding()]
    param()

    $tools = [System.Collections.Generic.List[object]]::new()
    $errors = [System.Collections.Generic.List[object]]::new()
    foreach ($tool in @(Get-JorAction -Kind tool -IncludeInvalid -WarningAction SilentlyContinue)) {
        if (-not $tool.Valid) {
            $errors.Add([ordered]@{ id = $tool.id; problems = @($tool.Problems) })
            continue
        }
        $model = ConvertTo-JorActionApiModel -Action $tool
        $model['target'] = @($tool.target)
        $model['network'] = $tool.network
        $model['elevation'] = $tool.elevation
        if ($tool.PSObject.Properties['references']) { $model['references'] = @($tool.references) }
        $tools.Add($model)
    }
    New-JorApiResult -Body ([ordered]@{ tools = $tools.ToArray(); errors = $errors.ToArray() })
}

function Invoke-JorRunStartHandler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        $Body
    )

    $action = [string](Get-JorApiBodyValue -Body $Body -Name 'action')
    if (-not $action) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Geef de actie op.' }
    }
    $parameters = Get-JorApiBodyValue -Body $Body -Name 'parameters'
    if ($null -ne $parameters -and $parameters -isnot [System.Collections.IDictionary] -and $parameters -isnot [System.Management.Automation.PSCustomObject]) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'parameters moet een object zijn.' }
    }
    # Actions that change: { preview: true } first, then { previewRunId, confirmation }.
    $preview = (Get-JorApiBodyValue -Body $Body -Name 'preview') -eq $true
    $previewRunId = [string](Get-JorApiBodyValue -Body $Body -Name 'previewRunId')
    $confirmation = [string](Get-JorApiBodyValue -Body $Body -Name 'confirmation')
    if ($confirmation.Length -gt 200) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'De bevestiging is te lang.' }
    }
    try {
        $run = Register-JorRun -Tenant $Id -Action $action -Parameters $parameters -Preview:$preview -PreviewRunId $previewRunId -Confirmation $confirmation
    }
    catch {
        return Resolve-JorRunErrorResult -Exception $_.Exception
    }

    $entry = [pscustomobject]@{
        RunId        = $run.RunId
        Tenant       = $run.Tenant
        Run          = $run
        Cancellation = [System.Threading.CancellationTokenSource]::new()
        Events       = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
        ProcessId    = $null
        Final        = $null
    }
    $null = (Get-JorRunStore).Active.TryAdd($run.RunId, $entry)
    $kind = if ($run.Preview) { 'Preview' } elseif ($null -ne $run.ApprovedChanges) { 'Uitvoering' } else { 'Run' }
    Write-JorLog -Message ("{0} {1} gestart: {2} voor {3}." -f $kind, $run.RunId, $run.Action, $run.Tenant)
    New-JorApiResult -StatusCode 202 -Body ([ordered]@{ run = ConvertTo-JorRunApiModel -Record $run.State.Record })
}

function Invoke-JorRunListHandler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id
    )

    # '_local': the tool runs of this computer (only via /api/tools, see Invoke-JorApiHandler).
    if ($Id -cne '_local' -and -not (Find-JorTenantProfile -Id $Id)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    $runs = @(Get-JorRun -Tenant $Id.ToLowerInvariant() -First 200 | ForEach-Object { ConvertTo-JorRunApiModel -Record $_ })
    New-JorApiResult -Body ([ordered]@{ runs = $runs })
}

function Invoke-JorRunningListHandler {
    <#
    .SYNOPSIS
        GET /api/runs/running: the runs that are busy now, over all tenants (the top bar indicator).
    #>
    [CmdletBinding()]
    param()

    # shortcut: reads the newest 20 runs per tenant; a run with 20 newer runs after it is missed, raise -First if that happens.
    $running = @(Get-JorTenant -WarningAction SilentlyContinue | ForEach-Object {
            Get-JorRun -Tenant ([string]$_.id).ToLowerInvariant() -First 20 -WarningAction SilentlyContinue
        } | Where-Object { $_.status -eq 'running' } | Sort-Object -Property @{ Expression = { [string]$_.startedAt }; Descending = $true })
    New-JorApiResult -Body ([ordered]@{ runs = @($running | ForEach-Object { ConvertTo-JorRunApiModel -Record $_ }) })
}

function Invoke-JorRunGetHandler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $RunId
    )

    $record = Get-JorRun -Tenant $Id.ToLowerInvariant() -RunId $RunId -IncludeLog
    if (-not $record) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = 'Deze run bestaat niet (meer).' }
    }
    New-JorApiResult -Body ([ordered]@{ run = ConvertTo-JorRunApiModel -Record $record; events = @($record.events) })
}

function Invoke-JorRunResultHandler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $RunId
    )

    $raw = Get-JorRunResult -Tenant $Id.ToLowerInvariant() -RunId $RunId -Raw
    if (-not $raw) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = 'Deze run heeft geen resultaat.' }
    }
    $result = New-JorApiResult
    $result | Add-Member -NotePropertyName 'RawJson' -NotePropertyValue $raw
    $result
}

function Invoke-JorRunExportHandler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $RunId,

        [string]
        $Format
    )

    $map = @{ csv = 'Csv'; xlsx = 'Excel'; excel = 'Excel'; json = 'Json' }
    $key = ([string]$Format).ToLowerInvariant()
    if (-not $map.ContainsKey($key)) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Kies csv, xlsx of json.' }
    }
    try {
        $file = Export-JorRunResult -Tenant $Id.ToLowerInvariant() -RunId $RunId -Format $map[$key]
    }
    catch [System.Management.Automation.ItemNotFoundException] {
        return New-JorApiResult -StatusCode 404 -Body @{ error = $_.Exception.Message }
    }
    catch [System.InvalidOperationException] {
        return New-JorApiResult -StatusCode 409 -Body @{ error = $_.Exception.Message }
    }
    Write-JorAudit -Tenant $Id.ToLowerInvariant() -Action 'jorshell.run.export' -Parameters @{ runId = $RunId; format = $map[$key] } -Result Success -Detail $file.FileName
    $result = New-JorApiResult
    $result | Add-Member -NotePropertyName 'File' -NotePropertyValue $file
    $result
}

function Invoke-JorRunCancelHandler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $RunId
    )

    $entry = $null
    if (-not (Get-JorRunStore).Active.TryGetValue($RunId, [ref]$entry) -or $entry.Tenant -ne $Id.ToLowerInvariant()) {
        return New-JorApiResult -StatusCode 409 -Body @{ error = 'Deze run loopt niet (meer).' }
    }
    if ($null -ne $entry.Final) {
        return New-JorApiResult -StatusCode 409 -Body @{ error = 'Deze run is al afgerond.' }
    }
    $entry.Cancellation.Cancel()
    Write-JorLog -Level Warn -Message "Run $RunId wordt gestopt op verzoek van de gebruiker."
    New-JorApiResult -StatusCode 202 -Body @{ cancelling = $true }
}

function Close-JorActiveRun {
    <#
    .SYNOPSIS
        Stops every active run of this server (when it shuts down) and finishes their records.
    #>
    [CmdletBinding()]
    param()

    $store = Get-JorRunStore
    foreach ($entry in @($store.Active.Values)) {
        try { $entry.Cancellation.Cancel() } catch { Write-Verbose $_.Exception.Message }
        if ($entry.ProcessId) {
            Stop-Process -Id $entry.ProcessId -Force -ErrorAction SilentlyContinue
        }
    }
    $store.Active.Clear()
    $null = @(Repair-JorInterruptedRun -IncludeCurrentProcess)
}

function Invoke-JorAuditListHandler {
    <#
    .SYNOPSIS
        Audit records for the audit log viewer, newest first.
    .DESCRIPTION
        Query: tenant, kind (read,preview,change,admin), result (success,failed,cancelled,blocked),
        search, from and to (ISO 8601), limit (1-2000, default 500).
    #>
    [CmdletBinding()]
    param(
        [System.Collections.IDictionary]
        $Query = @{}
    )

    $source = $Query
    $value = { param([string]$Name) [string](Get-JorApiBodyValue -Body $source -Name $Name) }
    $filter = @{}
    $tenant = & $value 'tenant'
    if ($tenant) {
        if ($tenant -notmatch '^[a-z0-9-]{1,40}$') {
            return New-JorApiResult -StatusCode 400 -Body @{ error = 'Ongeldig tenant-id.' }
        }
        $filter['Tenant'] = $tenant
    }
    $kinds = @{ read = 'Read'; preview = 'Preview'; change = 'Change'; admin = 'Admin' }
    $results = @{ success = 'Success'; failed = 'Failed'; cancelled = 'Cancelled'; blocked = 'Blocked' }
    foreach ($pair in @(@('kind', 'Kind', $kinds), @('result', 'Result', $results))) {
        $text = & $value $pair[0]
        if (-not $text) { continue }
        $items = @($text.ToLowerInvariant() -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $unknown = @($items | Where-Object { -not $pair[2].ContainsKey($_) })
        if ($unknown.Count -gt 0) {
            return New-JorApiResult -StatusCode 400 -Body @{ error = "Onbekende waarde '$($unknown[0])' voor $($pair[0])." }
        }
        $filter[$pair[1]] = @($items | ForEach-Object { $pair[2][$_] })
    }
    $search = & $value 'search'
    if ($search) {
        $filter['Search'] = $search.Substring(0, [Math]::Min(200, $search.Length))
    }
    foreach ($name in 'from', 'to') {
        $text = & $value $name
        if (-not $text) { continue }
        $moment = [datetime]::MinValue
        if (-not [datetime]::TryParse($text, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$moment)) {
            return New-JorApiResult -StatusCode 400 -Body @{ error = "Ongeldige datum voor ${name}: $text" }
        }
        $filter[$(if ($name -eq 'from') { 'From' } else { 'To' })] = $moment
    }
    $limit = 500
    $limitText = & $value 'limit'
    if ($limitText -and (-not [int]::TryParse($limitText, [ref]$limit) -or $limit -lt 1 -or $limit -gt 2000)) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'limit moet tussen 1 en 2000 liggen.' }
    }

    $all = @(Get-JorAuditEntry @filter -WarningAction SilentlyContinue)
    $newest = [System.Collections.Generic.List[object]]::new()
    for ($index = $all.Count - 1; $index -ge 0 -and $newest.Count -lt $limit; $index--) {
        $newest.Add($all[$index])
    }
    New-JorApiResult -Body ([ordered]@{ entries = $newest.ToArray(); total = $all.Count; truncated = $all.Count -gt $limit })
}
