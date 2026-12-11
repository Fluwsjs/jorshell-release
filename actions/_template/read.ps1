<#
.SYNOPSIS
    __DESCRIPTION__
.DESCRIPTION
    Template of a read action (risk read). How an action works:

    - JorShell passes -JorContext (the tenant, its connections and the run) and one parameter
      per entry in action.json, with the same names. Do not connect yourself: the services in
      action.json are connected before this script starts.
    - Return objects, one per row; their properties become the columns of the result table.
      Never use Write-Host: log with Write-JorLog (Info, Warn, Error), live in the Log tab.
    - Graph: Invoke-JorGraph -JorContext $JorContext -Uri '<path relative to v1.0>' [-All].
      Exchange Online: its cmdlets (Get-EXOMailbox and so on) are available when Exchange is
      in services. On-premises AD: splat Get-JorAdParameter into the AD cmdlets.
    - Throw for an error that ends the run; the message is shown as it is, so write Dutch.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [string]
    $Search,

    [bool]
    $IncludeDisabled = $false
)

$uri = 'users?$select=id,displayName,userPrincipalName,accountEnabled&$top=999'
if ($Search) {
    $filter = [uri]::EscapeDataString("startswith(displayName,'$($Search.Replace("'", "''"))')")
    $uri += "&`$filter=$filter"
}

$count = 0
foreach ($user in Invoke-JorGraph -JorContext $JorContext -Uri $uri -All) {
    if (-not $IncludeDisabled -and -not $user.accountEnabled) {
        continue
    }
    $count++
    [pscustomobject]@{
        DisplayName       = $user.displayName
        UserPrincipalName = $user.userPrincipalName
        AccountEnabled    = [bool]$user.accountEnabled
        Id                = $user.id
    }
}
Write-JorLog -Message "$count gebruiker(s) gevonden."
