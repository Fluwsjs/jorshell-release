function New-JorPassword {
    <#
    .SYNOPSIS
        Generates a random password that meets the Entra ID and AD complexity rules.
    .DESCRIPTION
        Uses a cryptographic random generator. The password has at least one capital, one
        small letter, one digit and one symbol, and leaves out characters that look alike
        (0/O, 1/l/I). Never log or return the password in a result: show it with
        Write-JorSecret.
    .PARAMETER Length
        Length, 12 to 64. Default 16.
    .OUTPUTS
        System.String
    .EXAMPLE
        $password = New-JorPassword -Length 16
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Generates a value; changes nothing.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [ValidateRange(12, 64)]
        [int]
        $Length = 16
    )

    $sets = @('ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnopqrstuvwxyz', '23456789', '!#$%&*+-=?@')
    $all = -join $sets
    $chars = [System.Collections.Generic.List[char]]::new()
    foreach ($set in $sets) {
        $chars.Add($set[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32($set.Length)])
    }
    while ($chars.Count -lt $Length) {
        $chars.Add($all[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32($all.Length)])
    }
    # Shuffle (Fisher-Yates), so the required characters are not always in front.
    for ($i = $chars.Count - 1; $i -gt 0; $i--) {
        $j = [System.Security.Cryptography.RandomNumberGenerator]::GetInt32($i + 1)
        $swap = $chars[$i]
        $chars[$i] = $chars[$j]
        $chars[$j] = $swap
    }
    -join $chars
}
