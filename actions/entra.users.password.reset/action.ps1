<#
.SYNOPSIS
    Gives users a new random temporary password, shown once after the run.
.DESCRIPTION
    The password is generated only when the change runs (never in the preview) and handed to
    Write-JorSecret: it never appears in the log, the result, the run history or the audit log.
    Accounts synchronized from on-premises AD are skipped (reset them in AD, or use password
    writeback in the My Account portal), as is your own account. Resetting the password of an
    administrator needs a role such as Privileged Authentication Administrator.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Length', Justification = 'Used inside the Invoke-JorChange script block.')]
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Users,

    [bool]
    $ForceChange = $true,

    [ValidateRange(12, 64)]
    [int]
    $Length = 16
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$operation = if ($ForceChange) { 'Wachtwoord resetten (nieuw wachtwoord bij aanmelden)' } else { 'Wachtwoord resetten' }
foreach ($name in (Get-ActionNameList -Value $Users -Maximum 50)) {
    $user = Get-ActionUser -JorContext $JorContext -Identity $name
    if (-not $user) {
        Write-JorLog -Level Warn -Message "Gebruiker '$name' niet gevonden."
        [pscustomobject]@{ UserPrincipalName = $name; DisplayName = $null; MustChange = $null; Result = 'Niet gevonden' }
        continue
    }
    $row = [ordered]@{ UserPrincipalName = $user.userPrincipalName; DisplayName = $user.displayName; MustChange = $ForceChange; Result = $null }
    if (Test-ActionOwnAccount -JorContext $JorContext -User $user) {
        $row.Result = 'Overgeslagen: dit is je eigen account'
    }
    elseif ($user.onPremisesSyncEnabled) {
        $row.Result = 'Overgeslagen: komt uit on-prem AD, reset het daar'
    }
    else {
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName -Operation $operation -PassThru -ScriptBlock {
            $password = New-JorPassword -Length $Length
            Invoke-JorGraph -JorContext $JorContext -Method PATCH -Uri "users/$($user.id)" -Body @{ passwordProfile = @{ password = $password; forceChangePasswordNextSignIn = $ForceChange } }
            Write-JorSecret -Target $user.userPrincipalName -Name 'Tijdelijk wachtwoord' -Value $password
        }
        $row.Result = $change.Label
    }
    [pscustomobject]$row
}
