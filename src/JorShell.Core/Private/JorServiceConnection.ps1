function Connect-JorGraphService {
    <#
    .SYNOPSIS
        Signs in to Microsoft Graph for the tenant in the context and verifies the tenant.
    .DESCRIPTION
        AppOnly uses the certificate of the context's role. AccessToken uses a token from the
        JorShell sign-in session (checked for tenant, audience and expiry first). Interactive
        uses the system browser (WAM disabled for the duration of the sign-in) and keeps the
        token in this process only.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [System.Security.Cryptography.X509Certificates.X509Certificate2]
        $Certificate,

        [securestring]
        $AccessToken,

        [string[]]
        $Scopes
    )

    Import-JorDependency -Name 'Microsoft.Graph.Authentication'
    $tenantId = $JorContext.Tenant.tenantId

    if ($JorContext.AuthMode -eq 'AccessToken') {
        if (-not $AccessToken) {
            throw 'Er is geen Graph-token voor deze run. Meld je opnieuw aan bij de tenant.'
        }
        $null = Assert-JorAccessToken -Token (ConvertFrom-JorSecureString -SecureString $AccessToken) -TenantId $tenantId -Service Graph
        $null = Connect-MgGraph -AccessToken $AccessToken -NoWelcome -ErrorAction Stop
    }
    elseif ($JorContext.AuthMode -eq 'Interactive') {
        Assert-JorInteractiveSignInAllowed -TenantProfile $JorContext.Tenant
        # WAM needs a visible parent window, which a JorShell child process does not have.
        $wamWasDisabled = [bool](Get-MgGraphOption).DisableLoginByWAM
        try {
            if (-not $wamWasDisabled) {
                Set-MgGraphOption -DisableLoginByWAM $true
            }
            $scopeList = if ($Scopes) { $Scopes } else { @('Organization.Read.All') }
            $null = Connect-MgGraph -TenantId $tenantId -Scopes $scopeList -ContextScope Process -NoWelcome -ErrorAction Stop
        }
        finally {
            if (-not $wamWasDisabled) {
                Set-MgGraphOption -DisableLoginByWAM $false
            }
        }
    }
    else {
        if (-not $Certificate) {
            throw 'Voor app-only aanmelden bij Graph is een certificaat nodig.'
        }
        $null = Connect-MgGraph -ClientId $JorContext.AppId -TenantId $tenantId -Certificate $Certificate -ContextScope Process -NoWelcome -ErrorAction Stop
    }

    $mgContext = Get-MgContext
    if (-not $mgContext -or [string]$mgContext.TenantId -ne $tenantId) {
        $seen = if ($mgContext) { [string]$mgContext.TenantId } else { 'geen' }
        $null = Disconnect-MgGraph -ErrorAction SilentlyContinue
        throw "Graph is verbonden met tenant $seen in plaats van $tenantId ($($JorContext.Tenant.displayName)). De verbinding is verbroken."
    }

    $JorContext.Services['Graph'] = [pscustomobject]@{
        Connected = $true
        AuthType  = [string]$mgContext.AuthType
        Account   = if ($JorContext.AuthMode -ne 'AppOnly') { [string]$mgContext.Account } else { $null }
        Scopes    = @($mgContext.Scopes)
    }
    if ($JorContext.AuthMode -ne 'AppOnly' -and -not $JorContext.Account) {
        $JorContext.Account = [string]$mgContext.Account
    }
}

function Connect-JorExchangeService {
    <#
    .SYNOPSIS
        Connects to Exchange Online for the tenant in the context and verifies the tenant.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [System.Security.Cryptography.X509Certificates.X509Certificate2]
        $Certificate,

        [securestring]
        $AccessToken
    )

    Import-JorDependency -Name 'ExchangeOnlineManagement'
    $tenantProfile = $JorContext.Tenant
    $common = @{
        ShowBanner            = $false
        ShowProgress          = $false
        SkipLoadingCmdletHelp = $true
        ErrorAction           = 'Stop'
    }

    if ($JorContext.AuthMode -eq 'AccessToken') {
        if (-not $AccessToken) {
            throw 'Er is geen Exchange-token voor deze run: meld je aan met Exchange Online erbij.'
        }
        $plain = ConvertFrom-JorSecureString -SecureString $AccessToken
        $claims = Assert-JorAccessToken -Token $plain -TenantId $tenantProfile.tenantId -Service Exchange
        $userPrincipalName = @($claims['upn'], $claims['unique_name'], $claims['preferred_username'], $JorContext.Account) |
            Where-Object { $_ -and ([string]$_).Contains('@') } | Select-Object -First 1
        if (-not $userPrincipalName) {
            throw 'Het Exchange-token bevat geen gebruikersnaam.'
        }
        Connect-ExchangeOnline @common -AccessToken $plain -UserPrincipalName ([string]$userPrincipalName)
    }
    elseif ($JorContext.AuthMode -eq 'Interactive') {
        Assert-JorInteractiveSignInAllowed -TenantProfile $tenantProfile
        Connect-ExchangeOnline @common -DisableWAM
    }
    else {
        if (-not $tenantProfile.initialDomain) {
            throw "Voor Exchange Online is het initiële domein (.onmicrosoft.com) nodig. Vul het in bij tenant '$($tenantProfile.displayName)'."
        }
        if (-not $Certificate) {
            throw 'Voor app-only aanmelden bij Exchange Online is een certificaat nodig.'
        }
        Connect-ExchangeOnline @common -AppId $JorContext.AppId -Certificate $Certificate -Organization $tenantProfile.initialDomain
    }

    $connection = @(Get-ConnectionInformation | Where-Object { [string]$_.State -eq 'Connected' }) | Select-Object -Last 1
    $seen = if ($connection) { ([string]$connection.TenantID).ToLowerInvariant() } else { '' }
    if ($seen -ne $tenantProfile.tenantId) {
        Disconnect-ExchangeOnline -Confirm:$false -ErrorAction SilentlyContinue
        throw "Exchange Online is verbonden met tenant '$seen' in plaats van $($tenantProfile.tenantId) ($($tenantProfile.displayName)). De verbinding is verbroken."
    }

    $JorContext.Services['Exchange'] = [pscustomobject]@{
        Connected    = $true
        ConnectionId = [string]$connection.ConnectionId
        Organization = [string]$connection.Organization
    }
}

function Connect-JorTeamsService {
    <#
    .SYNOPSIS
        Connects to Microsoft Teams (only needed for Teams policies; the rest goes via Graph).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [System.Security.Cryptography.X509Certificates.X509Certificate2]
        $Certificate
    )

    if ($JorContext.AuthMode -eq 'AccessToken') {
        throw 'Teams-PowerShell met je eigen account via de JorShell-aanmelding is nog niet beschikbaar. Teams en leden lopen via Graph.'
    }
    Import-JorDependency -Name 'MicrosoftTeams'
    $tenantId = $JorContext.Tenant.tenantId
    if ($JorContext.AuthMode -eq 'Interactive') {
        Assert-JorInteractiveSignInAllowed -TenantProfile $JorContext.Tenant
        $result = Connect-MicrosoftTeams -TenantId $tenantId -DisableWAM -ErrorAction Stop
    }
    else {
        if (-not $Certificate) {
            throw 'Voor app-only aanmelden bij Teams is een certificaat nodig.'
        }
        $result = Connect-MicrosoftTeams -TenantId $tenantId -Certificate $Certificate -ApplicationId $JorContext.AppId -ErrorAction Stop
    }

    $seen = [string](Get-JorMemberValue -InputObject (Get-JorMemberValue -InputObject $result -Name 'Tenant') -Name 'Id')
    if ($seen -and $seen.ToLowerInvariant() -ne $tenantId) {
        Disconnect-MicrosoftTeams -ErrorAction SilentlyContinue
        throw "Teams is verbonden met tenant $seen in plaats van $tenantId. De verbinding is verbroken."
    }
    $JorContext.Services['Teams'] = [pscustomobject]@{ Connected = $true }
}

function Test-JorTcpPort {
    <#
    .SYNOPSIS
        Returns $true when a TCP connection to HostName:Port succeeds within the timeout.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]
        $HostName,

        [Parameter(Mandatory)]
        [ValidateRange(1, 65535)]
        [int]
        $Port,

        [ValidateRange(100, 60000)]
        [int]
        $TimeoutMs = 3000
    )

    $client = [System.Net.Sockets.TcpClient]::new()
    try {
        $task = $client.ConnectAsync($HostName, $Port)
        if (-not $task.Wait($TimeoutMs)) {
            return $false
        }
        return $client.Connected
    }
    catch {
        return $false
    }
    finally {
        $client.Dispose()
    }
}

function Connect-JorAdService {
    <#
    .SYNOPSIS
        Prepares on-premises AD access: checks the module and ADWS port and loads the credential
        from SecretManagement. Actions use it through Get-JorAdParameter.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext
    )

    $tenantProfile = $JorContext.Tenant
    if (-not $tenantProfile.isHybrid) {
        throw "Tenant '$($tenantProfile.displayName)' is niet hybride; on-premises AD is niet beschikbaar."
    }
    if (-not $tenantProfile.adServer) {
        throw "Er is geen AD-server ingesteld voor tenant '$($tenantProfile.displayName)'."
    }
    if (-not (Get-Module -ListAvailable -Name 'ActiveDirectory')) {
        throw 'De ActiveDirectory-module (RSAT) is niet geïnstalleerd op deze computer.'
    }
    if (-not (Test-JorTcpPort -HostName $tenantProfile.adServer -Port 9389)) {
        throw "AD-server $($tenantProfile.adServer) is niet bereikbaar op poort 9389 (Active Directory Web Services). Controleer VPN of netwerk."
    }

    $credential = $null
    if ($tenantProfile.adCredentialSecretName) {
        Import-JorDependency -Name 'Microsoft.PowerShell.SecretManagement'
        $credential = Get-Secret -Name $tenantProfile.adCredentialSecretName -ErrorAction Stop
        if ($credential -isnot [System.Management.Automation.PSCredential]) {
            throw "Secret '$($tenantProfile.adCredentialSecretName)' is geen PSCredential."
        }
    }
    $JorContext.Services['AD'] = [pscustomobject]@{
        Connected  = $true
        Server     = $tenantProfile.adServer
        Credential = $credential
    }
}
