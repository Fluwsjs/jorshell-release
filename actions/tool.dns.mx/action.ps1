<#
.SYNOPSIS
    The MX records of a domain in order of preference, with the mail provider they point to.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Domain
)

# Known providers by the end of the mail server name (offline list).
$providers = [ordered]@{
    'mail.protection.outlook.com' = 'Exchange Online (Microsoft 365)'
    'aspmx.l.google.com'          = 'Google Workspace'
    'googlemail.com'              = 'Google Workspace'
    'pphosted.com'                = 'Proofpoint'
    'mimecast.com'                = 'Mimecast'
    'barracudanetworks.com'       = 'Barracuda'
    'messagelabs.com'             = 'Symantec Email Security'
    'antispamcloud.com'           = 'SpamExperts'
    'spamexperts.com'             = 'SpamExperts'
    'trendmicro.eu'               = 'Trend Micro'
    'trendmicro.com'              = 'Trend Micro'
    'iphmx.com'                   = 'Cisco Secure Email'
    'hornetsecurity.com'          = 'Hornetsecurity'
}
$answer = Resolve-JorDns -JorContext $JorContext -Name $Domain -Type MX -Resolver system
if ($answer.status -eq 'nxdomain') {
    New-JorCheckResult -Check 'mx.records' -Target $answer.name -Status Fail -Summary "$($answer.name) bestaat niet (NXDOMAIN)." -Evidence $answer
    return
}
if ($answer.status -notin 'ok', 'nodata') {
    New-JorCheckResult -Check 'mx.records' -Target $answer.name -Status Error -Summary $answer.message -Evidence $answer
    return
}
$servers = @($answer.records | Where-Object type -EQ 'MX' | ForEach-Object {
        $preference, $name = ([string]$_.data) -split '\s+', 2
        $name = $name.TrimEnd('.').ToLowerInvariant()
        $provider = $providers.Keys | Where-Object { $name -eq $_ -or $name.EndsWith(".$_") } | ForEach-Object { $providers[$_] } | Select-Object -First 1
        [pscustomobject][ordered]@{ preference = [int]$preference; server = $name; ttl = $_.ttl; provider = $provider }
    } | Sort-Object preference, server)
if ($servers.Count -eq 0) {
    New-JorCheckResult -Check 'mx.records' -Target $answer.name -Status Fail -Evidence $answer `
        -Summary "$($answer.name) heeft geen MX-records: mail voor dit domein kan niet worden afgeleverd (of valt terug op het A-record)."
    return
}
if ($servers.Count -eq 1 -and $servers[0].server -in '', '.') {
    New-JorCheckResult -Check 'mx.records' -Target $answer.name -Status Info -Evidence $servers -Summary "$($answer.name) heeft een null MX (RFC 7505): het domein ontvangt bewust geen mail."
    return
}
Write-JorLog -Message "$($servers.Count) mailserver(s) voor $($answer.name)"
New-JorCheckResult -Check 'mx.records' -Target $answer.name -Status Pass -Evidence $servers `
    -Summary ("$($servers.Count) mailserver(s): " + (@($servers | ForEach-Object { "$($_.preference) $($_.server)" }) -join '; ') + '.')
$known = @($servers.provider | Where-Object { $_ } | Select-Object -Unique)
$summary = if ($known.Count -eq 0) {
    'Geen bekende provider herkend: de mail loopt via een eigen server of een minder bekende dienst.'
}
elseif ($known.Count -eq 1) {
    "Mail komt binnen bij $($known[0])."
}
else {
    "Mail komt binnen via meerdere providers: $($known -join ', '). Controleer of dat de bedoeling is (bijvoorbeeld een spamfilter voor Exchange Online)."
}
New-JorCheckResult -Check 'mx.provider' -Target $answer.name -Status Info -Summary "$summary Wil je weten of poort 25 van een mailserver open staat, gebruik dan de TCP-poortdiagnose op die server (vaak blokkeert de provider van je eigen internetverbinding poort 25)." -Evidence ([ordered]@{ providers = $known })
