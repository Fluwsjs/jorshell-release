function Test-JorApiRequest {
    <#
    .SYNOPSIS
        Decides whether an incoming HTTP request may be handled.
    .DESCRIPTION
        Binding to 127.0.0.1 alone does not stop a malicious website in your own browser from
        calling a local API. Every request therefore passes these checks:
        1. Host header must be 127.0.0.1:<port> or localhost:<port> (blocks DNS rebinding).
        2. /api/* requires the session token, from the X-JorShell-Token header or the
           HttpOnly SameSite=Strict session cookie.
        3. Requests to /api/* that change state (not GET/HEAD) must carry the header
           X-Requested-With: JorShell. Browsers cannot send that cross-site without a CORS
           preflight, which this server never approves.
        The function has no side effects, so it is unit-tested without a running server.
    .PARAMETER Method
        HTTP method.
    .PARAMETER Path
        Request path, for example /api/tenants.
    .PARAMETER HostHeader
        Value of the Host header.
    .PARAMETER SessionCookie
        Value of the jorshell_session cookie.
    .PARAMETER TokenHeader
        Value of the X-JorShell-Token header.
    .PARAMETER RequestedWith
        Value of the X-Requested-With header.
    .PARAMETER ExpectedToken
        Token of the running server.
    .PARAMETER AllowedHosts
        Accepted Host header values.
    .OUTPUTS
        PSCustomObject with Allowed (bool), StatusCode (int) and Reason (string).
    .EXAMPLE
        Test-JorApiRequest -Method GET -Path /api/health -HostHeader '127.0.0.1:8765' -TokenHeader $t -ExpectedToken $t -AllowedHosts '127.0.0.1:8765'
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Method,

        [Parameter(Mandatory)]
        [string]
        $Path,

        [AllowNull()]
        [AllowEmptyString()]
        [string]
        $HostHeader,

        [AllowNull()]
        [AllowEmptyString()]
        [string]
        $SessionCookie,

        [AllowNull()]
        [AllowEmptyString()]
        [string]
        $TokenHeader,

        [AllowNull()]
        [AllowEmptyString()]
        [string]
        $RequestedWith,

        [Parameter(Mandatory)]
        [string]
        $ExpectedToken,

        [Parameter(Mandatory)]
        [string[]]
        $AllowedHosts
    )

    $verdict = {
        param([bool]$Allowed, [int]$StatusCode, [string]$Reason)
        [pscustomobject]@{ Allowed = $Allowed; StatusCode = $StatusCode; Reason = $Reason }
    }

    if ([string]::IsNullOrEmpty($HostHeader) -or -not ($AllowedHosts -contains $HostHeader.ToLowerInvariant())) {
        return & $verdict $false 403 'Verzoek geweigerd: ongeldige Host-header.'
    }

    $isApi = $Path -eq '/api' -or $Path.StartsWith('/api/', [System.StringComparison]::OrdinalIgnoreCase)
    if (-not $isApi) {
        return & $verdict $true 200 ''
    }

    $presented = if (-not [string]::IsNullOrEmpty($TokenHeader)) { $TokenHeader } else { $SessionCookie }
    if (-not (Test-JorSessionToken -Expected $ExpectedToken -Actual $presented)) {
        return & $verdict $false 401 'Niet aangemeld. Open JorShell via Start-JorShell.ps1.'
    }

    if ($Method -notin @('GET', 'HEAD') -and $RequestedWith -ne 'JorShell') {
        return & $verdict $false 403 'Verzoek geweigerd: header X-Requested-With ontbreekt.'
    }

    return & $verdict $true 200 ''
}
