<#
.SYNOPSIS
    Removes users from a group with assigned membership. Users who are not a member are skipped.
.DESCRIPTION
    Dynamic groups, groups synchronized from on-premises AD and mail-enabled groups other than
    Microsoft 365 groups are refused: their members cannot be changed through Microsoft Graph.
    A Microsoft 365 group always keeps at least one owner; removing a member does not touch owners.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Group,

    [Parameter(Mandatory)]
    [string]
    $Users
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$names = Get-ActionNameList -Value $Users -Maximum 500
$groupObject = Resolve-ActionGroup -JorContext $JorContext -Group $Group -EditableMembers
Write-JorLog -Message "Groep: $($groupObject.displayName) ($($groupObject.id))."

$memberIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($member in Invoke-JorGraph -JorContext $JorContext -Uri "groups/$($groupObject.id)/members?`$select=id&`$top=999" -All) {
    $null = $memberIds.Add([string]$member.id)
}
Write-JorLog -Message "De groep heeft nu $($memberIds.Count) lid/leden."

foreach ($name in $names) {
    $user = Get-ActionUser -JorContext $JorContext -Identity $name
    if (-not $user) {
        Write-JorLog -Level Warn -Message "Gebruiker '$name' niet gevonden."
        [pscustomobject]@{ UserPrincipalName = $name; DisplayName = $null; Group = $groupObject.displayName; Result = 'Niet gevonden' }
        continue
    }
    if (-not $memberIds.Contains([string]$user.id)) {
        [pscustomobject]@{ UserPrincipalName = $user.userPrincipalName; DisplayName = $user.displayName; Group = $groupObject.displayName; Result = 'Geen lid' }
        continue
    }
    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName `
        -Operation "Verwijderen uit groep '$($groupObject.displayName)'" -PassThru -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Method DELETE -Uri "groups/$($groupObject.id)/members/$($user.id)/`$ref"
    }
    [pscustomobject]@{ UserPrincipalName = $user.userPrincipalName; DisplayName = $user.displayName; Group = $groupObject.displayName; Result = $change.Label }
}
