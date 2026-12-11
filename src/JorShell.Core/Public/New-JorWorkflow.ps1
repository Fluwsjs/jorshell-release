function New-JorWorkflow {
    <#
    .SYNOPSIS
        Starts a workflow: an action made of numbered, idempotent steps.
    .DESCRIPTION
        Run each step with Invoke-JorWorkflowStep and finish with Complete-JorWorkflow, which
        returns one row per step. Every step reports Gelukt, Overgeslagen or Mislukt (in a
        preview: Gepland or Overgeslagen). A failing step stops the workflow: the steps after
        it are not run and Complete-JorWorkflow throws after returning the rows, so the run
        fails and shows exactly what was already done.

        Steps must be idempotent: a step that finds the desired state already in place changes
        nothing and is reported as Overgeslagen. Running a workflow again after fixing a
        problem therefore only does what is still missing.
    .PARAMETER JorContext
        The context of the run (the -JorContext of the action).
    .PARAMETER Name
        Name of the workflow, in Dutch, for example 'Onboarding'.
    .PARAMETER Subject
        Whom the workflow is about, for example a user principal name. Shown in the log.
    .OUTPUTS
        JorShell.Workflow
    .EXAMPLE
        $workflow = New-JorWorkflow -JorContext $JorContext -Name 'Onboarding' -Subject $upn
        Invoke-JorWorkflowStep -Workflow $workflow -Name 'Account aanmaken' -ScriptBlock { ... }
        Complete-JorWorkflow -Workflow $workflow
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory object only.')]
    [CmdletBinding()]
    [OutputType('JorShell.Workflow')]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Name,

        [string]
        $Subject
    )

    if (-not $JorContext.PSObject.Properties['Changes']) {
        throw 'New-JorWorkflow heeft een context van Connect-JorTenant of van de JorShell-runner nodig.'
    }
    $mode = if ($JorContext.WhatIf) { 'preview' } else { 'uitvoeren' }
    Write-JorLog -Message ("Workflow {0}{1} ({2})." -f $Name, $(if ($Subject) { " voor $Subject" } else { '' }), $mode)
    [pscustomobject]@{
        PSTypeName = 'JorShell.Workflow'
        Context    = $JorContext
        Name       = $Name
        Subject    = $Subject
        Steps      = [System.Collections.Generic.List[object]]::new()
        Failed     = $null
    }
}
