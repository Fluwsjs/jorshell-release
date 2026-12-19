<#
.SYNOPSIS
    The network of this computer: adapters, gateway, DNS, proxy and VPN.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'Every action gets the context; this tool only reads this computer.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext
)

$network = Get-JorLocalNetwork
$computer = [System.Environment]::MachineName
$adapters = @($network.adapters)
if ($adapters.Count -eq 0) {
    New-JorCheckResult -Check 'net.adapters' -Target $computer -Status Fail -Summary 'Geen actieve netwerkadapter: deze computer heeft geen verbinding.' -Evidence $network
    return
}
$names = @($adapters | ForEach-Object { "$($_.name) ($(@($_.addresses | Where-Object { $_ -notmatch '^fe80' }) -join ', '))" })
New-JorCheckResult -Check 'net.adapters' -Target $computer -Status Info -Summary "$($adapters.Count) actieve adapter(s): $($names -join '; ')." -Evidence $adapters

$gateways = @($network.gateways)
$status, $summary = if ($gateways.Count -eq 0) { 'Warning', 'Geen standaardgateway ingesteld: deze computer komt niet buiten het eigen netwerk.' }
elseif (@($gateways | Where-Object reachable).Count -eq 0) { 'Fail', "De gateway ($(@($gateways.address) -join ', ')) antwoordt niet op ping. Controleer de kabel of de Wi-Fi-verbinding (sommige routers antwoorden bewust niet)." }
else { 'Pass', "De gateway antwoordt: $(@($gateways | Where-Object reachable | ForEach-Object { "$($_.address) in $($_.rttMs) ms" }) -join ', ')." }
New-JorCheckResult -Check 'net.gateway' -Target $computer -Status $status -Summary $summary -Evidence $gateways

New-JorCheckResult -Check 'net.dns' -Target $computer -Status $(if ($network.dns.ok) { 'Pass' } else { 'Fail' }) -Evidence ([ordered]@{ servers = @($adapters.dns | Select-Object -Unique); result = $network.dns }) -Summary $(
    if ($network.dns.ok) { "DNS werkt: $($network.dns.message)" } else { "DNS werkt niet: $($network.dns.message)" })

New-JorCheckResult -Check 'net.proxy' -Target $computer -Status Info -Evidence ([ordered]@{ proxy = $network.proxy }) -Summary $(
    if ($network.proxy) { "Verkeer naar https-sites gaat via de proxy $($network.proxy)." } else { 'Geen proxy: verkeer gaat direct naar internet.' })

$vpn = @($adapters | Where-Object vpn)
New-JorCheckResult -Check 'net.vpn' -Target $computer -Status Info -Evidence @($vpn | ForEach-Object name) -Summary $(
    if ($vpn.Count -gt 0) { "VPN actief: $(@($vpn.name) -join ', ')." } else { 'Geen actieve VPN-adapter gevonden.' })

$small = @($adapters | Where-Object { $_.mtu -and $_.mtu -lt 1500 -and -not $_.vpn })
New-JorCheckResult -Check 'net.mtu' -Target $computer -Status $(if ($small.Count -gt 0) { 'Warning' } else { 'Info' }) -Evidence @($adapters | ForEach-Object { [ordered]@{ adapter = $_.name; mtu = $_.mtu } }) -Summary $(
    if ($small.Count -gt 0) { "MTU kleiner dan 1500 op $(@($small | ForEach-Object { "$($_.name) ($($_.mtu))" }) -join ', '): grote pakketten worden dan opgeknipt of gaan verloren." }
    else { "MTU: $(@($adapters | Where-Object mtu | ForEach-Object { "$($_.name) $($_.mtu)" }) -join ', ')." })
