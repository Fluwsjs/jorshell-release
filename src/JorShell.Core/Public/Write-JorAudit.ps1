function Write-JorAudit {
    <#
    .SYNOPSIS
        Appends one record to the JorShell audit log.
    .DESCRIPTION
        Every run, from the web app or the console, ends with exactly one audit record in
        data/audit/audit-<yyyy-MM>.jsonl (UTC month). A record contains: timestamp (UTC),
        runId, user, computer, tenant, action, parameters (secrets masked), whatIf, result,
        durationMs and an optional detail text; for actions also risk, changes and
        previewRunId. The file is append-only and safe for parallel runs.
    .PARAMETER Tenant
        Tenant profile id the run was executed against. Always explicit, never implied.
    .PARAMETER Action
        Action id, for example 'entra.users.stale'.
    .PARAMETER Parameters
        Parameters of the run. Secret-looking keys, SecureString and PSCredential are masked.
    .PARAMETER IsWhatIf
        True when the run was a WhatIf (preview) run.
    .PARAMETER Result
        Success, Failed, Cancelled or Blocked (stopped by a safety check).
    .PARAMETER DurationMs
        Duration of the run in milliseconds.
    .PARAMETER RunId
        Id of the run. A new GUID when omitted.
    .PARAMETER Detail
        Optional short explanation, for example the error message of a failed run.
    .PARAMETER Risk
        Risk level of the action (read, change, destructive); stored as 'risk'.
    .PARAMETER Changes
        Changes of the run per status (planned, done, skipped, failed, declined).
    .PARAMETER PreviewRunId
        For the execution of an action that changes: the run id of its WhatIf preview.
    .PARAMETER PassThru
        Return the written record.
    .EXAMPLE
        Write-JorAudit -Tenant contoso-test -Action entra.users.stale -Parameters @{ Days = 90 } -Result Success -DurationMs 5321
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Action,

        [System.Collections.IDictionary]
        $Parameters = @{},

        [bool]
        $IsWhatIf = $false,

        [Parameter(Mandatory)]
        [ValidateSet('Success', 'Failed', 'Cancelled', 'Blocked')]
        [string]
        $Result,

        [ValidateRange(0, [long]::MaxValue)]
        [long]
        $DurationMs = 0,

        [ValidateNotNullOrEmpty()]
        [string]
        $RunId = [guid]::NewGuid().ToString(),

        [string]
        $Detail,

        [ValidateSet('', 'read', 'change', 'destructive')]
        [string]
        $Risk,

        [AllowNull()]
        [System.Collections.IDictionary]
        $Changes,

        [string]
        $PreviewRunId,

        [switch]
        $PassThru
    )

    $config = Get-JorConfig
    $identity = Get-JorIdentity
    $now = [datetime]::UtcNow

    $record = [ordered]@{
        timestamp  = $now.ToString('o')
        runId      = $RunId
        user       = $identity.User
        computer   = $identity.Computer
        tenant     = $Tenant
        action     = $Action
        parameters = ConvertTo-JorRedactedValue -InputObject $Parameters
        whatIf     = $IsWhatIf
        result     = $Result
        durationMs = $DurationMs
        detail     = if ($Detail) { $Detail } else { $null }
    }
    # Only for actions: risk level, changes per status, and the preview an execution carried out.
    if ($Risk) {
        $record['risk'] = $Risk
    }
    if ($Changes) {
        $record['changes'] = $Changes
    }
    if ($PreviewRunId) {
        $record['previewRunId'] = $PreviewRunId
    }

    $file = Join-Path $config.AuditPath ('audit-{0}.jsonl' -f $now.ToString('yyyy-MM'))
    # Hash chain (docs/adr/0006-auditketen.md): the previous hash and the new line in one step, under the mutex.
    Add-JorJsonLine -Path $file -MutexName 'JorShell.Audit' -LineFactory {
        param($Path)
        $record['prevHash'] = Get-JorAuditChainHead -File $Path
        ConvertTo-JorChainedLine -Body ($record | ConvertTo-Json -Compress -Depth 10) -PreviousHash $record['prevHash']
    }

    if ($PassThru) {
        [pscustomobject]$record
    }
}
