<#
.SYNOPSIS
    Pings one host: per packet the time in the live log, then loss, min/avg/max and jitter.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Target,

    [ValidateRange(1, 100)]
    [int]
    $Count = 4,

    [ValidateRange(0, 1472)]
    [int]
    $Size = 32,

    [ValidateRange(100, 5000)]
    [int]
    $IntervalMs = 1000
)

$labels = @{ TimedOut = 'geen antwoord'; DestinationHostUnreachable = 'host onbereikbaar'; DestinationNetworkUnreachable = 'netwerk onbereikbaar'; PacketTooBig = 'pakket te groot'; TtlExpired = 'TTL verlopen' }
$replies = foreach ($reply in Send-JorPing -JorContext $JorContext -HostName $Target -Count $Count -Size $Size -IntervalMs $IntervalMs) {
    if ($reply.status -eq 'Success') { Write-JorLog -Message "Antwoord van $($reply.address): $($reply.rttMs) ms (pakket $($reply.sequence))" }
    else { Write-JorLog -Level Warn -Message "Pakket $($reply.sequence): $(if ($labels.ContainsKey($reply.status)) { $labels[$reply.status] } else { $reply.status })" }
    $reply
}
$times = @($replies | Where-Object { $null -ne $_.rttMs } | ForEach-Object { [int]$_.rttMs })
$sent = @($replies).Count
$lost = $sent - $times.Count
$loss = [math]::Round(100 * $lost / [math]::Max(1, $sent), 1)
# Jitter as the mean difference between consecutive round trips (RFC 3550, without smoothing).
$jitter = if ($times.Count -ge 2) { [math]::Round((@(for ($i = 1; $i -lt $times.Count; $i++) { [math]::Abs($times[$i] - $times[$i - 1]) }) | Measure-Object -Average).Average, 1) } else { $null }
$stats = if ($times.Count -gt 0) { $times | Measure-Object -Minimum -Maximum -Average } else { $null }
$evidence = [ordered]@{
    sent = $sent; received = $times.Count; lossPct = $loss
    minMs = if ($stats) { $stats.Minimum } else { $null }; avgMs = if ($stats) { [math]::Round($stats.Average, 1) } else { $null }; maxMs = if ($stats) { $stats.Maximum } else { $null }
    jitterMs = $jitter; rtts = $times; address = @($replies | Where-Object address | Select-Object -First 1).address
}
$status, $summary = if ($times.Count -eq 0) {
    'Fail', "$Target gaf op geen van de $sent pakketten antwoord. De host is onbereikbaar, of een firewall houdt ping (ICMP) tegen; dat laatste is bij veel servers normaal."
}
elseif ($lost -gt 0) {
    'Warning', "$lost van de $sent pakketten verloren ($loss%). Tijd $($evidence.minMs)/$($evidence.avgMs)/$($evidence.maxMs) ms (min/gem/max)$(if ($null -ne $jitter) { ", jitter $jitter ms" })."
}
else {
    'Pass', "Alle $sent pakketten beantwoord. Tijd $($evidence.minMs)/$($evidence.avgMs)/$($evidence.maxMs) ms (min/gem/max)$(if ($null -ne $jitter) { ", jitter $jitter ms" })."
}
New-JorCheckResult -Check 'ping.summary' -Target $Target -Status $status -Summary $summary -Evidence $evidence
