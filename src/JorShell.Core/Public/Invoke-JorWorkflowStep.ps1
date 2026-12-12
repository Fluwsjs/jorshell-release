function Invoke-JorWorkflowStep {
    <#
    .SYNOPSIS
        Runs one numbered step of a workflow and records its outcome.
    .DESCRIPTION
        The step gets the next number. Its script block makes its changes through
        Invoke-JorChange, so the WhatIf preview plans them and the execution only performs what
        the preview showed.

        The script block is dot-sourced in the scope of the caller: variables it sets (such as
        the id of a new account) stay available to the next steps.

        The outcome:
        - The script block may return a hashtable @{ Status = 'Done'|'Skipped'|'Planned';
          Detail = '...' }, or only a detail string. The last one returned counts.
        - Otherwise the changes decide: in a preview Gepland when it planned changes, else
          Overgeslagen; when executing Gelukt when it made changes, else Overgeslagen.
        - An error makes the step Mislukt. The workflow then stops: the next steps are recorded
          as Niet uitgevoerd without running.
    .PARAMETER Workflow
        The workflow from New-JorWorkflow.
    .PARAMETER Name
        Name of the step, in Dutch, for example 'Account aanmaken'.
    .PARAMETER ScriptBlock
        The step.
    .PARAMETER SkipReason
        Do not run the step and record it as Overgeslagen with this reason, for example
        'Niet gekozen' for an optional step.
    .OUTPUTS
        The recorded step (Number, Name, Status, Label, Detail), with -PassThru.
    .EXAMPLE
        Invoke-JorWorkflowStep -Workflow $workflow -Name 'Sessies intrekken' -ScriptBlock {
            Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Sessies intrekken' -ScriptBlock {
                Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "users/$id/revokeSignInSessions"
            }
        }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Workflow')]
        $Workflow,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [scriptblock]
        $ScriptBlock,

        [string]
        $SkipReason,

        [switch]
        $PassThru
    )

    $context = $Workflow.Context
    $number = $Workflow.Steps.Count + 1
    $preview = [bool]$context.WhatIf
    $status = $null
    $detail = $null

    if ($Workflow.Failed) {
        $status = 'NotRun'
        $detail = "Niet uitgevoerd omdat stap $($Workflow.Failed.Number) mislukte."
    }
    elseif ($SkipReason) {
        $status = 'Skipped'
        $detail = $SkipReason
    }
    else {
        Write-JorLog -Message "Stap ${number}: $Name" -Data @{ step = [ordered]@{ number = $number; name = $Name; status = 'Running'; detail = $null } }
        $before = [ordered]@{}
        foreach ($key in @($context.Changes.Keys)) { $before[$key] = [int]$context.Changes[$key] }
        try {
            $returned = @(. $ScriptBlock)
            $answer = $null
            foreach ($item in $returned) {
                if ($item -is [System.Collections.IDictionary] -or $item -is [string]) { $answer = $item }
            }
            if ($answer -is [string]) {
                $detail = $answer
            }
            elseif ($null -ne $answer) {
                if ($answer.Contains('Detail')) { $detail = [string]$answer['Detail'] }
                if ($answer.Contains('Status')) {
                    $status = [string]$answer['Status']
                    if ($status -notin 'Done', 'Skipped', 'Planned') {
                        throw "Onbekende stapstatus '$status'. Gebruik Done, Skipped of Planned."
                    }
                }
            }
            if (-not $status) {
                $delta = @{}
                foreach ($key in @($context.Changes.Keys)) { $delta[$key] = [int]$context.Changes[$key] - [int]$before[$key] }
                if ($preview) {
                    $status = if ($delta['planned'] -gt 0) { 'Planned' } else { 'Skipped' }
                    if (-not $detail) {
                        $detail = if ($delta['planned'] -gt 0) { "$($delta['planned']) wijziging(en) gepland." } else { 'Niets te doen: al in orde.' }
                    }
                }
                elseif ($delta['done'] -gt 0) {
                    $status = 'Done'
                    if (-not $detail) { $detail = "$($delta['done']) wijziging(en) uitgevoerd." }
                    if ($delta['skipped'] -gt 0) { $detail += " $($delta['skipped']) overgeslagen: stond(en) niet in de preview." }
                }
                else {
                    $status = 'Skipped'
                    if ($delta['skipped'] -gt 0) {
                        $detail = "$($delta['skipped']) wijziging(en) overgeslagen: stond(en) niet in de preview."
                    }
                    elseif ($delta['declined'] -gt 0) {
                        $detail = 'Niet bevestigd.'
                    }
                    elseif (-not $detail) {
                        $detail = 'Niets te doen: al in orde.'
                    }
                }
            }
        }
        catch {
            $status = 'Failed'
            $detail = $_.Exception.Message
        }
    }

    $label = switch ($status) {
        'Done' { 'Gelukt' }
        'Skipped' { 'Overgeslagen' }
        'Planned' { 'Gepland' }
        'Failed' { 'Mislukt' }
        default { 'Niet uitgevoerd' }
    }
    $step = [pscustomobject]@{
        PSTypeName = 'JorShell.WorkflowStep'
        Number     = $number
        Name       = $Name
        Status     = $status
        Label      = $label
        Detail     = $detail
    }
    $Workflow.Steps.Add($step)
    if ($status -eq 'Failed') {
        $Workflow.Failed = $step
    }
    $level = switch ($status) { 'Failed' { 'Error' } 'NotRun' { 'Warn' } default { 'Info' } }
    $message = "Stap $number ($Name): $label"
    if ($detail) { $message += " - $detail" }
    Write-JorLog -Level $level -Message $message -Data @{ step = [ordered]@{ number = $number; name = $Name; status = $status; detail = $detail } }
    if ($PassThru) {
        $step
    }
}
