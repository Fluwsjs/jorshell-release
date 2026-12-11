function Connect-JorTenant {
    <#
    .SYNOPSIS
        Connects to the services of one tenant and returns the explicit JorShell context.
    .DESCRIPTION
        How JorShell signs in depends on the profile's authMode:
          delegated  your own administrator account. In a run started by the web app the tokens
                     come from the JorShell sign-in session (-AccessToken); in the console you
                     sign in in the system browser.
          app        app-only with the certificate of the chosen role's app registration
                     (Reader for read actions, Operator for changes).
        -Interactive forces your own account, also for an app-registration tenant.

        Every service connection is verified against the tenant GUID of the profile; a
        connection to another tenant is closed immediately and raises an error. Tokens stay in
        this process; JorShell caches nothing on disk.

        Pass the returned context to every action with -JorContext.
    .PARAMETER Tenant
        Tenant profile id (see Get-JorTenant).
    .PARAMETER Role
        Reader (default) or Operator. With your own account the role does not change the token,
        but Invoke-JorGraph still refuses writes in a Reader context.
    .PARAMETER Service
        Services to connect: Graph, Exchange, Teams, AD.
    .PARAMETER Interactive
        Sign in with your own account in the system browser.
    .PARAMETER Scopes
        Graph scopes for interactive sign-in. Default: the Reader list (Operator list for the
        Operator role) of config/app-permissions.json.
    .PARAMETER OptionalService
        Services to connect when possible: a failing connection is logged as a warning and
        the context simply lacks that service (used by the assessment for Exchange Online).
    .PARAMETER AccessToken
        Access tokens per service (Graph, Exchange) as SecureString, handed over by the
        JorShell sign-in session. Used by the run engine, not typed by hand.
    .PARAMETER Account
        The signed-in account that belongs to -AccessToken.
    .OUTPUTS
        JorShell.Context
    .EXAMPLE
        $ctx = Connect-JorTenant -Tenant contoso-test -Service Graph, Exchange

        Connects as Reader to Graph and Exchange Online.
    #>
    [CmdletBinding()]
    [OutputType('JorShell.Context')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Tenant,

        [ValidateSet('Reader', 'Operator')]
        [string]
        $Role = 'Reader',

        [ValidateSet('Graph', 'Exchange', 'Teams', 'AD')]
        [string[]]
        $Service = @('Graph'),

        [switch]
        $Interactive,

        [string[]]
        $Scopes,

        [ValidateSet('Exchange')]
        [string[]]
        $OptionalService = @(),

        [hashtable]
        $AccessToken,

        [string]
        $Account
    )

    $tenantProfile = Get-JorTenant -Id $Tenant
    $authMode = if ($AccessToken) { 'AccessToken' } elseif ($Interactive -or $tenantProfile.authMode -eq 'delegated') { 'Interactive' } else { 'AppOnly' }
    if ($authMode -eq 'Interactive') {
        Assert-JorInteractiveSignInAllowed -TenantProfile $tenantProfile
    }
    $context = New-JorContextObject -TenantProfile $tenantProfile -Role $Role -AuthMode $authMode -Account $Account
    $services = @($Service | Select-Object -Unique)

    $certificate = $null
    if ($authMode -eq 'AppOnly' -and (@($services) + @($OptionalService) | Where-Object { $_ -ne 'AD' })) {
        $app = $tenantProfile.apps.($Role.ToLowerInvariant())
        $certificate = Resolve-JorCertificate -Thumbprint $app.certThumbprint
    }
    if ($authMode -eq 'Interactive' -and -not $Scopes) {
        $Scopes = (Get-JorAppPermission -Role $Role).Graph
    }
    $token = { param($Name) if ($AccessToken) { Get-JorMemberValue -InputObject $AccessToken -Name $Name } else { $null } }

    $modeLabel = switch ($authMode) { 'AccessToken' { "eigen account ($Account)" } 'Interactive' { 'eigen account, interactief' } default { 'app-only' } }
    Write-JorLog -Message ("Verbinden met {0} als {1} ({2}): {3}" -f $tenantProfile.displayName, $Role, $modeLabel, ($services -join ', '))
    try {
        foreach ($name in $services) {
            switch ($name) {
                'Graph' { Connect-JorGraphService -JorContext $context -Certificate $certificate -AccessToken (& $token 'Graph') -Scopes $Scopes }
                'Exchange' { Connect-JorExchangeService -JorContext $context -Certificate $certificate -AccessToken (& $token 'Exchange') }
                'Teams' { Connect-JorTeamsService -JorContext $context -Certificate $certificate }
                'AD' { Connect-JorAdService -JorContext $context }
            }
            Write-JorLog -Message "Verbonden met $name."
        }
        foreach ($name in @($OptionalService | Where-Object { $_ -notin $services })) {
            try {
                Connect-JorExchangeService -JorContext $context -Certificate $certificate -AccessToken (& $token 'Exchange')
                Write-JorLog -Message "Verbonden met $name."
            }
            catch {
                Write-JorLog -Level Warn -Message "Verbinden met $name lukte niet; verder zonder ${name}: $($_.Exception.Message)"
            }
        }
    }
    catch {
        Disconnect-JorTenant -JorContext $context
        throw
    }
    $context
}
