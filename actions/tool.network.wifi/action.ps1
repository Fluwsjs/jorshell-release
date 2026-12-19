<#
.SYNOPSIS
    The Wi-Fi connection of this computer: signal, channel, standard, speed and security.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'Every action gets the context; this tool only reads this computer.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext
)

$adapters = @(Get-JorWifiStatus)
$computer = [System.Environment]::MachineName
if ($adapters.Count -eq 0) {
    New-JorCheckResult -Check 'wifi.connection' -Target $computer -Status Info -Summary 'Deze computer heeft geen Wi-Fi-adapter.' -Evidence $null
    return
}
$connected = @($adapters | Where-Object { $_.ssid })
if ($connected.Count -eq 0) {
    New-JorCheckResult -Check 'wifi.connection' -Target $computer -Status Info -Evidence $adapters -Summary "Wi-Fi is niet verbonden ($(@($adapters | ForEach-Object { "$($_.adapter): $($_.state)" }) -join '; '))."
    return
}
foreach ($wifi in $connected) {
    $where = $wifi.ssid
    New-JorCheckResult -Check 'wifi.connection' -Target $where -Status Pass -Evidence $wifi `
        -Summary "Verbonden met $($wifi.ssid) via $($wifi.adapter): $($wifi.standard), $($wifi.band) kanaal $($wifi.channel), $($wifi.receiveMbps) Mbit/s ontvangen en $($wifi.transmitMbps) Mbit/s verzenden."

    $rssi = $wifi.rssi
    $status, $summary = if ($null -ne $rssi) {
        if ($rssi -ge -67) { 'Pass', "Goed signaal: $rssi dBm (kwaliteit $($wifi.signalQuality)%)." }
        elseif ($rssi -ge -75) { 'Warning', "Matig signaal: $rssi dBm (kwaliteit $($wifi.signalQuality)%). Bellen en videovergaderen kunnen haperen; ga dichter bij het access point zitten." }
        else { 'Fail', "Zwak signaal: $rssi dBm (kwaliteit $($wifi.signalQuality)%). Verwacht trage en wegvallende verbindingen." }
    }
    elseif ($wifi.signalQuality -ge 70) { 'Pass', "Goed signaal: kwaliteit $($wifi.signalQuality)%." }
    elseif ($wifi.signalQuality -ge 50) { 'Warning', "Matig signaal: kwaliteit $($wifi.signalQuality)%." }
    else { 'Fail', "Zwak signaal: kwaliteit $($wifi.signalQuality)%." }
    New-JorCheckResult -Check 'wifi.signal' -Target $where -Status $status -Summary $summary -Evidence ([ordered]@{ rssi = $rssi; signalQuality = $wifi.signalQuality })

    $status, $summary = if ($wifi.authentication -in 'Open', 'Gedeelde sleutel' -or $wifi.cipher -in 'Geen', 'WEP-40', 'WEP-104', 'TKIP') { 'Fail', "Onveilige beveiliging: $($wifi.authentication) met $($wifi.cipher). Anderen kunnen het verkeer meelezen." }
    elseif ($wifi.authentication -in 'WPA', 'WPA-PSK') { 'Warning', "Verouderde beveiliging: $($wifi.authentication) ($($wifi.cipher)). Gebruik WPA2 of WPA3." }
    else { 'Pass', "Beveiliging: $($wifi.authentication) met $($wifi.cipher)." }
    New-JorCheckResult -Check 'wifi.security' -Target $where -Status $status -Summary $summary -Evidence ([ordered]@{ authentication = $wifi.authentication; cipher = $wifi.cipher })

    if ($wifi.channel) {
        $busy = $wifi.band -eq '2,4 GHz' -and $wifi.networksOnChannel -gt 5
        New-JorCheckResult -Check 'wifi.channel' -Target $where -Status $(if ($busy) { 'Warning' } else { 'Info' }) -Evidence ([ordered]@{ channel = $wifi.channel; band = $wifi.band; networksOnChannel = $wifi.networksOnChannel }) -Summary $(
            if ($busy) { "Druk kanaal: $($wifi.networksOnChannel) netwerken op kanaal $($wifi.channel) (2,4 GHz). Kies als het kan 5 GHz." }
            else { "Kanaal $($wifi.channel) ($($wifi.band)), $($wifi.networksOnChannel) netwerk(en) zichtbaar op dit kanaal." })
    }
}
