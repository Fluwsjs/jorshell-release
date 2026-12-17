function Get-JorRunStreamSnapshot {
    <#
    .SYNOPSIS
        What a browser that starts following a run needs: the log so far and, when the run has
        finished, its end summary.
    .DESCRIPTION
        Used by the Server-Sent Events route. Active runs come from memory; finished runs from
        the run history on disk.
    .PARAMETER Tenant
        Tenant profile id.
    .PARAMETER RunId
        Run id.
    .OUTPUTS
        PSCustomObject with Found, RunId, Active, Events and Final.
    .EXAMPLE
        Get-JorRunStreamSnapshot -Tenant contoso-test -RunId 20261209-143201-ab12cd
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^(?:_local|[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9]))$')]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [ValidatePattern('^\d{8}-\d{6}-[0-9a-f]{6}$')]
        [string]
        $RunId
    )

    $entry = $null
    if ((Get-JorRunStore).Active.TryGetValue($RunId, [ref]$entry) -and $entry.Tenant -eq $Tenant) {
        return [pscustomobject]@{
            Found  = $true
            RunId  = $RunId
            Active = $null -eq $entry.Final
            Events = @($entry.Events.ToArray())
            Final  = $entry.Final
        }
    }
    $record = Get-JorRun -Tenant $Tenant -RunId $RunId -IncludeLog
    if (-not $record) {
        return [pscustomobject]@{ Found = $false; RunId = $RunId; Active = $false; Events = @(); Final = $null }
    }
    [pscustomobject]@{
        Found  = $true
        RunId  = $RunId
        Active = $false
        Events = @($record.events)
        Final  = ConvertTo-JorRunSummary -Record $record
    }
}
