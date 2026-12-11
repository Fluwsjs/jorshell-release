function Repair-JorInterruptedRun {
    <#
    .SYNOPSIS
        Finishes runs that were interrupted (JorShell closed or its process killed during a run).
    .DESCRIPTION
        A run that is still marked as running while the process that owned it no longer exists
        is completed as failed ("onderbroken") with its audit record, so every run keeps exactly
        one audit record. Start-JorShellServer runs this at start and stop.
    .PARAMETER IncludeCurrentProcess
        Also finish runs owned by this process. Only safe when no run of this process is still
        busy, such as when the server starts or has stopped.
    .OUTPUTS
        JorShell.RunRecord for every repaired run.
    .EXAMPLE
        Repair-JorInterruptedRun
    #>
    [CmdletBinding()]
    [OutputType('JorShell.RunRecord')]
    param(
        [switch]
        $IncludeCurrentProcess
    )

    $markers = (Get-JorConfig).ActiveRunsPath
    if (-not (Test-Path -LiteralPath $markers)) {
        return
    }
    $current = Get-JorRunOwner
    foreach ($file in @(Get-ChildItem -LiteralPath $markers -Filter '*.json' -File)) {
        try {
            $marker = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
            $folder = Get-JorRunFolder -Tenant ([string]$marker.tenant) -RunId ([string]$marker.runId)
            $record = Read-JorRunRecord -Folder $folder
        }
        catch {
            Write-Warning "Run-marker $($file.Name) is onleesbaar en wordt verwijderd: $($_.Exception.Message)"
            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue
            continue
        }
        if (-not $record -or $record['status'] -ne 'running') {
            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue
            continue
        }
        $ownedHere = [int]$record['ownerPid'] -eq $current.ProcessId -and [long]$record['ownerStartTicks'] -eq $current.StartTicks
        if ((Test-JorRunOwnerAlive -Record $record) -and -not ($ownedHere -and $IncludeCurrentProcess)) {
            continue
        }
        $events = @(Read-JorRunEvent -Folder $folder)
        $state = ConvertTo-JorRunState -Record $record -Folder $folder -EventCount $events.Count
        $null = Add-JorRunEvent -State $state -Level Error -Message 'Onderbroken: JorShell stopte tijdens deze run.'
        $final = Complete-JorRunRecord -State $state -Status failed -ErrorMessage 'Onderbroken: JorShell stopte tijdens deze run.'
        Write-JorLog -Level Warn -Message "Run $($record['runId']) ($($record['actionName']), $($record['tenant'])) was onderbroken en is afgesloten."
        ConvertTo-JorRunRecordObject -Record $final
    }
}
