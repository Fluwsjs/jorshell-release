<#
.SYNOPSIS
    Secures a compromised account: evidence first, then block, reset, revoke, MFA, forwarding,
    inbox rules, send block, report.
.DESCRIPTION
    Follows Microsoft's guidance for a compromised account, in numbered, idempotent steps (see
    New-JorWorkflow). The evidence is saved before anything changes, in
    data/<tenant>/incidents/<date_time>-<name>/snapshot.json, next to the report: inbox rules,
    forwarding, MFA methods with the date they were added, mailbox delegates, apps the user
    consented to and the sign-ins of the last 14 days (sign-in logs disappear after 30 days).

    The new password is shown once after the run (Write-JorSecret) and never logged or stored.
    Accounts synchronized from on-premises AD are blocked and reset in AD (the tenant must be
    hybrid: isHybrid with adServer).

    Only forwarding outside the organization is switched off, and only suspicious inbox rules
    (Get-ActionRuleInfo) unless DisableAllRules: rules are disabled, not removed, so a rule the
    employee still needs can be turned back on. Delegates and app consents are reported, never
    removed: whether they are legitimate is for a person to judge.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Parameters are used inside the workflow step script blocks, which run in this scope.')]
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $User,

    [string]
    $Ticket,

    [bool]
    $BlockSignIn = $true,

    [bool]
    $RemoveMfa = $true,

    [bool]
    $DisableAllRules = $false
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')
. (Join-Path $PSScriptRoot '..' '_workflows' 'WorkflowHelpers.ps1')
. (Join-Path $PSScriptRoot '..' '_workflows' 'WorkflowReport.ps1')

$tenantProfile = $JorContext.Tenant
$preview = [bool]$JorContext.WhatIf
$workflow = New-JorWorkflow -JorContext $JorContext -Name 'Gehackt account' -Subject $User
$days = 14
$since = [datetime]::UtcNow.AddDays(-$days)

# Values the steps share (the steps are dot-sourced into this scope).
$account = $null
$upn = $null
$synced = $false
$adAccount = $null
$ad = @{}
$roles = @()
$methods = @()
$signIns = @()
$signInsNote = $null
$grants = @()
$grantsNote = $null
$mailbox = $null
$domains = @()
$rules = @()
$rulesNote = $null
$delegates = @()
$blocked = $false
$blockedNote = $null
$snapshot = $null
$folder = $null
$adChanged = $false
# An address outside the accepted domains of the tenant.
$isExternal = { param($Address) ([string]$Address) -match '@([^@\s>\]]+)$' -and $domains -notcontains $Matches[1].ToLowerInvariant() }
# Graph dates arrive as text or, through ConvertFrom-Json, as DateTime.
$toLocal = {
    param($Value)
    if (-not $Value) { return $null }
    $date = if ($Value -is [datetime]) { $Value } else { [datetime]::Parse([string]$Value, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal) }
    $date.ToUniversalTime().ToLocalTime()
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Gegevens verzamelen' -ScriptBlock {
    $script:account = Get-WorkflowUser -JorContext $JorContext -Identity $User -Select "$WorkflowUserFields,onPremisesSecurityIdentifier"
    if (-not $account) {
        throw "Account '$User' niet gevonden."
    }
    if (Test-ActionOwnAccount -JorContext $JorContext -User $account) {
        throw 'Dit is het account waarmee je nu bent aangemeld. Herstel het met een ander beheeraccount.'
    }
    $script:upn = [string]$account.userPrincipalName
    $script:synced = [bool]$account.onPremisesSyncEnabled
    $notes = [System.Collections.Generic.List[string]]::new()
    if ($synced) {
        if (-not $tenantProfile.isHybrid) {
            throw 'Dit account wordt gesynchroniseerd vanuit on-prem AD, maar de tenant staat niet als hybride ingesteld. Zet isHybrid en adServer in het tenantprofiel, zodat JorShell het wachtwoord in AD kan resetten.'
        }
        $script:ad = Get-JorAdParameter -JorContext $JorContext
        $script:adAccount = Get-ADUser -Identity ([string]$account.onPremisesSecurityIdentifier) -Properties Enabled @ad -ErrorAction Stop
        $notes.Add("Gesynchroniseerd vanuit AD ($($adAccount.SamAccountName)): blokkeren en resetten gebeurt daar.")
    }

    $script:roles = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($account.id)/memberOf/microsoft.graph.directoryRole?`$select=id,displayName" -All)
    if ($roles.Count -gt 0) {
        $notes.Add("Let op: heeft beheerrol(len) $(($roles.displayName) -join ', '); controleer wat dit account in de tenant heeft gewijzigd.")
    }

    $script:methods = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($account.id)/authentication/methods" -All | Where-Object { $WorkflowMethodPaths.Contains([string]$_.'@odata.type') })
    $recent = @($methods | Where-Object { $created = & $toLocal (Get-ActionProperty -InputObject $_ -Name createdDateTime); $created -and $created.ToUniversalTime() -ge $since })
    if ($recent.Count -gt 0) {
        $notes.Add("$($recent.Count) MFA-methode(s) toegevoegd in de laatste $days dagen: $(@($recent | ForEach-Object { $WorkflowMethodPaths[[string]$_.'@odata.type'][1] }) -join ', ').")
    }

    try {
        $filter = [uri]::EscapeDataString("userId eq '$($account.id)' and createdDateTime ge $($since.ToString('yyyy-MM-ddTHH:mm:ssZ'))")
        $script:signIns = @(Invoke-JorGraph -JorContext $JorContext -Uri "auditLogs/signIns?`$filter=$filter&`$top=50")
        $countries = @($signIns | Where-Object { [int](Get-ActionProperty -InputObject $_.status -Name errorCode) -eq 0 } |
                ForEach-Object { Get-ActionProperty -InputObject $_.location -Name countryOrRegion } | Where-Object { $_ } | Sort-Object -Unique)
        $notes.Add("$($signIns.Count) aanmelding(en) in $days dagen$(if ($countries.Count) { ", gelukt vanuit $($countries -join ', ')" }).")
    }
    catch {
        $script:signInsNote = "Aanmeldingen niet gelezen (Entra ID P1 nodig?): $($_.Exception.Message)"
        $notes.Add($signInsNote)
    }

    try {
        $script:grants = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($account.id)/oauth2PermissionGrants" -All | ForEach-Object {
                $app = Invoke-JorGraph -JorContext $JorContext -Uri "servicePrincipals/$($_.clientId)?`$select=displayName,publisherName"
                [pscustomobject]@{ app = [string]$app.displayName; publisher = [string](Get-ActionProperty -InputObject $app -Name publisherName); scope = ([string]$_.scope).Trim() }
            })
        if ($grants.Count -gt 0) { $notes.Add("Gaf $($grants.Count) app(s) toegang tot de eigen gegevens: $(($grants.app) -join ', ').") }
    }
    catch {
        $script:grantsNote = "Apps met toestemming niet gelezen: $($_.Exception.Message)"
        $notes.Add($grantsNote)
    }

    $script:mailbox = @(Get-EXOMailbox -Identity $upn -Properties RecipientTypeDetails, ForwardingAddress, ForwardingSmtpAddress, DeliverToMailboxAndForward -ErrorAction SilentlyContinue) | Select-Object -First 1
    if ($mailbox) {
        try {
            $script:domains = @(Get-AcceptedDomain -ErrorAction Stop | ForEach-Object { ([string]$_.DomainName).ToLowerInvariant() })
            $script:rules = @(Get-InboxRule -Mailbox $upn -ErrorAction Stop | ForEach-Object {
                    [pscustomobject]@{
                        id = $(if ($_.RuleIdentity) { [string]$_.RuleIdentity } else { [string]$_.Name }); name = [string]$_.Name; enabled = [bool]$_.Enabled
                        info = Get-ActionRuleInfo -Rule $_ -Domains $domains
                    }
                })
            $suspicious = @($rules | Where-Object { $_.info.Reasons.Count -gt 0 })
            if ($suspicious.Count -gt 0) { $notes.Add("$($suspicious.Count) verdachte inboxregel(s): $(($suspicious.name) -join ', ').") }
        }
        catch {
            $script:rulesNote = "Inboxregels niet gelezen: $($_.Exception.Message)"
            $notes.Add($rulesNote)
        }
        $smtp = [string]$mailbox.ForwardingSmtpAddress -replace '^smtp:', ''
        if ($smtp -and (& $isExternal $smtp)) { $notes.Add("Stuurt door naar extern adres $smtp.") }
        $script:delegates = @(
            Get-EXOMailboxPermission -Identity $upn -ErrorAction SilentlyContinue | Where-Object { -not $_.IsInherited -and [string]$_.User -notmatch '^(NT AUTHORITY\\|S-1-5-)' } |
                ForEach-Object { [pscustomobject]@{ user = [string]$_.User; rights = (@($_.AccessRights) -join ', ') } }
            Get-EXORecipientPermission -Identity $upn -ErrorAction SilentlyContinue | Where-Object { [string]$_.Trustee -notmatch '^(NT AUTHORITY\\|S-1-5-)' } |
                ForEach-Object { [pscustomobject]@{ user = [string]$_.Trustee; rights = (@($_.AccessRights) -join ', ') } }
        )
        if ($delegates.Count -gt 0) { $notes.Add("$($delegates.Count) gemachtigde(n) op de mailbox: $(($delegates.user | Sort-Object -Unique) -join ', ').") }
        try {
            $script:blocked = @(Get-BlockedSenderAddress -SenderAddress $upn -ErrorAction Stop).Count -gt 0
            if ($blocked) { $notes.Add('Geblokkeerd voor verzenden (verstuurde waarschijnlijk spam).') }
        }
        catch {
            $script:blockedNote = "Verzendblokkade niet gecontroleerd: $($_.Exception.Message)"
        }
    }
    else {
        $notes.Add('Geen mailbox in Exchange Online.')
    }

    @{ Status = 'Done'; Detail = (@("$($account.displayName) ($upn).") + $notes) -join ' ' }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Bewijs vastleggen' -ScriptBlock {
    $stamp = Get-Date -Format 'yyyy-MM-dd_HHmmss'
    $script:folder = Join-Path (Get-JorTenantDataPath -Tenant $tenantProfile.id -ChildPath 'incidents') "$stamp-$(ConvertTo-WorkflowNamePart -Text $upn.Split('@')[0])"
    $script:snapshot = [ordered]@{
        schema                = 1
        createdAt             = [datetime]::UtcNow.ToString('o')
        tenant                = $tenantProfile.id
        ticket                = "$Ticket".Trim()
        user                  = [ordered]@{ id = $account.id; userPrincipalName = $upn; displayName = $account.displayName; accountEnabled = $account.accountEnabled; synced = $synced }
        roles                 = @($roles | ForEach-Object { $_.displayName })
        authenticationMethods = @($methods | ForEach-Object {
                $created = & $toLocal (Get-ActionProperty -InputObject $_ -Name createdDateTime)
                [ordered]@{ id = $_.id; type = $WorkflowMethodPaths[[string]$_.'@odata.type'][1]; createdDateTime = $(if ($created) { $created.ToString('o') }); detail = [string](Get-ActionProperty -InputObject $_ -Name displayName) }
            })
        forwarding            = if ($mailbox) {
            [ordered]@{ smtpAddress = ([string]$mailbox.ForwardingSmtpAddress -replace '^smtp:', ''); address = [string]$mailbox.ForwardingAddress; keepCopy = [bool]$mailbox.DeliverToMailboxAndForward }
        }
        else { $null }
        inboxRules            = @($rules | ForEach-Object {
                [ordered]@{ name = $_.name; enabled = $_.enabled; actions = @($_.info.Actions); forwardsTo = @($_.info.Targets); suspicious = @($_.info.Reasons) }
            })
        mailboxDelegates      = @($delegates | ForEach-Object { [ordered]@{ user = $_.user; rights = $_.rights } })
        appConsents           = @($grants | ForEach-Object { [ordered]@{ app = $_.app; publisher = $_.publisher; scope = $_.scope } })
        signIns               = @($signIns | ForEach-Object {
                $time = & $toLocal $_.createdDateTime
                [ordered]@{
                    time = $(if ($time) { $time.ToString('o') }); app = [string]$_.appDisplayName; client = [string](Get-ActionProperty -InputObject $_ -Name clientAppUsed)
                    ipAddress = [string]$_.ipAddress; city = [string](Get-ActionProperty -InputObject $_.location -Name city); country = [string](Get-ActionProperty -InputObject $_.location -Name countryOrRegion)
                    errorCode = [int](Get-ActionProperty -InputObject $_.status -Name errorCode)
                }
            })
        blockedForSending     = $blocked
        notRead               = @($signInsNote, $grantsNote, $rulesNote, $blockedNote | Where-Object { $_ })
    }
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Bewijs opslaan in JorShell' -ScriptBlock {
        $null = New-Item -ItemType Directory -Path $folder -Force
        [System.IO.File]::WriteAllText((Join-Path $folder 'snapshot.json'), ($snapshot | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))
    }
    if (-not $preview) {
        "Opgeslagen in $folder."
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Aanmelden blokkeren' -SkipReason $(if (-not $BlockSignIn) { 'Niet gekozen.' }) -ScriptBlock {
    if ($synced) {
        if (-not $adAccount.Enabled) {
            return @{ Status = 'Skipped'; Detail = 'Al uitgeschakeld in AD.' }
        }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Account uitschakelen in AD' -ScriptBlock {
            Disable-ADAccount -Identity $adAccount.DistinguishedName @ad -ErrorAction Stop
        }
        $script:adChanged = $true
        return
    }
    if ($account.accountEnabled -eq $false) {
        return @{ Status = 'Skipped'; Detail = 'Aanmelden was al geblokkeerd.' }
    }
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Aanmelden blokkeren' -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Method PATCH -Uri "users/$($account.id)" -Body @{ accountEnabled = $false }
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Wachtwoord resetten' -ScriptBlock {
    # Made only when the change runs (never in the preview) and shown once after the run.
    if ($synced) {
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Wachtwoord resetten in AD (tijdelijk, nieuw wachtwoord bij aanmelden)' -PassThru -ScriptBlock {
            $password = New-JorPassword -Length 16
            Set-ADAccountPassword -Identity $adAccount.DistinguishedName -Reset -NewPassword ([System.Net.NetworkCredential]::new('', $password).SecurePassword) @ad -ErrorAction Stop
            Set-ADUser -Identity $adAccount.DistinguishedName -ChangePasswordAtLogon $true @ad -ErrorAction Stop
            Write-JorSecret -Target $upn -Name 'Tijdelijk wachtwoord' -Value $password
        }
        $script:adChanged = $true
    }
    else {
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Wachtwoord resetten (tijdelijk, nieuw wachtwoord bij aanmelden)' -PassThru -ScriptBlock {
            $password = New-JorPassword -Length 16
            Invoke-JorGraph -JorContext $JorContext -Method PATCH -Uri "users/$($account.id)" -Body @{ passwordProfile = @{ forceChangePasswordNextSignIn = $true; password = $password } }
            Write-JorSecret -Target $upn -Name 'Tijdelijk wachtwoord' -Value $password
        }
    }
    if ($change.Status -eq 'planned') { 'Het tijdelijke wachtwoord zie je één keer, na het uitvoeren.' }
    elseif ($change.Status -eq 'done') { 'Het tijdelijke wachtwoord staat één keer onder het resultaat.' }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Sessies intrekken' -ScriptBlock {
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Alle sessies en vernieuwingstokens intrekken' -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "users/$($account.id)/revokeSignInSessions"
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'MFA-methodes verwijderen' -SkipReason $(if (-not $RemoveMfa) { 'Niet gekozen.' }) -ScriptBlock {
    if ($methods.Count -eq 0) {
        return @{ Status = 'Skipped'; Detail = 'Geen MFA-methodes.' }
    }
    $ordered = foreach ($type in $WorkflowMethodPaths.Keys) { $methods | Where-Object { [string]$_.'@odata.type' -eq $type } }
    foreach ($method in $ordered) {
        $path = $WorkflowMethodPaths[[string]$method.'@odata.type']
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "MFA-methode verwijderen: $($path[1]) ($($method.id))" -ScriptBlock {
            Invoke-JorGraph -JorContext $JorContext -Method DELETE -Uri "users/$($account.id)/authentication/$($path[0])/$($method.id)"
        }
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Extern doorsturen uitzetten' -SkipReason $(if (-not $mailbox) { 'Geen mailbox.' }) -ScriptBlock {
    $notes = [System.Collections.Generic.List[string]]::new()
    $smtp = [string]$mailbox.ForwardingSmtpAddress -replace '^smtp:', ''
    if ($smtp -and (& $isExternal $smtp)) {
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Doorsturen naar $smtp uitzetten" -ScriptBlock {
            Set-Mailbox -Identity $upn -ForwardingSmtpAddress $null -Confirm:$false -ErrorAction Stop
        }
    }
    elseif ($smtp) {
        $notes.Add("Stuurt intern door naar $smtp; blijft staan.")
    }
    if ($mailbox.ForwardingAddress) {
        $notes.Add("Stuurt door naar $($mailbox.ForwardingAddress) (ingesteld door een beheerder); controleer of dat klopt.")
    }
    if ($notes.Count -gt 0) { $notes -join ' ' } elseif (-not $smtp) { 'Stuurt niet door.' }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Inboxregels uitzetten' -SkipReason $(if (-not $mailbox) { 'Geen mailbox.' }) -ScriptBlock {
    if ($rulesNote) {
        throw $rulesNote
    }
    $chosen = @($rules | Where-Object { $DisableAllRules -or $_.info.Reasons.Count -gt 0 })
    foreach ($rule in @($chosen | Where-Object { $_.enabled })) {
        $why = if ($rule.info.Reasons.Count -gt 0) { $rule.info.Reasons -join ', ' } else { 'alle regels gekozen' }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Inboxregel '$($rule.name)' uitzetten ($why)" -ScriptBlock {
            # -Force: the rule is changed outside Outlook, which drops client-only Outlook rules of this mailbox without asking.
            Disable-InboxRule -Identity $rule.id -Mailbox $upn -Force -Confirm:$false -ErrorAction Stop
        }
    }
    $off = @($chosen | Where-Object { -not $_.enabled }).Count
    if ($chosen.Count -eq 0) { 'Geen verdachte inboxregels.' }
    elseif ($off -gt 0 -and $off -eq $chosen.Count) { "$off regel(s) stond(en) al uit." }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Verzendblokkade opheffen' -SkipReason $(if (-not $mailbox) { 'Geen mailbox.' } elseif ($blockedNote) { $blockedNote } elseif (-not $blocked) { 'Niet geblokkeerd voor verzenden.' }) -ScriptBlock {
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Verzendblokkade opheffen' -ScriptBlock {
        Remove-BlockedSenderAddress -SenderAddress $upn -Confirm:$false -ErrorAction Stop
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Synchroniseren met Entra ID' -SkipReason $(if (-not $tenantProfile.isHybrid) { 'Niet hybride.' } elseif (-not $adChanged) { 'Geen wijzigingen in AD.' }) -ScriptBlock {
    $template = (Get-JorRoleTemplate -Tenant $tenantProfile.id).Defaults
    if (-not $template.onPrem.syncServer) {
        return @{ Status = 'Skipped'; Detail = 'Geen defaults.onPrem.syncServer in config/roletemplates.json: de wijzigingen komen mee met de volgende geplande synchronisatie (standaard binnen 30 min).' }
    }
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Synchronisatie starten op $($template.onPrem.syncServer)" -ScriptBlock {
        Start-JorAdSync -JorContext $JorContext -Server $template.onPrem.syncServer
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Incidentrapport' -ScriptBlock {
    if ($preview) {
        return @{ Status = 'Planned'; Detail = 'Na het uitvoeren: rapport (HTML, printbaar als PDF) en bewijs in data/<tenant>/incidents/, en als download bij de run.' }
    }
    $identity = Get-JorIdentity
    $suspicious = @($rules | Where-Object { $_.info.Reasons.Count -gt 0 })
    $forwarding = $snapshot.forwarding
    $smtp = if ($forwarding) { $forwarding.smtpAddress } else { '' }
    $recent = @($snapshot.authenticationMethods | Where-Object { $_.createdDateTime -and [datetime]::Parse($_.createdDateTime).ToUniversalTime() -ge $since })
    $followUp = @(
        'Geef de medewerker het tijdelijke wachtwoord via een veilig kanaal, niet per mail naar dit account.'
        $(if ($BlockSignIn) { "Sta aanmelden weer toe (actie 'Aanmelden toestaan of blokkeren') zodra de medewerker het nieuwe wachtwoord heeft." })
        $(if ($RemoveMfa) { 'Laat de medewerker MFA opnieuw registreren, het liefst met een tijdelijke toegangspas, en controleer daarna welke methodes er staan.' })
        'Kijk in Gebruiker 360° of er nog aanmeldingen van onbekende locaties of apparaten zijn.'
        'Zoek met Message trace naar mail die de aanvaller verstuurde, en waarschuw de ontvangers.'
        $(if ($grants.Count) { 'Beoordeel de apps waaraan de medewerker toestemming gaf en trek onbekende apps in.' })
        $(if ($delegates.Count) { 'Controleer of de gemachtigden op de mailbox kloppen.' })
        $(if ($roles.Count) { 'Het account heeft beheerrollen: controleer het auditlog van de tenant op wijzigingen door dit account.' })
        'Beoordeel of dit een datalek is. Een datalek met risico voor betrokkenen meld je binnen 72 uur bij de Autoriteit Persoonsgegevens.'
    )
    $time = { param($Iso) if ($Iso) { ([datetime]::Parse($Iso)).ToString('d-M-yyyy HH:mm') } }
    $meta = @(
        (Get-Date).ToString('d MMMM yyyy HH:mm', [cultureinfo]'nl-NL')
        "uitgevoerd door $(if ($JorContext.Account) { "$($JorContext.Account) op $($identity.Computer)" } else { "$($identity.User) op $($identity.Computer)" })"
        $(if ("$Ticket".Trim()) { "ticket $("$Ticket".Trim())" })
        "JorShell $((Get-JorConfig).Version)"
    )
    $cards = [ordered]@{
        'Verdachte inboxregels'                = $suspicious.Count
        'Extern doorsturen'                    = $(if ($smtp -and (& $isExternal $smtp)) { 'Ja' } else { 'Nee' })
        "Nieuwe MFA-methodes ($days dagen)"    = $recent.Count
        'Gemachtigden op de mailbox'           = $delegates.Count
        'Apps met toestemming'                 = $grants.Count
        "Aanmeldingen ($days dagen)"           = $(if ($signInsNote) { '?' } else { $signIns.Count })
    }
    $lists = [ordered]@{
        'Vervolgstappen'                         = $followUp
        'Inboxregels'                            = @($snapshot.inboxRules | ForEach-Object {
                "$($_.name): $(if ($_.actions) { $_.actions -join '; ' } else { 'geen acties' })$(if ($_.suspicious) { " - verdacht: $($_.suspicious -join ', ')" })$(if (-not $_.enabled) { ' (stond uit)' })"
            })
        'Doorsturen'                             = @($(if ($smtp) { "Naar $smtp$(if (& $isExternal $smtp) { ' (extern)' })" }), $(if ($forwarding -and $forwarding.address) { "Naar $($forwarding.address)" }))
        'MFA-methodes'                           = @($snapshot.authenticationMethods | ForEach-Object { "$($_.type)$(if ($_.detail) { " ($($_.detail))" })$(if ($_.createdDateTime) { ", toegevoegd $(& $time $_.createdDateTime)" })" })
        'Gemachtigden op de mailbox'             = @($delegates | ForEach-Object { "$($_.user): $($_.rights)" })
        'Apps met toestemming van de medewerker' = @($grants | ForEach-Object { "$($_.app)$(if ($_.publisher) { " ($($_.publisher))" }): $($_.scope)" })
        "Aanmeldingen, laatste $days dagen"      = @($snapshot.signIns | ForEach-Object {
                "$(& $time $_.time) · $($_.app) · $($_.ipAddress) · $((@($_.city, $_.country) | Where-Object { $_ }) -join ', ') · $(if ($_.errorCode -eq 0) { 'gelukt' } else { "mislukt ($($_.errorCode))" })"
            })
        'Beheerrollen'                           = @($snapshot.roles)
        'Niet gelezen'                           = @($snapshot.notRead)
    }
    $null = New-Item -ItemType Directory -Path $folder -Force
    $path = Join-Path $folder 'rapport.html'
    $html = ConvertTo-WorkflowReportHtml -Title "Gehackt account $($account.displayName)" -Subtitle "$upn · $($tenantProfile.displayName) ($($tenantProfile.primaryDomain))" -Meta $meta `
        -Steps @($workflow.Steps) -CardsTitle 'Wat er gevonden is' -Cards $cards -Lists $lists -Footer 'Het volledige bewijs staat als snapshot.json naast dit rapport.'
    [System.IO.File]::WriteAllText($path, $html, [System.Text.UTF8Encoding]::new($false))
    $baseName = "incident-$(ConvertTo-WorkflowNamePart -Text $upn.Split('@')[0])"
    Publish-JorRunFile -Path $path -Name "$baseName.html"
    Publish-JorRunFile -Path (Join-Path $folder 'snapshot.json') -Name "$baseName-bewijs.json"
    @{ Status = 'Done'; Detail = "Rapport en bewijs in $folder; ook te downloaden bij deze run." }
}

Complete-JorWorkflow -Workflow $workflow
