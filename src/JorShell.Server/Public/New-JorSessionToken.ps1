function New-JorSessionToken {
    <#
    .SYNOPSIS
        Creates a cryptographically random, URL-safe session token.
    .DESCRIPTION
        A new token is created at every server start. The browser receives it once through the
        /auth link and keeps it in an HttpOnly, SameSite=Strict cookie. Scripts send it in the
        X-JorShell-Token header. A token is useless after the server stops.
    .PARAMETER ByteCount
        Number of random bytes. Default 32 (256 bits).
    .EXAMPLE
        $token = New-JorSessionToken
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Only returns a new value; changes no system state.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [ValidateRange(16, 128)]
        [int]
        $ByteCount = 32
    )

    $bytes = [System.Security.Cryptography.RandomNumberGenerator]::GetBytes($ByteCount)
    [System.Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}
