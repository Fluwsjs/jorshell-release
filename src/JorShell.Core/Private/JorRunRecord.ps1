# Run history: data/<tenant>/runs/<runId>/ with run.json (the record), events.jsonl (the log)
# and result.json (columns and rows). Every run ends with exactly one audit record, written
# by Complete-JorRunRecord. Runs that have not finished keep a marker in data/runs-active, so
# a run that was interrupted (JorShell closed, process killed) can be finalized later.

$script:JorRunIdPattern = '^\d{8}-\d{6}-[0-9a-f]{6}$'

# Handlers of Write-JorSecret and Publish-JorRunFile: set by the run process
# (Runner/JorShell.Runner.ps1) and, for files, by a console run (Invoke-JorAction).
$script:JorSecretHandler = $null
$script:JorFileHandler = $null
$script:JorConsoleRunState = $null

function New-JorRunId {
    <#
    .SYNOPSIS
        A new run id: UTC time plus a random suffix, so folders sort chronologically.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an id only.')]
    [CmdletBinding()]
    [OutputType([string])]
    param()

    '{0}-{1}' -f [datetime]::UtcNow.ToString('yyyyMMdd-HHmmss'), [System.Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(3)).ToLowerInvariant()
}

function Write-JorJsonFile {
    <#
    .SYNOPSIS
        Writes JSON to a file atomically (temporary file, then replace), UTF-8 without BOM.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path,

        [Parameter(Mandatory)]
        [AllowNull()]
        $Value,

        [int]
        $Depth = 10,

        [switch]
        $Compress
    )

    $json = ConvertTo-Json -InputObject $Value -Depth $Depth -Compress:$Compress
    $temp = '{0}.{1}.tmp' -f $Path, [guid]::NewGuid().ToString('N')
    [System.IO.File]::WriteAllText($temp, $json, [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::Move($temp, $Path, $true)
}

function Get-JorRunOwner {
    <#
    .SYNOPSIS
        Identifies the current process (id plus start time, so a reused process id is not mistaken for it).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $process = [System.Diagnostics.Process]::GetCurrentProcess()
    [pscustomobject]@{ ProcessId = $process.Id; StartTicks = $process.StartTime.ToUniversalTime().Ticks }
}

function Test-JorRunOwnerAlive {
    <#
    .SYNOPSIS
        True when the process that owns a running run still exists.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        $Record
    )

    $ownerPid = Get-JorMemberValue -InputObject $Record -Name 'ownerPid'
    $ownerTicks = Get-JorMemberValue -InputObject $Record -Name 'ownerStartTicks'
    if (-not $ownerPid) {
        return $false
    }
    try {
        $process = [System.Diagnostics.Process]::GetProcessById([int]$ownerPid)
        return $process.StartTime.ToUniversalTime().Ticks -eq [long]$ownerTicks
    }
    catch {
        return $false
    }
}

function Get-JorRunFolder {
    <#
    .SYNOPSIS
        Folder of one run: data/<tenant>/runs/<runId>.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [string]
        $RunId,

        [switch]
        $Create
    )

    if ($RunId -notmatch $script:JorRunIdPattern) {
        throw [System.ArgumentException]::new("Ongeldig run-id '$RunId'.")
    }
    Get-JorTenantDataPath -Tenant $Tenant -ChildPath "runs/$RunId" -Create:$Create
}

function ConvertTo-JorRunState {
    <#
    .SYNOPSIS
        The in-memory state of a run that is being written: its record, folder and event counter.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.Specialized.OrderedDictionary]
        $Record,

        [Parameter(Mandatory)]
        [string]
        $Folder,

        [int]
        $EventCount = 0
    )

    [pscustomobject]@{
        PSTypeName = 'JorShell.RunState'
        Record     = $Record
        Folder     = $Folder
        EventCount = $EventCount
        Completed  = $false
        Lock       = [object]::new()
    }
}

function Initialize-JorRunRecord {
    <#
    .SYNOPSIS
        Creates the run folder with run.json (status running) and the active-run marker.
    #>
    [CmdletBinding()]
    [OutputType('JorShell.RunState')]
    param(
        [Parameter(Mandatory)]
        $TenantProfile,

        [Parameter(Mandatory)]
        $Action,

        [System.Collections.IDictionary]
        $Values = @{},

        [Parameter(Mandatory)]
        [ValidateSet('web', 'console')]
        [string]
        $Source,

        [Parameter(Mandatory)]
        [ValidateSet('delegated', 'app', 'none')]
        [string]
        $AuthMode,

        [string]
        $Account,

        # A WhatIf preview of an action that changes.
        [switch]
        $Preview,

        # The preview this execution carries out.
        [string]
        $PreviewRunId,

        # Use this id instead of a new one (the id was needed before the record existed).
        [string]
        $RunId
    )

    $runId = if ($RunId) { $RunId } else { New-JorRunId }
    $folder = Get-JorRunFolder -Tenant $TenantProfile.id -RunId $runId -Create
    $identity = Get-JorIdentity
    $owner = Get-JorRunOwner
    $record = [ordered]@{
        schema         = 1
        runId          = $runId
        tenant         = $TenantProfile.id
        tenantName     = $TenantProfile.displayName
        tenantDomain   = $TenantProfile.primaryDomain
        tenantGuid     = $TenantProfile.tenantId
        action         = $Action.id
        actionName     = $Action.name
        product        = $Action.product
        category       = $Action.category
        risk           = $Action.risk
        parameters     = ConvertTo-JorRedactedValue -InputObject ([System.Collections.IDictionary]$Values)
        parametersHash = Get-JorParameterHash -Values $Values
        whatIf         = [bool]$Preview
        previewRunId   = if ($PreviewRunId) { $PreviewRunId } else { $null }
        changes        = $null
        source         = $Source
        authMode       = $AuthMode
        account        = if ($Account) { $Account } else { $null }
        user           = $identity.User
        computer       = $identity.Computer
        status         = 'running'
        startedAt      = [datetime]::UtcNow.ToString('o')
        finishedAt     = $null
        durationMs     = $null
        rowCount       = $null
        truncated      = $false
        columns        = @()
        defaultColumns = @($Action.output.defaultColumns)
        files          = @()
        error          = $null
        ownerPid       = $owner.ProcessId
        ownerStartTicks = $owner.StartTicks
    }
    Write-JorJsonFile -Path (Join-Path $folder 'run.json') -Value $record

    $markers = (Get-JorConfig).ActiveRunsPath
    if (-not (Test-Path -LiteralPath $markers)) {
        $null = New-Item -ItemType Directory -Path $markers -Force
    }
    Write-JorJsonFile -Path (Join-Path $markers "$runId.json") -Value ([ordered]@{ tenant = $TenantProfile.id; runId = $runId }) -Compress

    ConvertTo-JorRunState -Record $record -Folder $folder
}

function Add-JorRunFile {
    <#
    .SYNOPSIS
        Copies a file that a run publishes (Publish-JorRunFile) into the run folder (files/) and
        lists it in the run record, so the web app can offer it as a download.
    .OUTPUTS
        The file entry ({ name, size }), or $null when the file does not exist.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.RunState')]
        $State,

        [Parameter(Mandatory)]
        [string]
        $Path,

        [string]
        $Name
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Write-JorLog -Level Warn -Message "Bestand '$Path' bestaat niet en is niet bij de run gezet."
        return $null
    }
    if (-not $Name) {
        $Name = [System.IO.Path]::GetFileName($Path)
    }
    # Only a plain file name: no folders, no odd characters.
    $extension = [System.IO.Path]::GetExtension($Name) -replace '[^A-Za-z0-9.]', ''
    $base = [System.IO.Path]::GetFileNameWithoutExtension($Name) -replace '[^A-Za-z0-9._-]+', '-'
    $base = $base.Trim('-', '.')
    if (-not $base) { $base = 'bestand' }
    if ($base.Length -gt 100) { $base = $base.Substring(0, 100) }
    $folder = Join-Path $State.Folder 'files'
    if (-not (Test-Path -LiteralPath $folder)) {
        $null = New-Item -ItemType Directory -Path $folder -Force
    }
    $fileName = "$base$extension"
    $counter = 2
    while (Test-Path -LiteralPath (Join-Path $folder $fileName)) {
        $fileName = "$base-$counter$extension"
        $counter++
    }
    $target = Join-Path $folder $fileName
    Copy-Item -LiteralPath $Path -Destination $target
    $entry = [ordered]@{ name = $fileName; size = (Get-Item -LiteralPath $target).Length }
    [System.Threading.Monitor]::Enter($State.Lock)
    try {
        $State.Record.files = @(@($State.Record.files) + $entry)
    }
    finally {
        [System.Threading.Monitor]::Exit($State.Lock)
    }
    Write-JorLog -Message "Bestand bij de run gezet: $fileName."
    $entry
}

function Add-JorRunEvent {
    <#
    .SYNOPSIS
        Appends one log line to events.jsonl of a run and returns it with its sequence number.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.RunState')]
        $State,

        [ValidateSet('Info', 'Warn', 'Error')]
        [string]
        $Level = 'Info',

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Message,

        [string]
        $Timestamp,

        # A change of Invoke-JorChange: { target, operation, status, error }.
        [System.Collections.IDictionary]
        $Change,

        # A workflow step of Invoke-JorWorkflowStep: { number, name, status, detail }.
        [System.Collections.IDictionary]
        $Step
    )

    if ($Message.Length -gt 4000) {
        $Message = $Message.Substring(0, 4000) + '...'
    }
    $line = [ordered]@{
        timestamp = if ($Timestamp) { $Timestamp } else { [datetime]::UtcNow.ToString('o') }
        level     = $Level
        message   = $Message
    }
    if ($Change) {
        $line['change'] = $Change
    }
    if ($Step) {
        $line['step'] = $Step
    }
    [System.Threading.Monitor]::Enter($State.Lock)
    try {
        Add-JorJsonLine -Path (Join-Path $State.Folder 'events.jsonl') -Line ($line | ConvertTo-Json -Compress -Depth 4) -MutexName "JorShell.Run.$($State.Record.runId)"
        $State.EventCount++
        $seq = $State.EventCount
    }
    finally {
        [System.Threading.Monitor]::Exit($State.Lock)
    }
    $runEvent = [ordered]@{ seq = $seq; timestamp = $line.timestamp; level = $Level; message = $Message }
    if ($Change) {
        $runEvent['change'] = $Change
    }
    if ($Step) {
        $runEvent['step'] = $Step
    }
    $runEvent
}

function Read-JorRunEvent {
    <#
    .SYNOPSIS
        Reads events.jsonl of a run; the sequence number is the line number.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Folder
    )

    $file = Join-Path $Folder 'events.jsonl'
    if (-not (Test-Path -LiteralPath $file)) {
        return
    }
    $seq = 0
    foreach ($line in [System.IO.File]::ReadLines($file)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $seq++
        try {
            $entry = $line | ConvertFrom-Json -DateKind String
            $runEvent = [ordered]@{ seq = $seq; timestamp = [string]$entry.timestamp; level = [string]$entry.level; message = [string]$entry.message }
            # Web runs store 'change'; console runs store the whole log entry with 'data.change'.
            $change = ConvertTo-JorRunChange -InputObject $entry
            if ($change) {
                $runEvent['change'] = $change
            }
            $step = ConvertTo-JorRunStep -InputObject $entry
            if ($step) {
                $runEvent['step'] = $step
            }
            $runEvent
        }
        catch {
            Write-Verbose "Onleesbare logregel $seq in ${file}."
        }
    }
}

function Read-JorRunRecord {
    <#
    .SYNOPSIS
        Reads run.json of a run as an ordered dictionary, or returns $null when it does not exist.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Folder
    )

    $file = Join-Path $Folder 'run.json'
    if (-not (Test-Path -LiteralPath $file)) {
        return $null
    }
    $raw = Get-Content -LiteralPath $file -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -DateKind String
    $record = [ordered]@{}
    foreach ($key in $raw.Keys) {
        $record[$key] = $raw[$key]
    }
    $record
}

function Complete-JorRunRecord {
    <#
    .SYNOPSIS
        Finishes a run: writes result.json and the final run.json, removes the active marker and
        writes the audit record. Does nothing when the run was already completed.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.RunState')]
        $State,

        [Parameter(Mandatory)]
        [ValidateSet('success', 'failed', 'cancelled')]
        [string]
        $Status,

        [string]
        $ErrorMessage,

        $Table,

        [long]
        $DurationMs = -1
    )

    [System.Threading.Monitor]::Enter($State.Lock)
    try {
        if ($State.Completed) {
            return $State.Record
        }
        $State.Completed = $true
    }
    finally {
        [System.Threading.Monitor]::Exit($State.Lock)
    }

    $record = $State.Record
    $finished = [datetime]::UtcNow
    if ($DurationMs -lt 0) {
        $DurationMs = [long]($finished - [datetime]::Parse($record.startedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()).TotalMilliseconds
    }

    $rows = @()
    if ($null -ne $Table) {
        $columns = @(Get-JorMemberValue -InputObject $Table -Name 'columns')
        $rows = @(Get-JorMemberValue -InputObject $Table -Name 'rows')
        $stored = [ordered]@{ columns = $columns; rows = $rows }
        # Diagnoses (output.type 'checks') also keep their check results with the raw evidence.
        $checks = Get-JorMemberValue -InputObject $Table -Name 'checks'
        if ($null -ne $checks) { $stored['checks'] = @($checks) }
        Write-JorJsonFile -Path (Join-Path $State.Folder 'result.json') -Value $stored -Depth $(if ($null -ne $checks) { 14 } else { 5 }) -Compress
        $record.columns = $columns
        $record.rowCount = $rows.Count
        $record.truncated = [bool](Get-JorMemberValue -InputObject $Table -Name 'truncated')
    }
    $record.status = $Status
    $record.finishedAt = $finished.ToString('o')
    $record.durationMs = $DurationMs
    $record.error = if ($ErrorMessage) { $ErrorMessage } else { $null }
    $changes = $null
    if ($record.Contains('risk') -and $record.risk -ne 'read') {
        # From the log, so changes made before a failure or a stop are counted too.
        $changes = Get-JorRunChangeSummary -Folder $State.Folder
        $record['changes'] = $changes
    }
    Write-JorJsonFile -Path (Join-Path $State.Folder 'run.json') -Value $record

    $marker = Join-Path (Get-JorConfig).ActiveRunsPath "$($record.runId).json"
    Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue

    $isPreview = $record.Contains('whatIf') -and $record.whatIf -eq $true
    $auditResult = switch ($Status) { 'success' { 'Success' } 'cancelled' { 'Cancelled' } default { 'Failed' } }
    $detail = switch ($Status) {
        'success' {
            if ($isPreview) { 'Preview: {0} wijziging(en) gepland, via {1}' -f $changes.planned, $record.source }
            elseif ($changes) { '{0} wijziging(en) uitgevoerd, via {1}' -f $changes.done, $record.source }
            else { '{0} rij(en), via {1}' -f $record.rowCount, $record.source }
        }
        'cancelled' { "Gestopt, via $($record.source)" }
        default { $ErrorMessage }
    }
    if ($changes -and -not $isPreview -and $Status -ne 'success') {
        $detail = '{0} ({1} wijziging(en) al uitgevoerd)' -f $detail, $changes.done
    }
    if ($changes -and $changes.skipped -gt 0) {
        $detail = '{0}; {1} overgeslagen omdat ze niet in de preview stonden' -f $detail, $changes.skipped
    }
    $previewRunId = if ($record.Contains('previewRunId')) { [string]$record.previewRunId } else { '' }
    Write-JorAudit -Tenant $record.tenant -Action $record.action -Parameters $record.parameters -IsWhatIf $isPreview -Result $auditResult `
        -DurationMs $DurationMs -RunId $record.runId -Detail $detail -Risk ([string]$record.risk) -Changes $changes -PreviewRunId $previewRunId
    if (-not $isPreview -and $Status -eq 'success' -and $record.action -in $script:JorDossierActions) {
        # After the run and its audit record: a dossier that cannot be written never fails the run.
        try { Add-JorDossierRun -Record $record -Rows $rows }
        catch { Write-JorLog -Level Warning -Message "Het on/offboardingdossier is niet bijgewerkt: $($_.Exception.Message)" }
    }
    $record
}

function ConvertTo-JorRunRecordObject {
    <#
    .SYNOPSIS
        A run record as returned to callers: without process details, and a running run whose
        process no longer exists shown as 'interrupted'.
    #>
    [CmdletBinding()]
    [OutputType('JorShell.RunRecord')]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Record
    )

    $out = [ordered]@{ PSTypeName = 'JorShell.RunRecord' }
    foreach ($key in $Record.Keys) {
        if ($key -notin 'ownerPid', 'ownerStartTicks', 'schema', 'parametersHash') { $out[$key] = $Record[$key] }
    }
    # Runs recorded by JorShell 0.3 have no whatIf/previewRunId/changes.
    foreach ($key in 'whatIf', 'previewRunId', 'changes') {
        if (-not $out.Contains($key)) { $out[$key] = if ($key -eq 'whatIf') { $false } else { $null } }
    }
    if ($out['status'] -eq 'running' -and -not (Test-JorRunOwnerAlive -Record $Record)) {
        $out['status'] = 'interrupted'
    }
    [pscustomobject]$out
}