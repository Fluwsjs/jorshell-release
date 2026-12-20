<#
.SYNOPSIS
    Checks whether the IPv4 address of a mail server is on known DNS blocklists (DNSBL).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Target,

    [bool]
    $IncludeRestricted = $false
)

# The zones must also be in network.destinations of action.json (a test checks that).
# Restricted: free only under conditions (Spamhaus: small and non-commercial, not via public
# resolvers; Barracuda: a registered DNS server), so only when the user turns them on.
$lists = @(
    @{ Id = 'spamcop'; Zone = 'bl.spamcop.net'; Name = 'SpamCop' }
    @{ Id = 'psbl'; Zone = 'psbl.surriel.com'; Name = 'PSBL' }
    @{ Id = 'mailspike'; Zone = 'bl.mailspike.net'; Name = 'Mailspike' }
    @{ Id = 'uceprotect1'; Zone = 'dnsbl-1.uceprotect.net'; Name = 'UCEPROTECT niveau 1' }
    @{ Id = 'dronebl'; Zone = 'dnsbl.dronebl.org'; Name = 'DroneBL' }
    @{ Id = '0spam'; Zone = 'bl.0spam.org'; Name = '0spam' }
    @{ Id = 's5h'; Zone = 'all.s5h.net'; Name = 's5h.net' }
    @{ Id = 'gbudb'; Zone = 'truncate.gbudb.net'; Name = 'GBUdb Truncate' }
    @{ Id = 'blocklistde'; Zone = 'bl.blocklist.de'; Name = 'blocklist.de' }
    @{ Id = 'spamhaus'; Zone = 'zen.spamhaus.org'; Name = 'Spamhaus ZEN'; Restricted = $true }
    @{ Id = 'barracuda'; Zone = 'b.barracudacentral.org'; Name = 'Barracuda'; Restricted = $true }
) | Where-Object { $IncludeRestricted -or -not $_.Restricted }

$address = $null
$addresses = if ([System.Net.IPAddress]::TryParse($Target, [ref]$address)) {
    if ($address.AddressFamily -ne 'InterNetwork') {
        throw 'De meeste blacklists controleren alleen IPv4-adressen. Vul het IPv4-adres van de mailserver in.'
    }
    @($address.ToString())
}
else {
    $answer = Resolve-JorDns -JorContext $JorContext -Name $Target -Type A
    @($answer.records | Where-Object type -EQ 'A' | ForEach-Object data | Select-Object -Unique -First 4)
}
if ($addresses.Count -eq 0) {
    New-JorCheckResult -Check 'blocklist.address' -Target $Target -Status Error -Summary "$Target heeft geen IPv4-adres (A-record). Controleer de naam, of vul het IP-adres in."
    return
}

foreach ($ip in $addresses) {
    $listed = [System.Collections.Generic.List[string]]::new()
    $silent = [System.Collections.Generic.List[string]]::new()
    foreach ($list in $lists) {
        Write-JorLog -Message "$ip bij $($list.Name) ($($list.Zone))"
        $answer = Test-JorDnsBlocklist -JorContext $JorContext -Zone $list.Zone -Address $ip
        $evidence = [ordered]@{ zone = $answer.zone; status = $answer.status; codes = $answer.codes; reason = $answer.reason }
        $status, $summary = switch ($answer.status) {
            'listed' {
                $listed.Add($list.Name)
                $why = if ($answer.reason) { " Reden: $($answer.reason)" } else { '' }
                'Fail', "$ip staat op $($list.Name) ($($answer.codes -join ', ')).$why"
            }
            'clean' { 'Pass', "$ip staat niet op $($list.Name)." }
            default {
                $silent.Add($list.Name)
                'Error', "$($list.Name): $($answer.message)"
            }
        }
        New-JorCheckResult -Check "blocklist.$($list.Id)" -Target $ip -Status $status -Summary $summary -Evidence $evidence -DurationMs $answer.durationMs
    }
    $asked = $lists.Count - $silent.Count
    $notAnswered = if ($silent.Count -gt 0) { " $($silent.Count) lijst(en) gaven geen bruikbaar antwoord: $($silent -join ', ')." } else { '' }
    if ($listed.Count -gt 0) {
        New-JorCheckResult -Check 'blocklist.summary' -Target $ip -Status Fail -Evidence ([ordered]@{ listed = @($listed); unanswered = @($silent) }) `
            -Summary "$ip staat op $($listed.Count) van $asked lijsten: $($listed -join ', ').$notAnswered Vraag verwijdering aan via de website van de lijst, nadat de oorzaak (een besmette computer, een open relay, een gekaapt account) is opgelost."
    }
    elseif ($asked -eq 0) {
        New-JorCheckResult -Check 'blocklist.summary' -Target $ip -Status Error -Evidence ([ordered]@{ unanswered = @($silent) }) `
            -Summary "Geen enkele lijst gaf een bruikbaar antwoord. Controleer de DNS-server van deze computer."
    }
    else {
        New-JorCheckResult -Check 'blocklist.summary' -Target $ip -Status Pass -Evidence ([ordered]@{ listed = @(); unanswered = @($silent) }) `
            -Summary "$ip staat op geen van de $asked lijsten.$notAnswered"
    }
}
