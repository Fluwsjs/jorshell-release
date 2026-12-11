function Resolve-JorGraphUri {
    <#
    .SYNOPSIS
        Turns 'users', '/users', 'beta/users' or a full Graph URL into an absolute Graph URL.
        Any host other than graph.microsoft.com is refused (no calls outside Microsoft APIs).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Uri,

        [ValidateSet('v1.0', 'beta')]
        [string]
        $ApiVersion = 'v1.0'
    )

    if ($Uri -match '^[a-z][a-z0-9+.-]*://') {
        $parsed = [uri]$Uri
        if ($parsed.Scheme -ne 'https' -or $parsed.Host -ne 'graph.microsoft.com') {
            throw "Alleen https://graph.microsoft.com is toegestaan, niet '$($parsed.Scheme)://$($parsed.Host)'."
        }
        return $parsed.AbsoluteUri
    }
    $path = $Uri.TrimStart('/')
    if ($path -match '^(v1\.0|beta)/') {
        return "https://graph.microsoft.com/$path"
    }
    "https://graph.microsoft.com/$ApiVersion/$path"
}

function Assert-JorGraphTenant {
    <#
    .SYNOPSIS
        Throws unless the current Graph session belongs to the tenant of the context.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext
    )

    $mgContext = Get-MgContext
    if (-not $mgContext) {
        throw "Er is geen Graph-verbinding. Verbind eerst met Connect-JorTenant -Tenant $($JorContext.Tenant.id)."
    }
    if ([string]$mgContext.TenantId -ne $JorContext.Tenant.tenantId) {
        throw "Geweigerd: de Graph-sessie hoort bij tenant $($mgContext.TenantId), maar deze actie is voor $($JorContext.Tenant.displayName) ($($JorContext.Tenant.tenantId))."
    }
}

function Invoke-JorGraphRequestRaw {
    <#
    .SYNOPSIS
        One Graph request without error handling: returns StatusCode, Headers and Body.
        Kept separate so tests can mock the transport.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Method,

        [Parameter(Mandatory)]
        [string]
        $Uri,

        $Body,

        [System.Collections.IDictionary]
        $Headers
    )

    $request = @{
        Method                  = $Method
        Uri                     = $Uri
        OutputType              = 'PSObject'
        SkipHttpErrorCheck      = $true
        StatusCodeVariable      = 'jorStatusCode'
        ResponseHeadersVariable = 'jorResponseHeaders'
        ErrorAction             = 'Stop'
    }
    if ($null -ne $Body) {
        $request.Body = if ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 20 -Compress }
        $request.ContentType = 'application/json'
    }
    if ($Headers -and $Headers.Count -gt 0) {
        $request.Headers = $Headers
    }

    $jorStatusCode = 0
    $jorResponseHeaders = $null
    $result = Invoke-MgGraphRequest @request
    [pscustomobject]@{
        # A missing status means the cmdlet did not report one; it did not throw, so it succeeded.
        StatusCode = if ($jorStatusCode) { [int]$jorStatusCode } else { 200 }
        Headers    = $jorResponseHeaders
        Body       = $result
    }
}

function Get-JorRetryDelay {
    <#
    .SYNOPSIS
        Seconds to wait before retrying: Retry-After when present, else exponential backoff.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        $Headers,

        [Parameter(Mandatory)]
        [int]
        $Attempt
    )

    $retryAfter = $null
    if ($Headers -is [System.Collections.IDictionary]) {
        foreach ($key in $Headers.Keys) {
            if ([string]$key -eq 'Retry-After') {
                $retryAfter = @($Headers[$key])[0]
            }
        }
    }
    $seconds = 0
    if ($retryAfter -and [int]::TryParse([string]$retryAfter, [ref]$seconds) -and $seconds -gt 0) {
        return [Math]::Min($seconds, 120)
    }
    [int][Math]::Min([Math]::Pow(2, $Attempt), 60)
}

function Format-JorGraphError {
    <#
    .SYNOPSIS
        Builds a readable Dutch error message from a failed Graph response.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [int]
        $StatusCode,

        $Body,

        [string]
        $Uri
    )

    $errorObject = Get-JorMemberValue -InputObject $Body -Name 'error'
    $code = [string](Get-JorMemberValue -InputObject $errorObject -Name 'code')
    $message = [string](Get-JorMemberValue -InputObject $errorObject -Name 'message')
    $path = ([uri]$Uri).AbsolutePath
    $text = "Graph-fout $StatusCode op $path"
    if ($code) { $text += " ($code)" }
    if ($message) { $text += ": $message" }
    switch ($StatusCode) {
        401 { $text += ' Aanmelding verlopen of ongeldig.' }
        403 { $text += ' De app of het account mist het benodigde recht; voer de verbindingstest uit.' }
        404 { $text += ' Het object bestaat niet (meer).' }
    }
    $text
}
