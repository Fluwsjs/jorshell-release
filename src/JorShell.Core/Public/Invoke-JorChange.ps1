function Invoke-JorChange {
    <#
    .SYNOPSIS
        Performs one change of a JorShell action, or only plans it during a WhatIf preview.
    .DESCRIPTION
        Every change an action makes goes through Invoke-JorChange:
        - During the preview (the action runs with -WhatIf) the script block does not run: the
          change is recorded as planned and appears in the preview.
        - Otherwise the script block runs and the change is recorded as done. When it fails, the
          change is recorded as failed and the error is thrown again, so the action stops and
          the run shows what was already done.
        - A run that executes an approved preview only performs the changes that were in that
          preview. Any other change is skipped with a warning: the tenant changed in between.
        - In the console, -Confirm on the action asks per change; answering no records it as
          declined.

        Every change is written to the log with Write-JorLog, so it shows in the live log and
        in the Wijzigingen tab, also when a run fails halfway. In a run of the run engine,
        Invoke-JorGraph only allows writes inside the script block of Invoke-JorChange.

        Target and Operation are shown, logged and audited: never put a secret in them. The
        same change must produce the same Target and Operation in the preview and in the
        execution, so include the new value in Operation, not the current one.
    .PARAMETER JorContext
        The context of the run (the -JorContext of the action).
    .PARAMETER Cmdlet
        $PSCmdlet of the action script, which must use [CmdletBinding(SupportsShouldProcess)].
    .PARAMETER Target
        What is changed, for example a user principal name.
    .PARAMETER Operation
        What happens, in Dutch, for example "Toevoegen aan groep 'Sales'".
    .PARAMETER ScriptBlock
        The change itself, for example an Invoke-JorGraph call with -Method POST.
    .PARAMETER PassThru
        Return a JorShell.Change object (Target, Operation, Status, Label, Output) so the action
        can report the outcome. Status is planned, done, skipped or declined.
    .OUTPUTS
        JorShell.Change with -PassThru; otherwise nothing.
    .EXAMPLE
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName `
            -Operation "Toevoegen aan groep '$($group.displayName)'" -PassThru -ScriptBlock {
                Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "groups/$($group.id)/members/`$ref" `
                    -Body @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$($user.id)" }
            }
        [pscustomobject]@{ Gebruiker = $user.userPrincipalName; Resultaat = $change.Label }
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'ShouldProcess runs on the PSCmdlet of the calling action (-Cmdlet), so -WhatIf and -Confirm of that action apply.')]
    [CmdletBinding()]
    [OutputType('JorShell.Change')]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [System.Management.Automation.PSCmdlet]
        $Cmdlet,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ValidateLength(1, 1000)]
        [string]
        $Target,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ValidateLength(1, 1000)]
        [string]
        $Operation,

        [Parameter(Mandatory)]
        [scriptblock]
        $ScriptBlock,

        [switch]
        $PassThru
    )

    foreach ($name in 'WhatIf', 'ActiveChange', 'ApprovedChanges', 'Changes') {
        if (-not $JorContext.PSObject.Properties[$name]) {
            throw 'Invoke-JorChange heeft een context van Connect-JorTenant of van de JorShell-runner nodig.'
        }
    }

    $status = $null
    $output = $null
    $approved = $JorContext.ApprovedChanges
    $key = ConvertTo-JorChangeKey -Target $Target -Operation $Operation
    if (-not $JorContext.WhatIf -and $null -ne $approved -and -not $approved.Contains($key)) {
        $status = 'skipped'
    }
    else {
        $reason = [System.Management.Automation.ShouldProcessReason]::None
        $description = "$($Operation): $Target"
        $go = $Cmdlet.ShouldProcess($description, "$Operation uitvoeren voor $($Target)?", 'Wijziging bevestigen', [ref]$reason)
        if ($go -and $JorContext.WhatIf) {
            # A preview never changes anything, even when the action forgot to pass -WhatIf on.
            $go = $false
            $reason = [System.Management.Automation.ShouldProcessReason]::WhatIf
        }
        if (-not $go) {
            $status = if ($reason -eq [System.Management.Automation.ShouldProcessReason]::WhatIf) { 'planned' } else { 'declined' }
        }
        else {
            $JorContext.ActiveChange = $JorContext.ActiveChange + 1
            try {
                $output = & $ScriptBlock
                $status = 'done'
            }
            catch {
                $failure = $_
                Write-JorChangeEvent -JorContext $JorContext -Target $Target -Operation $Operation -Status 'failed' -ErrorMessage $failure.Exception.Message
                throw $failure
            }
            finally {
                $JorContext.ActiveChange = $JorContext.ActiveChange - 1
            }
        }
    }

    Write-JorChangeEvent -JorContext $JorContext -Target $Target -Operation $Operation -Status $status
    if ($PassThru) {
        [pscustomobject]@{
            PSTypeName = 'JorShell.Change'
            Target     = $Target
            Operation  = $Operation
            Status     = $status
            Label      = Get-JorChangeLabel -Status $status
            Output     = $output
        }
    }
}
