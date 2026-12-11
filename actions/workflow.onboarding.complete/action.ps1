<#
.SYNOPSIS
    Finishes an onboarding: groups, Teams, distribution lists and shared mailboxes of the profile.
.DESCRIPTION
    For when the mailbox did not exist yet during the onboarding (licence via a group can take
    a while). Every step is idempotent: what is already in place is skipped.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $User,

    [Parameter(Mandatory)]
    [string]
    $RoleTemplate
)

. (Join-Path $PSScriptRoot '..' '_workflows' 'WorkflowHelpers.ps1')

$preview = [bool]$JorContext.WhatIf
$template = Get-JorRoleTemplate -Tenant $JorContext.Tenant.id -Id $RoleTemplate
$workflow = New-JorWorkflow -JorContext $JorContext -Name 'Onboarding afronden' -Subject $User

$account = $null
$upn = $null
$objects = $null
$mailbox = $null

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Gegevens controleren' -ScriptBlock {
    $script:account = Get-WorkflowUser -JorContext $JorContext -Identity $User
    if (-not $account) {
        throw "Medewerker '$User' niet gevonden."
    }
    $script:upn = [string]$account.userPrincipalName
    $script:objects = Resolve-WorkflowProfileObject -JorContext $JorContext -Template $template
    @{ Status = 'Done'; Detail = "$($account.displayName) ($upn), profiel $($template.name)." }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Groepslidmaatschappen (licenties via groepen)' -ScriptBlock {
    Add-WorkflowGroupMember -JorContext $JorContext -Cmdlet $PSCmdlet -User $account -Upn $upn -Groups $objects.Groups -Kind groep
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Teams' -ScriptBlock {
    Add-WorkflowGroupMember -JorContext $JorContext -Cmdlet $PSCmdlet -User $account -Upn $upn -Groups $objects.Teams -Kind team
}

$needsMailbox = @($template.distributionLists).Count + @($template.sharedMailboxes).Count -gt 0
Invoke-JorWorkflowStep -Workflow $workflow -Name 'Mailbox controleren' -SkipReason $(if (-not $needsMailbox) { 'Niet nodig: geen distributielijsten of gedeelde mailboxen in het profiel.' }) -ScriptBlock {
    $minutes = if ($preview) { 0 } else { [Math]::Min(5, $template.defaults.mailboxWaitMinutes) }
    $script:mailbox = Wait-WorkflowMailbox -Upn $upn -Minutes $minutes
    if (-not $mailbox) {
        throw 'De mailbox bestaat nog niet. Controleer of de medewerker een licentie met Exchange Online heeft en probeer het later opnieuw.'
    }
    @{ Status = 'Done'; Detail = 'Mailbox is er.' }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Distributielijsten' -ScriptBlock {
    Add-WorkflowDistributionListMember -JorContext $JorContext -Cmdlet $PSCmdlet -User $account -Upn $upn -Lists $objects.DistributionLists
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Gedeelde mailboxen' -ScriptBlock {
    Add-WorkflowSharedMailboxAccess -JorContext $JorContext -Cmdlet $PSCmdlet -Upn $upn -Exists ([bool]$mailbox) -Mailboxes $objects.SharedMailboxes
}

Complete-JorWorkflow -Workflow $workflow
