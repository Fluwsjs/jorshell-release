<#
.SYNOPSIS
    Revokes the sign-in sessions of users: they must sign in again everywhere.
.DESCRIPTION
    Access tokens that were already issued stay valid until they expire (up to about an hour),
    except in apps that support continuous access evaluation.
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

foreach ($name in (Get-ActionNameList -Value $Users -Maximum 200)) {
    $user = Get-ActionUser -JorContext $JorContext -Identity $name
    if (-not $user) {
        Write-JorLog -Level Warn -Message "Gebruiker '$name' niet gevonden."
        [pscustomobject]@{ UserPrincipalName = $name; DisplayName = $null; Result = 'Niet gevonden' }
        continue
    }
    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName -Operation 'Sessies intrekken' -PassThru -ScriptBlock {
        $null = Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "users/$($user.id)/revokeSignInSessions"
    }
    [pscustomobject]@{ UserPrincipalName = $user.userPrincipalName; DisplayName = $user.displayName; Result = $change.Label }
}
