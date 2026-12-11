<#
.SYNOPSIS
    Lists deleted users that can still be restored (30 days after deletion).
.DESCRIPTION
    The UPN of a deleted user starts with its object id without dashes; OriginalUpn shows the
    address it had. Restore with the action 'Verwijderde gebruikers terugzetten'.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [string]
    $Search
)

$fields = 'id,displayName,userPrincipalName,mail,deletedDateTime,userType,onPremisesSyncEnabled'
$deleted = @(Invoke-JorGraph -JorContext $JorContext -Uri "directory/deletedItems/microsoft.graph.user?`$select=$fields&`$top=999" -All)
Write-JorLog -Message "$($deleted.Count) verwijderde gebruiker(s) gelezen."
$now = [datetime]::UtcNow
foreach ($user in $deleted) {
    $original = ([string]$user.userPrincipalName) -replace '^[0-9a-fA-F]{32}', ''
    if ($Search -and "$($user.displayName) $original $($user.mail)" -notlike "*$Search*") { continue }
    $when = if ($user.deletedDateTime) { ([datetime]$user.deletedDateTime).ToUniversalTime() } else { $null }
    [pscustomobject]@{
        DisplayName       = $user.displayName
        UserPrincipalName = $original
        Mail              = $user.mail
        Deleted           = $when
        DaysLeft          = if ($when) { [Math]::Max(0, 30 - [int][Math]::Floor(($now - $when).TotalDays)) } else { $null }
        UserType          = $user.userType
        FromOnPremAd      = [bool]$user.onPremisesSyncEnabled
        Id                = $user.id
    }
}
