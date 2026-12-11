function Invoke-JorDirectoryBatch {
    <#
    .SYNOPSIS
        Up to 20 Graph GET requests in one JSON batch, with a bearer token. Read only.
    .DESCRIPTION
        Sends POST https://graph.microsoft.com/v1.0/$batch, which only carries the GET requests
        given (any other method is refused here). Returns a hashtable id -> @{ Status; Body }.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Token,

        # id -> relative URL, for example @{ user = '/users/abc?$select=id' }.
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Requests
    )

    if ($Requests.Count -gt 20) {
        throw 'Een Graph-batch bevat maximaal 20 aanvragen.'
    }
    $body = @{
        requests = @($Requests.Keys | ForEach-Object {
                $url = [string]$Requests[$_]
                if (-not $url.StartsWith('/')) { $url = "/$url" }
                @{ id = [string]$_; method = 'GET'; url = $url }
            })
    } | ConvertTo-Json -Depth 5 -Compress

    $raw = Invoke-JorDirectoryBatchRaw -Token $Token -Body $body
    $statusCode = $raw.Status
    $response = $raw.Body
    if ($statusCode -ne 200) {
        $graphError = Get-JorMemberValue -InputObject (Get-JorMemberValue -InputObject $response -Name 'error') -Name 'message'
        switch ($statusCode) {
            401 { throw 'Microsoft Graph weigerde de aanmelding (401). Meld je opnieuw aan.' }
            429 { throw 'Microsoft Graph vraagt om even te wachten (429). Probeer het zo opnieuw.' }
            default { throw "Microsoft Graph gaf fout $statusCode$(if ($graphError) { ": $graphError" })." }
        }
    }
    $results = @{}
    foreach ($item in @(Get-JorMemberValue -InputObject $response -Name 'responses')) {
        $results[[string]$item.id] = @{ Status = [int]$item.status; Body = Get-JorMemberValue -InputObject $item -Name 'body' }
    }
    $results
}

function Get-JorSkuDisplayName {
    <#
    .SYNOPSIS
        Readable name of a license SKU (skuPartNumber); the part number itself when unknown.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyString()]
        [string]
        $SkuPartNumber
    )

    $names = @{
        SPE_E3 = 'Microsoft 365 E3'; SPE_E5 = 'Microsoft 365 E5'; SPE_F1 = 'Microsoft 365 F3'; SPB = 'Microsoft 365 Business Premium'
        O365_BUSINESS_PREMIUM = 'Microsoft 365 Business Standard'; O365_BUSINESS_ESSENTIALS = 'Microsoft 365 Business Basic'
        O365_BUSINESS = 'Microsoft 365 Apps for business'; OFFICESUBSCRIPTION = 'Microsoft 365 Apps for enterprise'
        ENTERPRISEPACK = 'Office 365 E3'; ENTERPRISEPREMIUM = 'Office 365 E5'; STANDARDPACK = 'Office 365 E1'; DESKLESSPACK = 'Office 365 F3'
        EXCHANGESTANDARD = 'Exchange Online (Plan 1)'; EXCHANGEENTERPRISE = 'Exchange Online (Plan 2)'; EXCHANGEARCHIVE_ADDON = 'Exchange Online Archiving'
        AAD_PREMIUM = 'Microsoft Entra ID P1'; AAD_PREMIUM_P2 = 'Microsoft Entra ID P2'; EMS = 'Enterprise Mobility + Security E3'
        EMSPREMIUM = 'Enterprise Mobility + Security E5'; INTUNE_A = 'Microsoft Intune Plan 1'
        ATP_ENTERPRISE = 'Microsoft Defender for Office 365 (Plan 1)'; THREAT_INTELLIGENCE = 'Microsoft Defender for Office 365 (Plan 2)'
        MCOEV = 'Teams Phone Standard'; POWER_BI_PRO = 'Power BI Pro'; POWER_BI_STANDARD = 'Power BI (gratis)'; FLOW_FREE = 'Power Automate Free'
        PROJECTPROFESSIONAL = 'Project Plan 3'; VISIOCLIENT = 'Visio Plan 2'; Microsoft_365_Copilot = 'Microsoft 365 Copilot'
    }
    if ($SkuPartNumber -and $names.ContainsKey($SkuPartNumber)) { $names[$SkuPartNumber] } else { $SkuPartNumber }
}

function Get-JorSignInErrorInfo {
    <#
    .SYNOPSIS
        Dutch explanation of an Entra ID sign-in error code: title, advice and kind.
    .DESCRIPTION
        Kind is success, interrupt (an expected step such as an MFA prompt; not a problem by
        itself) or failure. Action, when set, names the JorShell action that usually helps.
        Unknown codes return a generic failure with the code and Microsoft's own reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [int]
        $Code,

        [string]
        $FailureReason
    )

    $table = @{
        0       = @('success', 'Gelukt', '', $null)
        50126   = @('failure', 'Verkeerde gebruikersnaam of wachtwoord', 'Typt de gebruiker het juiste wachtwoord? Komen de pogingen van veel verschillende IP-adressen of landen, dan is het mogelijk een wachtwoordaanval.', 'entra.users.password.reset')
        50053   = @('failure', 'Account tijdelijk vergrendeld', 'Smart lockout na te veel foute wachtwoorden, of aanmelden vanaf een verdacht IP-adres. Wacht tot de vergrendeling afloopt of reset het wachtwoord; kijk of de pogingen van de gebruiker zelf komen.', 'entra.users.password.reset')
        50057   = @('failure', 'Account uitgeschakeld', 'Het account is geblokkeerd voor aanmelden. Sta aanmelden toe als dat de bedoeling is.', 'entra.users.signin.set')
        50055   = @('failure', 'Wachtwoord verlopen', 'Reset het wachtwoord, of laat de gebruiker het zelf wijzigen.', 'entra.users.password.reset')
        50144   = @('failure', 'Wachtwoord in on-prem AD verlopen', 'Het wachtwoord moet in Active Directory worden gewijzigd.', $null)
        50056   = @('failure', 'Geen of ongeldig wachtwoord', 'Er staat geen bruikbaar wachtwoord voor dit account. Reset het wachtwoord.', 'entra.users.password.reset')
        50034   = @('failure', 'Gebruiker bestaat niet', 'De gebruikersnaam bestaat niet in deze tenant. Controleer op typefouten of een oude UPN.', $null)
        50020   = @('failure', 'Account hoort niet bij deze tenant', 'Gast of extern account dat hier niet bestaat. Controleer de uitnodiging.', $null)
        90072   = @('failure', 'Gastaccount niet aanwezig', 'Het account van de andere organisatie bestaat niet als gast in deze tenant, of de uitnodiging is niet geaccepteerd.', $null)
        500121  = @('failure', 'MFA mislukt of geweigerd', 'De MFA-melding is geweigerd, verlopen of fout ingevuld. Veel geweigerde meldingen kunnen op MFA-moeheid (een aanval) wijzen: vraag het de gebruiker.', 'entra.users.authmethods.list')
        53003   = @('failure', 'Geblokkeerd door Conditional Access', 'Een Conditional Access-beleid blokkeert deze aanmelding. Kijk welk beleid en waarom (locatie, apparaat, app).', $null)
        53000   = @('failure', 'Apparaat niet compliant', 'Conditional Access vraagt een compliant apparaat. Kijk bij de apparaten van de gebruiker naar de compliancestatus en synchroniseer.', 'intune.devices.action')
        53001   = @('failure', 'Apparaat niet aan het domein gekoppeld', 'Conditional Access vraagt een hybride gekoppeld apparaat.', $null)
        53002   = @('failure', 'App niet goedgekeurd', 'Conditional Access vraagt een goedgekeurde app of app-beveiligingsbeleid.', $null)
        53004   = @('failure', 'MFA-registratie geblokkeerd', 'De gebruiker mag MFA nu niet registreren (bijvoorbeeld door locatie of risico).', $null)
        530032  = @('failure', 'Geblokkeerd door beveiligingsbeleid', 'Security defaults of een tenantbeleid blokkeert deze aanmelding, vaak verouderde authenticatie.', $null)
        50105   = @('failure', 'Niet toegewezen aan de app', 'De app vraagt toewijzing; de gebruiker (of zijn groep) is niet toegewezen.', $null)
        65001   = @('failure', 'Toestemming voor de app ontbreekt', 'De app heeft nog geen toestemming (consent) van een beheerder of de gebruiker.', $null)
        50097   = @('failure', 'Apparaatauthenticatie vereist', 'Het apparaat moet zich aanmelden (geregistreerd of gekoppeld apparaat).', $null)
        50155   = @('failure', 'Apparaatauthenticatie mislukt', 'Het apparaat is verwijderd of uitgeschakeld in Entra ID, of het certificaat klopt niet.', $null)
        7000112 = @('failure', 'App uitgeschakeld', 'De app is in deze tenant uitgeschakeld.', $null)
        50173   = @('failure', 'Oude aanmelding ongeldig', 'Na een wachtwoordwijziging of het intrekken van sessies moet de gebruiker opnieuw aanmelden. Meestal vanzelf opgelost.', $null)
        50133   = @('failure', 'Sessie ongeldig na wachtwoordwijziging', 'Opnieuw aanmelden lost dit op.', $null)
        70044   = @('failure', 'Sessie verlopen', 'Opnieuw aanmelden lost dit op.', $null)
        81010   = @('failure', 'Naadloze SSO mislukt', 'Kerberos-ticket ongeldig of verlopen; meestal valt de aanmelding terug op een wachtwoord.', $null)
        50074   = @('interrupt', 'MFA gevraagd', 'Normale stap: de gebruiker moest MFA doen.', $null)
        50076   = @('interrupt', 'MFA gevraagd', 'Normale stap: MFA was nodig (locatie of beleid).', $null)
        50079   = @('interrupt', 'MFA-registratie gevraagd', 'De gebruiker moest MFA registreren.', $null)
        50072   = @('interrupt', 'MFA-registratie gevraagd', 'De gebruiker moest MFA registreren.', $null)
        50140   = @('interrupt', 'Aangemeld blijven?', 'Normale vraag om aangemeld te blijven.', $null)
        50125   = @('interrupt', 'Wachtwoordreset of registratie', 'Onderbreking voor een wachtwoordreset of registratie.', $null)
        50158   = @('interrupt', 'Externe controle', 'Een externe beveiligingscontrole (bijvoorbeeld een ander MFA-systeem) was nodig.', $null)
        50199   = @('interrupt', 'Bevestiging gevraagd', 'Normale beveiligingsvraag.', $null)
        50089   = @('interrupt', 'Aanmeldstap verlopen', 'De gebruiker deed er te lang over; opnieuw proberen.', $null)
        16000   = @('interrupt', 'Account kiezen', 'De gebruiker moest een account kiezen.', $null)
        16001   = @('interrupt', 'Account kiezen', 'De gebruiker moest een account kiezen.', $null)
        51006   = @('interrupt', 'Opnieuw aanmelden gevraagd', 'Sterkere aanmelding was nodig.', $null)
    }
    if ($table.ContainsKey($Code)) {
        $entry = $table[$Code]
        return [pscustomobject]@{ Code = $Code; Kind = $entry[0]; Title = $entry[1]; Advice = $entry[2]; Action = $entry[3] }
    }
    $reason = if ($FailureReason) { $FailureReason } else { 'Onbekende fout' }
    [pscustomobject]@{ Code = $Code; Kind = 'failure'; Title = "Fout $Code"; Advice = "Microsoft meldt: $reason"; Action = $null }
}

function Get-JorUserDiagnosis {
    <#
    .SYNOPSIS
        Findings about the sign-in health of a user, from the data of Get-JorUserOverview.
    .DESCRIPTION
        Each finding has severity (error, warning, info or ok), title, detail, advice and
        optionally an action (id and parameter values) that usually solves it.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Overview,

        [int]
        $Days = 14,

        [datetime]
        $Now = (Get-Date).ToUniversalTime()
    )

    $user = $Overview.user
    $upn = $user.userPrincipalName
    $findings = [System.Collections.Generic.List[object]]::new()
    $add = {
        param($Severity, $Title, $Detail, $Advice, $ActionId, $Values)
        $action = $null
        if ($ActionId) { $action = [ordered]@{ id = $ActionId; values = $(if ($Values) { $Values } else { [ordered]@{ Users = $upn } }) } }
        $findings.Add([ordered]@{ severity = $Severity; title = $Title; detail = $Detail; advice = $Advice; action = $action })
    }
    $synced = [bool]$user.synced
    $when = {
        param($Iso)
        try { [datetime]::Parse([string]$Iso, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal).ToLocalTime().ToString('d-M-yyyy HH:mm') }
        catch { [string]$Iso }
    }
    $deviceNames = @($Overview.devices | ForEach-Object { $_.deviceName } | Where-Object { $_ })

    if ($user.accountEnabled -eq $false) {
        $advice = if ($synced) { 'Het account komt uit on-prem AD: schakel het daar in.' } else { 'Sta aanmelden weer toe als dat de bedoeling is.' }
        & $add 'error' 'Account is uitgeschakeld' 'Aanmelden is geblokkeerd voor dit account.' $advice $(if ($synced) { $null } else { 'entra.users.signin.set' }) $(if ($synced) { $null } else { [ordered]@{ Users = $upn; Mode = 'Allow' } })
    }

    $risk = $Overview.risk
    if ($risk -and $risk.riskState -in 'atRisk', 'confirmedCompromised' -and $risk.riskLevel -in 'high', 'medium') {
        $severity = if ($risk.riskLevel -eq 'high' -or $risk.riskState -eq 'confirmedCompromised') { 'error' } else { 'warning' }
        $state = if ($risk.riskState -eq 'confirmedCompromised') { 'bevestigd gecompromitteerd' } else { 'risico' }
        & $add $severity "Gebruiker staat op $state ($($risk.riskLevel))" "Entra ID Protection: $($risk.riskDetail)." "Kijk in de aanmeldingen of er onbekende locaties tussen staan. Is het account gehackt, zet het dan veilig: wachtwoord, sessies, MFA, doorsturen en inboxregels in `u{00E9}`u{00E9}n keer." 'workflow.compromised' ([ordered]@{ User = $upn })
    }

    $sections = $Overview.sections
    if ($sections.authMethods.available) {
        $strong = @($Overview.authMethods | Where-Object { $_.type -ne 'password' })
        if ($strong.Count -eq 0 -and $user.userType -ne 'Guest') {
            & $add 'warning' 'Geen MFA-methode geregistreerd' 'Alleen een wachtwoord: bij een MFA-vraag kan de gebruiker niet verder, en het account is kwetsbaar.' 'Laat de gebruiker MFA registreren via https://aka.ms/mysecurityinfo, eventueel met een Temporary Access Pass.' $null $null
        }
    }
    if ($sections.licenses.available -and @($Overview.licenses).Count -eq 0 -and $user.userType -ne 'Guest' -and $user.accountEnabled) {
        & $add 'info' 'Geen licentie' 'Zonder licentie heeft de gebruiker geen mailbox, Teams of Office.' 'Wijs een licentie toe als de gebruiker die nodig heeft.' 'entra.users.licenses.set' $null
    }

    if (-not $sections.signIns.available) {
        & $add 'info' 'Aanmeldingen niet beschikbaar' $sections.signIns.message 'Aanmeldlogboeken vragen Entra ID P1 of P2 en het recht AuditLog.Read.All.' $null $null
    }
    else {
        $signIns = @($Overview.signIns)
        $failures = @($signIns | Where-Object { $_.status -eq 'failure' })
        $successes = @($signIns | Where-Object { $_.status -eq 'success' })
        foreach ($group in ($failures | Group-Object { $_.errorCode } | Sort-Object Count -Descending)) {
            $first = $group.Group[0]
            $info = Get-JorSignInErrorInfo -Code ([int]$group.Name) -FailureReason $first.failureReason
            $countries = @($group.Group | ForEach-Object { $_.country } | Where-Object { $_ } | Sort-Object -Unique)
            $ips = @($group.Group | ForEach-Object { $_.ipAddress } | Where-Object { $_ } | Sort-Object -Unique)
            $detail = "$($group.Count)x in de laatste $Days dagen, laatst op $(& $when $first.time). Vanaf $($ips.Count) IP-adres(sen)$(if ($countries) { " in $($countries -join ', ')" })."
            $severity = if ($group.Name -in '50053', '50057', '50055', '53003', '53000', '50144', '50056') { 'error' } else { 'warning' }
            $advice = $info.Advice
            if ($group.Name -eq '53003') {
                $policies = @($group.Group | ForEach-Object { $_.blockedBy } | Where-Object { $_ } | Sort-Object -Unique)
                if ($policies) { $detail += " Beleid: $($policies -join ', ')." }
            }
            if ($group.Name -in '50126', '50053' -and ($ips.Count -ge 5 -or $countries.Count -ge 3)) {
                $severity = 'error'
                $advice = 'Veel verschillende IP-adressen of landen: dit lijkt op een wachtwoordaanval. Controleer of MFA aan staat, overweeg een nieuw wachtwoord en het intrekken van sessies.'
            }
            if ($synced -and $group.Name -in '50126', '50055', '50053') {
                $advice += ' Het wachtwoord van dit account komt uit on-prem AD.'
            }
            if ($group.Name -eq '500121' -and $group.Count -ge 5) {
                $severity = 'error'
                $advice = "$($group.Count) mislukte MFA-pogingen: vraag de gebruiker of hij die meldingen zelf kreeg. Zo niet, dan kent iemand het wachtwoord: reset het."
            }
            $actionId = if ($synced -and $info.Action -eq 'entra.users.password.reset') { $null } else { $info.Action }
            $values = if ($actionId -eq 'entra.users.signin.set') { [ordered]@{ Users = $upn; Mode = 'Allow' } } else { $null }
            if ($actionId -eq 'intune.devices.action') {
                # The device action takes device names, not the user.
                if ($deviceNames.Count -gt 0) { $values = [ordered]@{ Devices = ($deviceNames -join "`n"); Action = 'Sync' } } else { $actionId = $null }
            }
            & $add $severity $info.Title $detail $advice $actionId $values
        }

        $legacy = @($signIns | Where-Object { $_.legacy })
        if ($legacy.Count -gt 0) {
            $clients = @($legacy | ForEach-Object { $_.client } | Sort-Object -Unique)
            & $add 'warning' 'Verouderde aanmeldprotocollen' "$($legacy.Count) aanmelding(en) via $($clients -join ', ')." 'Deze protocollen ondersteunen geen MFA. Zet de app of het apparaat over naar moderne authenticatie; blokkeer verouderde authenticatie met Conditional Access.' $null $null
        }

        if ($failures.Count -eq 0) {
            if ($signIns.Count -eq 0) {
                & $add 'info' "Geen interactieve aanmeldingen in de laatste $Days dagen" 'De gebruiker heeft zich niet interactief aangemeld, of het account wordt niet gebruikt.' '' $null $null
            }
            else {
                & $add 'ok' 'Geen mislukte aanmeldingen' "$($successes.Count) gelukte aanmelding(en) in de laatste $Days dagen." '' $null $null
            }
        }
    }

    $last = $user.lastSuccessfulSignIn
    if (-not $last) { $last = $user.lastSignIn }
    if ($user.accountEnabled -and $last) {
        $age = ($Now - ([datetime]::Parse($last, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal))).TotalDays
        if ($age -gt 90) {
            & $add 'info' 'Lang niet aangemeld' "Laatste aanmelding $([math]::Floor($age)) dagen geleden." 'Is het account nog nodig? Overweeg offboarding.' $null $null
        }
    }

    $order = @{ error = 0; warning = 1; info = 2; ok = 3 }
    @($findings | Sort-Object -Property @{ Expression = { $order[$_.severity] } } -Stable)
}

function Invoke-JorDirectoryBatchRaw {
    <#
    .SYNOPSIS
        The HTTP call of Invoke-JorDirectoryBatch: returns Status and Body. Kept separate so tests can mock the transport.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Token,

        [Parameter(Mandatory)]
        [string]
        $Body
    )

    $statusCode = 0
    try {
        $response = Invoke-RestMethod -Method Post -Uri 'https://graph.microsoft.com/v1.0/$batch' -Headers @{ Authorization = "Bearer $Token" } `
            -Body $Body -ContentType 'application/json' -TimeoutSec 60 -SkipHttpErrorCheck -StatusCodeVariable statusCode
    }
    catch {
        throw "Microsoft Graph is niet bereikbaar: $($_.Exception.Message)"
    }
    [pscustomobject]@{ Status = [int]$statusCode; Body = $response }
}
