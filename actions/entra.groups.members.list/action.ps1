<#
.SYNOPSIS
    Lists the members and owners of a group.
.DESCRIPTION
    One row per member, with Role 'Lid', 'Eigenaar' or 'Lid en eigenaar'. Owners that are not
    a member get their own row. With Transitive, members of nested groups are included.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Group,

    [bool]
    $Transitive = $false
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$groupObject = Resolve-ActionGroup -JorContext $JorContext -Group $Group
Write-JorLog -Message "Groep: $($groupObject.displayName) ($($groupObject.id))."
$fields = 'id,displayName,userPrincipalName,mail,accountEnabled,userType'
$relation = if ($Transitive) { 'transitiveMembers' } else { 'members' }
$members = @(Invoke-JorGraph -JorContext $JorContext -Uri "groups/$($groupObject.id)/$($relation)?`$select=$fields&`$top=999" -All)
$owners = @(Invoke-JorGraph -JorContext $JorContext -Uri "groups/$($groupObject.id)/owners?`$select=$fields&`$top=999" -All)
Write-JorLog -Message "$($members.Count) lid/leden en $($owners.Count) eigenaar/eigenaren."

$typeLabels = @{ user = 'Gebruiker'; group = 'Groep'; device = 'Apparaat'; servicePrincipal = 'App'; orgContact = 'Contactpersoon' }
$ownerIds = [System.Collections.Generic.HashSet[string]]::new([string[]]@($owners | ForEach-Object { [string]$_.id }))
$memberIds = [System.Collections.Generic.HashSet[string]]::new([string[]]@($members | ForEach-Object { [string]$_.id }))
$rows = foreach ($entry in @($members) + @($owners | Where-Object { -not $memberIds.Contains([string]$_.id) })) {
    $type = ([string]$entry.'@odata.type') -replace '^#microsoft\.graph\.', ''
    $isMember = $memberIds.Contains([string]$entry.id)
    $isOwner = $ownerIds.Contains([string]$entry.id)
    [pscustomobject]@{
        DisplayName       = $entry.displayName
        UserPrincipalName = if ($entry.PSObject.Properties['userPrincipalName']) { $entry.userPrincipalName } else { $null }
        Mail              = if ($entry.PSObject.Properties['mail']) { $entry.mail } else { $null }
        Type              = if ($typeLabels.ContainsKey($type)) { $typeLabels[$type] } else { $type }
        Role              = if ($isMember -and $isOwner) { 'Lid en eigenaar' } elseif ($isOwner) { 'Eigenaar' } else { 'Lid' }
        AccountEnabled    = if ($entry.PSObject.Properties['accountEnabled']) { $entry.accountEnabled } else { $null }
        UserType          = if ($entry.PSObject.Properties['userType']) { $entry.userType } else { $null }
        Group             = $groupObject.displayName
        Id                = $entry.id
    }
}
$rows | Sort-Object -Property Role, DisplayName
