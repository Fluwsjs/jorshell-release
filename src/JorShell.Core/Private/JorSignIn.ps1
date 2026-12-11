# Sign-in with the administrator's own account (delegated), kept in memory only.
#
# The JorShell server signs in once per tenant through Microsoft's own public clients
# (Microsoft Graph Command Line Tools, Exchange Online PowerShell) in the system browser.
# MSAL keeps the tokens in this process's memory; nothing is written to disk. Every run
# gets short-lived access tokens over stdin (see Invoke-JorChildProcess -UseSession).

# Key of the pending sign-in of Find-JorTenant (profile ids cannot contain '#').
$script:JorDiscoveryKey = '#new'
# Minutes a sign-in of Find-JorTenant waits for a new profile to take it over.
$script:JorDiscoveryMinutes = 30

function Get-JorSignInService {
    <#
    .SYNOPSIS
        Public client and resource used to sign in to a service with the user's own account.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Graph', 'Exchange')]
        [string]
        $Name
    )

    switch ($Name) {
        # Microsoft Graph Command Line Tools: the app Connect-MgGraph uses.
        'Graph' {
            [pscustomobject]@{ Name = 'Graph'; Label = 'Microsoft Graph'; ClientId = '14d82eec-204b-4c2f-b7e8-296a70dab67e'; Resource = 'https://graph.microsoft.com'; ResourceAppId = '00000003-0000-0000-c000-000000000000' }
        }
        # Microsoft Exchange REST API Based PowerShell: the app Connect-ExchangeOnline uses.
        'Exchange' {
            [pscustomobject]@{ Name = 'Exchange'; Label = 'Exchange Online'; ClientId = 'fb78d390-0c51-40cd-8e17-fdbfab77341b'; Resource = 'https://outlook.office365.com'; ResourceAppId = '00000002-0000-0ff1-ce00-000000000000' }
        }
    }
}

function Get-JorSignInScope {
    <#
    .SYNOPSIS
        Delegated scopes requested at sign-in. Graph uses the Reader (read) or Operator (change)
        permission list of config/app-permissions.json; Exchange uses its default scope.
    .DESCRIPTION
        With -Extra, Change requests the Reader list plus only those Graph permissions (for
        example the graphScopes of one action), so consent is asked for no more than needed.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Graph', 'Exchange')]
        [string]
        $Service,

        [Parameter(Mandatory)]
        [ValidateSet('Read', 'Change')]
        [string]
        $Access,

        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]
        $Extra = @()
    )

    if ($Service -eq 'Exchange') {
        return , @('https://outlook.office365.com/.default')
    }
    $Extra = @($Extra | Where-Object { $_ })
    $names = if ($Access -eq 'Change' -and $Extra.Count -eq 0) {
        @((Get-JorAppPermission -Role Operator).Graph)
    }
    else {
        @((Get-JorAppPermission -Role Reader).Graph) + @($Extra)
    }
    , @($names | Where-Object { $_ } | Select-Object -Unique | ForEach-Object { "https://graph.microsoft.com/$_" })
}

function Get-JorGrantedScope {
    <#
    .SYNOPSIS
        The delegated permissions an access token really carries (its 'scp' claim), without the
        resource prefix. Falls back to the scopes MSAL reports.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        $AuthenticationResult
    )

    $names = @()
    try {
        $claims = Get-JorTokenClaim -Token ([string]$AuthenticationResult.AccessToken)
        $names = @(([string]$claims['scp']) -split '\s+')
    }
    catch {
        $names = @(Get-JorMemberValue -InputObject $AuthenticationResult -Name 'Scopes')
    }
    , @($names | Where-Object { $_ } | ForEach-Object { ($_ -replace '^https://graph\.microsoft\.com/', '') } |
            Where-Object { $_ -notin 'openid', 'profile', 'email', 'offline_access' } | Sort-Object -Unique)
}

function Get-JorSessionStore {
    <#
    .SYNOPSIS
        Process-wide in-memory store of sign-in sessions, shared by all Pode runspaces.
    .DESCRIPTION
        Module variables exist once per runspace, so the store lives in the AppDomain instead.
        It holds signed-in sessions (MSAL clients and accounts) and pending sign-ins.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $domain = [System.AppDomain]::CurrentDomain
    $store = $domain.GetData('JorShell.SessionStore')
    if ($null -ne $store -and $store.PSObject.Properties['AppClients']) {
        return $store
    }
    [System.Threading.Monitor]::Enter($domain)
    try {
        $store = $domain.GetData('JorShell.SessionStore')
        if ($null -eq $store) {
            $store = [pscustomobject]@{
                Sessions = [System.Collections.Concurrent.ConcurrentDictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
                Pending  = [System.Collections.Concurrent.ConcurrentDictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
            }
            $domain.SetData('JorShell.SessionStore', $store)
        }
        # Sign-ins of Find-JorTenant that no profile has taken over yet, by tenant GUID.
        # AppClients: MSAL clients of app registrations for reads in the server process (directory search).
        foreach ($name in 'Discovered', 'AppClients') {
            if (-not $store.PSObject.Properties[$name]) {
                $store | Add-Member -NotePropertyName $name -NotePropertyValue ([System.Collections.Concurrent.ConcurrentDictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase))
            }
        }
    }
    finally {
        [System.Threading.Monitor]::Exit($domain)
    }
    $store
}

function Import-JorMsal {
    <#
    .SYNOPSIS
        Loads the Microsoft Authentication Library (MSAL) that ships with Microsoft.Graph.Authentication.
    #>
    [CmdletBinding()]
    param()

    if ('Microsoft.Identity.Client.PublicClientApplicationBuilder' -as [type]) {
        return
    }
    $module = Get-Module -ListAvailable -Name 'Microsoft.Graph.Authentication' | Sort-Object -Property Version -Descending | Select-Object -First 1
    if (-not $module) {
        throw 'Module Microsoft.Graph.Authentication is nodig om aan te melden. Installeer met: Install-PSResource Microsoft.Graph.Authentication -Scope CurrentUser'
    }
    # A process holds one version of a library, and an older one makes Connect-ExchangeOnline fail
    # later in this process (ExchangeOnlineManagement ships newer ones): take the newest of both.
    $roots = @($module.ModuleBase) + @(Get-Module -ListAvailable -Name 'ExchangeOnlineManagement' | Sort-Object -Property Version -Descending | Select-Object -First 1 -ExpandProperty ModuleBase)
    $newest = {
        param($Name)
        Get-ChildItem -LiteralPath $roots -Recurse -Filter $Name -File |
            Where-Object { $_.FullName -notmatch '[\\/](Desktop|netFramework)[\\/]' } |
            Sort-Object -Property { [System.Reflection.AssemblyName]::GetAssemblyName($_.FullName).Version } -Descending |
            Select-Object -First 1
    }
    $msal = & $newest 'Microsoft.Identity.Client.dll'
    if (-not $msal) {
        throw "MSAL (Microsoft.Identity.Client.dll) niet gevonden in $($module.ModuleBase)."
    }
    $abstractions = & $newest 'Microsoft.IdentityModel.Abstractions.dll'
    try {
        if ($abstractions -and -not ('Microsoft.IdentityModel.Abstractions.IIdentityLogger' -as [type])) {
            Add-Type -LiteralPath $abstractions.FullName
        }
        Add-Type -LiteralPath $msal.FullName
    }
    catch {
        if (-not ('Microsoft.Identity.Client.PublicClientApplicationBuilder' -as [type])) {
            throw "MSAL kon niet worden geladen: $($_.Exception.Message)"
        }
    }
}

function New-JorMsalClient {
    <#
    .SYNOPSIS
        Creates an MSAL public client for one service and tenant, with an in-memory token cache.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory object only.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Graph', 'Exchange')]
        [string]
        $Service,

        [Parameter(Mandatory)]
        [string]
        $TenantId
    )

    $definition = Get-JorSignInService -Name $Service
    # Tenant-specific authority: the token always comes from this tenant, never from another one.
    $builder = [Microsoft.Identity.Client.PublicClientApplicationBuilder]::Create($definition.ClientId)
    $builder = $builder.WithAuthority("https://login.microsoftonline.com/$TenantId").WithRedirectUri('http://localhost')
    $builder.Build()
}

function Invoke-JorMsalInteractive {
    <#
    .SYNOPSIS
        Interactive sign-in in the system browser. Returns the MSAL AuthenticationResult.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Client,

        [Parameter(Mandatory)]
        [string[]]
        $Scopes,

        [string]
        $LoginHint,

        [System.Threading.CancellationToken]
        $CancellationToken = [System.Threading.CancellationToken]::None
    )

    $page = '<!doctype html><html lang="nl"><meta charset="utf-8"><title>JorShell</title>' +
    '<body style="background:#0E1E38;color:#E8EEF7;font-family:Segoe UI,system-ui,sans-serif;padding:48px">{0}</body></html>'
    $options = [Microsoft.Identity.Client.SystemWebViewOptions]::new()
    $options.HtmlMessageSuccess = $page -f '<h1 style="color:#F0A830">Aangemeld</h1><p>Je kunt dit tabblad sluiten en teruggaan naar JorShell.</p>'
    # MSAL fills in {0} (error) and {1} (description) itself.
    $options.HtmlMessageError = $page.Replace('{0}', '<h1 style="color:#EF4444">Aanmelden mislukt</h1><p>{0}: {1}</p><p>Sluit dit tabblad; JorShell toont wat er mis ging.</p>')

    $builder = $Client.AcquireTokenInteractive($Scopes).WithUseEmbeddedWebView($false).WithSystemWebViewOptions($options)
    $builder = if ($LoginHint) {
        $builder.WithLoginHint($LoginHint)
    }
    else {
        # Without a hint, always show the account picker so no other customer's session is reused.
        $builder.WithPrompt([Microsoft.Identity.Client.Prompt]::SelectAccount)
    }
    $builder.ExecuteAsync($CancellationToken).GetAwaiter().GetResult()
}

function Invoke-JorMsalSilent {
    <#
    .SYNOPSIS
        Returns a fresh access token from the in-memory cache, or $null when the user has to
        sign in again (expired refresh token, Conditional Access sign-in frequency, revoked).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Client,

        [Parameter(Mandatory)]
        [string[]]
        $Scopes,

        [Parameter(Mandatory)]
        $Account
    )

    try {
        $Client.AcquireTokenSilent($Scopes, $Account).ExecuteAsync().GetAwaiter().GetResult()
    }
    catch {
        $exception = Get-JorInnerException -Exception $_.Exception
        if ($exception.GetType().Name -eq 'MsalUiRequiredException') {
            return $null
        }
        throw
    }
}

function Clear-JorMsalAccount {
    <#
    .SYNOPSIS
        Removes an account and its tokens from an MSAL client's in-memory cache.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Client,

        [Parameter(Mandatory)]
        $Account
    )

    $null = $Client.RemoveAsync($Account).GetAwaiter().GetResult()
}

function Clear-JorTenantSessionCache {
    <#
    .SYNOPSIS
        Drops the accounts and tokens of a session from the MSAL in-memory caches.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Session
    )

    foreach ($entry in @($Session.Services.Values)) {
        try {
            Clear-JorMsalAccount -Client $entry.Client -Account $entry.MsalAccount
        }
        catch {
            Write-Verbose "Tokencache leegmaken mislukt: $($_.Exception.Message)"
        }
    }
}

function Get-JorInnerException {
    <#
    .SYNOPSIS
        Unwraps PowerShell's MethodInvocationException (and AggregateException) to the real exception.
    #>
    [CmdletBinding()]
    [OutputType([System.Exception])]
    param(
        [Parameter(Mandatory)]
        [System.Exception]
        $Exception
    )

    $current = $Exception
    while (($current -is [System.Management.Automation.MethodInvocationException] -or $current -is [System.AggregateException]) -and $current.InnerException) {
        $current = $current.InnerException
    }
    $current
}

function Format-JorSignInError {
    <#
    .SYNOPSIS
        Turns an MSAL or Entra ID sign-in error into a readable Dutch message with a hint.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [System.Exception]
        $Exception,

        [Parameter(Mandatory)]
        [string]
        $ServiceLabel,

        [switch]
        $Cancelled,

        [switch]
        $TimedOut,

        [int]
        $TimeoutSeconds
    )

    $inner = Get-JorInnerException -Exception $Exception
    if ($TimedOut) {
        return "Aanmelden bij $ServiceLabel duurde langer dan $TimeoutSeconds seconden en is gestopt. Probeer het opnieuw."
    }
    if ($Cancelled -or $inner -is [System.OperationCanceledException]) {
        return 'Aanmelden is geannuleerd.'
    }

    $text = [string]$inner.Message
    $code = [regex]::Match($text, 'AADSTS\d+').Value
    $errorCode = [string](Get-JorMemberValue -InputObject $inner -Name 'ErrorCode')
    $firstLine = ($text -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
    $hint = switch -Regex ("$code $errorCode") {
        'AADSTS65001|consent_required' { "Er is nog geen toestemming gegeven voor $ServiceLabel in deze tenant. Meld je aan als beheerder en geef toestemming namens de organisatie, of vraag een Global Administrator dat te doen."; break }
        'AADSTS9009[45]' { "Een beheerder moet eerst toestemming geven voor de rechten die JorShell vraagt (Microsoft Graph Command Line Tools). Vraag een Global Administrator van de klant om aan te melden en toestemming te geven namens de organisatie."; break }
        'AADSTS50105' { 'Je account is niet toegewezen aan deze Microsoft-app in de tenant van de klant. Vraag de beheerder om je toe te wijzen.'; break }
        'AADSTS53003' { 'Aanmelden is geblokkeerd door Conditional Access van de klant.'; break }
        'AADSTS50020|AADSTS90072|AADSTS50034|AADSTS50059' { 'Dit account bestaat niet in deze tenant. Kies het beheerdersaccount van deze klant.'; break }
        'AADSTS50076|AADSTS50079' { 'De klant vereist MFA; rond de MFA-stap af in het aanmeldvenster.'; break }
        'access_denied|authentication_canceled|AADSTS65004' { 'Aanmelden is in de browser afgebroken of geweigerd.'; break }
        default { $null }
    }
    $message = "Aanmelden bij $ServiceLabel mislukt"
    if ($code) { $message += " ($code)" }
    $message += '.'
    if ($hint) { $message += " $hint" }
    elseif ($firstLine) { $message += " $firstLine" }
    $message
}

function ConvertTo-JorSessionSummary {
    <#
    .SYNOPSIS
        Public view of a sign-in session: account, services and times, never tokens.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        $Session,

        $Pending
    )

    if (-not $Session -and -not $Pending) {
        return $null
    }
    $expiresOn = $null
    if ($Session) {
        $expiresOn = @($Session.Services.Values | ForEach-Object { $_.ExpiresOn } | Sort-Object) | Select-Object -First 1
    }
    [pscustomobject]@{
        PSTypeName = 'JorShell.TenantSession'
        tenant     = $Tenant
        state      = if ($Pending) { 'signing-in' } else { 'signed-in' }
        account    = if ($Session) { $Session.Account } else { $null }
        access     = if ($Pending) { $Pending.Access.ToLowerInvariant() } else { $Session.Access.ToLowerInvariant() }
        services   = if ($Pending) { @($Pending.Services | ForEach-Object { $_.ToLowerInvariant() }) } else { @($Session.Services.Keys | ForEach-Object { $_.ToLowerInvariant() }) }
        signedInAt = if ($Session) { $Session.SignedInAt } else { $null }
        # Graph permissions of the sign-in (names only), to see whether an action may change.
        scopes     = if ($Session -and $Session.Services.Contains('Graph')) { @(Get-JorMemberValue -InputObject $Session.Services['Graph'] -Name 'GrantedScopes') } else { @() }
        startedAt  = if ($Pending) { $Pending.StartedAt } else { $null }
        expiresOn  = if ($expiresOn) { ([datetime]$expiresOn).ToString('o') } else { $null }
    }
}

function Get-JorSessionAccessToken {
    <#
    .SYNOPSIS
        Fresh access tokens for every service of a signed-in tenant session (for one run).
    .DESCRIPTION
        Uses the in-memory refresh token. When Entra ID requires a new sign-in, the session is
        removed and a readable error is thrown. -Service limits it to those services.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [ValidateSet('Graph', 'Exchange')]
        [string[]]
        $Service
    )

    $store = Get-JorSessionStore
    $session = $null
    if (-not $store.Sessions.TryGetValue($Tenant, [ref]$session)) {
        throw "Je bent niet aangemeld bij tenant '$Tenant'. Meld je eerst aan."
    }

    $tokens = @{}
    foreach ($name in @($session.Services.Keys)) {
        if ($Service -and $name -notin $Service) {
            continue
        }
        $entry = $session.Services[$name]
        $label = (Get-JorSignInService -Name $name).Label
        $result = $null
        try {
            $result = Invoke-JorMsalSilent -Client $entry.Client -Scopes $entry.Scopes -Account $entry.MsalAccount
        }
        catch {
            throw (Format-JorSignInError -Exception $_.Exception -ServiceLabel $label)
        }
        if (-not $result) {
            $removed = $null
            $null = $store.Sessions.TryRemove($Tenant, [ref]$removed)
            Write-JorLog -Level Warn -Message "Aanmelding bij $label voor $($session.DisplayName) is verlopen."
            throw "Je aanmelding bij $label voor $($session.DisplayName) is verlopen, bijvoorbeeld door de aanmeldfrequentie van de klant. Meld je opnieuw aan."
        }
        if (([string]$result.TenantId).ToLowerInvariant() -ne $session.TenantId) {
            throw "Geweigerd: het token voor $label hoort bij tenant $($result.TenantId) in plaats van $($session.TenantId)."
        }
        $entry.ExpiresOn = $result.ExpiresOn.UtcDateTime
        if ($name -eq 'Graph') {
            $entry | Add-Member -NotePropertyName 'GrantedScopes' -NotePropertyValue (Get-JorGrantedScope -AuthenticationResult $result) -Force
        }
        $tokens[$name] = [string]$result.AccessToken
    }
    [pscustomobject]@{
        Account = $session.Account
        Access  = $session.Access
        Tokens  = $tokens
    }
}
