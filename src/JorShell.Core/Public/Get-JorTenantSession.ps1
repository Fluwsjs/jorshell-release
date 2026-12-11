function Get-JorTenantSession {
    <#
    .SYNOPSIS
        Shows which tenants you are signed in to with your own account in this JorShell session.
    .DESCRIPTION
        Returns per tenant the account, services, access level and times, and whether a sign-in
        is still waiting in the browser. Never returns tokens.
    .PARAMETER Tenant
        Only this tenant profile id. Returns nothing when not signed in.
    .OUTPUTS
        JorShell.TenantSession
    .EXAMPLE
        Get-JorTenantSession
    #>
    [CmdletBinding()]
    [OutputType('JorShell.TenantSession')]
    param(
        [string]
        $Tenant
    )

    $store = Get-JorSessionStore
    $ids = if ($Tenant) {
        @($Tenant)
    }
    else {
        @(@($store.Sessions.Keys) + @($store.Pending.Keys) | Where-Object { $_ -ne $script:JorDiscoveryKey } | Sort-Object -Unique)
    }
    foreach ($id in $ids) {
        $session = $null
        $pending = $null
        $null = $store.Sessions.TryGetValue($id, [ref]$session)
        $null = $store.Pending.TryGetValue($id, [ref]$pending)
        ConvertTo-JorSessionSummary -Tenant $id.ToLowerInvariant() -Session $session -Pending $pending
    }
}
