<#
.SYNOPSIS
    Shows the public IPv4 and IPv6 address of this computer, as a website sees it.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext
)

foreach ($family in @(@{ Name = 'IPv4'; Host = 'api4.ipify.org'; Kind = 'InterNetwork' }, @{ Name = 'IPv6'; Host = 'api6.ipify.org'; Kind = 'InterNetworkV6' })) {
    Write-JorLog -Message "Publiek $($family.Name)-adres opvragen bij $($family.Host)"
    $answer = Get-JorHttpText -JorContext $JorContext -Url "https://$($family.Host)/" -TimeoutSeconds 5 -MaxBytes 1KB
    $address = $null
    $text = if ($answer.body) { $answer.body.Trim() } else { '' }
    $valid = $answer.status -eq 200 -and [System.Net.IPAddress]::TryParse($text, [ref]$address) -and $address.AddressFamily -eq $family.Kind
    $evidence = [ordered]@{ service = $family.Host; status = $answer.status; error = $answer.error }
    if ($valid) {
        $evidence.address = $address.ToString()
        $summary = "Je publieke $($family.Name)-adres is $($address.ToString())."
        if ($family.Name -eq 'IPv4') { $summary += ' Controleer met de Blacklistcheck of het op een spamlijst staat.' }
        New-JorCheckResult -Check "publicip.$($family.Name.ToLowerInvariant())" -Target $family.Name -Status Pass -Summary $summary -Evidence $evidence -DurationMs $answer.durationMs
    }
    elseif ($family.Name -eq 'IPv6') {
        # Many networks have no IPv6 to the internet: that is information, not a fault.
        New-JorCheckResult -Check 'publicip.ipv6' -Target 'IPv6' -Status Info -Evidence $evidence -DurationMs $answer.durationMs `
            -Summary 'Geen publiek IPv6-adres: deze computer of dit netwerk gaat niet via IPv6 naar internet.'
    }
    else {
        $reason = if ($answer.error) { $answer.error } else { "onverwacht antwoord (HTTP $($answer.status))" }
        New-JorCheckResult -Check 'publicip.ipv4' -Target 'IPv4' -Status Error -Evidence $evidence -DurationMs $answer.durationMs `
            -Summary "Het publieke IPv4-adres kon niet worden opgevraagd: $reason. Controleer de internetverbinding of de proxy."
    }
}
