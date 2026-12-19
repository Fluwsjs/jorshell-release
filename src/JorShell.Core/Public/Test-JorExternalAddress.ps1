function Test-JorExternalAddress {
    <#
    .SYNOPSIS
        Whether a mail address (smtp:user@domain or user@domain) is outside the accepted domains.
    .DESCRIPTION
        One rule for the assessment and the morning check. A text without a domain is not
        external.
    .PARAMETER Address
        The address, with or without smtp: in front.
    .PARAMETER AcceptedDomain
        The accepted domains of Exchange Online.
    .EXAMPLE
        Test-JorExternalAddress -Address 'smtp:piet@gmail.com' -AcceptedDomain 'contoso.nl'
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        $Address,

        [AllowEmptyCollection()]
        [string[]]
        $AcceptedDomain = @()
    )

    $text = ([string]$Address) -replace '^smtp:', ''
    if ($text -notmatch '@(.+)$') { return $false }
    $domain = $Matches[1].ToLowerInvariant()
    $domain -notin @($AcceptedDomain | ForEach-Object { ([string]$_).ToLowerInvariant() })
}
