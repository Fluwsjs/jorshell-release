<#
.SYNOPSIS
    Tests at most 10 TCP ports of one host: open, closed or filtered, with the first banner line of FTP, SSH and SMTP.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Target,

    [ValidateSet('none', 'rdp', 'smb', 'https', 'smtp', 'sip', 'vpn')]
    [string]
    $Preset = 'https',

    [string]
    $Ports,

    [bool]
    $Authorized = $false
)

if (-not $Authorized) {
    throw 'Bevestig eerst dat je gemachtigd bent om dit doel te testen ("Ik ben gemachtigd").'
}

$presets = @{
    none  = @()
    rdp   = @(3389)
    smb   = @(445)
    https = @(443)
    smtp  = @(25, 465, 587)
    sip   = @(5060, 5061)
    # IPsec (UDP 500 and 4500) cannot be tested with TCP.
    vpn   = @(443, 1194, 1723, 10443)
}
$names = @{ 21 = 'FTP'; 22 = 'SSH'; 25 = 'SMTP'; 80 = 'HTTP'; 443 = 'HTTPS'; 445 = 'SMB'; 465 = 'SMTPS'; 587 = 'SMTP submission'; 1194 = 'OpenVPN'; 1723 = 'PPTP'; 3389 = 'RDP'; 5060 = 'SIP'; 5061 = 'SIP over TLS'; 10443 = 'SSL-VPN' }

$own = @(if ($Ports) { $Ports -split '[,;\s]+' | Where-Object { $_ } })
$bad = @($own | Where-Object { $_ -notmatch '^\d{1,5}$' -or [int]$_ -lt 1 -or [int]$_ -gt 65535 })
if ($bad.Count -gt 0) {
    throw "Ongeldige poort: $(($bad | Select-Object -First 3) -join ', '). Een poort is een getal van 1 tot en met 65535."
}
$list = @(@($presets[$Preset]) + @($own | ForEach-Object { [int]$_ }) | Select-Object -Unique)
if ($list.Count -eq 0) { throw 'Kies een voorinstelling of geef een of meer poorten.' }
if ($list.Count -gt 10) { throw "Maximaal 10 poorten per keer; dit zijn er $($list.Count)." }

Write-JorLog -Message "Poorten $($list -join ', ') van $Target (gemachtigd bevestigd)"
foreach ($answer in Test-JorTcpPort -JorContext $JorContext -HostName $Target -Port $list -Banner) {
    $label = if ($names.ContainsKey($answer.port)) { "$($answer.port) ($($names[$answer.port]))" } else { [string]$answer.port }
    $status, $summary = switch ($answer.state) {
        'open' { 'Pass', "Poort $label is open op $($answer.host)$(if ($answer.banner) { ". De server meldt: $($answer.banner)" } else { '.' })" }
        'closed' { 'Fail', "Poort $label is dicht: $($answer.host) weigert de verbinding. Er luistert daar geen dienst." }
        'filtered' { 'Warning', "Poort $label geeft geen antwoord: waarschijnlijk houdt een firewall het verkeer tegen (gefilterd)." }
        default { 'Error', "Poort $label kon niet worden getest: $($answer.message)" }
    }
    New-JorCheckResult -Check 'tcp.port' -Target "$($answer.host):$($answer.port)" -Status $status -Summary $summary -Evidence $answer -DurationMs $answer.durationMs
}
