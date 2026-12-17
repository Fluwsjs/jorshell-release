<#
.SYNOPSIS
    Looks up DNS records with their TTL at one resolver, and optionally compares all resolvers.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Name,

    [ValidateSet('common', 'A', 'AAAA', 'CNAME', 'MX', 'TXT', 'NS', 'SOA', 'SRV', 'PTR', 'CAA')]
    [string]
    $RecordType = 'common',

    [ValidateSet('system', '1.1.1.1', '8.8.8.8', '9.9.9.9', 'authoritative')]
    [string]
    $Resolver = 'system',

    [bool]
    $Compare = $false
)

$isAddress = $Name -match '^[\d.]+$' -or $Name.Contains(':')
$types = if ($RecordType -ne 'common') { @($RecordType) } elseif ($isAddress) { @('PTR') } else { @('A', 'AAAA', 'CNAME', 'MX', 'TXT', 'NS', 'SOA', 'CAA') }

function Get-RecordText($Answer, [string]$Type) {
    $text = @($Answer.records | ForEach-Object { if ($_.type -eq $Type) { "$($_.data) (TTL $($_.ttl))" } else { "$($_.type) $($_.data)" } }) -join '; '
    if ($text.Length -gt 900) { $text.Substring(0, 900) + [string][char]0x2026 } else { $text }
}

foreach ($type in $types) {
    Write-JorLog -Message "$type van $Name bij $Resolver"
    $answer = Resolve-JorDns -JorContext $JorContext -Name $Name -Type $type -Resolver $Resolver
    $status, $summary = switch ($answer.status) {
        'ok' {
            $count = @($answer.records | Where-Object type -EQ $type).Count
            'Pass', "$count $type-record$(if ($count -ne 1) { 's' }) via $($answer.resolver): $(Get-RecordText $answer $type)"
        }
        'nodata' { 'Info', "Geen $type-records via $($answer.resolver)$(if ($answer.records) { " (wel: $(Get-RecordText $answer $type))" })." }
        'nxdomain' { 'Fail', "$($answer.name) bestaat niet volgens $($answer.resolver) (NXDOMAIN). Controleer de spelling, of het domein is (nog) niet geregistreerd." }
        default { 'Error', $answer.message }
    }
    New-JorCheckResult -Check "dns.$($type.ToLowerInvariant())" -Target $answer.name -Status $status -Summary $summary -Evidence $answer -DurationMs $answer.durationMs

    if ($Compare) {
        $answers = foreach ($other in 'system', '1.1.1.1', '8.8.8.8', '9.9.9.9', 'authoritative') {
            Resolve-JorDns -JorContext $JorContext -Name $Name -Type $type -Resolver $other
        }
        # Compare the data only: TTLs count down differently at every resolver.
        $sets = @($answers | ForEach-Object { if ($_.status -in 'ok', 'nodata') { (@($_.records | Where-Object type -EQ $type | ForEach-Object data | Sort-Object -Unique) -join ' | ') } else { "($($_.status))" } })
        $distinct = @($sets | Select-Object -Unique)
        $evidence = [ordered]@{}
        for ($i = 0; $i -lt $answers.Count; $i++) { $evidence[$answers[$i].resolver] = $sets[$i] }
        if ($distinct.Count -eq 1) {
            New-JorCheckResult -Check "dns.compare.$($type.ToLowerInvariant())" -Target $answer.name -Status Pass -Summary "Alle $($answers.Count) resolvers geven hetzelfde $type-antwoord." -Evidence $evidence
        }
        else {
            $differs = @(for ($i = 0; $i -lt $answers.Count; $i++) { if ($sets[$i] -ne $sets[0]) { $answers[$i].resolver } }) -join ', '
            New-JorCheckResult -Check "dns.compare.$($type.ToLowerInvariant())" -Target $answer.name -Status Warning -Evidence $evidence `
                -Summary "De resolvers zijn het niet eens over $type ($differs wijkt af van $($answers[0].resolver)). Na een wijziging kan dat tot de TTL voorbij is; anders klopt de zone of een resolver niet."
        }
    }
}
