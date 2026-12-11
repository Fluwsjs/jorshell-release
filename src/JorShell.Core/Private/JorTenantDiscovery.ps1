# Signing in before a tenant profile exists (Find-JorTenant) and handing that sign-in to the
# profile that is added for it, so the administrator signs in only once.

function Invoke-JorSessionSignIn {
    <#
    .SYNOPSIS
        Interactive sign-in to each service with one account, verified against one tenant.
    .DESCRIPTION
        The first service signs in at -Authority: a tenant GUID, a domain name or 'organizations'
        (the tenant of the account you pick). Without -TenantId the first sign-in decides the
        tenant; every following service signs in at that tenant GUID. A sign-in that ends up in
        another tenant, or with another account, is refused. Errors are thrown as readable Dutch
        messages. Returns TenantId, Account and the MSAL entries per service (no tokens).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Authority,

        [string]
        $TenantId,

        [Parameter(Mandatory)]
        [string]
        $TenantLabel,

        [Parameter(Mandatory)]
        [ValidateSet('Graph', 'Exchange')]
        [string[]]
        $Service,

        [Parameter(Mandatory)]
        [ValidateSet('Read', 'Change')]
        [string]
        $Access,

        # Extra Graph permissions to request with Change (for example the graphScopes of an action).
        [AllowEmptyCollection()]
        [string[]]
        $Scope = @(),

        [string]
        $LoginHint,

        # Pending entry with Cancellation (CancellationTokenSource) and UserCancelled.
        [Parameter(Mandatory)]
        $Pending,

        [int]
        $TimeoutSeconds = 300
    )

    $guid = '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    $expected = if ($TenantId) { $TenantId.ToLowerInvariant() } else { $null }
    $currentLabel = 'Microsoft'
    try {
        $signedIn = [ordered]@{}
        $hint = $LoginHint
        $username = $null
        foreach ($name in $Service) {
            $definition = Get-JorSignInService -Name $name
            $currentLabel = $definition.Label
            Write-JorLog -Message "Aanmelden bij $($definition.Label) voor $($TenantLabel): rond de aanmelding af in je browser."
            $client = New-JorMsalClient -Service $name -TenantId $(if ($expected) { $expected } else { $Authority })
            $scopes = Get-JorSignInScope -Service $name -Access $Access -Extra $Scope
            $result = Invoke-JorMsalInteractive -Client $client -Scopes $scopes -LoginHint $hint -CancellationToken $Pending.Cancellation.Token

            $resultTenant = ([string]$result.TenantId).ToLowerInvariant()
            if ($resultTenant -notmatch $guid) {
                throw "Geweigerd: $($definition.Label) gaf geen geldige tenant terug."
            }
            if (-not $expected) {
                $expected = $resultTenant
            }
            if ($resultTenant -ne $expected) {
                throw "Geweigerd: je bent bij $($definition.Label) aangemeld in tenant $resultTenant in plaats van $expected ($TenantLabel)."
            }
            $resultAccount = [string]$result.Account.Username
            if ($username -and -not [string]::Equals($resultAccount, $username, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "Geweigerd: bij $($definition.Label) meldde je je aan als $resultAccount, maar eerder als $username. Gebruik voor elke dienst hetzelfde account."
            }
            $username = $resultAccount
            $hint = $resultAccount
            $signedIn[$name] = [pscustomobject]@{
                Client      = $client
                MsalAccount = $result.Account
                Scopes      = $scopes
                ExpiresOn   = $result.ExpiresOn.UtcDateTime
                # What the token really allows: consent given earlier counts too.
                GrantedScopes = if ($name -eq 'Graph') { Get-JorGrantedScope -AuthenticationResult $result } else { @() }
            }
            Write-JorLog -Message "Aangemeld bij $($definition.Label) als $username."
        }
        [pscustomobject]@{ TenantId = $expected; Account = $username; Services = $signedIn }
    }
    catch {
        if ($_.Exception.Message -like 'Geweigerd:*') {
            throw $_.Exception.Message
        }
        $timedOut = $Pending.Cancellation.IsCancellationRequested -and -not $Pending.UserCancelled
        throw (Format-JorSignInError -Exception $_.Exception -ServiceLabel $currentLabel -Cancelled:$Pending.UserCancelled -TimedOut:$timedOut -TimeoutSeconds $TimeoutSeconds)
    }
}

function Register-JorTenantSession {
    <#
    .SYNOPSIS
        Makes a session the sign-in of its tenant profile, replacing (and clearing) an earlier one.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Session
    )

    $store = Get-JorSessionStore
    $previous = $null
    if ($store.Sessions.TryGetValue($Session.Tenant, [ref]$previous) -and -not [object]::ReferenceEquals($previous, $Session)) {
        Clear-JorTenantSessionCache -Session $previous
    }
    $store.Sessions[$Session.Tenant] = $Session
}

function Get-JorOrganizationInfo {
    <#
    .SYNOPSIS
        Reads the tenant ID, name, domains and directory sync state from Microsoft Graph.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $AccessToken
    )

    $uri = 'https://graph.microsoft.com/v1.0/organization?$select=id,displayName,verifiedDomains,onPremisesSyncEnabled'
    try {
        $response = Invoke-RestMethod -Method Get -Uri $uri -Headers @{ Authorization = "Bearer $AccessToken" } -TimeoutSec 30
    }
    catch {
        throw "De tenantgegevens konden niet worden gelezen uit Microsoft Graph: $($_.Exception.Message)"
    }
    $organization = @($response.value) | Select-Object -First 1
    if (-not $organization) {
        throw 'Microsoft Graph gaf geen tenantgegevens terug.'
    }
    $domains = @($organization.verifiedDomains)
    $default = $domains | Where-Object { $_.isDefault } | Select-Object -First 1
    $initial = $domains | Where-Object { $_.isInitial } | Select-Object -First 1
    [pscustomobject]@{
        id                    = ([string]$organization.id).ToLowerInvariant()
        displayName           = [string]$organization.displayName
        defaultDomain         = if ($default) { ([string]$default.name).ToLowerInvariant() } else { $null }
        initialDomain         = if ($initial) { ([string]$initial.name).ToLowerInvariant() } else { $null }
        onPremisesSyncEnabled = [bool]$organization.onPremisesSyncEnabled
    }
}

function Clear-JorDiscoveredSession {
    <#
    .SYNOPSIS
        Forgets sign-ins of Find-JorTenant that no profile has taken over, and their tokens.
    #>
    [CmdletBinding()]
    param()

    $store = Get-JorSessionStore
    foreach ($key in @($store.Discovered.Keys)) {
        $found = $null
        if ($store.Discovered.TryRemove($key, [ref]$found)) {
            Clear-JorTenantSessionCache -Session $found
        }
    }
}

function Move-JorDiscoveredSession {
    <#
    .SYNOPSIS
        Hands the sign-in of Find-JorTenant to a new tenant profile with the same tenant ID.
    .DESCRIPTION
        Only a profile that connects with your own account takes the sign-in over, and only
        within 30 minutes of signing in. Otherwise the sign-in is dropped.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $TenantProfile
    )

    $store = Get-JorSessionStore
    $found = $null
    if (-not $store.Discovered.TryRemove([string]$TenantProfile.tenantId, [ref]$found)) {
        return
    }
    $fresh = ([datetime]::UtcNow - [datetime]$found.FoundAt).TotalMinutes -lt $script:JorDiscoveryMinutes
    if ($TenantProfile.authMode -ne 'delegated' -or -not $fresh) {
        Clear-JorTenantSessionCache -Session $found
        return
    }
    $found.Tenant = $TenantProfile.id
    $found.DisplayName = $TenantProfile.displayName
    Register-JorTenantSession -Session $found
    Write-JorAudit -Tenant $TenantProfile.id -Action 'jorshell.session.signin' -IsWhatIf $false `
        -Parameters @{ account = $found.Account; services = @($found.Services.Keys); access = $found.Access } -Result 'Success' `
        -Detail "Aangemeld als $($found.Account) (aanmelding van het toevoegen overgenomen)."
    Write-JorLog -Message "Aangemeld bij $($TenantProfile.displayName) als $($found.Account): de aanmelding van het toevoegen is overgenomen."
    if ($TenantProfile.signInAccount -and -not [string]::Equals($found.Account, $TenantProfile.signInAccount, [System.StringComparison]::OrdinalIgnoreCase)) {
        Write-JorLog -Level Warn -Message "Aangemeld als $($found.Account); het profiel van $($TenantProfile.displayName) noemt $($TenantProfile.signInAccount)."
    }
}
