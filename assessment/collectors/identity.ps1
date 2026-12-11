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
        AffectedObjects = @($globals | ForEach-Object { '{0} ({1}){2}' -f $_.DisplayName, $_.UserPrincipalName, $(if ($_.Eligible -contains $globalName) { ', in aanmerking' } else { '' }) })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'ID-05' -Title 'Permanente beheerrollen (zonder PIM)' -Severity Medium -Requires EntraP2 `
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
    -Recommendation 'Schakel inactieve accounts uit en verwijder ze na controle; ontneem ze licenties. Overweeg toegangsbeoordelingen voor accounts zonder eigenaar.' `
    -Reference 'https://learn.microsoft.com/entra/identity/monitoring-health/howto-manage-inactive-user-accounts' -ScriptBlock {
    $data = Get-AssessmentUser
    if (-not $data.HasSignIn) { return @{ Status = 'NotApplicable'; Detail = 'Aanmeldgegevens zijn niet leesbaar (Entra ID P1 en het recht AuditLog.Read.All zijn nodig).' } }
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
    -Recommendation 'Verwijder gasten die de tenant niet meer gebruiken, of laat eigenaren ze periodiek beoordelen met toegangsbeoordelingen.' `
    -Reference 'https://learn.microsoft.com/entra/id-governance/access-reviews-external-users' -ScriptBlock {
    $data = Get-AssessmentUser
    if (-not $data.HasSignIn) { return @{ Status = 'NotApplicable'; Detail = 'Aanmeldgegevens zijn niet leesbaar (Entra ID P1 en het recht AuditLog.Read.All zijn nodig).' } }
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
