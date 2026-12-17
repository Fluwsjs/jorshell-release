function Get-JorRun {
    <#
    .SYNOPSIS
        Returns the run history of a tenant (newest first), or one run with its log.
    .DESCRIPTION
        Reads data/<tenant>/runs/<runId>/run.json. Runs from the web app and from the console
        are both listed. A run that is still marked as running while its process no longer
        exists is shown with status 'interrupted'.
    .PARAMETER Tenant
        Tenant profile id.
    .PARAMETER RunId
        One run, for example 20261209-143201-ab12cd.
    .PARAMETER First
        Maximum number of runs in the list. Default 100.
    .PARAMETER IncludeLog
        Add the log lines of the run (events) to the result.
    .OUTPUTS
        JorShell.RunRecord
    .EXAMPLE
        Get-JorRun -Tenant contoso-test -First 10 | Format-Table startedAt, actionName, status, rowCount
    .EXAMPLE
        (Get-JorRun -Tenant contoso-test -RunId 20261209-143201-ab12cd -IncludeLog).events
    #>
    [CmdletBinding()]
    [OutputType('JorShell.RunRecord')]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^(?:_local|[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9]))$')]
        [string]
        $Tenant,

        [string]
        $RunId,

        [ValidateRange(1, 5000)]
        [int]
        $First = 100,

        [switch]
        $IncludeLog
    )

    if ($RunId) {
        $folder = Get-JorRunFolder -Tenant $Tenant -RunId $RunId
        $record = Read-JorRunRecord -Folder $folder
        if (-not $record) {
            return
        }
        $out = ConvertTo-JorRunRecordObject -Record $record
        if ($IncludeLog) {
            $out | Add-Member -NotePropertyName 'events' -NotePropertyValue @(Read-JorRunEvent -Folder $folder)
        }
        return $out
    }

    $root = Get-JorTenantDataPath -Tenant $Tenant -ChildPath 'runs'
    if (-not (Test-Path -LiteralPath $root)) {
        return
    }
    $folders = @(Get-ChildItem -LiteralPath $root -Directory | Where-Object { $_.Name -match $script:JorRunIdPattern } |
            Sort-Object Name -Descending | Select-Object -First $First)
    $records = foreach ($item in $folders) {
        try {
            $record = Read-JorRunRecord -Folder $item.FullName
        }
        catch {
            Write-Warning "Run $($item.Name) van $Tenant is onleesbaar: $($_.Exception.Message)"
            continue
        }
        if ($record) {
            ConvertTo-JorRunRecordObject -Record $record
        }
    }
    # Run ids only order by the second: runs started in the same second are ordered by their start time.
    @($records) | Sort-Object -Property @{ Expression = { [string]$_.startedAt }; Descending = $true }
}
