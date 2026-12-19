function Get-JorCheckErrorKind {
    <#
    .SYNOPSIS
        What kind of error a Graph or Exchange error text is: NotLicensed, NoAccess, SignIn or Other.
    .DESCRIPTION
        One set of patterns for the assessment and the morning check. NotLicensed: the tenant lacks
        a licence or the service (also 400 "not applicable to target tenant"). NoAccess: the
        account or the Reader app lacks a permission or role. SignIn: Graph refused the sign-in (401).
    .PARAMETER Message
        The text of the error.
    .EXAMPLE
        Get-JorCheckErrorKind -Message 'Graph-fout 403 op users (Authorization_RequestDenied): Insufficient privileges'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyString()]
        [string]
        $Message
    )

    if ($Message -match 'Graph-fout 401|\(401\)') { return 'SignIn' }
    if ($Message -match 'NonPremium|RequestFromNonPremiumTenant|PremiumLicense|not licensed|does not have (a |the )?(valid |required )?licen[cs]e|licen[cs]e (is )?required|without a valid license|Tenant is not licensed|not applicable to target tenant') {
        return 'NotLicensed'
    }
    if ($Message -match 'Graph-fout 403|Forbidden|Authorization_RequestDenied|AccessDenied|Insufficient privileges|not authorized') { return 'NoAccess' }
    'Other'
}
