function Invoke-JorRun {
    <#
    .SYNOPSIS
        Executes a run from Register-JorRun in its own pwsh process and finishes its record.
    .DESCRIPTION
        The run engine of the web app. The action runs in a fresh process (see
        Invoke-JorChildProcess), so connections and modules never leak between runs or tenants,
        and stopping a run really stops it. Log lines are written to events.jsonl as they
        arrive and passed to -OnEvent ({ seq, timestamp, level, message }) for the live log.
        At the end result.json, run.json and one audit record are written. Never throws for a
        failing action: the returned record has status failed and the error.
    .PARAMETER Run
        The run returned by Register-JorRun.
    .PARAMETER CancellationToken
        Cancels the run: the process tree is stopped and the run ends as cancelled.
    .PARAMETER OnEvent
        Script block called with every log event of the run.
    .PARAMETER OnSecret
        Script block called with every value the run shows once ({target, name, value}). The
        value is never written to the run folder; the caller keeps it in memory.
    .PARAMETER OnStart
        Script block called with the process id once the run process has started.
    .OUTPUTS
        JorShell.RunRecord
    .EXAMPLE
        $record = Invoke-JorRun -Run (Register-JorRun -Tenant contoso-test -Action entra.groups.list)
    #>
    [CmdletBinding()]
    [OutputType('JorShell.RunRecord')]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Run')]
        $Run,

        [System.Threading.CancellationToken]
        $CancellationToken = [System.Threading.CancellationToken]::None,

        [scriptblock]
        $OnEvent,

        [scriptblock]
        $OnStart,

        [scriptblock]
        $OnSecret
    )

    # Distinct names: the log callback below runs inside Invoke-JorChildProcess and finds them by scope.
    $jorRunState = $Run.State
    $jorRunOnEvent = $OnEvent
    $jorRunEmit = {
        param([string]$Level, [string]$Message, [string]$Timestamp, $Change, $Step)
        if ($Level -notin 'Info', 'Warn', 'Error') { $Level = 'Info' }
        $runEvent = Add-JorRunEvent -State $jorRunState -Level $Level -Message $Message -Timestamp $Timestamp -Change $Change -Step $Step
        if ($jorRunOnEvent) {
            try { & $jorRunOnEvent $runEvent } catch { Write-Verbose "OnEvent faalde: $($_.Exception.Message)" }
        }
    }

    $record = $jorRunState.Record
    $kind = if ($Run.Preview) { 'Preview gestart' } elseif ($record.previewRunId) { 'Uitvoeren gestart' } else { 'Run gestart' }
    & $jorRunEmit 'Info' ("{0}: {1} voor {2} ({3})." -f $kind, $record.actionName, $record.tenantName, $record.tenantDomain)
    if ($record.previewRunId) {
        & $jorRunEmit 'Info' ("Op basis van preview {0}, bevestigd door {1}." -f $record.previewRunId, $record.user)
    }
    $childParameters = @{ Tenant = $Run.Tenant; Action = $Run.Action; Parameters = $Run.Values }
    if ($Run.Preview) {
        $childParameters['Preview'] = $true
    }
    if ($null -ne $Run.ApprovedChanges) {
        $childParameters['ApprovedChange'] = @($Run.ApprovedChanges)
    }
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $status = 'failed'
    $errorMessage = $null
    $table = $null
    try {
        if ($CancellationToken.IsCancellationRequested) {
            $status = 'cancelled'
        }
        elseif ($null -ne $Run.ApprovedChanges -and -not (Test-JorPreviewFresh -FinishedAt (Get-JorMemberValue -InputObject $Run -Name 'PreviewFinishedAt'))) {
            # The run waited too long in the queue: no process, before any UAC prompt.
            $errorMessage = Get-JorPreviewExpiredMessage
        }
        else {
            $elevated = [bool](Get-JorMemberValue -InputObject $Run -Name 'Elevated')
            $child = Invoke-JorChildProcess -Operation 'Invoke-JorActionCore' -UseSession:$Run.UseSession -Elevated:$elevated -TimeoutSeconds ([Math]::Max(60, $Run.TimeoutSeconds)) `
                -Parameters $childParameters -CancellationToken $CancellationToken -OnStart $OnStart -OnSecret $OnSecret `
                -OnFile { param($Item) $null = Add-JorRunFile -State $jorRunState -Path ([string]$Item.path) -Name ([string]$Item.name) } `
                -OnLog { param($Entry) & $jorRunEmit ([string]$Entry.level) ([string]$Entry.message) ([string]$Entry.timestamp) (ConvertTo-JorRunChange -InputObject $Entry) (ConvertTo-JorRunStep -InputObject $Entry) }
            if ($child.Cancelled) {
                $status = 'cancelled'
            }
            elseif ($child.Success) {
                $status = 'success'
                $table = $child.Result
            }
            else {
                $errorMessage = $child.Error
                # A failed action can still have rows, such as the steps of a workflow.
                $table = $child.Result
            }
        }
    }
    catch {
        # Typically an expired sign-in before the process could start.
        $errorMessage = $_.Exception.Message
    }

    switch ($status) {
        'success' { & $jorRunEmit 'Info' ('Gereed: {0} rij(en) in {1:N1} s.' -f @(Get-JorMemberValue -InputObject $table -Name 'rows').Count, $stopwatch.Elapsed.TotalSeconds) }
        'cancelled' { & $jorRunEmit 'Warn' 'Run gestopt.' }
        default { & $jorRunEmit 'Error' "Mislukt: $errorMessage" }
    }
    $final = Complete-JorRunRecord -State $jorRunState -Status $status -ErrorMessage $errorMessage -Table $table -DurationMs $stopwatch.ElapsedMilliseconds
    ConvertTo-JorRunRecordObject -Record $final
}
