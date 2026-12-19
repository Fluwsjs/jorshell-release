<#
.SYNOPSIS
    Traceroute with ping and a rising TTL: one packet per hop, at most 30 hops.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Target,

    [ValidateRange(1, 30)]
    [int]
    $MaxHops = 30
)

$hops = [System.Collections.Generic.List[object]]::new()
$reached = $false
for ($ttl = 1; $ttl -le $MaxHops -and -not $reached; $ttl++) {
    $reply = @(Send-JorPing -JorContext $JorContext -HostName $Target -Count 1 -Ttl $ttl -TimeoutMs 1500)[0]
    $answered = $reply.status -in 'Success', 'TtlExpired', 'TimeExceeded'
    $hop = [ordered]@{ hop = $ttl; address = $(if ($answered) { $reply.address } else { $null }); timeMs = $(if ($answered) { $reply.elapsedMs } else { $null }); status = $reply.status }
    $hops.Add($hop)
    Write-JorLog -Message $(if ($answered) { "$ttl  $($reply.address)  $($reply.elapsedMs) ms" } else { "$ttl  *  (geen antwoord)" })
    $reached = $reply.status -eq 'Success'
}
$silent = @($hops | Where-Object { -not $_.address }).Count
$evidence = [ordered]@{ hops = $hops.ToArray(); reached = $reached }
if ($reached) {
    New-JorCheckResult -Check 'traceroute.path' -Target $Target -Status Pass -Evidence $evidence `
        -Summary "$Target bereikt in $($hops.Count) hop$(if ($hops.Count -ne 1) { 's' })$(if ($silent) { "; $silent router(s) gaven geen antwoord, wat vaak normaal is" })."
}
else {
    New-JorCheckResult -Check 'traceroute.path' -Target $Target -Status Warning -Evidence $evidence `
        -Summary "$Target niet bereikt binnen $MaxHops hops. Het pad stopt na de laatste router die antwoordde; daarna houdt een firewall ICMP tegen of is de host onbereikbaar."
}
