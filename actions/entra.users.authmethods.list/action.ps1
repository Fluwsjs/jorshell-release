<#
.SYNOPSIS
    Lists the registered authentication methods of users.
.DESCRIPTION
    One row per user. HasMfa is true when the user has a method besides the password;
    PhishingResistant when one of them is a passkey (FIDO2), Windows Hello for Business or a
    platform credential.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Users
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$labels = [ordered]@{
    '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod' = 'Microsoft Authenticator'
    '#microsoft.graph.fido2AuthenticationMethod'                   = 'Passkey (FIDO2)'
    '#microsoft.graph.windowsHelloForBusinessAuthenticationMethod' = 'Windows Hello for Business'
    '#microsoft.graph.platformCredentialAuthenticationMethod'      = 'Platformreferentie'
    '#microsoft.graph.softwareOathAuthenticationMethod'            = 'Authenticator-app (OATH)'
    '#microsoft.graph.hardwareOathAuthenticationMethod'            = 'Hardwaretoken (OATH)'
    '#microsoft.graph.phoneAuthenticationMethod'                   = 'Telefoon'
    '#microsoft.graph.emailAuthenticationMethod'                   = 'E-mail'
    '#microsoft.graph.temporaryAccessPassAuthenticationMethod'     = 'Tijdelijke toegangspas'
    '#microsoft.graph.passwordAuthenticationMethod'                = 'Wachtwoord'
}
$strong = @('#microsoft.graph.fido2AuthenticationMethod', '#microsoft.graph.windowsHelloForBusinessAuthenticationMethod', '#microsoft.graph.platformCredentialAuthenticationMethod')

foreach ($name in (Get-ActionNameList -Value $Users -Maximum 200)) {
    $user = Get-ActionUser -JorContext $JorContext -Identity $name
    if (-not $user) {
        Write-JorLog -Level Warn -Message "Gebruiker '$name' niet gevonden."
        [pscustomobject]@{ UserPrincipalName = $name; DisplayName = $null; Methods = 'Niet gevonden'; MethodCount = $null; HasMfa = $null; PhishingResistant = $null; PhoneNumbers = $null }
        continue
    }
    $methods = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($user.id)/authentication/methods" -All)
    $types = @($methods | ForEach-Object { [string]$_.'@odata.type' })
    $other = @($types | Where-Object { $_ -ne '#microsoft.graph.passwordAuthenticationMethod' })
    $names = foreach ($type in $labels.Keys) {
        $count = @($other | Where-Object { $_ -eq $type }).Count
        if ($count -eq 1) { $labels[$type] } elseif ($count -gt 1) { "$($labels[$type]) ($count)" }
    }
    $unknown = @($other | Where-Object { -not $labels.Contains($_) } | ForEach-Object { $_ -replace '^#microsoft\.graph\.|AuthenticationMethod$', '' } | Select-Object -Unique)
    [pscustomobject]@{
        UserPrincipalName = $user.userPrincipalName
        DisplayName       = $user.displayName
        Methods           = (@($names) + $unknown) -join ', '
        MethodCount       = $other.Count
        HasMfa            = $other.Count -gt 0
        PhishingResistant = @($other | Where-Object { $strong -contains $_ }).Count -gt 0
        PhoneNumbers      = (@($methods | Where-Object { $_.'@odata.type' -eq '#microsoft.graph.phoneAuthenticationMethod' } | ForEach-Object { "$($_.phoneNumber) ($($_.phoneType))" }) -join ', ')
    }
}
