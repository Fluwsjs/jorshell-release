function Find-JorTenant {
    <#
    .SYNOPSIS
        Signs in with your own administrator account to a tenant that is not in JorShell yet, and
        reads its details for a new tenant profile.
    .DESCRIPTION
        Opens the Microsoft sign-in page in the default browser. Without -Domain you sign in to the
        tenant of the account you pick: the customer's own admin account. With -Domain you sign in
        to the tenant that owns that domain, for example with a partner or guest account.

        Returns the tenant ID, name, default and initial domain and whether directory sync is on,
        read from Microsoft Graph. Nothing is saved: add the profile with Add-JorTenant (or in
        JorShell). The sign-in stays in memory for 30 minutes and is taken over by the new profile
        when it uses your own account and the same tenant ID, so you sign in only once. When the
        tenant is already in JorShell with your own account, that profile gets the sign-in.
    .PARAMETER Domain
        A domain of the customer, such as klant.nl. Only needed when your account lives in another
        tenant (partner or guest account).
    .PARAMETER Service
        Services to sign in to: Graph (always) and Exchange. Default both.
    .PARAMETER TimeoutSeconds
        Maximum time to complete the sign-in in the browser. Default 300.
    .OUTPUTS
        JorShell.FoundTenant (no tokens)
    .EXAMPLE
        $found = Find-JorTenant
        Add-JorTenant -InputObject @{ id = 'klant-a'; displayName = $found.displayName; tenantId = $found.tenantId; primaryDomain = $found.primaryDomain; initialDomain = $found.initialDomain; signInAccount = $found.account; accentColor = '#22C55E' }

        Signs in, then adds the tenant; the new profile is signed in right away.
    #>
    [CmdletBinding()]
    [OutputType('JorShell.FoundTenant')]
    param(
        [ValidatePattern('^(?=.{4,253}$)([a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,63}$')]
        [string]
        $Domain,

        [ValidateSet('Graph', 'Exchange')]
        [string[]]
        $Service = @('Graph', 'Exchange'),

        [ValidateRange(30, 900)]
        [int]
        $TimeoutSeconds = 300
    )

    $services = @(@('Graph') + @($Service) | Select-Object -Unique)
    $authority = if ($Domain) { $Domain.Trim().ToLowerInvariant() } else { 'organizations' }
    $label = if ($Domain) { $authority } else { 'de tenant van je account' }
    Import-JorMsal

    $store = Get-JorSessionStore
    $cancellation = [System.Threading.CancellationTokenSource]::new([System.TimeSpan]::FromSeconds($TimeoutSeconds))
    $pending = [pscustomobject]@{
        Tenant        = $script:JorDiscoveryKey
        Access        = 'Read'
        Services      = $services
        StartedAt     = [datetime]::UtcNow.ToString('o')
        Cancellation  = $cancellation
        UserCancelled = $false
    }
    if (-not $store.Pending.TryAdd($script:JorDiscoveryKey, $pending)) {
        $cancellation.Dispose()
        throw 'Er loopt al een aanmelding voor een nieuwe tenant. Rond die af in je browser of annuleer hem.'
    }

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $tenantId = $null
    try {
        $signIn = Invoke-JorSessionSignIn -Authority $authority -TenantLabel $label -Service $services -Access Read -Pending $pending -TimeoutSeconds $TimeoutSeconds
        $tenantId = $signIn.TenantId
        $graph = $signIn.Services['Graph']
        $token = Invoke-JorMsalSilent -Client $graph.Client -Scopes $graph.Scopes -Account $graph.MsalAccount
        if (-not $token) {
            throw 'Microsoft gaf na het aanmelden geen toegangstoken. Probeer het opnieuw.'
        }
        $organization = Get-JorOrganizationInfo -AccessToken $token.AccessToken
        $token = $null
        if ($organization.id -ne $tenantId) {
            throw "Geweigerd: Microsoft Graph gaf de gegevens van tenant $($organization.id) in plaats van $tenantId."
        }
    }
    catch {
        $message = $_.Exception.Message
        $auditTenant = if ($tenantId) { $tenantId } else { 'nieuw' }
        Write-JorAudit -Tenant $auditTenant -Action 'jorshell.tenant.discover' -IsWhatIf $false -DurationMs ([int]$stopwatch.ElapsedMilliseconds) `
            -Parameters @{ domain = $Domain; services = $services } -Result $(if ($pending.UserCancelled) { 'Cancelled' } else { 'Failed' }) -Detail $message
        Write-JorLog -Level $(if ($pending.UserCancelled) { 'Info' } else { 'Error' }) -Message "Aanmelden bij een nieuwe tenant: $message"
        throw $message
    }
    finally {
        $removed = $null
        $null = $store.Pending.TryRemove($script:JorDiscoveryKey, [ref]$removed)
        $cancellation.Dispose()
    }

    $session = [pscustomobject]@{
        Tenant      = $null
        TenantId    = $tenantId
        DisplayName = $organization.displayName
        Account     = $signIn.Account
        Access      = 'Read'
        SignedInAt  = [datetime]::UtcNow.ToString('o')
        Services    = $signIn.Services
        FoundAt     = [datetime]::UtcNow
    }

    # Only one found tenant at a time: forget an earlier one that was never added.
    Clear-JorDiscoveredSession
    $existing = @(Get-JorTenant -WarningAction SilentlyContinue) | Where-Object { $_.tenantId -eq $tenantId } | Select-Object -First 1
    if ($existing -and $existing.authMode -eq 'delegated') {
        $session.Tenant = $existing.id
        $session.DisplayName = $existing.displayName
        Register-JorTenantSession -Session $session
        Write-JorAudit -Tenant $existing.id -Action 'jorshell.session.signin' -IsWhatIf $false -DurationMs ([int]$stopwatch.ElapsedMilliseconds) `
            -Parameters @{ account = $session.Account; services = $services; access = 'Read' } -Result 'Success' `
            -Detail "Aangemeld als $($session.Account) ($($services -join ', '))."
        Write-JorLog -Message "$($organization.displayName) staat al in JorShell als '$($existing.id)'; je bent daar nu aangemeld als $($session.Account)."
    }
    elseif ($existing) {
        # That profile connects through app registrations: do not keep a sign-in for it.
        Clear-JorTenantSessionCache -Session $session
        Write-JorLog -Message "$($organization.displayName) staat al in JorShell als '$($existing.id)' (app-registratie)."
    }
    else {
        $store.Discovered[$tenantId] = $session
        Write-JorLog -Message "Tenant gevonden: $($organization.displayName) ($tenantId), aangemeld als $($session.Account)."
    }
    Write-JorAudit -Tenant $(if ($existing) { $existing.id } else { $tenantId }) -Action 'jorshell.tenant.discover' -IsWhatIf $false `
        -DurationMs ([int]$stopwatch.ElapsedMilliseconds) -Parameters @{ domain = $Domain; services = $services; account = $session.Account } `
        -Result 'Success' -Detail "Tenant gevonden: $($organization.displayName) ($tenantId)."

    $initialDomain = if ($organization.initialDomain -like '*.onmicrosoft.com') { $organization.initialDomain } else { $null }
    [pscustomobject]@{
        PSTypeName            = 'JorShell.FoundTenant'
        tenantId              = $tenantId
        displayName           = $organization.displayName
        primaryDomain         = if ($organization.defaultDomain) { $organization.defaultDomain } else { $initialDomain }
        initialDomain         = $initialDomain
        onPremisesSyncEnabled = $organization.onPremisesSyncEnabled
        account               = $session.Account
        services              = @($services | ForEach-Object { $_.ToLowerInvariant() })
        existingTenant        = if ($existing) { $existing.id } else { $null }
        existingAuthMode      = if ($existing) { $existing.authMode } else { $null }
    }
}
