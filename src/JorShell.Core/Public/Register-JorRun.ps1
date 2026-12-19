function Register-JorRun {
    <#
    .SYNOPSIS
        Registers a run of an action for the web app's run engine: checks everything, then
        creates the run record (status running). Invoke-JorRun executes it.
    .DESCRIPTION
        Checks the tenant, the action, the parameters and, for a tenant that uses your own
        account, that you are signed in for every service the action needs.

        An action with risk change or destructive runs in two steps:
        - -Preview: a WhatIf run with the Reader role that plans the changes and changes nothing.
        - Then the execution with -PreviewRunId of that preview. It is only accepted when the
          preview succeeded for the same action and parameters, is at most 30 minutes old, planned
          at least one change and was not executed before. A destructive action also needs the
          display name of the tenant in -Confirmation. The execution only performs the changes
          of the preview. With your own account, the sign-in must include the Graph permissions
          of the action (code 'change-access'). A refused execution is audited as Blocked.

        A run that cannot start throws an exception whose Data['jorKind'] is Invalid, NotFound
        or Conflict, Data['problems'] lists field-level problems and Data['code'] names the
        reason for the web app.
    .PARAMETER Tenant
        Tenant profile id.
    .PARAMETER Action
        Action id.
    .PARAMETER Parameters
        Parameters of the action by name.
    .PARAMETER Preview
        Run an action that changes as a WhatIf preview.
    .PARAMETER PreviewRunId
        For the execution of an action that changes: the run id of its preview.
    .PARAMETER Confirmation
        For a destructive action: the display name of the tenant, typed by the user.
    .OUTPUTS
        JorShell.Run
    .EXAMPLE
        $preview = Invoke-JorRun -Run (Register-JorRun -Tenant contoso-test -Action entra.groups.members.add -Parameters $p -Preview)
        Invoke-JorRun -Run (Register-JorRun -Tenant contoso-test -Action entra.groups.members.add -Parameters $p -PreviewRunId $preview.runId)
    #>
    [CmdletBinding()]
    [OutputType('JorShell.Run')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Action,

        [AllowNull()]
        $Parameters = @{},

        [switch]
        $Preview,

        [string]
        $PreviewRunId,

        [string]
        $Confirmation
    )

    $request = Resolve-JorActionRequest -Tenant $Tenant -Action $Action -Parameters $Parameters
    $tenantProfile = $request.TenantProfile
    $manifest = $request.Action
    $services = @($manifest.services)
    $changes = $manifest.risk -ne 'read'
    if (-not $changes -and ($Preview -or $PreviewRunId)) {
        throw (New-JorRunError -Kind Invalid -Message "'$($manifest.name)' leest alleen: een preview is niet nodig.")
    }
    $isExecution = $changes -and -not $Preview

    $authMode = 'none'
    $account = $null
    $useSession = $false
    if ($services.Count -gt 0 -and $tenantProfile.authMode -eq 'delegated') {
        $session = Get-JorTenantSession -Tenant $tenantProfile.id
        if (-not $session -or $session.state -ne 'signed-in') {
            throw (New-JorRunError -Kind Conflict -Code 'sign-in' -Message "Meld je eerst aan bij $($tenantProfile.displayName) om '$($manifest.name)' uit te voeren.")
        }
        foreach ($service in $services) {
            switch ($service) {
                'Exchange' {
                    if (@($session.services) -notcontains 'exchange') {
                        throw (New-JorRunError -Kind Conflict -Code 'sign-in' -Message "'$($manifest.name)' heeft Exchange Online nodig. Meld je opnieuw aan bij $($tenantProfile.displayName) met 'Ook Exchange Online' aangevinkt.")
                    }
                }
                'Teams' {
                    throw (New-JorRunError -Kind Conflict -Message 'Teams-PowerShell met je eigen account is nog niet beschikbaar.')
                }
            }
        }
        if ($isExecution -and $services -contains 'Graph') {
            $granted = @(Get-JorMemberValue -InputObject $session -Name 'scopes')
            $missing = @($manifest.graphScopes | Where-Object { $granted -notcontains $_ })
            if ($missing.Count -gt 0) {
                throw (New-JorRunError -Kind Conflict -Code 'change-access' -Scopes $missing -Message (
                        "Je aanmelding bij $($tenantProfile.displayName) heeft nog geen wijzigrechten voor '$($manifest.name)' ({0}). Meld je aan met wijzigrechten." -f ($missing -join ', ')))
            }
        }
        $authMode = 'delegated'
        $account = $session.account
        $useSession = $true
    }
    elseif ($services.Count -gt 0) {
        $authMode = 'app'
        if ($isExecution -and -not (Get-JorMemberValue -InputObject (Get-JorMemberValue -InputObject $tenantProfile -Name 'apps') -Name 'operator')) {
            throw (New-JorRunError -Kind Conflict -Code 'operator-missing' -Message (
                    "Voor $($tenantProfile.displayName) is alleen een lees-app (JorShell-Reader) ingesteld. Voer setup/New-JorShellTenantApp.ps1 uit zonder -ReaderOnly om ook JorShell-Operator te maken."))
        }
    }

    $approval = $null
    $runId = $null
    if ($isExecution) {
        $approval = Resolve-JorPreviewApproval -TenantProfile $tenantProfile -Action $manifest -Values $request.Values -PreviewRunId $PreviewRunId `
            -Confirmation $Confirmation -AuthMode $authMode -RequireConfirmation
        $runId = New-JorRunId
        Lock-JorPreview -Folder $approval.Folder -RunId $runId
    }

    $state = Initialize-JorRunRecord -TenantProfile $tenantProfile -Action $manifest -Values $request.Values -Source web -AuthMode $authMode -Account $account `
        -Preview:($changes -and $Preview) -PreviewRunId $(if ($approval) { $approval.PreviewRunId } else { '' }) -RunId $runId
    [pscustomobject]@{
        PSTypeName      = 'JorShell.Run'
        RunId           = $state.Record.runId
        Tenant          = $tenantProfile.id
        Action          = $manifest.id
        Risk            = $manifest.risk
        State           = $state
        # Typed parameters for the run process; only their masked copy is stored.
        Values          = $request.Values
        Preview         = [bool]($changes -and $Preview)
        # The changes the execution may perform (the preview's planned changes).
        ApprovedChanges = if ($approval) { $approval.Approved } else { $null }
        # Checked again just before the run process starts (a run can wait in the queue).
        PreviewFinishedAt = if ($approval) { $approval.PreviewFinishedAt } else { $null }
        UseSession      = $useSession
        TimeoutSeconds  = [int]$manifest.timeoutMinutes * 60
        # A tool with admin rights: the execution through UAC, the preview without (docs/adr/0005-elevation.md).
        Elevated        = [string](Get-JorMemberValue -InputObject $manifest -Name 'elevation') -eq 'required' -and $isExecution
    }
}
