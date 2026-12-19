function Start-JorRunTask {
    <#
    .SYNOPSIS
        Queues the Pode task of a run that the start handler registered.
    .DESCRIPTION
        For the run routes: a result with status 202 gets its Pode task. When queueing fails, the
        run is closed as failed and removed from the active store, and the result becomes a 500.
        The preview stays used: a preview counts once.
    .PARAMETER Result
        The result of the RunStart or ToolRunStart handler. Any other status is returned unchanged.
    .EXAMPLE
        $result = Start-JorRunTask -Result (Invoke-JorApiHandler -Name RunStart -Id $id -Body $body)
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Called by a route; the user already confirmed the run.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Result
    )

    if ($Result.StatusCode -ne 202) {
        return $Result
    }
    $runId = [string]$Result.Body.run.runId
    try {
        $null = Invoke-PodeTask -Name 'JorRun' -ArgumentList @{ RunId = $runId }
        return $Result
    }
    catch {
        Write-JorLog -Level Error -Message "Run $runId kon niet worden ingepland: $($_.Exception.Message)"
    }

    $message = 'De run kon niet worden gestart. Herstart JorShell.'
    $entry = $null
    if ((Get-JorRunStore).Active.TryRemove($runId, [ref]$entry)) {
        try {
            if ($entry.Run.State.Record.previewRunId) {
                $message += ' Maak daarna een nieuwe preview.'
            }
            $null = Complete-JorRun -Run $entry.Run -ErrorMessage $message
        }
        catch {
            Write-JorLog -Level Error -Message "Run $runId kon niet als mislukt worden afgesloten: $($_.Exception.Message)"
        }
        finally {
            $entry.Cancellation.Dispose()
        }
    }
    New-JorApiResult -StatusCode 500 -Body @{ error = $message }
}
