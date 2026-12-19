# Changes of actions (Invoke-JorChange) and the bond between a WhatIf preview and its execution.
#
# An action with risk change or destructive always runs twice: first as a preview (-WhatIf,
# Reader role, nothing changes), then, after confirmation, as the execution (Operator role).
# The execution must name a successful preview of the same action with the same parameters,
# at most $JorPreviewMaxMinutes old, that was not executed before. It only performs the
# changes that the preview planned.

$script:JorPreviewMaxMinutes = 30
$script:JorChangeStatuses = @('planned', 'done', 'skipped', 'failed', 'declined')

function ConvertTo-JorChangeKey {
    <#
    .SYNOPSIS
        The key that identifies one change in a preview and in its execution.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Target,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Operation
    )

    "$Operation`n$Target"
}

function Get-JorChangeLabel {
    <#
    .SYNOPSIS
        Dutch label of a change status.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('planned', 'done', 'skipped', 'failed', 'declined')]
        [string]
        $Status
    )

    switch ($Status) {
        'planned' { 'Gepland' }
        'done' { 'Uitgevoerd' }
        'skipped' { 'Overgeslagen: stond niet in de preview' }
        'failed' { 'Mislukt' }
        'declined' { 'Niet uitgevoerd' }
    }
}

function Write-JorChangeEvent {
    <#
    .SYNOPSIS
        Counts a change in the context and writes it to the log with its details in Data.change.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $Target,

        [Parameter(Mandatory)]
        [string]
        $Operation,

        [Parameter(Mandatory)]
        [ValidateSet('planned', 'done', 'skipped', 'failed', 'declined')]
        [string]
        $Status,

        [string]
        $ErrorMessage
    )

    $JorContext.Changes[$Status] = [int]$JorContext.Changes[$Status] + 1
    $level = switch ($Status) { 'failed' { 'Error' } 'skipped' { 'Warn' } default { 'Info' } }
    $message = '{0}: {1}: {2}' -f (Get-JorChangeLabel -Status $Status), $Operation, $Target
    if ($ErrorMessage) {
        $message += " ($ErrorMessage)"
    }
    $change = [ordered]@{ target = $Target; operation = $Operation; status = $Status; error = if ($ErrorMessage) { $ErrorMessage } else { $null } }
    Write-JorLog -Level $level -Message $message -Data @{ change = $change }
}

function ConvertTo-JorRunChange {
    <#
    .SYNOPSIS
        The change of a log entry or run event (its 'change' or 'data.change'), or $null.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [AllowNull()]
        $InputObject
    )

    if ($null -eq $InputObject) {
        return $null
    }
    $change = Get-JorMemberValue -InputObject $InputObject -Name 'change'
    if ($null -eq $change) {
        $data = Get-JorMemberValue -InputObject $InputObject -Name 'data'
        if ($null -ne $data) {
            $change = Get-JorMemberValue -InputObject $data -Name 'change'
        }
    }
    if ($null -eq $change) {
        return $null
    }
    $status = [string](Get-JorMemberValue -InputObject $change -Name 'status')
    if ($status -notin $script:JorChangeStatuses) {
        return $null
    }
    $errorText = Get-JorMemberValue -InputObject $change -Name 'error'
    [ordered]@{
        target    = [string](Get-JorMemberValue -InputObject $change -Name 'target')
        operation = [string](Get-JorMemberValue -InputObject $change -Name 'operation')
        status    = $status
        error     = if ($errorText) { [string]$errorText } else { $null }
    }
}

function ConvertTo-JorRunStep {
    <#
    .SYNOPSIS
        The workflow step of a log entry or run event (its 'step' or 'data.step'), or $null.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [AllowNull()]
        $InputObject
    )

    if ($null -eq $InputObject) {
        return $null
    }
    $step = Get-JorMemberValue -InputObject $InputObject -Name 'step'
    if ($null -eq $step) {
        $data = Get-JorMemberValue -InputObject $InputObject -Name 'data'
        if ($null -ne $data) {
            $step = Get-JorMemberValue -InputObject $data -Name 'step'
        }
    }
    if ($null -eq $step) {
        return $null
    }
    $status = [string](Get-JorMemberValue -InputObject $step -Name 'status')
    if ($status -notin 'Running', 'Done', 'Skipped', 'Planned', 'Failed', 'NotRun') {
        return $null
    }
    $detail = Get-JorMemberValue -InputObject $step -Name 'detail'
    [ordered]@{
        number = [int](Get-JorMemberValue -InputObject $step -Name 'number')
        name   = [string](Get-JorMemberValue -InputObject $step -Name 'name')
        status = $status
        detail = if ($detail) { [string]$detail } else { $null }
    }
}

function Get-JorRunChangeSummary {
    <#
    .SYNOPSIS
        Counts the changes of a run per status from its events.jsonl.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Folder
    )

    $summary = [ordered]@{ planned = 0; done = 0; skipped = 0; failed = 0; declined = 0 }
    foreach ($runEvent in @(Read-JorRunEvent -Folder $Folder)) {
        if ($runEvent['change']) {
            $summary[$runEvent['change'].status]++
        }
    }
    $summary
}

function Get-JorParameterHash {
    <#
    .SYNOPSIS
        SHA-256 of the typed parameters of a run, so an execution can be matched to its preview
        without storing secret values.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [System.Collections.IDictionary]
        $Values
    )

    $sorted = [ordered]@{}
    if ($Values) {
        foreach ($key in @($Values.Keys | ForEach-Object { [string]$_ } | Sort-Object)) {
            $sorted[$key] = $Values[$key]
        }
    }
    $json = ConvertTo-Json -InputObject $sorted -Compress -Depth 5
    [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($json))).ToLowerInvariant()
}

function Resolve-JorPreviewApproval {
    <#
    .SYNOPSIS
        Checks that an execution may run on the basis of a preview and returns the changes that
        preview planned. Refusals are audited as Blocked and thrown as New-JorRunError.
    .DESCRIPTION
        The preview must be a successful WhatIf run of the same action in the same tenant (tenant
        GUID and authentication mode unchanged), with the same parameters, at most $JorPreviewMaxMinutes minutes old, with at least one planned
        change and not executed before. With -RequireConfirmation, a destructive action also
        needs the display name of the tenant typed in -Confirmation.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $TenantProfile,

        [Parameter(Mandatory)]
        $Action,

        [AllowNull()]
        [System.Collections.IDictionary]
        $Values,

        [AllowEmptyString()]
        [string]
        $PreviewRunId,

        [AllowEmptyString()]
        [string]
        $Confirmation,

        # How the execution signs in; it must match the preview's.
        [Parameter(Mandatory)]
        [ValidateSet('delegated', 'app', 'none')]
        [string]
        $AuthMode,

        [switch]
        $RequireConfirmation
    )

    $refuse = {
        param([string]$Kind, [string]$Message, [string]$Code, [object[]]$Problems = @())
        Write-JorAudit -Tenant $TenantProfile.id -Action $Action.id -Parameters (ConvertTo-JorRedactedValue -InputObject $Values) -IsWhatIf $false `
            -Result 'Blocked' -Risk $Action.risk -PreviewRunId $PreviewRunId -Detail $Message
        Write-JorLog -Level Warn -Message "Uitvoeren van '$($Action.name)' in $($TenantProfile.displayName) geweigerd: $Message"
        New-JorRunError -Kind $Kind -Message $Message -Code $Code -Problems $Problems
    }

    if (-not $PreviewRunId) {
        throw (& $refuse 'Conflict' "Maak eerst een WhatIf-preview van '$($Action.name)'; pas daarna kun je uitvoeren." 'preview-required')
    }
    if ($PreviewRunId -notmatch $script:JorRunIdPattern) {
        throw (& $refuse 'Invalid' "Ongeldig preview-id '$PreviewRunId'." 'preview-invalid')
    }
    $folder = Get-JorRunFolder -Tenant $TenantProfile.id -RunId $PreviewRunId
    $preview = Read-JorRunRecord -Folder $folder
    if (-not $preview) {
        throw (& $refuse 'Conflict' 'De preview bestaat niet (meer). Maak een nieuwe preview.' 'preview-invalid')
    }
    if ($preview['action'] -ne $Action.id -or $preview['whatIf'] -ne $true) {
        throw (& $refuse 'Conflict' "Run $PreviewRunId is geen preview van '$($Action.name)'." 'preview-invalid')
    }
    # Empty equals empty: _local has tenantId ''. Only a missing key is invalid.
    $sameTenant = $preview.Contains('tenantGuid') -and
        [string]::Equals(([string]$preview['tenantGuid']).Trim(), ([string]$TenantProfile.tenantId).Trim(), [System.StringComparison]::OrdinalIgnoreCase)
    if (-not $sameTenant -or -not $preview.Contains('authMode') -or [string]$preview['authMode'] -ne $AuthMode) {
        throw (& $refuse 'Conflict' 'Het tenantprofiel is gewijzigd sinds de preview (tenant-ID of aanmeldwijze). Maak een nieuwe preview.' 'preview-invalid')
    }
    if ($preview['status'] -ne 'success') {
        $message = if ($preview['status'] -eq 'running') { 'De preview loopt nog; wacht tot hij klaar is.' } else { 'De preview is niet geslaagd. Maak een nieuwe preview.' }
        throw (& $refuse 'Conflict' $message 'preview-invalid')
    }
    if ($preview['parametersHash'] -ne (Get-JorParameterHash -Values $Values)) {
        throw (& $refuse 'Conflict' 'De parameters wijken af van de preview. Maak een nieuwe preview met deze parameters.' 'preview-invalid')
    }
    if (-not (Test-JorPreviewFresh -FinishedAt $preview['finishedAt'])) {
        throw (& $refuse 'Conflict' (Get-JorPreviewExpiredMessage) 'preview-expired')
    }
    $executed = Join-Path $folder 'executed.json'
    if (Test-Path -LiteralPath $executed) {
        throw (& $refuse 'Conflict' 'Deze preview is al uitgevoerd. Maak een nieuwe preview om opnieuw uit te voeren.' 'preview-used')
    }

    $approved = [System.Collections.Generic.List[object]]::new()
    foreach ($runEvent in @(Read-JorRunEvent -Folder $folder)) {
        $change = $runEvent['change']
        if ($change -and $change.status -eq 'planned') {
            $approved.Add([ordered]@{ target = $change.target; operation = $change.operation })
        }
    }
    if ($approved.Count -eq 0) {
        throw (& $refuse 'Conflict' 'De preview toont geen wijzigingen: er is niets uit te voeren.' 'preview-empty')
    }

    if ($RequireConfirmation -and $Action.risk -eq 'destructive') {
        if (-not [string]::Equals(([string]$Confirmation).Trim(), $TenantProfile.displayName.Trim(), [System.StringComparison]::OrdinalIgnoreCase)) {
            $message = "Typ ter bevestiging de naam van de tenant: $($TenantProfile.displayName)."
            throw (& $refuse 'Invalid' $message 'confirmation' @([ordered]@{ field = 'confirmation'; message = $message }))
        }
    }

    [pscustomobject]@{
        PreviewRunId      = $PreviewRunId
        Folder            = $folder
        Approved          = $approved.ToArray()
        PreviewFinishedAt = ConvertTo-JorPreviewTime -Value $preview['finishedAt']
    }
}

function ConvertTo-JorPreviewTime {
    <#
    .SYNOPSIS
        The finish time of a preview in UTC, or $null when it is missing or unreadable.
    #>
    [CmdletBinding()]
    [OutputType([datetime])]
    param(
        [AllowNull()]
        [object]
        $Value
    )

    if ($Value -is [datetime]) { return $Value.ToUniversalTime() }
    $parsed = [datetime]::MinValue
    if ([datetime]::TryParse([string]$Value, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$parsed)) {
        return $parsed.ToUniversalTime()
    }
    $null
}

function Test-JorPreviewFresh {
    <#
    .SYNOPSIS
        Whether a preview that finished at -FinishedAt is at most $JorPreviewMaxMinutes old.
        Never throws: a missing or unreadable time counts as expired.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [object]
        $FinishedAt
    )

    $finished = ConvertTo-JorPreviewTime -Value $FinishedAt
    if ($null -eq $finished) { return $false }
    ([datetime]::UtcNow - $finished).TotalMinutes -le $script:JorPreviewMaxMinutes
}

function Get-JorPreviewExpiredMessage {
    <#
    .SYNOPSIS
        The Dutch message for an expired preview, the same at approval and at the start of the run.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    "De preview is ouder dan $($script:JorPreviewMaxMinutes) minuten. Maak een nieuwe preview: de tenant kan intussen veranderd zijn."
}

function Lock-JorPreview {
    <#
    .SYNOPSIS
        Marks a preview as executed by the given run. Only one execution can claim a preview:
        a second claim throws a Conflict.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Folder,

        [Parameter(Mandatory)]
        [string]
        $RunId
    )

    $json = ConvertTo-Json -InputObject ([ordered]@{ runId = $RunId; at = [datetime]::UtcNow.ToString('o') }) -Compress
    try {
        $stream = [System.IO.File]::Open((Join-Path $Folder 'executed.json'), [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    }
    catch {
        if ((Get-JorInnerException -Exception $_.Exception) -is [System.IO.IOException]) {
            throw (New-JorRunError -Kind Conflict -Code 'preview-used' -Message 'Deze preview is al uitgevoerd. Maak een nieuwe preview om opnieuw uit te voeren.')
        }
        throw
    }
    try {
        $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($json)
        $stream.Write($bytes, 0, $bytes.Length)
    }
    finally {
        $stream.Dispose()
    }
}
