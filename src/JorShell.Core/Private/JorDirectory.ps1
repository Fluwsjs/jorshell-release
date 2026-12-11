function Get-JorAppAccessToken {
    <#
    .SYNOPSIS
        App-only Microsoft Graph token of a tenant's app registration, for reads in this process.
    .DESCRIPTION
        Uses the certificate in Cert:\CurrentUser\My. The MSAL client is kept in memory per
        tenant, app and certificate, so MSAL reuses the token until it nearly expires.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $TenantProfile,

        [ValidateSet('Reader', 'Operator')]
        [string]
        $Role = 'Reader'
    )

    $app = Get-JorMemberValue -InputObject $TenantProfile.apps -Name $Role.ToLowerInvariant()
    if (-not $app -or -not $app.appId -or -not $app.certThumbprint) {
        throw "Voor $($TenantProfile.displayName) is geen JorShell-$Role-app ingesteld."
    }
    Import-JorMsal
    $store = Get-JorSessionStore
    $key = '{0}|{1}|{2}' -f $TenantProfile.tenantId, $app.appId, $app.certThumbprint
    $client = $null
    if (-not $store.AppClients.TryGetValue($key, [ref]$client)) {
        $certificate = Resolve-JorCertificate -Thumbprint $app.certThumbprint
        $builder = [Microsoft.Identity.Client.ConfidentialClientApplicationBuilder]::Create($app.appId)
        $client = $builder.WithCertificate($certificate).WithAuthority("https://login.microsoftonline.com/$($TenantProfile.tenantId)").Build()
        $null = $store.AppClients.TryAdd($key, $client)
    }
    try {
        $result = $client.AcquireTokenForClient([string[]]@('https://graph.microsoft.com/.default')).ExecuteAsync().GetAwaiter().GetResult()
    }
    catch {
        $inner = Get-JorInnerException -Exception $_.Exception
        throw "Aanmelden met JorShell-$Role voor $($TenantProfile.displayName) mislukte: $($inner.Message)"
    }
    $token = [string]$result.AccessToken
    $null = Assert-JorAccessToken -Token $token -TenantId $TenantProfile.tenantId -Service Graph
    $token
}

function Get-JorDirectoryToken {
    <#
    .SYNOPSIS
        A Graph token with read access to a tenant, for searches in this process: the in-memory
        sign-in of your own account, or the Reader app. Never the Operator app.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $TenantProfile
    )

    if ($TenantProfile.authMode -ne 'delegated') {
        return Get-JorAppAccessToken -TenantProfile $TenantProfile -Role Reader
    }
    $session = Get-JorSessionAccessToken -Tenant $TenantProfile.id -Service Graph
    $token = $session.Tokens['Graph']
    if (-not $token) {
        throw "Je aanmelding bij $($TenantProfile.displayName) heeft geen toegang tot Microsoft Graph. Meld je opnieuw aan."
    }
    $token
}

function Invoke-JorDirectoryRequest {
    <#
    .SYNOPSIS
        One GET on Microsoft Graph v1.0 with a bearer token. Returns the HTTP status and body;
        throws only when Graph cannot be reached.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Token,

        [Parameter(Mandatory)]
        [string]
        $Path,

        # Advanced query ($search): needs ConsistencyLevel eventual.
        [switch]
        $Advanced
    )

    $headers = @{ Authorization = "Bearer $Token" }
    if ($Advanced) {
        $headers['ConsistencyLevel'] = 'eventual'
    }
    $statusCode = 0
    try {
        $body = Invoke-RestMethod -Method Get -Uri "https://graph.microsoft.com/v1.0/$Path" -Headers $headers -TimeoutSec 15 -SkipHttpErrorCheck -StatusCodeVariable statusCode
    }
    catch {
        throw "Microsoft Graph is niet bereikbaar: $($_.Exception.Message)"
    }
    [pscustomobject]@{ Status = [int]$statusCode; Body = $body }
}

function Assert-JorDirectoryResponse {
    <#
    .SYNOPSIS
        Throws a readable Dutch error for a failed directory request.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Response,

        [Parameter(Mandatory)]
        $TenantProfile
    )

    if ($Response.Status -ge 200 -and $Response.Status -lt 300) {
        return
    }
    $graphError = Get-JorMemberValue -InputObject $Response.Body -Name 'error'
    $detail = [string](Get-JorMemberValue -InputObject $graphError -Name 'message')
    $suffix = if ($detail) { ": $detail" } else { '.' }
    $name = $TenantProfile.displayName
    switch ($Response.Status) {
        401 { throw "Microsoft Graph weigerde de aanmelding voor $name (401). Meld je opnieuw aan." }
        403 { throw "Je hebt in $name geen leesrechten op gebruikers of groepen (403)$suffix" }
        429 { throw 'Microsoft Graph vraagt om even te wachten (429). Probeer het zo opnieuw.' }
        default { throw "Zoeken in Microsoft Graph mislukte ($($Response.Status))$suffix" }
    }
}

function ConvertTo-JorDirectoryItem {
    <#
    .SYNOPSIS
        A user or group from Graph as a picker entry: what to show and what goes in the field.
    .DESCRIPTION
        Users go in the field as their UPN. Groups go in as their object ID, because names
        need not be unique. membersEditable follows the same rules as the actions that change
        members: no dynamic groups, no groups from on-premises AD, no distribution lists or
        mail-enabled security groups (those belong to Exchange Online).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('User', 'Group')]
        [string]
        $Kind,

        [Parameter(Mandatory)]
        $InputObject
    )

    $source = $InputObject
    $value = { param($Name) Get-JorMemberValue -InputObject $source -Name $Name }
    $id = [string](& $value 'id')
    $displayName = [string](& $value 'displayName')
    $mail = [string](& $value 'mail')
    if ($Kind -eq 'User') {
        $upn = [string](& $value 'userPrincipalName')
        $tags = [System.Collections.Generic.List[string]]::new()
        if ((& $value 'userType') -eq 'Guest') { $tags.Add('Gast') }
        if ((& $value 'accountEnabled') -eq $false) { $tags.Add('Uitgeschakeld') }
        return [pscustomobject][ordered]@{
            id              = $id
            kind            = 'user'
            displayName     = if ($displayName) { $displayName } else { $upn }
            value           = if ($upn) { $upn } else { $id }
            secondary       = $upn
            tags            = [string[]]$tags.ToArray()
            membersEditable = $null
            reason          = $null
        }
    }

    $types = @(& $value 'groupTypes')
    $unified = $types -contains 'Unified'
    $dynamic = $types -contains 'DynamicMembership'
    $synced = [bool](& $value 'onPremisesSyncEnabled')
    $mailEnabled = [bool](& $value 'mailEnabled')
    $label = if ($unified) { 'Microsoft 365' } elseif ($mailEnabled -and [bool](& $value 'securityEnabled')) { 'Beveiliging met e-mail' } elseif ($mailEnabled) { 'Distributielijst' } else { 'Beveiliging' }
    $tags = [System.Collections.Generic.List[string]]::new()
    $tags.Add($label)
    if ($dynamic) { $tags.Add('Dynamisch') }
    if ($synced) { $tags.Add('On-prem AD') }
    $reason = if ($dynamic) { 'Dynamisch lidmaatschap: de leden volgen uit een regel.' }
    elseif ($synced) { 'Komt uit on-prem AD: beheer de leden daar.' }
    elseif ($mailEnabled -and -not $unified) { 'Beheer de leden van deze groep in Exchange Online.' }
    else { $null }
    [pscustomobject][ordered]@{
        id              = $id
        kind            = 'group'
        displayName     = if ($displayName) { $displayName } else { $id }
        value           = $id
        secondary       = $mail
        tags            = [string[]]$tags.ToArray()
        membersEditable = $null -eq $reason
        reason          = $reason
    }
}
