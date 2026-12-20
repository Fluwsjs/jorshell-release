<#
.SYNOPSIS
    Looks up the registration of a domain (RDAP, or WHOIS for .eu, .be, .de and .io) or of an IP address (RDAP).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Name
)

# The servers per TLD and address block, from the IANA bootstrap (build/Update-JorRdapBootstrap.ps1).
$bootstrap = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'rdap.json') -Raw | ConvertFrom-Json -AsHashtable
$rdapAccept = 'application/rdap+json, application/json'

function ConvertTo-DateText($Value) {
    if ($null -eq $Value -or "$Value" -eq '') { return $null }
    $date = if ($Value -is [datetime]) { $Value.ToUniversalTime() } else { ([datetimeoffset]::Parse([string]$Value, [cultureinfo]::InvariantCulture)).UtcDateTime }
    $date.ToString('yyyy-MM-dd')
}

function Get-RdapEvent($Answer, [string]$Action) {
    $found = @($Answer['events'] | Where-Object { $_ -and $_['eventAction'] -eq $Action }) | Select-Object -First 1
    if ($found) { ConvertTo-DateText $found['eventDate'] } else { $null }
}

function Get-VcardName($Entity) {
    # vcardArray: ["vcard", [["fn", {}, "text", "Name"], ["kind", {}, "text", "org"], ...]]
    $properties = if ($Entity['vcardArray'] -and @($Entity['vcardArray']).Count -gt 1) { @($Entity['vcardArray'][1]) } else { @() }
    $fn = @($properties | Where-Object { $_[0] -eq 'fn' }) | Select-Object -First 1
    $kind = @($properties | Where-Object { $_[0] -eq 'kind' }) | Select-Object -First 1
    @{ Name = if ($fn) { [string]$fn[3] } else { $null }; Kind = if ($kind) { [string]$kind[3] } else { $null } }
}

function Test-InPrefix([System.Net.IPAddress]$Address, [string]$Prefix) {
    $network, $length = $Prefix.Split('/')
    $netBytes = [System.Net.IPAddress]::Parse($network).GetAddressBytes()
    $bytes = $Address.GetAddressBytes()
    if ($netBytes.Length -ne $bytes.Length) { return $false }
    $bits = [int]$length
    for ($i = 0; $i -lt $bytes.Length -and $bits -gt 0; $i++) {
        $mask = if ($bits -ge 8) { 0xFF } else { (0xFF -shl (8 - $bits)) -band 0xFF }
        if (($bytes[$i] -band $mask) -ne ($netBytes[$i] -band $mask)) { return $false }
        $bits -= 8
    }
    $true
}

function Get-HttpProblem($Answer) {
    if ($Answer.error) { return $Answer.error }
    if ($Answer.status -eq 429) { return 'Het register geeft aan dat er te vaak is gevraagd (HTTP 429). Probeer het over een paar minuten opnieuw.' }
    "Het register gaf HTTP $($Answer.status)."
}

function Write-DomainCheck([string]$Domain, [hashtable]$Facts, [string]$Source, $Evidence, [int]$DurationMs) {
    $since = if ($Facts.created) { " sinds $($Facts.created)" } else { '' }
    $registrar = if ($Facts.registrar) { ", registrar $($Facts.registrar)" } else { '; het register publiceert de registrar niet' }
    New-JorCheckResult -Check 'rdap.domain' -Target $Domain -Status Info -Evidence $Evidence -DurationMs $DurationMs `
        -Summary "$Domain is geregistreerd$since$registrar (bron: $Source)."

    if ($Facts.expires) {
        $days = [int][math]::Floor(([datetime]::ParseExact($Facts.expires, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture) - [datetime]::UtcNow.Date).TotalDays)
        $status, $summary = if ($days -lt 0) { 'Fail', "Het domein is verlopen op $($Facts.expires). Verleng het direct bij de registrar." }
        elseif ($days -le 30) { 'Warning', "Het domein verloopt over $days dagen ($($Facts.expires)). Controleer of automatisch verlengen aanstaat." }
        else { 'Pass', "Het domein verloopt op $($Facts.expires) (over $days dagen)." }
        New-JorCheckResult -Check 'rdap.expiry' -Target $Domain -Status $status -Summary $summary -Evidence ([ordered]@{ expires = $Facts.expires; daysLeft = $days })
    }
    else {
        New-JorCheckResult -Check 'rdap.expiry' -Target $Domain -Status Info `
            -Summary 'Dit register publiceert geen verloopdatum (zo gaat dat bij onder meer .nl, .eu, .be en .de). De registrar weet wanneer het domein wordt verlengd.'
    }

    $statuses = @($Facts.status | Where-Object { $_ })
    if ($statuses.Count -gt 0) {
        # Statuses that stop the domain from working, or that come before deletion (RFC 8056, ICANN EPP codes).
        $bad = @($statuses | Where-Object { $_ -match 'hold|redemption|pending ?delete|inactive|quarantine' })
        $status, $summary = if ($bad.Count -gt 0) { 'Warning', "Let op, status: $($bad -join ', '). Het domein werkt dan mogelijk niet of wordt opgeheven; neem contact op met de registrar." }
        else { 'Info', "Status: $($statuses -join ', ')." }
        New-JorCheckResult -Check 'rdap.status' -Target $Domain -Status $status -Summary $summary -Evidence ([ordered]@{ status = $statuses })
    }

    $servers = @($Facts.nameservers | Where-Object { $_ })
    if ($servers.Count -gt 0) {
        New-JorCheckResult -Check 'rdap.nameservers' -Target $Domain -Status Info -Summary "Name servers: $($servers -join ', ')." -Evidence ([ordered]@{ nameservers = $servers })
    }
    else {
        New-JorCheckResult -Check 'rdap.nameservers' -Target $Domain -Status Info -Summary 'Het register noemt geen name servers.'
    }

    if ($null -ne $Facts.dnssec) {
        $status, $summary = if ($Facts.dnssec) { 'Pass', 'Het domein is ondertekend met DNSSEC.' } else { 'Info', 'Het domein is niet ondertekend met DNSSEC.' }
        New-JorCheckResult -Check 'rdap.dnssec' -Target $Domain -Status $status -Summary $summary
    }
}

function ConvertFrom-Whois([string]$Text) {
    # The formats of the registries differ: "Key: value" lines, or a "Key:" line with indented lines below it.
    $facts = @{ registrar = $null; created = $null; expires = $null; status = [System.Collections.Generic.List[string]]::new(); nameservers = [System.Collections.Generic.List[string]]::new(); dnssec = $null; available = $false }
    $section = $null
    foreach ($raw in ($Text -split "`r?`n")) {
        if ($raw -match '^\s*[%#>]' -or -not $raw.Trim()) { continue }
        $indented = $raw -match '^\s'
        $line = $raw.Trim()
        if ($line -match '^(Domain not found|NOT FOUND|No match)') { $facts.available = $true; continue }
        if (-not $indented) {
            $section = $null
            if ($line -match '^([^:]+):\s*$') { $section = $Matches[1].Trim().ToLowerInvariant(); continue }
            if ($line -notmatch '^([^:]+):\s*(.+)$') { continue }
            $key = $Matches[1].Trim().ToLowerInvariant()
            $value = $Matches[2].Trim()
            switch -Regex ($key) {
                '^(status|domain status)$' {
                    if ($value -match '^(AVAILABLE|free)$') { $facts.available = $true }
                    elseif ($value -ne 'NOT AVAILABLE') { $facts.status.Add(($value -split '\s+')[0]) }
                }
                '^registrar$' { $facts.registrar = $value }
                '^(creation date|registered)$' { $facts.created = $value }
                '^registry expiry date$' { $facts.expires = $value }
                '^(name server|nserver)$' { $facts.nameservers.Add(($value -split '\s+')[0].ToLowerInvariant()) }
                '^dnssec$' { $facts.dnssec = $value -match '^signed' }
                '^dnskey$' { $facts.dnssec = $true }
            }
        }
        elseif ($section) {
            if ($section -eq 'registrar' -and $line -match '^Name:\s*(.+)$') { $facts.registrar = $Matches[1].Trim() }
            elseif ($section -in 'name servers', 'nameservers') { $facts.nameservers.Add(($line -split '\s+')[0].ToLowerInvariant()) }
            elseif ($section -eq 'flags') { $facts.status.Add($line) }
            elseif ($section -eq 'keys') { $facts.dnssec = $true }
        }
    }
    foreach ($field in 'created', 'expires') {
        if ($facts[$field]) {
            $parsed = [datetime]::MinValue
            $text = $facts[$field] -replace '^\w{3} (\w{3} \d{1,2} \d{4})$', '$1'
            $facts[$field] = if ([datetime]::TryParse($text, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$parsed)) { $parsed.ToString('yyyy-MM-dd') } else { $null }
        }
    }
    $facts.nameservers = @($facts.nameservers | Select-Object -Unique)
    $facts.status = @($facts.status | Select-Object -Unique)
    $facts
}

$address = $null
if ([System.Net.IPAddress]::TryParse($Name, [ref]$address)) {
    $map = if ($address.AddressFamily -eq 'InterNetwork') { $bootstrap['ipv4'] } else { $bootstrap['ipv6'] }
    # Special-purpose ranges (RFC 6890) sit inside blocks of the bootstrap (192.168.0.0/16 in ARIN's 192.0.0.0/8): no register has them.
    $special = @('0.0.0.0/8', '10.0.0.0/8', '100.64.0.0/10', '127.0.0.0/8', '169.254.0.0/16', '172.16.0.0/12', '192.0.0.0/24', '192.0.2.0/24',
        '192.168.0.0/16', '198.18.0.0/15', '198.51.100.0/24', '203.0.113.0/24', '224.0.0.0/3', '::/128', '::1/128', 'fc00::/7', 'fe80::/10', '2001:db8::/32', 'ff00::/8')
    $best = $null
    if (-not @($special | Where-Object { Test-InPrefix $address $_ })) {
        foreach ($prefix in $map.Keys) {
            if ((Test-InPrefix $address $prefix) -and (-not $best -or [int]$prefix.Split('/')[1] -gt [int]$best.Split('/')[1])) { $best = $prefix }
        }
    }
    if (-not $best) {
        New-JorCheckResult -Check 'rdap.ip' -Target $address.ToString() -Status Info `
            -Summary "$address staat in geen register: het is een privé-, gereserveerd of documentatieadres (RFC 6890), of nog niet uitgegeven."
        return
    }
    $url = "$($map[$best])ip/$address"
    Write-JorLog -Message "RDAP: $url"
    $answer = Get-JorHttpText -JorContext $JorContext -Url $url -Accept $rdapAccept
    if ($answer.status -ne 200) {
        New-JorCheckResult -Check 'rdap.ip' -Target $address.ToString() -Status Error -Summary (Get-HttpProblem $answer) -Evidence ([ordered]@{ url = $answer.url; status = $answer.status }) -DurationMs $answer.durationMs
        return
    }
    $data = $answer.body | ConvertFrom-Json -AsHashtable
    $organisation = @($data['entities'] | Where-Object { $_ -and @($_['roles']) -contains 'registrant' } | ForEach-Object { Get-VcardName $_ } | Where-Object { $_.Kind -eq 'org' -and $_.Name }) | Select-Object -First 1
    $evidence = [ordered]@{
        network      = $data['name']
        handle       = $data['handle']
        range        = "$($data['startAddress']) - $($data['endAddress'])"
        type         = $data['type']
        country      = $data['country']
        organisation = if ($organisation) { $organisation.Name } else { $null }
        registered   = Get-RdapEvent $data 'registration'
        lastChanged  = Get-RdapEvent $data 'last changed'
        source       = $answer.url
    }
    $who = if ($evidence.organisation) { " van $($evidence.organisation)" } else { '' }
    $country = if ($evidence.country) { ", land $($evidence.country)" } else { '' }
    New-JorCheckResult -Check 'rdap.ip' -Target $address.ToString() -Status Info -Evidence $evidence -DurationMs $answer.durationMs `
        -Summary "$address hoort bij netwerk $($evidence.network) ($($evidence.range))$who$country, bron $(([uri]$answer.url).Host)."
    return
}

$domain = ([System.Globalization.IdnMapping]::new().GetAscii($Name.TrimEnd('.'))).ToLowerInvariant()
$labels = $domain.Split('.')
if ($labels.Count -lt 2) { throw "Vul een domein in, zoals contoso.nl, niet alleen '$Name'." }
$tld = $labels[-1]

if ($bootstrap['whois'].Contains($tld)) {
    # These registries have no RDAP; they have no second level under the TLD either, so the last two labels are the domain.
    $registered = "$($labels[-2]).$tld"
    $server = $bootstrap['whois'][$tld]
    Write-JorLog -Message "WHOIS: $registered bij $server"
    $answer = Invoke-JorWhois -JorContext $JorContext -Server $server -Query $registered
    if ($answer.error) {
        New-JorCheckResult -Check 'rdap.domain' -Target $registered -Status Error -Summary $answer.error -DurationMs $answer.durationMs
        return
    }
    $facts = ConvertFrom-Whois $answer.text
    if ($facts.available) {
        New-JorCheckResult -Check 'rdap.domain' -Target $registered -Status Info -DurationMs $answer.durationMs -Summary "$registered is niet geregistreerd volgens $server."
        return
    }
    # Only the parsed fields: the raw text can hold contact details of the holder.
    $evidence = [ordered]@{ source = $server; registrar = $facts.registrar; created = $facts.created; expires = $facts.expires; status = $facts.status; nameservers = $facts.nameservers }
    Write-DomainCheck $registered $facts $server $evidence $answer.durationMs
    return
}

if (-not $bootstrap['domains'].Contains($tld)) {
    New-JorCheckResult -Check 'rdap.domain' -Target $domain -Status Error -Summary "Voor .$tld is geen RDAP-server bekend bij IANA, en JorShell kent geen WHOIS-server voor dit TLD."
    return
}
$base = $bootstrap['domains'][$tld]
# From the full name towards the TLD: www.contoso.nl is not registered, contoso.nl is; contoso.co.uk stays whole.
for ($skip = 0; $labels.Count - $skip -ge 2; $skip++) {
    $candidate = $labels[$skip..($labels.Count - 1)] -join '.'
    $url = "${base}domain/$candidate"
    Write-JorLog -Message "RDAP: $url"
    $answer = Get-JorHttpText -JorContext $JorContext -Url $url -Accept $rdapAccept
    if ($answer.status -eq 404) { continue }
    if ($answer.status -ne 200) {
        New-JorCheckResult -Check 'rdap.domain' -Target $candidate -Status Error -Summary (Get-HttpProblem $answer) -Evidence ([ordered]@{ url = $answer.url; status = $answer.status }) -DurationMs $answer.durationMs
        return
    }
    $data = $answer.body | ConvertFrom-Json -AsHashtable
    $registrar = @($data['entities'] | Where-Object { $_ -and @($_['roles']) -contains 'registrar' } | ForEach-Object { (Get-VcardName $_).Name } | Where-Object { $_ }) | Select-Object -First 1
    $facts = @{
        registrar   = $registrar
        created     = Get-RdapEvent $data 'registration'
        expires     = Get-RdapEvent $data 'expiration'
        status      = @($data['status'])
        nameservers = @($data['nameservers'] | Where-Object { $_ } | ForEach-Object { ([string]$_['ldhName']).ToLowerInvariant() })
        dnssec      = if ($data['secureDNS'] -is [System.Collections.IDictionary] -and $data['secureDNS'].Contains('delegationSigned')) { [bool]$data['secureDNS']['delegationSigned'] } else { $null }
    }
    $evidence = [ordered]@{ source = $answer.url; registrar = $facts.registrar; created = $facts.created; expires = $facts.expires; lastChanged = Get-RdapEvent $data 'last changed'; status = $facts.status; nameservers = $facts.nameservers; dnssec = $facts.dnssec }
    $found = if ($data['ldhName']) { ([string]$data['ldhName']).ToLowerInvariant() } else { $candidate }
    Write-DomainCheck $found $facts ([uri]$answer.url).Host $evidence $answer.durationMs
    return
}
New-JorCheckResult -Check 'rdap.domain' -Target $domain -Status Info -Summary "$domain is niet geregistreerd volgens het register ($(([uri]$base).Host))."
