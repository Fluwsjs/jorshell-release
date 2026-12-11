function Invoke-JorRunWorker {
    <#
    .SYNOPSIS
        Executes a run that the API registered, from a Pode task: runs it, streams its log to
        the browsers that follow it and sends the end event.
    .DESCRIPTION
        Called by the 'JorRun' Pode task. The run itself happens in its own pwsh process
        (Invoke-JorRun), so this task only waits and relays log lines.
    .PARAMETER RunId
        Id of a run in the active-run store.
    .EXAMPLE
        Invoke-JorRunWorker -RunId 20261209-143201-ab12cd
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^\d{8}-\d{6}-[0-9a-f]{6}$')]
        [string]
        $RunId
    )

    $store = Get-JorRunStore
    $entry = $null
    if (-not $store.Active.TryGetValue($RunId, [ref]$entry)) {
        Write-JorLog -Level Warn -Message "Run $RunId staat niet (meer) in de wachtrij."
        return
    }

    $final = $null
    try {
        $final = Invoke-JorRun -Run $entry.Run -CancellationToken $entry.Cancellation.Token `
            -OnStart { param($ProcessId) $entry.ProcessId = $ProcessId } `
            -OnSecret { param($Item) Add-JorRunSecret -RunId $RunId -Tenant $entry.Tenant -Item $Item } `
            -OnEvent {
            param($RunEvent)
            $entry.Events.Enqueue($RunEvent)
            Send-JorRunSseEvent -RunId $RunId -Type log -Data $RunEvent
        }
    }
    catch {
        Write-JorLog -Level Error -Message "Run ${RunId}: onverwachte fout in de run-engine: $($_.Exception.Message)"
    }
    # Whatever happened above, the run always leaves the active store and its followers get 'end'.
    try {
        if (-not $final) {
            $final = Get-JorRun -Tenant $entry.Tenant -RunId $RunId
        }
        if ($final) {
            $entry.Final = ConvertTo-JorRunSummary -Record $final
        }
    }
    catch {
        Write-JorLog -Level Error -Message "Run ${RunId}: afronden mislukt: $($_.Exception.Message)"
    }
    finally {
        if ($null -eq $entry.Final) {
            $entry.Final = [ordered]@{ runId = $RunId; status = 'failed'; rowCount = $null; durationMs = $null; error = 'De run-engine liep vast; zie het JorShell-log.' }
        }
        Send-JorRunSseEvent -RunId $RunId -Type end -Data $entry.Final
        if (Get-Command -Name 'Close-PodeSseConnection' -ErrorAction Ignore) {
            try { Close-PodeSseConnection -Name 'JorRun' -Group $RunId } catch { Write-Verbose $_.Exception.Message }
        }
        $removed = $null
        $null = $store.Active.TryRemove($RunId, [ref]$removed)
        $entry.Cancellation.Dispose()
    }
    Write-JorLog -Message ("Run {0} afgerond: {1}." -f $RunId, $entry.Final.status)
}
