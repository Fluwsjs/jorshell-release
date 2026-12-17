<#
.SYNOPSIS
    Follows the redirects of a URL, measures each phase and checks the security headers of the final answer.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Url
)

Write-JorLog -Message "Opvragen van $Url"
$probe = Invoke-JorHttpProbe -JorContext $JorContext -Url $Url
# Cookies stay out of the raw data: they can hold a session.
$hops = @($probe.hops | ForEach-Object {
        $hop = [ordered]@{}
        foreach ($property in $_.PSObject.Properties) { $hop[$property.Name] = $property.Value }
        $headers = [ordered]@{}
        foreach ($key in @($_.headers.Keys)) { if ($key -ne 'set-cookie') { $headers[$key] = $_.headers[$key] } }
        $hop.headers = $headers
        [pscustomobject]$hop
    })
$final = $hops[-1]

# The chain.
$steps = @($hops | ForEach-Object { if ($_.error) { "$($_.url) (fout)" } else { "$($_.url) ($($_.status))" } }) -join " $([char]0x2192) "
if ($final.error) {
    New-JorCheckResult -Check 'http.redirects' -Target $final.url -Status Error -Summary "$($final.url) gaf geen antwoord: $($final.error)" -Evidence @{ hops = $hops }
    return
}
$chainStatus, $chainSummary = if ($probe.stoppedReason) { 'Warning', "$steps. $($probe.stoppedReason)" }
elseif (([uri]$final.url).Scheme -eq 'http') { 'Warning', "$steps. Het eindadres gebruikt http zonder versleuteling: stuur door naar https." }
elseif ($hops.Count -gt 3) { 'Warning', "$steps. Dat zijn $($hops.Count - 1) doorverwijzingen; elke stap kost tijd, een is genoeg." }
else { 'Pass', $(if ($hops.Count -eq 1) { "$steps. Geen doorverwijzingen." } else { "$steps." }) }
New-JorCheckResult -Check 'http.redirects' -Target $probe.url -Status $chainStatus -Summary $chainSummary -Evidence @{ hops = $hops; stoppedReason = $probe.stoppedReason }

# The final answer.
$code = [int]$final.status
$finalStatus = if ($code -lt 300) { 'Pass' } elseif ($code -lt 500) { 'Warning' } else { 'Fail' }
New-JorCheckResult -Check 'http.status' -Target $final.url -Status $finalStatus -Summary "Antwoord $code $($final.reason) (HTTP/$($final.httpVersion)) van $($final.remoteAddress)." -Evidence @{ status = $code; reason = $final.reason; httpVersion = $final.httpVersion; remoteAddress = $final.remoteAddress }

$t = $final.timings
$total = [double]@($hops | ForEach-Object { $_.timings.totalMs } | Measure-Object -Sum).Sum
New-JorCheckResult -Check 'http.timing' -Target $final.url -Status $(if ($total -gt 3000) { 'Warning' } else { 'Info' }) -Evidence @{ final = $t; allHopsMs = $total } -DurationMs ([int]$total) `
    -Summary "Laatste stap: DNS $($t.dnsMs) ms, verbinden $($t.connectMs) ms, TLS $($t.tlsMs) ms, eerste byte $($t.ttfbMs) ms. Hele keten $([math]::Round($total)) ms$(if ($total -gt 3000) { ': traag' })."

if (([uri]$final.url).Scheme -ne 'https') { return }
$tls = [string]$final.tlsProtocol
New-JorCheckResult -Check 'http.tls' -Target $final.url -Status $(if ($tls -in 'Tls12', 'Tls13') { 'Pass' } else { 'Warning' }) -Evidence @{ protocol = $tls } `
    -Summary $(if ($tls -in 'Tls12', 'Tls13') { "Versleuteld met $($tls -replace 'Tls1(\d)', 'TLS 1.$1')." } else { "Versleuteld met ${tls}: verouderd. Zet TLS 1.2 of 1.3 aan op de server." })

# Security headers of the final answer, with advice (OWASP Secure Headers).
$headers = $final.headers
$header = { param($Name) if ($headers.Contains($Name)) { [string]$headers[$Name] } else { $null } }
$hsts = & $header 'strict-transport-security'
$maxAge = if ($hsts -match 'max-age\s*=\s*"?(\d+)') { [long]$Matches[1] } else { 0 }
$csp = & $header 'content-security-policy'
$checks = [ordered]@{
    'hsts' = $(if (-not $hsts) { 'Warning', 'Geen Strict-Transport-Security (HSTS): browsers kunnen nog via http beginnen. Advies: Strict-Transport-Security: max-age=31536000; includeSubDomains.' }
            elseif ($maxAge -lt 15552000) { 'Warning', "HSTS staat aan, maar max-age is kort ($maxAge seconden). Advies: minstens 15552000 (180 dagen), liefst 31536000." }
            else { 'Pass', "HSTS staat aan: $hsts" })
    'csp' = $(if ($csp) { 'Pass', 'Content-Security-Policy is ingesteld.' } else { 'Warning', 'Geen Content-Security-Policy: die beperkt welke scripts en bronnen een pagina mag laden. Advies: begin met Content-Security-Policy-Report-Only en scherp aan.' })
    'x-content-type-options' = $(if ((& $header 'x-content-type-options') -match 'nosniff') { 'Pass', 'X-Content-Type-Options: nosniff is ingesteld.' } else { 'Warning', 'Geen X-Content-Type-Options: nosniff. Advies: zet die header, zodat de browser het bestandstype niet raadt.' })
    'frame' = $(if ((& $header 'x-frame-options') -or $csp -match 'frame-ancestors') { 'Pass', 'De pagina is beschermd tegen insluiten in een frame (clickjacking).' } else { 'Warning', "Geen X-Frame-Options en geen frame-ancestors in de CSP: de pagina kan in een frame van een andere site staan. Advies: Content-Security-Policy: frame-ancestors 'self'." })
    'referrer-policy' = $(if (& $header 'referrer-policy') { 'Pass', "Referrer-Policy: $(& $header 'referrer-policy')." } else { 'Info', 'Geen Referrer-Policy. Advies: Referrer-Policy: strict-origin-when-cross-origin.' })
    'permissions-policy' = $(if (& $header 'permissions-policy') { 'Pass', 'Permissions-Policy is ingesteld.' } else { 'Info', 'Geen Permissions-Policy. Advies: zet camera, microfoon en locatie uit als de site die niet gebruikt.' })
}
foreach ($name in $checks.Keys) {
    New-JorCheckResult -Check "http.header.$name" -Target $final.url -Status $checks[$name][0] -Summary $checks[$name][1]
}
$banner = @('server', 'x-powered-by' | ForEach-Object { & $header $_ } | Where-Object { $_ -match '\d' })
if ($banner) {
    New-JorCheckResult -Check 'http.header.server' -Target $final.url -Status Info -Summary "De server noemt zijn software met versie ($($banner -join ', ')). Advies: laat het versienummer weg." -Evidence @{ server = $banner }
}
