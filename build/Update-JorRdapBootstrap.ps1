<#
.SYNOPSIS
    Refreshes the RDAP servers of the tool WHOIS / RDAP from the IANA bootstrap registries.
.DESCRIPTION
    Downloads the bootstrap files for domains, IPv4 and IPv6 (RFC 9224), writes the compact copy
    actions/tool.dns.rdap/rdap.json and sets network.destinations in its action.json to exactly
    those hosts plus the WHOIS servers. Run it by hand before a release; the test
    "keeps the RDAP destinations equal to rdap.json" fails when the two drift apart.
.EXAMPLE
    .\build\Update-JorRdapBootstrap.ps1
#>
[CmdletBinding()]
param(
    [string]
    $ToolPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'actions' 'tool.dns.rdap')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# TLDs without RDAP that many Dutch and Belgian customers use: asked with WHOIS on port 43.
$whois = [ordered]@{ be = 'whois.dns.be'; de = 'whois.denic.de'; eu = 'whois.eu'; io = 'whois.nic.io' }

function Get-Bootstrap([string]$Name) {
    $data = Invoke-RestMethod -Uri "https://data.iana.org/rdap/$Name.json" -TimeoutSec 30
    $map = [ordered]@{}
    foreach ($service in $data.services) {
        $url = @($service[1] | Where-Object { $_ -like 'https://*' }) | Select-Object -First 1
        if (-not $url) { continue }
        if (-not $url.EndsWith('/')) { $url += '/' }
        foreach ($key in $service[0]) { $map[([string]$key).ToLowerInvariant()] = $url }
    }
    @{ Publication = [string]$data.publication; Map = $map }
}

$domains = Get-Bootstrap 'dns'
$ipv4 = Get-Bootstrap 'ipv4'
$ipv6 = Get-Bootstrap 'ipv6'
$copy = [ordered]@{
    source      = 'https://data.iana.org/rdap/'
    publication = $domains.Publication
    domains     = $domains.Map
    ipv4        = $ipv4.Map
    ipv6        = $ipv6.Map
    whois       = $whois
}
$utf8 = [System.Text.UTF8Encoding]::new($false)
[System.IO.File]::WriteAllText((Join-Path $ToolPath 'rdap.json'), (ConvertTo-Json $copy -Depth 4 -Compress), $utf8)

$hosts = @(@($domains.Map.Values) + @($ipv4.Map.Values) + @($ipv6.Map.Values) | ForEach-Object { ([uri]$_).IdnHost.ToLowerInvariant() }) + @($whois.Values) |
    Sort-Object -Unique
$manifestFile = Join-Path $ToolPath 'action.json'
$manifest = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json -AsHashtable
$manifest.network = [ordered]@{ destinations = $hosts }
[System.IO.File]::WriteAllText($manifestFile, (ConvertTo-Json $manifest -Depth 8), $utf8)
"rdap.json: $($domains.Map.Count) TLD's, $($ipv4.Map.Count) IPv4- en $($ipv6.Map.Count) IPv6-blokken; $($hosts.Count) bestemmingen in action.json."
