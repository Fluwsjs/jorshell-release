function Complete-JorWorkflow {
    <#
    .SYNOPSIS
        Ends a workflow: returns one row per step and throws when a step failed.
    .DESCRIPTION
        The rows (Stap, Onderdeel, Status, Details) become the result table of the run. When a
        step failed, the rows are returned first and then an error is thrown, so the run fails
        and still shows which steps were done.
    .PARAMETER Workflow
        The workflow from New-JorWorkflow.
    .OUTPUTS
        PSCustomObject per step.
    .EXAMPLE
        Complete-JorWorkflow -Workflow $workflow
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Workflow')]
        $Workflow
    )

    foreach ($step in $Workflow.Steps) {
        [pscustomobject]@{
            Stap      = $step.Number
            Onderdeel = $step.Name
            Status    = $step.Label
            Details   = $step.Detail
        }
    }

    $counts = $Workflow.Steps | Group-Object -Property Label | ForEach-Object { "$($_.Count) $($_.Name.ToLowerInvariant())" }
    Write-JorLog -Message ("Workflow {0}: {1}." -f $Workflow.Name, ($counts -join ', '))
    if ($Workflow.Failed) {
        $failed = $Workflow.Failed
        throw ("Stap {0} ({1}) is mislukt: {2}. De stappen ervoor staan in het resultaat. Los het probleem op en start de workflow opnieuw: wat al gedaan is, wordt overgeslagen." -f $failed.Number, $failed.Name, ([string]$failed.Detail).TrimEnd('.'))
    }
}
