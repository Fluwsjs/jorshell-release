function Invoke-JorAction {
    <#
    .SYNOPSIS
        Runs one JorShell action for one tenant in this PowerShell session (console, scheduled task).
    .DESCRIPTION
        The same action the web app runs, without the web app: the parameters are checked
        against action.json, the action connects to the tenant, runs and disconnects. The run is
        stored in the run history of the tenant (data/<tenant>/runs) and ends with one audit
        record, so console runs also show up in JorShell.

        Actions that change (risk change or destructive):
        - -WhatIf runs the preview: Reader role, the changes are planned, nothing changes.
        - Without -WhatIf, PowerShell asks for confirmation (ConfirmImpact High) unless you add
          -Confirm:$false; the action then runs with the Operator role.
        - With -PreviewRunId only the changes of that preview are performed, under the same
          rules as in the web app (same parameters, at most 30 minutes old, executed once).

        For a tenant that uses your own account, the tokens of Connect-JorTenantSession are used
        when you signed in that way; otherwise the system browser opens for the sign-in.
    .PARAMETER Tenant
        Tenant profile id. Always explicit: there is no "current" tenant.
    .PARAMETER Action
        Action id, for example 'entra.users.list' (see Get-JorAction).
    .PARAMETER Parameters
        Parameters of the action by name, for example @{ Days = 90 }.
    .PARAMETER PreviewRunId
        Run id of a preview (Invoke-JorAction -WhatIf) whose changes this run carries out.
    .OUTPUTS
        JorShell.RunResult: the run record (status, duration, row count, changes per status) with
        the rows in Rows and every change (target, operation, status) in ChangeList.
    .EXAMPLE
        $run = Invoke-JorAction -Tenant contoso-test -Action entra.users.list -Parameters @{ IncludeDisabled = $false }
        $run.Rows | Format-Table DisplayName, UserPrincipalName, LastSignIn
    .EXAMPLE
        $p = @{ Group = 'Sales'; Users = "jan@contoso.nl`npiet@contoso.nl" }
        $preview = Invoke-JorAction -Tenant contoso-test -Action entra.groups.members.add -Parameters $p -WhatIf
        $preview.Rows | Format-Table
        Invoke-JorAction -Tenant contoso-test -Action entra.groups.members.add -Parameters $p -PreviewRunId $preview.runId
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType('JorShell.RunResult')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Action,

        [System.Collections.IDictionary]
        $Parameters = @{},

        [string]
        $PreviewRunId
    )

    # Decide preview or execution here; the run's own files are always written.
    $isWhatIf = [bool]$WhatIfPreference
    $WhatIfPreference = $false

    $request = Resolve-JorActionRequest -Tenant $Tenant -Action $Action -Parameters $Parameters
    $tenantProfile = $request.TenantProfile
    $manifest = $request.Action
    $changes = $manifest.risk -ne 'read'
    $isPreview = $changes -and $isWhatIf
    if ($PreviewRunId -and (-not $changes -or $isPreview)) {
        throw (New-JorRunError -Kind Invalid -Message '-PreviewRunId hoort alleen bij het uitvoeren van een wijzigende actie, zonder -WhatIf.')
    }

    # The approval compares it with the preview's authentication mode.
    $authMode = 'none'
    if (@($manifest.services).Count -gt 0) {
        $authMode = if ($tenantProfile.authMode -eq 'delegated') { 'delegated' } else { 'app' }
    }

    $approval = $null
    $runId = $null
    if ($changes -and -not $isPreview) {
        if ($PreviewRunId) {
            $approval = Resolve-JorPreviewApproval -TenantProfile $tenantProfile -Action $manifest -Values $request.Values -PreviewRunId $PreviewRunId -AuthMode $authMode
        }
        $target = '{0} ({1})' -f $tenantProfile.displayName, $tenantProfile.primaryDomain
        $label = if ($manifest.risk -eq 'destructive') { 'DESTRUCTIEF' } else { 'wijzigt de tenant' }
        if (-not $PSCmdlet.ShouldProcess($target, "$($manifest.name) uitvoeren ($label)")) {
            return
        }
        if ($approval) {
            $runId = New-JorRunId
            Lock-JorPreview -Folder $approval.Folder -RunId $runId
        }
    }

    $account = $null
    $tokens = $null
    if (@($manifest.services).Count -gt 0) {
        $session = if ($authMode -eq 'delegated') { Get-JorTenantSession -Tenant $tenantProfile.id } else { $null }
        if ($session -and $session.state -eq 'signed-in') {
            $sessionTokens = Get-JorSessionAccessToken -Tenant $tenantProfile.id
            $account = $sessionTokens.Account
            $tokens = @{}
            foreach ($name in $sessionTokens.Tokens.Keys) {
                $tokens[$name] = [System.Net.NetworkCredential]::new('', [string]$sessionTokens.Tokens[$name]).SecurePassword
            }
            $sessionTokens = $null
        }
    }

    $state = Initialize-JorRunRecord -TenantProfile $tenantProfile -Action $manifest -Values $request.Values -Source console -AuthMode $authMode -Account $account `
        -Preview:$isPreview -PreviewRunId $(if ($approval) { $approval.PreviewRunId } else { '' }) -RunId $runId
    $runId = $state.Record.runId
    $handler = "JorRun-$runId"
    Register-JorLogHandler -Name $handler -Path (Join-Path $state.Folder 'events.jsonl')
    Write-JorLog -Message ('{0} {1} gestart vanuit de console.' -f $(if ($isPreview) { 'Preview' } else { 'Run' }), $runId)

    $core = @{ Tenant = $tenantProfile.id; Action = $manifest.id; Parameters = $request.Values; AccessToken = $tokens; Account = $account }
    if ($isPreview) {
        $core['Preview'] = $true
    }
    if ($approval) {
        $core['ApprovedChange'] = @($approval.Approved)
    }
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $table = $null
    $status = 'success'
    $errorMessage = $null
    $script:JorConsoleRunState = $state
    try {
        $table = Invoke-JorActionCore @core
        Write-JorLog -Message ('Gereed: {0} rij(en) in {1:N1} s.' -f $table.rowCount, $stopwatch.Elapsed.TotalSeconds)
    }
    catch {
        $status = 'failed'
        $errorMessage = $_.Exception.Message
        # A failed action can still have rows, such as the steps of a workflow.
        $table = $_.Exception.Data['JorPartialResult']
        Write-JorLog -Level Error -Message "Mislukt: $errorMessage"
    }
    finally {
        $script:JorConsoleRunState = $null
        Unregister-JorLogHandler -Name $handler
        $tokens = $null
        $core = $null
    }
    $record = Complete-JorRunRecord -State $state -Status $status -ErrorMessage $errorMessage -Table $table -DurationMs $stopwatch.ElapsedMilliseconds

    $result = [ordered]@{ PSTypeName = 'JorShell.RunResult' }
    foreach ($key in $record.Keys) {
        if ($key -notin 'ownerPid', 'ownerStartTicks', 'schema', 'parametersHash') { $result[$key] = $record[$key] }
    }
    $result['Rows'] = @(if ($table) { $table.rows | ForEach-Object { [pscustomobject]$_ } })
    # 'changes' (the counts) is already a key, and keys ignore case.
    $result['ChangeList'] = @(Read-JorRunEvent -Folder $state.Folder | Where-Object { $_['change'] } | ForEach-Object { [pscustomobject]$_['change'] })
    $output = [pscustomobject]$result
    if ($status -eq 'failed') {
        Write-Error -Message "Actie $($manifest.id) voor $($tenantProfile.id) is mislukt: $errorMessage" -TargetObject $output
    }
    $output
}
