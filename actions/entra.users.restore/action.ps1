<#
.SYNOPSIS
    Restores deleted users from the Entra ID recycle bin.
.DESCRIPTION
    A name matches a deleted user by object id or by the UPN it had. When a name matches more
    than one deleted user, or an active user already has the UPN, the name is skipped.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Users
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$names = Get-ActionNameList -Value $Users -Maximum 100
$deleted = @(Invoke-JorGraph -JorContext $JorContext -Uri "directory/deletedItems/microsoft.graph.user?`$select=id,displayName,userPrincipalName,deletedDateTime&`$top=999" -All)
Write-JorLog -Message "$($deleted.Count) verwijderde gebruiker(s) in de prullenbak."

foreach ($name in $names) {
    $matched = @($deleted | Where-Object { [string]$_.id -eq $name -or (([string]$_.userPrincipalName) -replace '^[0-9a-fA-F]{32}', '') -eq $name })
    if ($matched.Count -eq 0) {
        [pscustomobject]@{ UserPrincipalName = $name; DisplayName = $null; Deleted = $null; Result = 'Niet gevonden in de prullenbak' }
        continue
    }
    if ($matched.Count -gt 1) {
        [pscustomobject]@{ UserPrincipalName = $name; DisplayName = $null; Deleted = $null; Result = "Overgeslagen: $($matched.Count) verwijderde gebruikers met deze UPN, gebruik het object-ID" }
        continue
    }
    $user = $matched[0]
    $original = ([string]$user.userPrincipalName) -replace '^[0-9a-fA-F]{32}', ''
    $row = [ordered]@{ UserPrincipalName = $original; DisplayName = $user.displayName; Deleted = $user.deletedDateTime; Result = $null }
    if (Get-ActionUser -JorContext $JorContext -Identity $original -Select 'id') {
        $row.Result = 'Overgeslagen: een actieve gebruiker heeft deze UPN al'
    }
    else {
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $original -Operation 'Gebruiker terugzetten' -PassThru -ScriptBlock {
            $null = Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "directory/deletedItems/$($user.id)/restore"
        }
        $row.Result = $change.Label
    }
    [pscustomobject]$row
}
