function Assert-JorInteractiveSignInAllowed {
    <#
    .SYNOPSIS
        Throws in a JorShell run process: a run never opens a browser sign-in by itself, it only
        uses the tokens of the JorShell sign-in session.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $TenantProfile
    )

    if ($env:JORSHELL_CHILD -eq '1') {
        throw "Je bent niet aangemeld bij $($TenantProfile.displayName). Meld je eerst aan in JorShell (of in de console met Connect-JorTenantSession)."
    }
}

function ConvertFrom-JorSecureString {
    <#
    .SYNOPSIS
        Returns the plain text of a SecureString (an access token handed to a run in memory).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [securestring]
        $SecureString
    )

    [System.Net.NetworkCredential]::new('', $SecureString).Password
}

function ConvertTo-JorSecureString {
    <#
    .SYNOPSIS
        Wraps an access token in a SecureString, as Connect-MgGraph -AccessToken expects.
    #>
    [CmdletBinding()]
    [OutputType([securestring])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Text
    )

    [System.Net.NetworkCredential]::new('', $Text).SecurePassword
}

function Get-JorTokenClaim {
    <#
    .SYNOPSIS
        Reads the claims of a JWT access token (no signature check: the service validates that).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Token
    )

    $parts = $Token.Split('.')
    if ($parts.Count -lt 2) {
        throw 'Ongeldig toegangstoken.'
    }
    $payload = $parts[1].Replace('-', '+').Replace('_', '/')
    switch ($payload.Length % 4) {
        2 { $payload += '==' }
        3 { $payload += '=' }
        1 { throw 'Ongeldig toegangstoken.' }
    }
    try {
        [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($payload)) | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw 'Ongeldig toegangstoken.'
    }
}

function Assert-JorAccessToken {
    <#
    .SYNOPSIS
        Throws unless an access token is for the expected tenant and service and still valid.
        Returns its claims.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Token,

        [Parameter(Mandatory)]
        [string]
        $TenantId,

        [Parameter(Mandatory)]
        [ValidateSet('Graph', 'Exchange')]
        [string]
        $Service
    )

    $claims = Get-JorTokenClaim -Token $Token
    $definition = Get-JorSignInService -Name $Service
    $tokenTenant = ([string]$claims['tid']).ToLowerInvariant()
    if ($tokenTenant -ne $TenantId.ToLowerInvariant()) {
        throw "Geweigerd: het token voor $($definition.Label) hoort bij tenant '$tokenTenant' in plaats van $TenantId."
    }
    $audience = ([string]$claims['aud']).TrimEnd('/')
    if ($audience -notin $definition.Resource, $definition.ResourceAppId) {
        throw "Geweigerd: het token is voor '$audience', niet voor $($definition.Label)."
    }
    $expires = 0
    if ([long]::TryParse([string]$claims['exp'], [ref]$expires) -and [System.DateTimeOffset]::FromUnixTimeSeconds($expires) -le [System.DateTimeOffset]::UtcNow) {
        throw "Het token voor $($definition.Label) is verlopen. Meld je opnieuw aan."
    }
    $claims
}
