function Find-JorDirectoryObject {
    <#
    .SYNOPSIS
        Searches the users or groups of a tenant by name, e-mail address, UPN or object ID.
    .DESCRIPTION
        For the user and group pickers of the web app. Reads only and is not audited.

        It uses the read access of the tenant:
        - with your own account, the sign-in in memory (Connect-JorTenantSession or the web
          app); without a sign-in it throws;
        - with app registrations, JorShell-Reader. Never the Operator app.

        It matches words that start with the query ($search with ConsistencyLevel eventual). When
        Graph refuses that query, it falls back to names that start with the query. An object
        ID finds exactly that object.

        Each result has:
        - displayName and secondary (UPN or e-mail address);
        - tags (for example Gast, Uitgeschakeld, Microsoft 365, Dynamisch);
        - value: what goes in the field, the UPN for a user and the object ID for a group;
        - for groups, membersEditable and reason: whether JorShell can change the members, and
          why not.
    .PARAMETER Tenant
        Id of the tenant profile.
    .PARAMETER Kind
        User or Group.
    .PARAMETER Query
        At least 2 characters. Quotes and backslashes are ignored.
    .PARAMETER Top
        Maximum number of results (1-50, default 15).
    .EXAMPLE
        Connect-JorTenantSession -Tenant contoso-test
        Find-JorDirectoryObject -Tenant contoso-test -Kind Group -Query sales | Format-Table displayName, tags, reason
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9-]{1,40}$')]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [ValidateSet('User', 'Group')]
        [string]
        $Kind,

        [Parameter(Mandatory)]
        [ValidateLength(2, 100)]
        [string]
        $Query,

        [ValidateRange(1, 50)]
        [int]
        $Top = 15
    )

    $tenantProfile = Get-JorTenant -Id $Tenant
    # Quotes and backslashes would end the $search phrase; they never occur in names worth finding.
    $text = (($Query -replace '["\\]', ' ') -replace '\s+', ' ').Trim()
    if ($text.Length -lt 2) {
        return
    }
    $token = Get-JorDirectoryToken -TenantProfile $tenantProfile

    $isUser = $Kind -eq 'User'
    $collection = if ($isUser) { 'users' } else { 'groups' }
    $select = if ($isUser) { 'id,displayName,userPrincipalName,mail,accountEnabled,userType' } else { 'id,displayName,mail,groupTypes,mailEnabled,securityEnabled,onPremisesSyncEnabled' }
    $properties = if ($isUser) { @('displayName', 'userPrincipalName', 'mail') } else { @('displayName', 'mail') }

    if ($text -match '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$') {
        $response = Invoke-JorDirectoryRequest -Token $token -Path ('{0}/{1}?$select={2}' -f $collection, $text.ToLowerInvariant(), $select)
        if ($response.Status -in 400, 404) {
            return
        }
        Assert-JorDirectoryResponse -Response $response -TenantProfile $tenantProfile
        $objects = @($response.Body)
    }
    else {
        $search = ($properties | ForEach-Object { '"{0}:{1}"' -f $_, $text }) -join ' OR '
        $path = '{0}?$search={1}&$select={2}&$top={3}' -f $collection, [uri]::EscapeDataString($search), $select, $Top
        $response = Invoke-JorDirectoryRequest -Token $token -Path $path -Advanced
        if ($response.Status -eq 400) {
            # Some tenants refuse $search on a property: fall back to names that start with the text.
            $literal = $text.Replace("'", "''")
            $filter = ($properties | ForEach-Object { "startswith($_,'$literal')" }) -join ' or '
            $path = '{0}?$filter={1}&$select={2}&$top={3}' -f $collection, [uri]::EscapeDataString($filter), $select, $Top
            $response = Invoke-JorDirectoryRequest -Token $token -Path $path
        }
        Assert-JorDirectoryResponse -Response $response -TenantProfile $tenantProfile
        $objects = @(Get-JorMemberValue -InputObject $response.Body -Name 'value')
    }

    $items = @($objects | Where-Object { $null -ne $_ } | ForEach-Object { ConvertTo-JorDirectoryItem -Kind $Kind -InputObject $_ })
    # Names that start with the text first, then the rest; alphabetical within each.
    $rank = {
        if ($_.displayName.StartsWith($text, [System.StringComparison]::OrdinalIgnoreCase)) { 0 }
        elseif ([string]$_.secondary -and ([string]$_.secondary).StartsWith($text, [System.StringComparison]::OrdinalIgnoreCase)) { 1 }
        else { 2 }
    }
    $items | Sort-Object -Property @{ Expression = $rank }, displayName | Select-Object -First $Top
}
