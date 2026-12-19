<#
.SYNOPSIS
    Checks the TLS certificate of a host: validity, host name, chain and the TLS versions it accepts.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Target,

    [ValidateRange(1, 65535)]
    [int]
    $Port = 443
)

$tls = Get-JorTlsCertificate -JorContext $JorContext -HostName $Target -Port $Port
$where = "$($tls.host):$($tls.port)"
if (-not $tls.ok) {
    New-JorCheckResult -Check 'tls.connect' -Target $where -Status Error -Summary "Geen TLS-verbinding met ${where}: $($tls.message)" -Evidence $tls -DurationMs $tls.durationMs
    return
}
Write-JorLog -Message "Certificaat van ${where}: $($tls.subject), geldig tot $($tls.notAfter)"

$status, $summary = if ([datetime]$tls.notBefore -gt [datetime]::UtcNow) { 'Fail', 'Het certificaat is nog niet geldig.' }
elseif ($tls.daysLeft -lt 0) { 'Fail', "Het certificaat is verlopen ($(-$tls.daysLeft) dagen geleden)." }
elseif ($tls.daysLeft -lt 30) { 'Warning', "Het certificaat verloopt over $($tls.daysLeft) dagen: vernieuw het op tijd." }
else { 'Pass', "Het certificaat is nog $($tls.daysLeft) dagen geldig." }
New-JorCheckResult -Check 'tls.validity' -Target $where -Status $status -Summary $summary -Evidence ([ordered]@{ subject = $tls.subject; issuer = $tls.issuer; notBefore = $tls.notBefore; notAfter = $tls.notAfter; daysLeft = $tls.daysLeft })

New-JorCheckResult -Check 'tls.hostname' -Target $where -Status $(if ($tls.hostnameMatch) { 'Pass' } else { 'Fail' }) -Evidence ([ordered]@{ names = $tls.names }) -Summary $(
    if ($tls.hostnameMatch) { "De naam $($tls.host) staat in het certificaat." }
    else { "De naam $($tls.host) staat niet in het certificaat ($((@($tls.names) | Select-Object -First 5) -join ', ')). Browsers geven dan een waarschuwing." })

$problems = @($tls.chainStatus | Where-Object { $_ -and $_ -ne 'NoError' })
$revocationOnly = $problems.Count -gt 0 -and @($problems | Where-Object { $_ -notin 'RevocationStatusUnknown', 'OfflineRevocation' }).Count -eq 0
$status, $summary = if ($tls.chainOk -and $problems.Count -eq 0) { 'Pass', "De keten klopt: $(@($tls.chain).Count) certificaten tot een vertrouwde root, niet ingetrokken." }
elseif ($revocationOnly) { 'Warning', 'De keten klopt, maar of het certificaat is ingetrokken kon niet worden gecontroleerd (OCSP/CRL niet bereikbaar).' }
elseif ($problems -contains 'PartialChain') { 'Fail', 'De keten is onvolledig: de server stuurt een tussencertificaat niet mee. Sommige apparaten en apps vertrouwen het certificaat dan niet.' }
elseif ($problems -contains 'Revoked') { 'Fail', 'Het certificaat is ingetrokken.' }
elseif ($problems -contains 'NotTimeValid') { 'Fail', 'Een certificaat in de keten is verlopen of nog niet geldig.' }
elseif ($problems -contains 'UntrustedRoot') { 'Fail', 'Het certificaat komt niet van een vertrouwde uitgever (zelfondertekend of een eigen CA).' }
else { 'Fail', "De keten klopt niet: $($problems -join ', ')." }
New-JorCheckResult -Check 'tls.chain' -Target $where -Status $status -Summary $summary -Evidence ([ordered]@{ chain = $tls.chain; status = $problems })

$accepted = @($tls.protocols.Keys | Where-Object { $tls.protocols[$_] })
$status, $summary = if (-not ($tls.protocols['TLS 1.2'] -or $tls.protocols['TLS 1.3'])) { 'Fail', "De server accepteert geen TLS 1.2 of 1.3 ($(if ($accepted) { $accepted -join ', ' } else { 'geen versie geaccepteerd' }))." }
elseif ($tls.protocols['TLS 1.0'] -or $tls.protocols['TLS 1.1']) { 'Warning', "De server accepteert nog verouderde versies: $(@('TLS 1.0', 'TLS 1.1' | Where-Object { $tls.protocols[$_] }) -join ' en ') (RFC 8996). Zet die uit." }
else { 'Pass', "De server accepteert $($accepted -join ' en '), en geen verouderde versies. (Deze computer kan TLS 1.0 en 1.1 zelf ook uitgeschakeld hebben.)" }
New-JorCheckResult -Check 'tls.protocols' -Target $where -Status $status -Summary $summary -Evidence $tls.protocols -DurationMs $tls.durationMs
