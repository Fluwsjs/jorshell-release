function Disconnect-JorTenantSession {
    <#
    .SYNOPSIS
        Signs out of a tenant (or all tenants) and cancels a sign-in that is still waiting.
    .DESCRIPTION
        Removes the account and its tokens from memory. Microsoft's own browser session is not
        touched: sign out there as well when you share the computer.
    .PARAMETER Tenant
        Tenant profile id.
    .PARAMETER All
        Sign out of every tenant, including a tenant found with Find-JorTenant.
    .PARAMETER NewTenant
        Cancel a sign-in of Find-JorTenant that is still waiting, and forget a found tenant that
        was not added.
    .EXAMPLE
        Disconnect-JorTenantSession -Tenant klant-a
    #>
    [CmdletBinding(DefaultParameterSetName = 'Tenant')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Tenant')]
        [ValidateNotNullOrEmpty()]
        [string]
        $Tenant,

        [Parameter(Mandatory, ParameterSetName = 'All')]
        [switch]
        $All,

        [Parameter(Mandatory, ParameterSetName = 'NewTenant')]
        [switch]
        $NewTenant
    )

    $store = Get-JorSessionStore
    $ids = if ($All) {
        @(@($store.Sessions.Keys) + @($store.Pending.Keys) | Sort-Object -Unique)
    }
    elseif ($NewTenant) {
        @($script:JorDiscoveryKey)
    }
    else {
        @($Tenant)
    }
    if ($All -or $NewTenant) {
        Clear-JorDiscoveredSession
    }

    foreach ($id in $ids) {
        $pending = $null
        if ($store.Pending.TryGetValue($id, [ref]$pending)) {
            $pending.UserCancelled = $true
            try {
                $pending.Cancellation.Cancel()
            }
            catch [System.ObjectDisposedException] {
                Write-Verbose 'De aanmelding was al afgerond.'
            }
        }
        $session = $null
        if ($store.Sessions.TryRemove($id, [ref]$session)) {
            Clear-JorTenantSessionCache -Session $session
            Write-JorAudit -Tenant $session.Tenant -Action 'jorshell.session.signout' -IsWhatIf $false `
                -Parameters @{ account = $session.Account } -Result 'Success' -Detail "Afgemeld ($($session.Account))."
            Write-JorLog -Message "Afgemeld bij $($session.DisplayName) ($($session.Account))."
        }
    }
}
