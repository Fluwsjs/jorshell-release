<#
.SYNOPSIS
    Assessment collector Exchange: external forwarding, mailbox auditing, SPF/DKIM/DMARC per
    domain and shared mailboxes that allow sign-in.
.NOTES
    SPF and DMARC are read from public DNS with the resolver of this computer (Resolve-DnsName);
    the other checks use Exchange Online (read-only cmdlets) and Microsoft Graph.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'Used by the helpers of _shared.ps1; the Exchange cmdlets use the connection of this context.')]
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

function Get-ExoMailboxData {
    <#
    .SYNOPSIS
        All mailboxes with the properties the checks need. Read once.
    #>
    [CmdletBinding()]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'exo-mailboxes' -ScriptBlock {
        Get-EXOMailbox -ResultSize Unlimited -Properties ForwardingSmtpAddress, ForwardingAddress, DeliverToMailboxAndForward, AuditEnabled, ExternalDirectoryObjectId -ErrorAction Stop
    }
}

function Get-ExoAcceptedDomain {
    <#
    .SYNOPSIS
        Accepted domains of Exchange Online (lower case). Read once.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'exo-domains' -ScriptBlock {
        Get-AcceptedDomain -ErrorAction Stop | ForEach-Object { ([string]$_.DomainName).ToLowerInvariant() }
    }
}

function Get-MailDomain {
    <#
    .SYNOPSIS
        Verified domains that handle email, without the onmicrosoft.com domains. Read once.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'mail-domains' -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Uri 'domains?$select=id,isVerified,supportedServices' -All |
            Where-Object { $_.isVerified -and @($_.supportedServices) -contains 'Email' -and [string]$_.id -notlike '*.onmicrosoft.com' } |
            ForEach-Object { ([string]$_.id).ToLowerInvariant() } | Sort-Object
    }
}

function Get-DnsText {
    <#
    .SYNOPSIS
        TXT records of a name; empty when the name does not exist.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Name
    )

    if (-not (Get-Command -Name 'Resolve-DnsName' -ErrorAction SilentlyContinue)) {
        throw 'Resolve-DnsName is niet beschikbaar op deze computer (alleen Windows).'
    }
    try {
        @(Resolve-DnsName -Name $Name -Type TXT -DnsOnly -ErrorAction Stop | Where-Object { $_.Type -eq 'TXT' } | ForEach-Object { ($_.Strings -join '') })
    }
    catch {
        if ($_.Exception.Message -match 'does not exist|bestaat niet|No records|DNS_ERROR_RCODE_NAME_ERROR|9003|9501') { return @() }
        throw "DNS-opvraging van $Name mislukt: $($_.Exception.Message)"
    }
}

function Test-ExternalAddress {
    <#
    .SYNOPSIS
        Whether an address (smtp:user@domain) is outside the accepted domains.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        $Address
    )

    $text = ([string]$Address) -replace '^smtp:', ''
    if ($text -notmatch '@(.+)$') { return $false }
    $domain = $Matches[1].ToLowerInvariant()
    $domain -notin @(Get-ExoAcceptedDomain)
}

Invoke-JorCheck -Assessment $Assessment -Id 'EXO-01' -Title 'Mailboxen die extern doorsturen' -Severity High -Service Exchange `
    -Recommendation 'Controleer iedere externe doorsturing met de eigenaar en verwijder wat niet zakelijk nodig is. Externe doorsturing is een bekend kanaal voor datalekken na accountovername.' `
    -Reference 'https://learn.microsoft.com/defender-office-365/outbound-spam-protection-about' -ScriptBlock {
    $forwarding = @(Get-ExoMailboxData | Where-Object { $_.ForwardingSmtpAddress -and (Test-ExternalAddress $_.ForwardingSmtpAddress) } | Sort-Object DisplayName)
    @{
        Status          = if ($forwarding.Count -gt 0) { 'Fail' } else { 'Pass' }
        Detail          = '{0} mailbox(en) sturen door naar een extern adres (doorsturen ingesteld op de mailbox; postvakregels van gebruikers zijn niet meegeteld).' -f $forwarding.Count
        AffectedObjects = @($forwarding | ForEach-Object { '{0} ({1}) -> {2}{3}' -f $_.DisplayName, $_.PrimarySmtpAddress, (([string]$_.ForwardingSmtpAddress) -replace '^smtp:', ''), $(if ($_.DeliverToMailboxAndForward) { ', houdt ook een kopie' } else { '' }) })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'EXO-02' -Title 'Transportregels die extern doorsturen' -Severity High -Service Exchange `
    -Recommendation 'Controleer transportregels die berichten naar externe adressen omleiden of kopiëren; verwijder ze of beperk ze tot wat aantoonbaar nodig is.' `
    -Reference 'https://learn.microsoft.com/exchange/security-and-compliance/mail-flow-rules/mail-flow-rules' -ScriptBlock {
    $rules = @(Get-TransportRule -ResultSize Unlimited -ErrorAction Stop)
    $found = [System.Collections.Generic.List[string]]::new()
    foreach ($rule in $rules) {
        $targets = @(@($rule.RedirectMessageTo) + @($rule.BlindCopyTo) + @($rule.CopyTo) + @($rule.AddToRecipients) | Where-Object { $_ -and (Test-ExternalAddress $_) })
        if ($targets.Count -gt 0) {
            $found.Add(('{0} [{1}]: {2}' -f $rule.Name, $rule.State, ($targets -join ', ')))
        }
    }
    @{
        Status          = if ($found.Count -gt 0) { 'Fail' } else { 'Pass' }
        Detail          = '{0} van de {1} transportregel(s) sturen berichten naar een extern adres.' -f $found.Count, $rules.Count
        AffectedObjects = $found.ToArray()
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'EXO-03' -Title 'Automatisch extern doorsturen (uitgaand spambeleid)' -Severity Medium -Service Exchange `
    -Recommendation 'Zet automatisch doorsturen in het uitgaande spambeleid op "Uit" en sta het alleen toe voor wie het nodig heeft, met een apart beleid.' `
    -Reference 'https://learn.microsoft.com/defender-office-365/outbound-spam-protection-about' -ScriptBlock {
    $policies = @(Get-HostedOutboundSpamFilterPolicy -ErrorAction Stop)
    $open = @($policies | Where-Object { [string]$_.AutoForwardingMode -eq 'On' })
    @{
        Status          = if ($open.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = if ($open.Count -gt 0) { "$($open.Count) uitgaand spambeleid staat automatisch extern doorsturen toe." } else { 'Automatisch extern doorsturen is uit of staat op de standaard (Automatisch = uit).' }
        AffectedObjects = @($policies | ForEach-Object { '{0}: {1}' -f $_.Name, $_.AutoForwardingMode })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'EXO-04' -Title 'Mailboxauditing' -Severity Medium -Service Exchange `
    -Recommendation 'Zet mailboxauditing aan op organisatieniveau (Set-OrganizationConfig -AuditDisabled $false) en op iedere mailbox; nodig om misbruik na een overname te onderzoeken.' `
    -Reference 'https://learn.microsoft.com/purview/audit-mailboxes' -ScriptBlock {
    $organization = Get-OrganizationConfig -ErrorAction Stop
    $off = @(Get-ExoMailboxData | Where-Object { $_.AuditEnabled -eq $false } | Sort-Object DisplayName)
    if ($organization.AuditDisabled) {
        @{ Status = 'Fail'; Detail = 'Mailboxauditing staat uit voor de hele organisatie.' }
    }
    else {
        @{
            Status          = if ($off.Count -gt 0) { 'Warning' } else { 'Pass' }
            Detail          = 'Mailboxauditing staat aan voor de organisatie; {0} mailbox(en) hebben auditing uit.' -f $off.Count
            AffectedObjects = @($off | ForEach-Object { '{0} ({1})' -f $_.DisplayName, $_.PrimarySmtpAddress })
        }
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'EXO-05' -Title 'SPF per domein' -Severity High `
    -Recommendation 'Publiceer per maildomein één SPF-record dat eindigt op -all (of ~all), met include:spf.protection.outlook.com en alleen de diensten die namens het domein mailen.' `
    -Reference 'https://learn.microsoft.com/defender-office-365/email-authentication-spf-configure' -ScriptBlock {
    $domains = @(Get-MailDomain)
    if ($domains.Count -eq 0) { return @{ Status = 'NotApplicable'; Detail = 'Geen eigen geverifieerde maildomeinen (alleen onmicrosoft.com).' } }
    $lines = [System.Collections.Generic.List[string]]::new()
    $fail = 0
    $warn = 0
    foreach ($domain in $domains) {
        $spf = @(Get-DnsText -Name $domain | Where-Object { $_ -match '^v=spf1\b' })
        if ($spf.Count -eq 0) { $fail++; $lines.Add("${domain}: geen SPF-record") }
        elseif ($spf.Count -gt 1) { $fail++; $lines.Add("${domain}: $($spf.Count) SPF-records (ongeldig)") }
        elseif ($spf[0] -match '[+?]all\b' -or $spf[0] -notmatch '[-~]all\b') { $warn++; $lines.Add("${domain}: zwak, $($spf[0])") }
        else { $lines.Add("${domain}: in orde, $($spf[0])") }
    }
    @{
        Status          = if ($fail -gt 0) { 'Fail' } elseif ($warn -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} maildomein(en): {1} zonder geldig SPF, {2} met een zwak SPF.' -f $domains.Count, $fail, $warn
        AffectedObjects = $lines.ToArray()
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'EXO-06' -Title 'DKIM per domein' -Severity Medium -Service Exchange `
    -Recommendation 'Publiceer de twee CNAME-records (selector1 en selector2) en zet DKIM-ondertekening aan per maildomein in Microsoft Defender.' `
    -Reference 'https://learn.microsoft.com/defender-office-365/email-authentication-dkim-configure' -ScriptBlock {
    $domains = @(Get-MailDomain)
    if ($domains.Count -eq 0) { return @{ Status = 'NotApplicable'; Detail = 'Geen eigen geverifieerde maildomeinen (alleen onmicrosoft.com).' } }
    $configs = @{}
    foreach ($config in @(Get-DkimSigningConfig -ErrorAction Stop)) { $configs[([string]$config.Domain).ToLowerInvariant()] = $config }
    $off = @($domains | Where-Object { -not ($configs[$_] -and $configs[$_].Enabled) })
    @{
        Status          = if ($off.Count -gt 0) { 'Fail' } else { 'Pass' }
        Detail          = '{0} van de {1} maildomein(en) ondertekenen niet met DKIM.' -f $off.Count, $domains.Count
        AffectedObjects = @($domains | ForEach-Object { '{0}: {1}' -f $_, $(if ($configs[$_] -and $configs[$_].Enabled) { 'aan' } else { 'uit' }) })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'EXO-07' -Title 'DMARC per domein' -Severity Medium `
    -Recommendation 'Publiceer per maildomein een DMARC-record (_dmarc) met rapportage (rua) en werk na controle van de rapporten toe naar p=quarantine of p=reject.' `
    -Reference 'https://learn.microsoft.com/defender-office-365/email-authentication-dmarc-configure' -ScriptBlock {
    $domains = @(Get-MailDomain)
    if ($domains.Count -eq 0) { return @{ Status = 'NotApplicable'; Detail = 'Geen eigen geverifieerde maildomeinen (alleen onmicrosoft.com).' } }
    $lines = [System.Collections.Generic.List[string]]::new()
    $fail = 0
    $warn = 0
    foreach ($domain in $domains) {
        $record = @(Get-DnsText -Name "_dmarc.$domain" | Where-Object { $_ -match '^v=DMARC1\b' }) | Select-Object -First 1
        if (-not $record) { $fail++; $lines.Add("${domain}: geen DMARC-record") }
        elseif ($record -match '\bp=none\b') { $warn++; $lines.Add("${domain}: alleen monitoren, $record") }
        else { $lines.Add("${domain}: in orde, $record") }
    }
    @{
        Status          = if ($fail -gt 0) { 'Fail' } elseif ($warn -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} maildomein(en): {1} zonder DMARC, {2} met p=none.' -f $domains.Count, $fail, $warn
        AffectedObjects = $lines.ToArray()
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'EXO-08' -Title 'Gedeelde mailboxen waarmee je kunt aanmelden' -Severity Medium -Service Exchange `
    -Recommendation 'Blokkeer aanmelden voor het account van iedere gedeelde mailbox; gebruikers openen de mailbox met hun eigen account en rechten.' `
    -Reference 'https://learn.microsoft.com/microsoft-365/admin/email/about-shared-mailboxes' -ScriptBlock {
    $users = @{}
    foreach ($user in @((Get-AssessmentUser).Users)) { $users[[string]$user.id] = $user }
    $shared = @(Get-ExoMailboxData | Where-Object { $_.RecipientTypeDetails -eq 'SharedMailbox' })
    $open = @($shared | Where-Object { $user = $users[[string]$_.ExternalDirectoryObjectId]; $user -and $user.accountEnabled } | Sort-Object DisplayName)
    @{
        Status          = if ($open.Count -gt 0) { 'Fail' } else { 'Pass' }
        Detail          = '{0} van de {1} gedeelde mailbox(en) hebben een account waarmee aangemeld kan worden.' -f $open.Count, $shared.Count
        AffectedObjects = @($open | ForEach-Object { '{0} ({1})' -f $_.DisplayName, $_.PrimarySmtpAddress })
    }
}
