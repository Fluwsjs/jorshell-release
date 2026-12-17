<#
.SYNOPSIS
    Calculates an IPv4 or IPv6 subnet, checks whether an address fits in it and splits it (VLSM). Offline.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'Offline: the tool connects to nothing.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Subnet,

    [string]
    $CheckAddress,

    [string]
    $Vlsm
)

function ConvertTo-IpNumber([System.Net.IPAddress]$Address) {
    $bytes = $Address.GetAddressBytes()
    [array]::Reverse($bytes)
    [bigint]::new([byte[]]($bytes + [byte]0))
}

function ConvertTo-IpAddress([bigint]$Number, [int]$Bits) {
    $little = $Number.ToByteArray()
    $bytes = [byte[]]::new($Bits / 8)
    [array]::Copy($little, $bytes, [math]::Min($little.Length, $bytes.Length))
    [array]::Reverse($bytes)
    [System.Net.IPAddress]::new($bytes).ToString()
}

function ConvertFrom-IpText([string]$Text) {
    $address = $null
    $ipv4 = $Text -match '^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$' -and @($Matches[1..4] | Where-Object { [int]$_ -gt 255 }).Count -eq 0
    if ($ipv4) { return [System.Net.IPAddress]::Parse($Text) }
    if ($Text.Contains(':') -and -not $Text.Contains('%') -and [System.Net.IPAddress]::TryParse($Text, [ref]$address)) { return $address }
    $null
}

# Parse "address/prefix", "address/mask" or "address mask".
$parts = @($Subnet.Trim() -split '\s*/\s*|\s+' | Where-Object { $_ })
$address = if ($parts.Count -eq 2) { ConvertFrom-IpText $parts[0] } else { $null }
if (-not $address) {
    throw "'$Subnet' is geen geldig subnet. Gebruik bijvoorbeeld 192.168.1.10/24, 192.168.1.10/255.255.255.0 of 2001:db8::/48."
}
$isV6 = $address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6
$bits = if ($isV6) { 128 } else { 32 }
$all = [bigint]::Pow(2, $bits) - 1
$prefix = -1
if ($parts[1] -match '^\d{1,3}$') {
    $prefix = [int]$parts[1]
}
elseif (-not $isV6 -and ($mask = ConvertFrom-IpText $parts[1]) -and $mask.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
    $maskNumber = ConvertTo-IpNumber $mask
    $hostPart = $all - $maskNumber
    # A valid mask is ones followed by zeros: the host part plus one is a power of two.
    if ((($hostPart + 1) -band $hostPart) -eq 0) { $prefix = 32 - [int][math]::Round([bigint]::Log($hostPart + 1, 2)) }
}
if ($prefix -lt 0 -or $prefix -gt $bits) {
    throw "'$($parts[1])' is geen geldige prefix of geldig masker. Een prefix loopt van 0 tot en met $bits; een masker is bijvoorbeeld 255.255.255.0."
}

$size = [bigint]::Pow(2, $bits - $prefix)
$number = ConvertTo-IpNumber $address
$network = $number - ($number % $size)
$last = $network + $size - 1
$label = "$(ConvertTo-IpAddress $network $bits)/$prefix"
$evidence = [ordered]@{
    address        = $address.ToString()
    network        = ConvertTo-IpAddress $network $bits
    prefix         = $prefix
    totalAddresses = $size.ToString()
}
if ($isV6) {
    $evidence.lastAddress = ConvertTo-IpAddress $last $bits
    $evidence.usableHosts = $size.ToString()
    $summary = "${label}: $(if ($bits - $prefix -gt 20) { "2^$($bits - $prefix)" } else { $size }) adressen, van $($evidence.network) tot en met $($evidence.lastAddress). IPv6 kent geen broadcast."
}
else {
    $first, $final, $usable = if ($prefix -eq 32) { $network, $network, 1 }
    elseif ($prefix -eq 31) { $network, $last, 2 }  # RFC 3021: both addresses of a point-to-point link.
    else { ($network + 1), ($last - 1), ($size - 2) }
    $evidence.mask = ConvertTo-IpAddress ($all - $size + 1) $bits
    $evidence.wildcard = ConvertTo-IpAddress ($size - 1) $bits
    $evidence.broadcast = if ($prefix -ge 31) { $null } else { ConvertTo-IpAddress $last $bits }
    $evidence.firstHost = ConvertTo-IpAddress $first $bits
    $evidence.lastHost = ConvertTo-IpAddress $final $bits
    $evidence.usableHosts = [string]$usable
    $summary = "${label}: $usable bruikbare adressen, van $($evidence.firstHost) tot en met $($evidence.lastHost). Masker $($evidence.mask), wildcard $($evidence.wildcard)" +
    $(if ($evidence.broadcast) { ", broadcast $($evidence.broadcast)." } else { '. Geen broadcast (RFC 3021).' })
}
New-JorCheckResult -Check 'ipcalc.subnet' -Target $label -Status Info -Summary $summary -Evidence $evidence

if ($CheckAddress) {
    $other = ConvertFrom-IpText $CheckAddress
    $inside = $other -and $other.AddressFamily -eq $address.AddressFamily -and ($candidate = ConvertTo-IpNumber $other) -ge $network -and $candidate -le $last
    New-JorCheckResult -Check 'ipcalc.contains' -Target $CheckAddress -Status $(if ($inside) { 'Pass' } else { 'Fail' }) -Evidence @{ address = $CheckAddress; subnet = $label } -Summary $(
        if ($inside) { "$CheckAddress valt in $label." }
        elseif ($other -and $other.AddressFamily -ne $address.AddressFamily) { "$CheckAddress is een ander soort adres (IPv4 of IPv6) dan $label." }
        else { "$CheckAddress valt buiten $label." })
}

if ($Vlsm) {
    $wanted = @($Vlsm -split '[,;\s]+' | Where-Object { $_ })
    if ($wanted.Count -gt 50 -or @($wanted | Where-Object { $_ -notmatch '^\d{1,9}$' -or [int]$_ -lt 1 }).Count -gt 0) {
        throw "Geef bij VLSM maximaal 50 aantallen hosts, als hele getallen vanaf 1, gescheiden door komma's (bijvoorbeeld 100, 50, 10)."
    }
    $next = $network
    $index = 0
    foreach ($hosts in @($wanted | ForEach-Object { [int]$_ } | Sort-Object -Descending)) {
        $index++
        # IPv4 needs a network and a broadcast address next to the hosts; a single host fits in a /32.
        $needed = if ($isV6 -or $hosts -eq 1) { $hosts } else { $hosts + 2 }
        $blockBits = [int][math]::Ceiling([math]::Log($needed, 2))
        $block = [bigint]::Pow(2, $blockBits)
        $start = $next
        if ($start + $block - 1 -gt $last) {
            New-JorCheckResult -Check 'ipcalc.vlsm' -Target $label -Status Fail -Summary "Subnet $index ($hosts hosts) past niet meer in $label. Kies een groter subnet of minder hosts." -Evidence @{ hosts = $hosts; prefix = $bits - $blockBits }
            break
        }
        $next = $start + $block
        $part = "$(ConvertTo-IpAddress $start $bits)/$($bits - $blockBits)"
        $range = if ($isV6 -or $block -le 2) { "$(ConvertTo-IpAddress $start $bits) tot en met $(ConvertTo-IpAddress ($next - 1) $bits)" } else { "$(ConvertTo-IpAddress ($start + 1) $bits) tot en met $(ConvertTo-IpAddress ($next - 2) $bits)" }
        New-JorCheckResult -Check 'ipcalc.vlsm' -Target $part -Status Info -Summary "Subnet $index voor $hosts hosts: $part, bruikbaar $range." -Evidence ([ordered]@{ hosts = $hosts; subnet = $part; range = $range; size = $block.ToString() })
    }
}
