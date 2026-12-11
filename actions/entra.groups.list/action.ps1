<#
.SYNOPSIS
    Lists the groups of the tenant with their type and, optionally, their member count.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [string]
    $Search,

    [ValidateSet('All', 'Microsoft365', 'Security', 'MailSecurity', 'Distribution')]
    [string]
    $GroupType = 'All',

    [bool]
    $IncludeMemberCount = $false
)

$typeLabels = @{
    Microsoft365 = 'Microsoft 365'
    Security     = 'Beveiliging'
    MailSecurity = 'Beveiliging met e-mail'
    Distribution = 'Distributielijst'
    Other        = 'Overig'
}

$fields = 'id,displayName,description,mail,groupTypes,mailEnabled,securityEnabled,membershipRule,onPremisesSyncEnabled,createdDateTime,resourceProvisioningOptions,visibility'
$query = ''
if ($Search) {
    $query = '&$filter=' + [uri]::EscapeDataString("startswith(displayName,'$($Search.Replace("'", "''"))')")
}
$groups = @(Invoke-JorGraph -JorContext $JorContext -Uri "groups?`$select=$fields&`$top=999$query" -All)
Write-JorLog -Message "$($groups.Count) groep(en) gelezen."

$selected = foreach ($group in $groups) {
    $types = @($group.groupTypes)
    $kind = if ($types -contains 'Unified') { 'Microsoft365' }
    elseif ($group.securityEnabled -and $group.mailEnabled) { 'MailSecurity' }
    elseif ($group.securityEnabled) { 'Security' }
    elseif ($group.mailEnabled) { 'Distribution' }
    else { 'Other' }
    if ($GroupType -ne 'All' -and $kind -ne $GroupType) { continue }
    [pscustomobject]@{ Group = $group; Kind = $kind }
}
$selected = @($selected)

$counts = @{}
if ($IncludeMemberCount -and $selected.Count -gt 0) {
    Write-JorLog -Message "Leden tellen van $($selected.Count) groep(en)..."
    $requests = @($selected | ForEach-Object { @{ id = [string]$_.Group.id; url = "groups/$($_.Group.id)/members/`$count" } })
    foreach ($answer in Invoke-JorGraphBatch -JorContext $JorContext -Request $requests -Headers @{ ConsistencyLevel = 'eventual' }) {
        if ($answer.Status -ne 200) { continue }
        $number = 0
        $text = [string]$answer.Body
        if (-not [int]::TryParse($text, [ref]$number)) {
            # In a batch, Graph may return a non-JSON body (text/plain) base64-encoded.
            try { $text = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($text)) } catch { $text = '' }
            if (-not [int]::TryParse($text, [ref]$number)) { continue }
        }
        $counts[$answer.Id] = $number
    }
    $missing = $selected.Count - $counts.Count
    if ($missing -gt 0) {
        Write-JorLog -Level Warn -Message "Van $missing groep(en) kon het aantal leden niet worden gelezen."
    }
}

foreach ($item in $selected) {
    $group = $item.Group
    $id = [string]$group.id
    [pscustomobject]@{
        DisplayName    = $group.displayName
        Type           = $typeLabels[$item.Kind]
        Membership     = if (@($group.groupTypes) -contains 'DynamicMembership') { 'Dynamisch' } else { 'Toegewezen' }
        Mail           = $group.mail
        IsTeam         = @($group.resourceProvisioningOptions) -contains 'Team'
        Members        = if ($counts.ContainsKey($id)) { $counts[$id] } else { $null }
        Visibility     = $group.visibility
        OnPremisesSync = [bool]$group.onPremisesSyncEnabled
        MembershipRule = $group.membershipRule
        Description    = $group.description
        Created        = $group.createdDateTime
        Id             = $id
    }
}
