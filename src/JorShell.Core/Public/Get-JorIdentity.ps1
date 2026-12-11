function Get-JorIdentity {
    <#
    .SYNOPSIS
        Returns the current user and computer name, as recorded in audit and log records.
    .DESCRIPTION
        Every audit record and log line names who ran it and on which computer. The values come
        from the environment of the PowerShell process (USERDOMAIN, USERNAME, COMPUTERNAME), with
        the .NET equivalents as a fallback.
    .OUTPUTS
        PSCustomObject with User (DOMAIN\user) and Computer.
    .EXAMPLE
        (Get-JorIdentity).User
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $user = [System.Environment]::UserName
    $domain = [System.Environment]::UserDomainName
    [pscustomobject]@{
        User     = if ($domain) { '{0}\{1}' -f $domain, $user } else { $user }
        Computer = [System.Environment]::MachineName
    }
}
