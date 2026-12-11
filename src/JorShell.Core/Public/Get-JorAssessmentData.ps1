function Get-JorAssessmentData {
    <#
    .SYNOPSIS
        Data that several checks of one assessment use, read once and then reused.
    .DESCRIPTION
        For collectors: the first call with a name runs the script block and keeps its output
        in the assessment; later calls return it. A failure is kept too, so later checks fail
        with the same error instead of asking Graph again.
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
        try {
            $cache[$Name] = @{ Value = @(& $ScriptBlock); Error = $null }
        }
        catch {
            $cache[$Name] = @{ Value = $null; Error = $_.Exception.Message }
        }
    }
    $entry = $cache[$Name]
    if ($entry.Error) {
        throw $entry.Error
    }
    # Unroll: callers get the objects, as if they had run the script block themselves.
    $entry.Value
}
