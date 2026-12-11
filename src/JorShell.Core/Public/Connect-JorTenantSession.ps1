function Connect-JorTenantSession {
    <#
    .SYNOPSIS
        Signs in to a tenant with your own administrator account, once per JorShell session.
    .DESCRIPTION
        Opens the Microsoft sign-in page in the default browser for each service (Graph first,
        then Exchange Online; the browser session usually makes the second one a single click).
        Uses Microsoft's own public clients, so no app registration is needed in the tenant.
        MFA, Conditional Access and PIM of the tenant apply as usual.

        The sign-in is verified against the tenant GUID of the profile and the same account must
        be used for every service. Tokens stay in the memory of this process: nothing is written
        to disk, and closing JorShell signs you out. Runs started with
        Invoke-JorChildProcess -UseSession get short-lived access tokens from this session.

        Read access requests the Graph permissions of the Reader list in
        config/app-permissions.json. Change with -Scope adds only those Graph permissions (the
        web app passes the graphScopes of the action you want to run); Change without -Scope
        adds the whole Operator list. What you can actually do is limited by your role in the
        tenant.
    .PARAMETER Tenant
        Tenant profile id.
    .PARAMETER Service
        Services to sign in to: Graph (always) and Exchange. Default both.
    .PARAMETER Access
        Read (default) or Change.
    .PARAMETER Scope
        With Change: the Graph permissions to add to the Reader list, for example
        'GroupMember.ReadWrite.All'.
    .PARAMETER TimeoutSeconds
        Maximum time to complete the sign-in in the browser. Default 300.
    .OUTPUTS
        JorShell.TenantSession (no tokens)
    .EXAMPLE
        Connect-JorTenantSession -Tenant klant-a

        Opens the browser to sign in to Microsoft Graph and Exchange Online for Klant A.
    #>
    [CmdletBinding()]
    [OutputType('JorShell.TenantSession')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Tenant,

        [ValidateSet('Graph', 'Exchange')]
        [string[]]
        $Service = @('Graph', 'Exchange'),

        [ValidateSet('Read', 'Change')]
        [string]
        $Access = 'Read',

        [ValidatePattern('^[A-Za-z][\w.-]{2,99}$')]
        [string[]]
        $Scope = @(),

        [ValidateRange(30, 900)]
        [int]
        $TimeoutSeconds = 300
    )

    $tenantProfile = Get-JorTenant -Id $Tenant
    $services = @(@('Graph') + @($Service) | Select-Object -Unique)
    Import-JorMsal

    $store = Get-JorSessionStore
    $cancellation = [System.Threading.CancellationTokenSource]::new([System.TimeSpan]::FromSeconds($TimeoutSeconds))
    $pending = [pscustomobject]@{
        Tenant        = $tenantProfile.id
        Access        = $Access
        Services      = $services
        StartedAt     = [datetime]::UtcNow.ToString('o')
        Cancellation  = $cancellation
        UserCancelled = $false
    }
    if (-not $store.Pending.TryAdd($tenantProfile.id, $pending)) {
        $cancellation.Dispose()
        throw "Er loopt al een aanmelding voor $($tenantProfile.displayName). Rond die af in je browser of annuleer hem."
    }

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $signIn = Invoke-JorSessionSignIn -Authority $tenantProfile.tenantId -TenantId $tenantProfile.tenantId -TenantLabel $tenantProfile.displayName `
            -Service $services -Access $Access -Scope @(if ($Access -eq 'Change') { $Scope }) -LoginHint $tenantProfile.signInAccount -Pending $pending -TimeoutSeconds $TimeoutSeconds
        $username = $signIn.Account
        if ($tenantProfile.signInAccount -and -not [string]::Equals($username, $tenantProfile.signInAccount, [System.StringComparison]::OrdinalIgnoreCase)) {
            Write-JorLog -Level Warn -Message "Aangemeld als $username; het profiel van $($tenantProfile.displayName) noemt $($tenantProfile.signInAccount)."
        }

        $session = [pscustomobject]@{
            Tenant      = $tenantProfile.id
            TenantId    = $tenantProfile.tenantId
            DisplayName = $tenantProfile.displayName
            Account     = $username
            Access      = $Access
            SignedInAt  = [datetime]::UtcNow.ToString('o')
            Services    = $signIn.Services
        }
        Register-JorTenantSession -Session $session

        Write-JorAudit -Tenant $tenantProfile.id -Action 'jorshell.session.signin' -IsWhatIf $false -DurationMs ([int]$stopwatch.ElapsedMilliseconds) `
            -Parameters @{ account = $username; services = $services; access = $Access; scopes = @($Scope) } -Result 'Success' `
            -Detail "Aangemeld als $username ($($services -join ', '))."
        ConvertTo-JorSessionSummary -Tenant $tenantProfile.id -Session $session
    }
    catch {
        $message = $_.Exception.Message
        Write-JorAudit -Tenant $tenantProfile.id -Action 'jorshell.session.signin' -IsWhatIf $false -DurationMs ([int]$stopwatch.ElapsedMilliseconds) `
            -Parameters @{ services = $services; access = $Access } -Result $(if ($pending.UserCancelled) { 'Cancelled' } else { 'Failed' }) -Detail $message
        Write-JorLog -Level $(if ($pending.UserCancelled) { 'Info' } else { 'Error' }) -Message "Aanmelden bij $($tenantProfile.displayName): $message"
        throw $message
    }
    finally {
        $removed = $null
        $null = $store.Pending.TryRemove($tenantProfile.id, [ref]$removed)
        $cancellation.Dispose()
    }
}
