<#
.SYNOPSIS
    Adds users to a group with assigned membership. Users who are already a member are skipped.
.DESCRIPTION
    The preview (-WhatIf) resolves the group and the users and plans one change per user that
    is not a member yet. Dynamic groups, groups synchronized from on-premises AD and
    mail-enabled groups other than Microsoft 365 groups are refused: their members cannot be
    added through Microsoft Graph.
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

$names = @($Users -split '[\r\n,;]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
if ($names.Count -eq 0) {
    throw 'Geef minstens één gebruiker op.'
}
if ($names.Count -gt 500) {
    throw "Maximaal 500 gebruikers per keer; je gaf er $($names.Count)."
}

# The group: by object id, by e-mail address or by its exact display name.
$fields = 'id,displayName,mail,groupTypes,mailEnabled,securityEnabled,onPremisesSyncEnabled'
$Group = $Group.Trim()
if ($Group -match '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$') {
    try {
        $found = @(Invoke-JorGraph -JorContext $JorContext -Uri "groups/$($Group)?`$select=$fields")
    }
    catch {
        if ($_.Exception.Message -notmatch '^Graph-fout 404') { throw }
        $found = @()
    }
}
else {
    $property = if ($Group -match '@') { 'mail' } else { 'displayName' }
    $filter = [uri]::EscapeDataString("$property eq '$($Group.Replace("'", "''"))'")
    $found = @(Invoke-JorGraph -JorContext $JorContext -Uri "groups?`$select=$fields&`$filter=$filter" -All)
}
if ($found.Count -eq 0) {
    throw "Groep '$Group' niet gevonden."
}
if ($found.Count -gt 1) {
    throw "Er zijn $($found.Count) groepen met de naam '$Group'. Gebruik het object-ID van de juiste groep."
}
$groupObject = $found[0]
$types = @($groupObject.groupTypes)
if ($types -contains 'DynamicMembership') {
    throw "Groep '$($groupObject.displayName)' heeft dynamisch lidmaatschap: de leden volgen uit de regel van de groep."
}
if ($groupObject.onPremisesSyncEnabled) {
    throw "Groep '$($groupObject.displayName)' komt uit on-prem AD: voeg de leden daar toe."
}
if ($groupObject.mailEnabled -and $types -notcontains 'Unified') {
    throw "Groep '$($groupObject.displayName)' is een distributielijst of beveiligingsgroep met e-mail: beheer de leden in Exchange Online."
}
Write-JorLog -Message "Groep: $($groupObject.displayName) ($($groupObject.id))."

$memberIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($member in Invoke-JorGraph -JorContext $JorContext -Uri "groups/$($groupObject.id)/members?`$select=id&`$top=999" -All) {
    $null = $memberIds.Add([string]$member.id)
}
Write-JorLog -Message "De groep heeft nu $($memberIds.Count) lid/leden."

foreach ($name in $names) {
    $user = $null
    try {
        $user = Invoke-JorGraph -JorContext $JorContext -Uri "users/$([uri]::EscapeDataString($name))?`$select=id,displayName,userPrincipalName"
    }
    catch {
        if ($_.Exception.Message -notmatch '^Graph-fout (400|404)') { throw }
    }
    if (-not $user) {
        Write-JorLog -Level Warn -Message "Gebruiker '$name' niet gevonden."
        [pscustomobject]@{ UserPrincipalName = $name; DisplayName = $null; Group = $groupObject.displayName; Result = 'Niet gevonden' }
        continue
    }
    if ($memberIds.Contains([string]$user.id)) {
        [pscustomobject]@{ UserPrincipalName = $user.userPrincipalName; DisplayName = $user.displayName; Group = $groupObject.displayName; Result = 'Al lid' }
        continue
    }

    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName `
        -Operation "Toevoegen aan groep '$($groupObject.displayName)'" -PassThru -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "groups/$($groupObject.id)/members/`$ref" `
            -Body @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$($user.id)" }
    }
    [pscustomobject]@{ UserPrincipalName = $user.userPrincipalName; DisplayName = $user.displayName; Group = $groupObject.displayName; Result = $change.Label }
}
