# Targets of tools (docs/adr/0004-manifest-v2.md): host names, IP addresses, subnets, URLs and
# ports, checked strictly before any tool sees them. Tools only use .NET APIs with these values,
# never a command line, but a strict check also keeps odd input out of logs and reports.
$script:JorTargetTypes = @('host', 'ip', 'cidr', 'url', 'port')

function ConvertTo-JorTargetValue {
    <#
    .SYNOPSIS
        Checks one target value and returns it normalized, or the reason it is refused.
    .DESCRIPTION
        host: a host name (RFC 1123; international names become punycode; one label such as
        'server01' is allowed for the local network) or an IP address. ip: IPv4 in dotted
        notation or IPv6, without zone. cidr: an IP address with a prefix length. url: http or
        https with a valid host, without user name or password. port: 1-65535.
        Spaces, control characters and characters that change the reading direction are refused.
    .OUTPUTS
        PSCustomObject with Value (normalized; an int for port) and Problem ($null when valid).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('host', 'ip', 'cidr', 'url', 'port')]
        [string]
        $Type,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Value
    )

    $refuse = { param($Problem) [pscustomobject]@{ Value = $null; Problem = $Problem } }
    $accept = { param($Normalized) [pscustomobject]@{ Value = $Normalized; Problem = $null } }
    $text = $Value.Trim()
    if ($text -eq '') { return & $refuse 'is leeg.' }
    if ($text.Length -gt 2048) { return & $refuse 'is te lang.' }
    if ($text -match '[\s\p{Cc}\p{Cf}]') { return & $refuse 'bevat spaties of ongeldige tekens.' }

    $parseIp = {
        param([string]$Candidate)
        if ($Candidate -match '^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$') {
            if (@($Matches[1..4] | Where-Object { [int]$_ -gt 255 }).Count -gt 0) { return $null }
            return [System.Net.IPAddress]::Parse($Candidate)
        }
        $address = $null
        if ($Candidate.Contains(':') -and -not $Candidate.Contains('%') -and [System.Net.IPAddress]::TryParse($Candidate, [ref]$address) -and
            $address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
            return $address
        }
        $null
    }
    $parseHost = {
        param([string]$Candidate)
        try {
            $ascii = [System.Globalization.IdnMapping]::new().GetAscii($Candidate.TrimEnd('.')).ToLowerInvariant()
        }
        catch {
            return $null
        }
        $label = '[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?'
        if ($ascii.Length -le 253 -and $ascii -cmatch "^$label(?:\.$label)*$" -and $ascii -cnotmatch '^[0-9.]+$') { return $ascii }
        $null
    }

    switch ($Type) {
        'port' {
            $port = 0
            if ($text -notmatch '^\d{1,5}$' -or -not [int]::TryParse($text, [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
                return & $refuse 'moet een poort van 1 tot en met 65535 zijn.'
            }
            return & $accept $port
        }
        'ip' {
            $address = & $parseIp $text
            if (-not $address) { return & $refuse 'moet een IPv4- of IPv6-adres zijn, bijvoorbeeld 192.168.1.10.' }
            return & $accept $address.ToString()
        }
        'cidr' {
            $parts = $text.Split('/')
            $address = if ($parts.Count -eq 2) { & $parseIp $parts[0] } else { $null }
            $prefix = -1
            $max = if ($address -and $address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) { 128 } else { 32 }
            if (-not $address -or $parts[1] -notmatch '^\d{1,3}$' -or -not [int]::TryParse($parts[1], [ref]$prefix) -or $prefix -gt $max) {
                return & $refuse 'moet een subnet zijn, bijvoorbeeld 192.168.1.0/24.'
            }
            return & $accept "$($address.ToString())/$prefix"
        }
        'host' {
            $address = & $parseIp $text
            if ($address) { return & $accept $address.ToString() }
            $name = & $parseHost $text
            if (-not $name) { return & $refuse 'moet een hostnaam of IP-adres zijn, bijvoorbeeld mail.contoso.nl.' }
            return & $accept $name
        }
        'url' {
            $uri = $null
            if (-not [uri]::TryCreate($text, [UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -notin 'http', 'https') {
                return & $refuse 'moet een adres zijn dat begint met https:// of http://.'
            }
            if ($uri.UserInfo) { return & $refuse 'mag geen gebruikersnaam of wachtwoord bevatten.' }
            $hostName = $uri.IdnHost.Trim('[', ']')
            if (-not ((& $parseIp $hostName) -or (& $parseHost $hostName))) {
                return & $refuse 'heeft geen geldige hostnaam.'
            }
            return & $accept $uri.AbsoluteUri
        }
    }
}
