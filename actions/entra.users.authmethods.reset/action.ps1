<#
.SYNOPSIS
    Removes every authentication method of users except the password, so they register MFA again.
.DESCRIPTION
    One change per method, the phone last: the default method can only go when it is the last
    one. Your own account is skipped. Users without methods get one row 'Geen methodes'.
    Removing methods of an administrator needs Privileged Authentication Administrator.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Users,

    [bool]
    $RevokeSessions = $true
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$methodPaths = [ordered]@{
    '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod' = @('microsoftAuthenticatorMethods', 'Microsoft Authenticator')
    '#microsoft.graph.fido2AuthenticationMethod'                   = @('fido2Methods', 'Passkey (FIDO2)')
    '#microsoft.graph.windowsHelloForBusinessAuthenticationMethod' = @('windowsHelloForBusinessMethods', 'Windows Hello for Business')
    '#microsoft.graph.platformCredentialAuthenticationMethod'      = @('platformCredentialMethods', 'Platformreferentie')
    '#microsoft.graph.softwareOathAuthenticationMethod'            = @('softwareOathMethods', 'Authenticator-app (OATH)')
    '#microsoft.graph.temporaryAccessPassAuthenticationMethod'     = @('temporaryAccessPassMethods', 'Tijdelijke toegangspas')
    '#microsoft.graph.emailAuthenticationMethod'                   = @('emailMethods', 'E-mail')
    # Phone last: the default method can only go when it is the last one.
    '#microsoft.graph.phoneAuthenticationMethod'                   = @('phoneMethods', 'Telefoon')
}

foreach ($name in (Get-ActionNameList -Value $Users -Maximum 50)) {
    $user = Get-ActionUser -JorContext $JorContext -Identity $name
    if (-not $user) {
        Write-JorLog -Level Warn -Message "Gebruiker '$name' niet gevonden."
        [pscustomobject]@{ UserPrincipalName = $name; Method = $null; Result = 'Niet gevonden' }
        continue
    }
    if (Test-ActionOwnAccount -JorContext $JorContext -User $user) {
        [pscustomobject]@{ UserPrincipalName = $user.userPrincipalName; Method = $null; Result = 'Overgeslagen: dit is je eigen account' }
        continue
    }
    $methods = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($user.id)/authentication/methods" -All)
    $ordered = @(foreach ($type in $methodPaths.Keys) { $methods | Where-Object { [string]$_.'@odata.type' -eq $type } })
    $other = @($methods | Where-Object { $_.'@odata.type' -ne '#microsoft.graph.passwordAuthenticationMethod' -and -not $methodPaths.Contains([string]$_.'@odata.type') })
    foreach ($method in $other) {
        Write-JorLog -Level Warn -Message "$($user.userPrincipalName): methode $($method.'@odata.type') kan JorShell niet verwijderen; doe dat in het Entra-beheercentrum."
    }
    if ($ordered.Count -eq 0) {
        [pscustomobject]@{ UserPrincipalName = $user.userPrincipalName; Method = $null; Result = 'Geen methodes' }
        continue
    }
    foreach ($method in $ordered) {
        $path = $methodPaths[[string]$method.'@odata.type']
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName -Operation "MFA-methode verwijderen: $($path[1]) ($($method.id))" -PassThru -ScriptBlock {
            Invoke-JorGraph -JorContext $JorContext -Method DELETE -Uri "users/$($user.id)/authentication/$($path[0])/$($method.id)"
        }
        [pscustomobject]@{ UserPrincipalName = $user.userPrincipalName; Method = $path[1]; Result = $change.Label }
    }
    if ($RevokeSessions) {
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName -Operation 'Sessies intrekken' -PassThru -ScriptBlock {
            $null = Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "users/$($user.id)/revokeSignInSessions"
        }
        [pscustomobject]@{ UserPrincipalName = $user.userPrincipalName; Method = 'Sessies'; Result = $change.Label }
    }
}
