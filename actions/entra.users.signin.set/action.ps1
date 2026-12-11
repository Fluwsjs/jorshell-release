<#
.SYNOPSIS
    Blocks or allows sign-in of users; when blocking, optionally revokes their sessions.
.DESCRIPTION
    Users that already have the requested state are skipped, as are your own account (when
    blocking) and accounts synchronized from on-premises AD: their state comes from AD.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Users,

    [ValidateSet('Block', 'Allow')]
    [string]
    $Mode = 'Block',

    [bool]
    $RevokeSessions = $true
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$names = Get-ActionNameList -Value $Users -Maximum 200
$enable = $Mode -eq 'Allow'
foreach ($name in $names) {
    $user = Get-ActionUser -JorContext $JorContext -Identity $name
    if (-not $user) {
        Write-JorLog -Level Warn -Message "Gebruiker '$name' niet gevonden."
        [pscustomobject]@{ UserPrincipalName = $name; DisplayName = $null; AccountEnabled = $null; Result = 'Niet gevonden' }
        continue
    }
    $changed = $false
    $row = [ordered]@{ UserPrincipalName = $user.userPrincipalName; DisplayName = $user.displayName; AccountEnabled = [bool]$user.accountEnabled; Result = $null }
    if (-not $enable -and (Test-ActionOwnAccount -JorContext $JorContext -User $user)) {
        $row.Result = 'Overgeslagen: dit is je eigen account'
    }
    elseif ($user.onPremisesSyncEnabled) {
        $row.Result = 'Overgeslagen: komt uit on-prem AD, wijzig het daar'
    }
    elseif ([bool]$user.accountEnabled -eq $enable) {
        $row.Result = if ($enable) { 'Mag al aanmelden' } else { 'Was al geblokkeerd' }
    }
    else {
        $operation = if ($enable) { 'Aanmelden toestaan' } else { 'Aanmelden blokkeren' }
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName -Operation $operation -PassThru -ScriptBlock {
            Invoke-JorGraph -JorContext $JorContext -Method PATCH -Uri "users/$($user.id)" -Body @{ accountEnabled = $enable }
        }
        $row.Result = $change.Label
        $changed = $change.Status -in 'planned', 'done'
    }
    if ($changed -and -not $enable -and $RevokeSessions) {
        $revoke = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName -Operation 'Sessies intrekken' -PassThru -ScriptBlock {
            $null = Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "users/$($user.id)/revokeSignInSessions"
        }
        $row.Result = "$($row.Result); sessies: $($revoke.Label.ToLowerInvariant())"
    }
    [pscustomobject]$row
}
