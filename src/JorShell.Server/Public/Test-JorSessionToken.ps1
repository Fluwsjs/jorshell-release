function Test-JorSessionToken {
    <#
    .SYNOPSIS
        Compares a presented session token with the expected one in constant time.
    .DESCRIPTION
        Every API request must carry the session token of this server run (cookie or header).
        The comparison takes the same time whatever the input, so the token cannot be guessed
        from response times.
    .PARAMETER Expected
        The token of the running server.
    .PARAMETER Actual
        The token presented by the client. Empty or missing means not authenticated.
    .EXAMPLE
        Test-JorSessionToken -Expected $serverToken -Actual $cookieValue
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Expected,

        [AllowNull()]
        [AllowEmptyString()]
        [string]
        $Actual
    )

    if ([string]::IsNullOrEmpty($Actual)) {
        return $false
    }
    $expectedBytes = [System.Text.Encoding]::UTF8.GetBytes($Expected)
    $actualBytes = [System.Text.Encoding]::UTF8.GetBytes($Actual)
    return [System.Security.Cryptography.CryptographicOperations]::FixedTimeEquals($expectedBytes, $actualBytes)
}
