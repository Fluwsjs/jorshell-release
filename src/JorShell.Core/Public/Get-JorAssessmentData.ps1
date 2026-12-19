function Get-JorAssessmentData {
    <#
    .SYNOPSIS
        Data that several checks of one assessment use, read once and then reused.
    .DESCRIPTION
        For collectors: the first call with a name runs the script block and keeps its output
        in the assessment; later calls return it. A failure is kept too, so later checks fail
        with the same error instead of asking Graph again.

        Every first read is recorded for the snapshot manifest (snapshot.json): name, status
        (Success, Failed, NotLicensed or PermissionDenied), reason, count, durationMs and source.
    .PARAMETER Assessment
        The assessment the collector received (-Assessment).
    .PARAMETER Name
        Key of the data, for example 'users'.
    .PARAMETER ScriptBlock
        Reads the data.
    .EXAMPLE
        $users = Get-JorAssessmentData -Assessment $Assessment -Name 'users' -ScriptBlock {
            Invoke-JorGraph -JorContext $JorContext -Uri 'users?$select=id,displayName' -All
        }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Assessment')]
        $Assessment,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [scriptblock]
        $ScriptBlock
    )

    $cache = $Assessment.Cache
    if (-not $cache.ContainsKey($Name)) {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $cache[$Name] = @{ Value = @(& $ScriptBlock); Error = $null }
        }
        catch {
            $cache[$Name] = @{ Value = $null; Error = $_.Exception.Message }
        }
        $datasets = $Assessment.PSObject.Properties['Datasets']
        if ($datasets -and $null -ne $datasets.Value) {
            $entry = $cache[$Name]
            $status = 'Success'
            if ($entry.Error) {
                $status = switch (Get-JorCheckErrorKind -Message $entry.Error) { 'NotLicensed' { 'NotLicensed' } 'NoAccess' { 'PermissionDenied' } default { 'Failed' } }
            }
            # shortcut: the source is the first Graph path or cmdlet in the script block; fase 2 collectors declare it.
            $text = $ScriptBlock.ToString()
            $source = if ($text -match '-Uri\s+["'']([^"''?$]+)') { $Matches[1] } elseif ($text -match '\b((Get|Invoke)-[A-Za-z]+)\b') { $Matches[1] } else { $null }
            $datasets.Value.Add([ordered]@{
                    name       = $Name
                    status     = $status
                    reason     = $entry.Error
                    # shortcut: top-level objects; a wrapper object (users) counts as 1 until the fase 2 datasets.
                    count      = if ($entry.Error) { 0 } else { @($entry.Value).Count }
                    durationMs = $stopwatch.ElapsedMilliseconds
                    source     = $source
                })
        }
    }
    $entry = $cache[$Name]
    if ($entry.Error) {
        throw $entry.Error
    }
    # Unroll: callers get the objects, as if they had run the script block themselves.
    $entry.Value
}
