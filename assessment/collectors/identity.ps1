<#
.SYNOPSIS
    Assessment collector Identiteit: MFA, administrators, break-glass, inactive users, guests
    and security defaults.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'Used by the helpers of _shared.ps1.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Assessment')]
    $Assessment
)

. (Join-Path $PSScriptRoot '_shared.ps1')
$settings = $Assessment.Settings
$now = [datetime]::UtcNow

Invoke-JorCheck -Assessment $Assessment -Id 'ID-01' -Title 'MFA-registratie van gebruikers' -Severity High -Requires EntraP1 `
    -Effort ShortTerm -Impact 'Gebruikers zonder MFA zijn met alleen een gestolen wachtwoord over te nemen.' `
    -Recommendation 'Laat alle gebruikers MFA registreren, bij voorkeur de Microsoft Authenticator of een passkey. Dwing dit af met een registratiecampagne of een Conditional Access-beleid.' `
    -Reference 'https://learn.microsoft.com/entra/identity/authentication/howto-mfa-getstarted' -ScriptBlock {
    $registration = Get-AssessmentRegistration
    if ($null -eq $registration) { throw 'het registratierapport van aanmeldmethoden is niet beschikbaar.' }
    $members = @((Get-AssessmentUser).Users | Where-Object { $_.accountEnabled -and $_.userType -ne 'Guest' })
    $missing = @($members | Where-Object { $item = $registration[[string]$_.id]; -not ($item -and $item.isMfaRegistered) })
    $percent = Get-AssessmentPercent -Part ($members.Count - $missing.Count) -Whole $members.Count
    $status = if ($missing.Count -eq 0) { 'Pass' } elseif ($percent -ge 90) { 'Warning' } else { 'Fail' }
    @{
        Status          = $status
        Detail          = '{0}% van de {1} actieve gebruikers heeft MFA geregistreerd; {2} niet.' -f $percent, $members.Count, $missing.Count
        AffectedObjects = @($missing | Sort-Object displayName | ForEach-Object { Format-AssessmentPrincipal $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-02' -Title 'Beheerders zonder MFA' -Severity Critical `
    -Effort QuickWin -Impact 'Een beheerder zonder MFA is het makkelijkste doelwit om de hele omgeving over te nemen.' `
    -Recommendation 'Laat iedere beheerder direct MFA registreren en dwing MFA af voor beheerrollen. Een beheerder zonder MFA is het grootste risico op overname van de tenant.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-old-require-mfa-admin' -ScriptBlock {
    $admins = @((Get-AssessmentAdmin).Users | Where-Object { $_.AccountEnabled -ne $false })
    $missing = @($admins | Where-Object { -not (Get-AssessmentUserMethod -UserId $_.Id).Mfa })
    @{
        Status          = if ($missing.Count -gt 0) { 'Fail' } else { 'Pass' }
        Detail          = '{0} van de {1} beheerders heeft geen MFA-methode geregistreerd.' -f $missing.Count, $admins.Count
        AffectedObjects = @($missing | ForEach-Object { Format-AssessmentAdmin $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-03' -Title 'Beheerders zonder phishingbestendige methode' -Severity Medium `
    -Effort ShortTerm -Impact 'Gewone MFA is met geavanceerde phishing te omzeilen; bij beheerders is dat extra gevaarlijk.' `
    -Recommendation 'Geef beheerders een phishingbestendige methode (passkey/FIDO2, Windows Hello for Business of certificaat) en vereis die met een authenticatiesterkte in Conditional Access.' `
    -Reference 'https://learn.microsoft.com/entra/identity/authentication/concept-authentication-strengths' -ScriptBlock {
    $admins = @((Get-AssessmentAdmin).Users | Where-Object { $_.AccountEnabled -ne $false })
    $missing = @($admins | Where-Object { -not (Get-AssessmentUserMethod -UserId $_.Id).PhishingResistant })
    @{
        Status          = if ($missing.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} van de {1} beheerders heeft geen phishingbestendige methode.' -f $missing.Count, $admins.Count
        AffectedObjects = @($missing | ForEach-Object { Format-AssessmentAdmin $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-04' -Title 'Aantal Global Administrators' -Severity High `
    -Effort QuickWin -Impact 'Te veel Global Administrators vergroot de kans op misbruik; te weinig maakt je kwetsbaar bij verlies van een account.' `
    -Recommendation ('Houd {0} tot {1} Global Administrators aan, inclusief break-glass-accounts. Geef anderen een beperktere rol (bijvoorbeeld User of Exchange Administrator).' -f $settings.globalAdminMin, $settings.globalAdminMax) `
    -Reference 'https://learn.microsoft.com/entra/identity/role-based-access-control/best-practices' -ScriptBlock {
    $globalName = $PrivilegedRoles[$GlobalAdminRole]
    $globals = @((Get-AssessmentAdmin).Users | Where-Object { $_.Roles -contains $globalName })
    $count = $globals.Count
    $status = if ($count -lt $settings.globalAdminMin -or $count -gt $settings.globalAdminMax) { 'Fail' } else { 'Pass' }
    $detail = if ($count -lt $settings.globalAdminMin) {
        "$count Global Administrator(s): bij verlies van dat account is de tenant onbeheerbaar."
    }
    else {
        "$count Global Administrator(s), actief of in aanmerking (PIM)."
    }
    @{
        Status          = $status
        Detail          = $detail
        Evidence        = @{ observed = "$count Global Administrator(s)"; expected = "$($settings.globalAdminMin) tot $($settings.globalAdminMax)" }
        AffectedObjects = @($globals | ForEach-Object { '{0} ({1}){2}' -f $_.DisplayName, $_.UserPrincipalName, $(if ($_.Eligible -contains $globalName) { ', in aanmerking' } else { '' }) })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-05' -Title 'Permanente beheerrollen (zonder PIM)' -Severity Medium -Requires EntraP2 `
    -Effort Project -Tags 'SCuBA:MS.AAD.7.4v1' -Impact 'Permanente beheerrechten zijn altijd te misbruiken, ook als de beheerder ze op dat moment niet nodig heeft.' `
    -Recommendation 'Maak beheerrollen "in aanmerking" in Privileged Identity Management, zodat beheerders ze alleen tijdelijk en met MFA activeren. Alleen break-glass-accounts blijven permanent.' `
    -Reference 'https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-configure' -ScriptBlock {
    if ($null -eq (Get-AssessmentRole).Schedules) { throw 'de PIM-gegevens zijn niet leesbaar.' }
    $permanent = @((Get-AssessmentAdmin).Users | Where-Object { $_.Permanent.Count -gt 0 -and "$($_.DisplayName) $($_.UserPrincipalName)" -notmatch $settings.breakGlassPattern })
    $eligible = @((Get-AssessmentAdmin).Users | Where-Object { $_.Eligible.Count -gt 0 })
    @{
        Status          = if ($permanent.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} beheerder(s) met een permanente rol (break-glass niet meegeteld); {1} met een rol in aanmerking.' -f $permanent.Count, $eligible.Count
        AffectedObjects = @($permanent | ForEach-Object { '{0} ({1}): permanent {2}' -f $_.DisplayName, $_.UserPrincipalName, ($_.Permanent -join ', ') })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-06' -Title 'Break-glass-accounts' -Severity Medium `
    -Effort QuickWin -Impact 'Zonder noodaccount kun je buitengesloten raken als aanmelden of MFA een keer niet werkt.' `
    -Recommendation 'Maak twee cloud-only noodaccounts (break-glass) met Global Administrator, een sterke phishingbestendige methode, uitgesloten van Conditional Access en met een melding bij elke aanmelding.' `
    -Reference 'https://learn.microsoft.com/entra/identity/role-based-access-control/security-emergency-access' -ScriptBlock {
    $globalName = $PrivilegedRoles[$GlobalAdminRole]
    $candidates = @((Get-AssessmentAdmin).Users | Where-Object { $_.Roles -contains $globalName -and "$($_.DisplayName) $($_.UserPrincipalName)" -match $settings.breakGlassPattern })
    $synced = @($candidates | Where-Object { $_.Synced })
    $status = if ($candidates.Count -eq 0) { 'Warning' } elseif ($synced.Count -gt 0) { 'Warning' } else { 'Pass' }
    $detail = if ($candidates.Count -eq 0) {
        'Geen Global Administrator herkend als break-glass-account (op naam: break glass, emergency, noodaccount). Controleer handmatig of er noodaccounts zijn.'
    }
    elseif ($synced.Count -gt 0) {
        "$($candidates.Count) break-glass-account(s) herkend, waarvan $($synced.Count) gesynchroniseerd uit AD: een noodaccount hoort cloud-only te zijn."
    }
    else {
        "$($candidates.Count) break-glass-account(s) herkend, cloud-only."
    }
    @{ Status = $status; Detail = $detail; AffectedObjects = @($candidates | ForEach-Object { Format-AssessmentAdmin $_ }) }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-07' -Title 'Inactieve gebruikers' -Severity Medium -Requires EntraP1 `
    -Effort QuickWin -Impact 'Vergeten accounts worden niet bewaakt en zijn een makkelijke ingang voor aanvallers.' `
    -Recommendation 'Schakel inactieve accounts uit en verwijder ze na controle; ontneem ze licenties. Overweeg toegangsbeoordelingen voor accounts zonder eigenaar.' `
    -Reference 'https://learn.microsoft.com/entra/identity/monitoring-health/howto-manage-inactive-user-accounts' -ScriptBlock {
    $data = Get-AssessmentUser
    if (-not $data.HasSignIn) { return @{ Status = $data.SignInStatus; Detail = 'Aanmeldgegevens zijn niet leesbaar (Entra ID P1 en het recht AuditLog.Read.All zijn nodig).' } }
    $limit = $now.AddDays(-[int]$settings.inactiveDays)
    $inactive = @($data.Users | Where-Object {
            $_.accountEnabled -and $_.userType -ne 'Guest' -and (ConvertTo-AssessmentDate $_.createdDateTime) -lt $limit -and
            -not ((Get-AssessmentLastSignIn $_) -gt $limit)
        })
    @{
        Status          = if ($inactive.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} ingeschakelde gebruiker(s) zonder aanmelding in de laatste {1} dagen (gedeelde mailboxen en serviceaccounts kunnen hiertussen staan).' -f $inactive.Count, $settings.inactiveDays
        AffectedObjects = @($inactive | Sort-Object displayName | ForEach-Object { '{0}: laatst aangemeld {1}' -f (Format-AssessmentPrincipal $_), (Format-AssessmentDate (Get-AssessmentLastSignIn $_)) })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-08' -Title 'Gastgebruikers' -Severity Info `
    -Reference 'https://learn.microsoft.com/entra/external-id/external-identities-overview' -ScriptBlock {
    $guests = @((Get-AssessmentUser).Users | Where-Object { $_.userType -eq 'Guest' })
    $enabled = @($guests | Where-Object { $_.accountEnabled })
    @{
        Status          = 'Pass'
        Detail          = '{0} gastgebruiker(s), waarvan {1} ingeschakeld.' -f $guests.Count, $enabled.Count
        AffectedObjects = @($guests | Sort-Object displayName | ForEach-Object { Format-AssessmentPrincipal $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-09' -Title 'Inactieve gastgebruikers' -Severity Low -Requires EntraP1 `
    -Effort QuickWin -Impact 'Oude gastaccounts geven externen nog steeds toegang tot gedeelde gegevens.' `
    -Recommendation 'Verwijder gasten die de tenant niet meer gebruiken, of laat eigenaren ze periodiek beoordelen met toegangsbeoordelingen.' `
    -Reference 'https://learn.microsoft.com/entra/id-governance/access-reviews-external-users' -ScriptBlock {
    $data = Get-AssessmentUser
    if (-not $data.HasSignIn) { return @{ Status = $data.SignInStatus; Detail = 'Aanmeldgegevens zijn niet leesbaar (Entra ID P1 en het recht AuditLog.Read.All zijn nodig).' } }
    $limit = $now.AddDays(-[int]$settings.guestInactiveDays)
    $inactive = @($data.Users | Where-Object {
            $_.userType -eq 'Guest' -and $_.accountEnabled -and (ConvertTo-AssessmentDate $_.createdDateTime) -lt $limit -and -not ((Get-AssessmentLastSignIn $_) -gt $limit)
        })
    @{
        Status          = if ($inactive.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} gast(en) zonder aanmelding in de laatste {1} dagen.' -f $inactive.Count, $settings.guestInactiveDays
        AffectedObjects = @($inactive | Sort-Object displayName | ForEach-Object { '{0}: laatst aangemeld {1}' -f (Format-AssessmentPrincipal $_), (Format-AssessmentDate (Get-AssessmentLastSignIn $_)) })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-10' -Title 'Security defaults of Conditional Access' -Severity High `
    -Effort QuickWin -Impact 'Zonder security defaults of Conditional Access dwingt niets MFA af in deze tenant.' `
    -Reference 'https://learn.microsoft.com/entra/fundamentals/security-defaults' -ScriptBlock {
    $defaults = Get-AssessmentSecurityDefault
    $hasP1 = $Assessment.Features['EntraP1'] -ne $false
    $enabledPolicies = @()
    if ($hasP1) {
        try { $enabledPolicies = @(Get-AssessmentCaPolicy | Where-Object { $_.state -eq 'enabled' }) } catch { $enabledPolicies = @() }
    }
    if ($defaults -and $hasP1 -and $enabledPolicies.Count -eq 0) {
        @{ Status = 'Warning'; Detail = 'Security defaults staan aan. De tenant heeft Entra ID P1: Conditional Access geeft meer controle.'; Recommendation = 'Bouw de basisbeleidsregels in Conditional Access na (MFA, legacy-authenticatie blokkeren, beheerders) en zet daarna security defaults uit.' }
    }
    elseif ($defaults) {
        @{ Status = 'Pass'; Detail = 'Security defaults staan aan: MFA-registratie, MFA voor beheerders en blokkeren van legacy-authenticatie zijn afgedwongen.' }
    }
    elseif ($enabledPolicies.Count -gt 0) {
        @{ Status = 'Pass'; Detail = "Security defaults staan uit; $($enabledPolicies.Count) Conditional Access-beleid(sregel)s staan aan (zie Conditional Access)." }
    }
    else {
        @{
            Status         = 'Fail'
            Detail         = 'Security defaults staan uit en er is geen actief Conditional Access-beleid: niets dwingt MFA af.'
            Recommendation = $(if ($hasP1) { 'Maak Conditional Access-beleid voor MFA en het blokkeren van legacy-authenticatie, of zet security defaults aan.' } else { 'Zet security defaults aan (Entra-beheercentrum, Overzicht, Eigenschappen).' })
        }
    }
}

function Get-AuthorizationPolicy {
    <#
    .SYNOPSIS
        The tenant's authorization policy (shared with the Apps collector). Read once.
    #>
    [CmdletBinding()]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'authorization-policy' -ScriptBlock { Invoke-JorGraph -JorContext $JorContext -Uri 'policies/authorizationPolicy' }
}

function Get-AuthenticationMethodState {
    <#
    .SYNOPSIS
        State (enabled/disabled) per authentication method of the methods policy. Read once.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $policy = Get-JorAssessmentData -Assessment $Assessment -Name 'auth-methods-policy' -ScriptBlock { Invoke-JorGraph -JorContext $JorContext -Uri 'policies/authenticationMethodsPolicy' }
    $states = @{}
    foreach ($method in @($policy.authenticationMethodConfigurations)) { $states[[string]$method.id] = [string]$method.state }
    $states
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-11' -Title 'Gebruikers mogen tenants maken' -Severity Low `
    -Effort QuickWin -Impact 'Gebruikers kunnen eigen tenants maken waar bedrijfsgegevens buiten het zicht van IT terechtkomen.' `
    -Recommendation 'Zet "Beperk niet-beheerders in het maken van tenants" aan in de gebruikersinstellingen van Entra ID.' `
    -Reference 'https://learn.microsoft.com/entra/fundamentals/users-default-permissions' -ScriptBlock {
    $allowed = [bool](Get-AuthorizationPolicy).defaultUserRolePermissions.allowedToCreateTenants
    $evidence = @{ observed = "allowedToCreateTenants = $($allowed.ToString().ToLowerInvariant())"; expected = 'allowedToCreateTenants = false' }
    if ($allowed) {
        @{ Status = 'Fail'; Detail = 'Iedere gebruiker mag een nieuwe tenant maken.'; Evidence = $evidence }
    }
    else {
        @{ Status = 'Pass'; Detail = 'Alleen beheerders mogen tenants maken.'; Evidence = $evidence }
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-12' -Title 'Wie gasten mag uitnodigen' -Severity Medium `
    -Effort QuickWin -Tags 'SCuBA:MS.AAD.8.2v1' -Impact 'Als iedereen gasten mag uitnodigen, krijgen externen toegang zonder dat iemand daarover beslist.' `
    -Recommendation 'Laat alleen beheerders en gebruikers met de rol Guest Inviter gasten uitnodigen (instellingen voor externe samenwerking).' `
    -Reference 'https://learn.microsoft.com/entra/external-id/external-collaboration-settings-configure' -ScriptBlock {
    $from = [string](Get-AuthorizationPolicy).allowInvitesFrom
    $evidence = @{ observed = "allowInvitesFrom = $from"; expected = 'allowInvitesFrom = adminsAndGuestInviters of none' }
    switch ($from) {
        'everyone' { @{ Status = 'Fail'; Detail = 'Iedereen, ook gasten, mag gasten uitnodigen.'; Evidence = $evidence } }
        'adminsGuestInvitersAndAllMembers' { @{ Status = 'Warning'; Detail = 'Alle leden mogen gasten uitnodigen.'; Evidence = $evidence } }
        default { @{ Status = 'Pass'; Detail = "Gasten uitnodigen is beperkt ($from)."; Evidence = $evidence } }
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-13' -Title 'Rechten van gasten in de directory' -Severity Medium `
    -Effort QuickWin -Tags 'SCuBA:MS.AAD.8.1v1' -Impact 'Gasten met ruime leesrechten kunnen de lijst van medewerkers en groepen inzien.' `
    -Recommendation 'Zet de toegang van gasten op "Gasttoegang is beperkt tot eigenschappen en lidmaatschappen van hun eigen directoryobjecten" (meest beperkend).' `
    -Reference 'https://learn.microsoft.com/entra/identity/users/users-restrict-guest-permissions' -ScriptBlock {
    $restricted = '2af84b1e-32c8-42b7-82bc-daa82404023b'
    $role = [string](Get-AuthorizationPolicy).guestUserRoleId
    $evidence = @{ observed = "guestUserRoleId = $role"; expected = "guestUserRoleId = $restricted (meest beperkt)" }
    if ($role -eq $restricted) {
        @{ Status = 'Pass'; Detail = 'Gasten hebben de meest beperkte toegang tot de directory.'; Evidence = $evidence }
    }
    else {
        $label = switch ($role) { 'a0b1b346-4d3e-4e8b-98f8-753987be4970' { 'dezelfde toegang als leden' } '10dae51f-b6af-4016-8d66-8c2a99b929b3' { 'beperkte toegang (standaard)' } default { "rol $role" } }
        @{ Status = 'Warning'; Detail = "Gasten hebben $label tot de directory, niet de meest beperkte."; Evidence = $evidence }
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-14' -Title 'Selfservice wachtwoordherstel' -Severity Low -Requires EntraP1 `
    -Effort ShortTerm -Impact 'Gebruikers die hun wachtwoord niet zelf kunnen herstellen, belasten de helpdesk en worden makkelijker misleid.' `
    -Recommendation 'Zet selfservice wachtwoordherstel aan en laat gebruikers hun methoden registreren, samen met MFA (gecombineerde registratie).' `
    -Reference 'https://learn.microsoft.com/entra/identity/authentication/tutorial-enable-sspr' -ScriptBlock {
    $registration = Get-AssessmentRegistration
    if ($null -eq $registration) { throw 'het registratierapport van aanmeldmethoden is niet beschikbaar.' }
    $members = @((Get-AssessmentUser).Users | Where-Object { $_.accountEnabled -and $_.userType -eq 'Member' })
    $missing = @($members | Where-Object { $item = $registration[[string]$_.id]; -not ($item -and $item.isSsprRegistered) })
    $percent = Get-AssessmentPercent -Part ($members.Count - $missing.Count) -Whole $members.Count
    @{
        Status          = if ($percent -lt 50) { 'Fail' } elseif ($percent -lt 90) { 'Warning' } else { 'Pass' }
        Detail          = '{0}% van de {1} actieve leden is geregistreerd voor wachtwoordherstel; {2} niet.' -f $percent, $members.Count, $missing.Count
        AffectedObjects = @($missing | Sort-Object displayName | ForEach-Object { Format-AssessmentPrincipal $_ })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-15' -Title 'Zwakke aanmeldmethoden toegestaan' -Severity Medium `
    -Effort ShortTerm -Tags 'SCuBA:MS.AAD.3.5v2' -Impact 'Codes via sms, telefoon of e-mail zijn te onderscheppen en bieden weinig bescherming tegen phishing.' `
    -Recommendation 'Zet sms, spraakoproep en eenmalige code via e-mail uit in het beleid voor aanmeldmethoden; gebruik de Microsoft Authenticator of passkeys.' `
    -Reference 'https://learn.microsoft.com/entra/identity/authentication/concept-authentication-methods-manage' -ScriptBlock {
    $states = Get-AuthenticationMethodState
    $weak = @('Sms', 'Voice', 'Email' | Where-Object { $states[$_] -eq 'enabled' })
    @{
        Status          = if ($weak.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = if ($weak.Count -gt 0) { "Zwakke methoden staan aan: $($weak -join ', ')." } else { 'Sms, spraakoproep en e-mailcode staan uit.' }
        AffectedObjects = $weak
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-16' -Title 'Passkeys (FIDO2) beschikbaar' -Severity Low `
    -Effort ShortTerm -Impact 'Passkeys zijn de sterkste bescherming tegen phishing; zonder kunnen gebruikers die niet gebruiken.' `
    -Recommendation 'Zet passkeys (FIDO2) aan in het beleid voor aanmeldmethoden, in elk geval voor beheerders.' `
    -Reference 'https://learn.microsoft.com/entra/identity/authentication/how-to-enable-passkey-fido2' -ScriptBlock {
    if ((Get-AuthenticationMethodState)['Fido2'] -eq 'enabled') {
        @{ Status = 'Pass'; Detail = 'Passkeys (FIDO2) staan aan.' }
    }
    else {
        @{ Status = 'Warning'; Detail = 'Passkeys (FIDO2) staan uit.' }
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-17' -Title 'Aangepaste lijst verboden wachtwoorden' -Severity Low -Requires EntraP1 `
    -Effort QuickWin -Impact 'Zonder eigen lijst kunnen gebruikers wachtwoorden met de bedrijfsnaam kiezen die aanvallers als eerste proberen.' `
    -Recommendation 'Zet de aangepaste lijst met verboden wachtwoorden aan en vul hem met de bedrijfsnaam, producten en plaatsnamen.' `
    -Reference 'https://learn.microsoft.com/entra/identity/authentication/tutorial-configure-custom-password-protection' -ScriptBlock {
    $rules = @(Invoke-JorGraph -JorContext $JorContext -Uri 'groupSettings' -All | Where-Object { $_.templateId -eq '5cf42378-d67d-4f36-ba46-e8b86229381d' -or $_.displayName -eq 'Password Rule Settings' }) | Select-Object -First 1
    $values = @{}
    foreach ($item in @($rules.values)) { $values[[string]$item.name] = [string]$item.value }
    $words = @(([string]$values['BannedPasswordList']) -split '\t' | Where-Object { $_.Trim() })
    if ($values['EnableBannedPasswordCheck'] -eq 'True' -and $words.Count -gt 0) {
        @{ Status = 'Pass'; Detail = "De aangepaste lijst staat aan met $($words.Count) woord(en)." }
    }
    else {
        @{ Status = 'Warning'; Detail = 'Er is geen aangepaste lijst met verboden wachtwoorden in gebruik.' }
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-18' -Title 'Wachtwoorden verlopen periodiek' -Severity Low `
    -Effort QuickWin -Tags 'SCuBA:MS.AAD.6.1v1' -Impact 'Gedwongen wachtwoordwissels leiden tot voorspelbare wachtwoorden en maken accounts juist zwakker.' `
    -Recommendation 'Laat wachtwoorden niet verlopen (beleid voor wachtwoordverloop in het Microsoft 365-beheercentrum) en zet in op MFA.' `
    -Reference 'https://learn.microsoft.com/microsoft-365/admin/manage/set-password-expiration-policy' -ScriptBlock {
    $domains = @(Invoke-JorGraph -JorContext $JorContext -Uri 'domains?$select=id,isVerified,authenticationType,passwordValidityPeriodInDays' -All |
            Where-Object { $_.isVerified -and [string]$_.authenticationType -eq 'Managed' })
    # $null and 2147483647 both mean that passwords never expire.
    $expiring = @($domains | Where-Object { $null -ne $_.passwordValidityPeriodInDays -and [long]$_.passwordValidityPeriodInDays -ne 2147483647 })
    @{
        Status          = if ($expiring.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} van de {1} beheerde domein(en) laten wachtwoorden periodiek verlopen.' -f $expiring.Count, $domains.Count
        Evidence        = @{ observed = '{0} domein(en) met passwordValidityPeriodInDays ingesteld' -f $expiring.Count; expected = 'Geen verloop (passwordValidityPeriodInDays leeg of 2147483647)' }
        AffectedObjects = @($expiring | ForEach-Object { '{0}: na {1} dagen' -f $_.id, $_.passwordValidityPeriodInDays })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-19' -Title 'Beheerders gesynchroniseerd vanuit on-prem' -Severity High `
    -Effort ShortTerm -Tags 'SCuBA:MS.AAD.7.3v1' -Impact 'Wie de lokale Active Directory overneemt, krijgt via een gesynchroniseerd beheerdersaccount ook de cloud in handen.' `
    -Recommendation 'Geef beheerrollen alleen aan aparte cloud-only accounts, niet aan accounts die uit de lokale Active Directory komen.' `
    -Reference 'https://learn.microsoft.com/entra/architecture/protect-m365-from-on-premises-attacks' -ScriptBlock {
    $synced = @((Get-AssessmentAdmin).Users | Where-Object { $_.Synced })
    @{
        Status          = if ($synced.Count -gt 0) { 'Fail' } else { 'Pass' }
        Detail          = '{0} beheerder(s) met een account dat uit de lokale Active Directory wordt gesynchroniseerd.' -f $synced.Count
        AffectedObjects = @($synced | ForEach-Object { Format-AssessmentAdmin $_ })
    }
}
