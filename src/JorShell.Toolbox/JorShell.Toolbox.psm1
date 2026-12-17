Set-StrictMode -Version 3.0

# Helpers of the Toolbox (docs/plans/FASE_2_PLAN.md, part A). Tools connect only through these
# functions: each checks the destination first (Assert-JorToolDestination) and stops at a time
# limit. Invoke-JorActionCore imports this module in the process of a tool run only, never in the
# server threads, so starting JorShell does not pay for it.
if (-not (Get-Command Assert-JorToolDestination -ErrorAction SilentlyContinue)) {
    throw 'JorShell.Toolbox heeft JorShell.Core nodig: importeer die eerst.'
}

$script:JorDnsResolvers = [ordered]@{
    'system'        = 'Systeem'
    '1.1.1.1'       = 'Cloudflare (1.1.1.1)'
    '8.8.8.8'       = 'Google (8.8.8.8)'
    '9.9.9.9'       = 'Quad9 (9.9.9.9)'
    'authoritative' = 'Autoritatief'
}
$script:JorDnsTypes = @('A', 'AAAA', 'CNAME', 'MX', 'TXT', 'NS', 'SOA', 'SRV', 'PTR', 'CAA')
# Servers that speak first: only for these ports a banner is read, and only its first line.
$script:JorBannerPorts = @(21, 22, 25, 587)
$script:JorRedirectCodes = @(301, 302, 303, 307, 308)

function Invoke-JorDnsQuery {
    # Resolve-DnsName has no time limit of its own: run it in a separate pipeline and stop waiting.
    param([string]$Name, [string]$Type, [string]$Server, [int]$TimeoutMs)

    $ps = [powershell]::Create()
    $null = $ps.AddCommand('Resolve-DnsName').AddParameter('Name', $Name).AddParameter('Type', $Type).AddParameter('DnsOnly')
    if ($Server) { $null = $ps.AddParameter('Server', $Server) }
    $async = $ps.BeginInvoke()
    if (-not $async.AsyncWaitHandle.WaitOne($TimeoutMs)) {
        $null = $ps.BeginStop($null, $null)
        return @{ Records = @(); Error = 'timeout' }
    }
    try {
        $records = @($ps.EndInvoke($async))
        $problem = if ($ps.Streams.Error.Count -gt 0) { $ps.Streams.Error[0] } else { $null }
        @{ Records = $records; Error = $problem }
    }
    catch {
        @{ Records = @(); Error = $_ }
    }
    finally {
        $ps.Dispose()
    }
}

function Get-JorSystemDnsServer {
    $servers = @([System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
            Where-Object { $_.OperationalStatus -eq 'Up' -and $_.NetworkInterfaceType -ne 'Loopback' } |
            ForEach-Object { $_.GetIPProperties().DnsAddresses } | Where-Object { -not $_.IsIPv6SiteLocal })
    $first = @($servers | Where-Object AddressFamily -EQ 'InterNetwork') + $servers | Select-Object -First 1
    if ($first) { $first.ToString() } else { $null }
}

function Invoke-JorCaaQuery {
    # Resolve-DnsName knows no CAA (type 257, RFC 8659): one UDP question, answer parsed here.
    param([string]$Name, [string]$Server, [int]$TimeoutMs)

    $id = Get-Random -Minimum 1 -Maximum 65535
    $query = [System.Collections.Generic.List[byte]]::new()
    $query.AddRange([byte[]]@(([int]$id -shr 8), ([int]$id -band 255), 1, 0, 0, 1, 0, 0, 0, 0, 0, 0))
    foreach ($label in $Name.TrimEnd('.').Split('.')) {
        $query.Add([byte]$label.Length)
        $query.AddRange([System.Text.Encoding]::ASCII.GetBytes($label))
    }
    $query.AddRange([byte[]]@(0, 1, 1, 0, 1))
    $udp = [System.Net.Sockets.UdpClient]::new()
    try {
        $udp.Client.ReceiveTimeout = $TimeoutMs
        $udp.Connect($Server, 53)
        $null = $udp.Send($query.ToArray(), $query.Count)
        $remote = [System.Net.IPEndPoint]::new([System.Net.IPAddress]::Any, 0)
        try { $answer = $udp.Receive([ref]$remote) }
        catch { return @{ Records = @(); Error = 'timeout' } }
    }
    finally {
        $udp.Dispose()
    }
    ConvertFrom-JorCaaAnswer -Answer $answer -Id $id -Name $Name
}

function ConvertFrom-JorCaaAnswer {
    param([byte[]]$Answer, [int]$Id, [string]$Name)

    if ($Answer.Length -lt 12 -or (([int]$Answer[0] -shl 8) + $Answer[1]) -ne $Id) { return @{ Records = @(); Error = 'invalid' } }
    $rcode = $Answer[3] -band 15
    if ($rcode -eq 3) { return @{ Records = @(); Error = 'nxdomain' } }
    if ($rcode -ne 0) { return @{ Records = @(); Error = "rcode $rcode" } }
    $skipName = {
        param([int]$At)
        while ($At -lt $Answer.Length) {
            $length = $Answer[$At]
            if ($length -eq 0) { return $At + 1 }
            if (($length -band 192) -eq 192) { return $At + 2 }
            $At += $length + 1
        }
        $At
    }
    $at = & $skipName 12
    $at += 4
    $count = ([int]$Answer[6] -shl 8) + $Answer[7]
    $records = for ($i = 0; $i -lt $count -and $at -lt $Answer.Length; $i++) {
        $at = & $skipName $at
        if ($at + 10 -gt $Answer.Length) { break }
        $type = ([int]$Answer[$at] -shl 8) + $Answer[$at + 1]
        $ttl = ([long]$Answer[$at + 4] -shl 24) + ([long]$Answer[$at + 5] -shl 16) + ([long]$Answer[$at + 6] -shl 8) + $Answer[$at + 7]
        $length = ([int]$Answer[$at + 8] -shl 8) + $Answer[$at + 9]
        $data = $at + 10
        $at = $data + $length
        if ($type -ne 257 -or $length -lt 2 -or $at -gt $Answer.Length) { continue }
        $tagLength = $Answer[$data + 1]
        $tag = [System.Text.Encoding]::ASCII.GetString($Answer, $data + 2, $tagLength)
        $value = [System.Text.Encoding]::ASCII.GetString($Answer, $data + 2 + $tagLength, $length - 2 - $tagLength)
        [pscustomobject]@{ Name = $Name; Type = 'CAA'; TTL = $ttl; Section = 'Answer'; Flags = $Answer[$data]; Tag = $tag; Value = $value }
    }
    @{ Records = @($records); Error = $null }
}

function ConvertTo-JorDnsRecordData {
    param($Record)

    switch ([string]$Record.Type) {
        'A' { return [string]$Record.IP4Address }
        'AAAA' { return [string]$Record.IP6Address }
        { $_ -in 'CNAME', 'NS', 'PTR' } { return [string]$Record.NameHost }
        'MX' { return "$($Record.Preference) $($Record.NameExchange)" }
        'TXT' { return (@($Record.Strings) -join '') }
        'SOA' { return "$($Record.PrimaryServer) $($Record.NameAdministrator) $($Record.SerialNumber)" }
        'SRV' { return "$($Record.Priority) $($Record.Weight) $($Record.Port) $($Record.NameTarget)" }
        'CAA' { return "$($Record.Flags) $($Record.Tag) ""$($Record.Value)""" }
    }
    [string]$Record
}

function Find-JorAuthoritativeServer {
    # The name servers of the zone: walk up from the name until a level answers with NS records.
    param([string]$Name, [int]$TimeoutMs)

    $labels = $Name.TrimEnd('.').Split('.')
    for ($i = 0; $i -lt $labels.Count - 1; $i++) {
        $zone = $labels[$i..($labels.Count - 1)] -join '.'
        $answer = Invoke-JorDnsQuery -Name $zone -Type NS -TimeoutMs $TimeoutMs
        $servers = @($answer.Records | Where-Object { [string]$_.Type -eq 'NS' -and [string]$_.Section -eq 'Answer' } | ForEach-Object { [string]$_.NameHost } | Sort-Object)
        if ($servers.Count -gt 0) { return $servers[0] }
    }
    $null
}

function Resolve-JorDns {
    <#
    .SYNOPSIS
        Asks one resolver for the records of one name and type, with the TTL.
    .DESCRIPTION
        Checks the name as destination first. Resolver: system (the DNS servers of this
        computer), 1.1.1.1, 8.8.8.8, 9.9.9.9 or authoritative (a name server of the zone itself).
        Uses Resolve-DnsName -Server; only CAA, which that cmdlet does not know, is asked with
        one UDP question of its own. Never throws for a DNS answer: Status says what happened.
    .OUTPUTS
        PSCustomObject with name, type, resolver, server, status (ok, nodata, nxdomain, timeout
        or error), message, records (name, type, ttl, data) and durationMs.
    .EXAMPLE
        Resolve-JorDns -JorContext $JorContext -Name contoso.nl -Type MX -Resolver 1.1.1.1
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'DNS is not a plural.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [ValidateSet('A', 'AAAA', 'CNAME', 'MX', 'TXT', 'NS', 'SOA', 'SRV', 'PTR', 'CAA')]
        [string]
        $Type,

        [ValidateSet('system', '1.1.1.1', '8.8.8.8', '9.9.9.9', 'authoritative')]
        [string]
        $Resolver = 'system',

        [ValidateRange(1, 30)]
        [int]
        $TimeoutSeconds = 5
    )

    $checked = Assert-JorToolDestination -JorContext $JorContext -Destination $Name
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $timeoutMs = $TimeoutSeconds * 1000
    $result = [ordered]@{
        name       = $checked
        type       = $Type
        resolver   = $script:JorDnsResolvers[$Resolver]
        server     = $null
        status     = 'ok'
        message    = $null
        records    = @()
        durationMs = 0
    }
    $done = {
        $result.durationMs = [int]$watch.ElapsedMilliseconds
        [pscustomobject]$result
    }

    $server = switch ($Resolver) {
        'system' { $null }
        'authoritative' {
            $ns = Find-JorAuthoritativeServer -Name $checked -TimeoutMs $timeoutMs
            if (-not $ns) {
                $result.status = 'error'
                $result.message = "Geen name server gevonden voor $checked."
                return & $done
            }
            $result.resolver = "Autoritatief ($ns)"
            $ns
        }
        default { $Resolver }
    }
    $result.server = $server

    $answer = if ($Type -eq 'CAA') {
        $ip = if (-not $server) { Get-JorSystemDnsServer }
        elseif ($server -match '^[\d.]+$') { $server }
        else { @((Invoke-JorDnsQuery -Name $server -Type A -TimeoutMs $timeoutMs).Records | Where-Object { [string]$_.Type -eq 'A' } | ForEach-Object { [string]$_.IP4Address }) | Select-Object -First 1 }
        if (-not $ip) { @{ Records = @(); Error = 'Geen DNS-server gevonden om CAA aan te vragen.' } }
        else { Invoke-JorCaaQuery -Name $checked -Server $ip -TimeoutMs $timeoutMs }
    }
    else {
        Invoke-JorDnsQuery -Name $checked -Type $Type -Server $server -TimeoutMs $timeoutMs
    }

    if ($answer.Error) {
        $text = if ($answer.Error -is [System.Management.Automation.ErrorRecord]) { "$($answer.Error.FullyQualifiedErrorId) $($answer.Error.Exception.Message)" } else { [string]$answer.Error }
        if ($text -match 'RCODE_NAME_ERROR|nxdomain|does not exist') {
            $result.status = 'nxdomain'
            $result.message = "$checked bestaat niet (NXDOMAIN)."
        }
        elseif ($text -match 'NO_RECORDS|no records') {
            $result.status = 'nodata'
            $result.message = "$checked heeft geen $Type-records."
        }
        elseif ($text -match 'timeout|TIMEOUT|timed out') {
            $result.status = 'timeout'
            $result.message = "Geen antwoord van $($result.resolver) binnen $TimeoutSeconds seconden."
        }
        else {
            $result.status = 'error'
            $result.message = "De DNS-vraag mislukte: $(($text -split "`n")[0])"
        }
        return & $done
    }

    $result.records = @($answer.Records | Where-Object { [string]$_.Section -eq 'Answer' -and [string]$_.Type -in $script:JorDnsTypes } | ForEach-Object {
            [pscustomobject][ordered]@{ name = ([string]$_.Name).ToLowerInvariant(); type = [string]$_.Type; ttl = [long]$_.TTL; data = ConvertTo-JorDnsRecordData -Record $_ }
        })
    if (@($result.records | Where-Object type -EQ $Type).Count -eq 0) {
        $result.status = 'nodata'
        $result.message = "$checked heeft geen $Type-records, of de naam bestaat niet."
    }
    & $done
}

function Connect-JorTcpSocket {
    param([string]$HostName, [int]$Port, [int]$TimeoutMs, [bool]$ReadBanner)

    $client = [System.Net.Sockets.TcpClient]::new()
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $out = @{ State = 'open'; Address = $null; Banner = $null; Message = $null; DurationMs = 0 }
    try {
        $task = $client.ConnectAsync($HostName, $Port)
        $finished = $false
        try { $finished = $task.Wait($TimeoutMs) }
        catch {
            $socketError = $_.Exception.GetBaseException()
            $code = if ($socketError -is [System.Net.Sockets.SocketException]) { [string]$socketError.SocketErrorCode } else { '' }
            $out.State = switch ($code) {
                'ConnectionRefused' { 'closed' }
                'TimedOut' { 'filtered' }
                default { 'error' }
            }
            $out.Message = $socketError.Message
            return $out
        }
        if (-not $finished) {
            $out.State = 'filtered'
            return $out
        }
        $out.Address = [string]$client.Client.RemoteEndPoint
        if ($ReadBanner) {
            $buffer = [byte[]]::new(512)
            $read = $client.GetStream().ReadAsync($buffer, 0, $buffer.Length)
            if ($read.Wait(2000) -and $read.Result -gt 0) {
                $line = (([System.Text.Encoding]::ASCII.GetString($buffer, 0, $read.Result) -split "`r?`n")[0]) -replace '[^\x20-\x7E]', ''
                $out.Banner = $line.Substring(0, [math]::Min(200, $line.Length))
            }
        }
        $out
    }
    finally {
        $out.DurationMs = [int]$watch.ElapsedMilliseconds
        $client.Dispose()
    }
}

function Test-JorTcpPort {
    <#
    .SYNOPSIS
        Tries TCP connections to at most 10 ports of one host: open, closed or filtered.
    .DESCRIPTION
        Checks the host as destination first. Open: the connection was accepted. Closed: the host
        refused it. Filtered: no answer within the time limit (a firewall drops it). With -Banner
        the first line the server sends is read, only for FTP (21), SSH (22) and SMTP (25, 587).
        Waits 100 ms between ports.
    .OUTPUTS
        One PSCustomObject per port: host, port, state, address, banner, message, durationMs.
    .EXAMPLE
        Test-JorTcpPort -JorContext $JorContext -HostName mail.contoso.nl -Port 25, 587 -Banner
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $HostName,

        [Parameter(Mandatory)]
        [ValidateCount(1, 10)]
        [ValidateRange(1, 65535)]
        [int[]]
        $Port,

        [ValidateRange(1, 30)]
        [int]
        $TimeoutSeconds = 3,

        [switch]
        $Banner
    )

    $checked = Assert-JorToolDestination -JorContext $JorContext -Destination $HostName
    $first = $true
    foreach ($number in @($Port | Select-Object -Unique)) {
        if (-not $first) { Start-Sleep -Milliseconds 100 }
        $first = $false
        $answer = Connect-JorTcpSocket -HostName $checked -Port $number -TimeoutMs ($TimeoutSeconds * 1000) -ReadBanner ($Banner -and $number -in $script:JorBannerPorts)
        [pscustomobject][ordered]@{
            host       = $checked
            port       = $number
            state      = $answer.State
            address    = $answer.Address
            banner     = $answer.Banner
            message    = $answer.Message
            durationMs = $answer.DurationMs
        }
    }
}

$script:JorHttpProbeSource = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Net;
using System.Net.Http;
using System.Net.Security;
using System.Net.Sockets;
using System.Threading;
using System.Threading.Tasks;

namespace JorShell.Toolbox
{
    public sealed class HttpProbeResult
    {
        public int Status;
        public string Reason;
        public string Version;
        public string RemoteAddress;
        public string TlsProtocol;
        public Dictionary<string, string> Headers = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        public double DnsMs, ConnectMs, TlsMs, TtfbMs, TotalMs;
    }

    // One request without redirects, with the time of each phase: DNS and connect in
    // ConnectCallback, TLS done when the handler asks for the plain stream, then the headers.
    public static class HttpProbe
    {
        public static HttpProbeResult Send(string url, string method, int timeoutMs)
        {
            var result = new HttpProbeResult();
            var watch = Stopwatch.StartNew();
            double dnsAt = 0, connectAt = 0, tlsAt = 0;
            var handler = new SocketsHttpHandler
            {
                AllowAutoRedirect = false,
                UseCookies = false,
                UseProxy = false,
                AutomaticDecompression = DecompressionMethods.None,
                ConnectTimeout = TimeSpan.FromMilliseconds(timeoutMs),
                PooledConnectionLifetime = TimeSpan.Zero
            };
            handler.ConnectCallback = async (context, token) =>
            {
                var addresses = await Dns.GetHostAddressesAsync(context.DnsEndPoint.Host, token).ConfigureAwait(false);
                dnsAt = watch.Elapsed.TotalMilliseconds;
                var socket = new Socket(SocketType.Stream, ProtocolType.Tcp) { NoDelay = true };
                try { await socket.ConnectAsync(addresses, context.DnsEndPoint.Port, token).ConfigureAwait(false); }
                catch { socket.Dispose(); throw; }
                connectAt = watch.Elapsed.TotalMilliseconds;
                result.RemoteAddress = socket.RemoteEndPoint == null ? null : socket.RemoteEndPoint.ToString();
                return new NetworkStream(socket, true);
            };
            handler.PlaintextStreamFilter = (context, token) =>
            {
                tlsAt = watch.Elapsed.TotalMilliseconds;
                var ssl = context.PlaintextStream as SslStream;
                if (ssl != null) { result.TlsProtocol = ssl.SslProtocol.ToString(); }
                return new ValueTask<System.IO.Stream>(context.PlaintextStream);
            };
            using (var client = new HttpClient(handler) { Timeout = TimeSpan.FromMilliseconds(timeoutMs) })
            using (var request = new HttpRequestMessage(new HttpMethod(method), url))
            {
                request.Headers.TryAddWithoutValidation("User-Agent", "JorShell-Toolbox/1.0");
                using (var response = client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead).GetAwaiter().GetResult())
                {
                    double headersAt = watch.Elapsed.TotalMilliseconds;
                    result.Status = (int)response.StatusCode;
                    result.Reason = response.ReasonPhrase;
                    result.Version = response.Version.ToString();
                    foreach (var header in response.Headers) { result.Headers[header.Key] = string.Join(", ", header.Value); }
                    foreach (var header in response.Content.Headers) { result.Headers[header.Key] = string.Join(", ", header.Value); }
                    if (tlsAt == 0) { tlsAt = connectAt; }
                    result.DnsMs = Math.Round(dnsAt, 1);
                    result.ConnectMs = Math.Round(connectAt - dnsAt, 1);
                    result.TlsMs = Math.Round(tlsAt - connectAt, 1);
                    result.TtfbMs = Math.Round(headersAt - tlsAt, 1);
                    result.TotalMs = Math.Round(headersAt, 1);
                }
            }
            return result;
        }
    }
}
'@

function Send-JorHttpRequest {
    param([string]$Url, [string]$Method, [int]$TimeoutMs)

    # shortcut: compiled on first use (about a second); cache the assembly on disk if that starts to matter.
    if (-not ('JorShell.Toolbox.HttpProbe' -as [type])) { Add-Type -TypeDefinition $script:JorHttpProbeSource }
    try {
        $answer = [JorShell.Toolbox.HttpProbe]::Send($Url, $Method, $TimeoutMs)
        $headers = [ordered]@{}
        foreach ($key in @($answer.Headers.Keys | Sort-Object)) { $headers[$key.ToLowerInvariant()] = $answer.Headers[$key] }
        @{
            Status        = $answer.Status
            Reason        = $answer.Reason
            Version       = $answer.Version
            RemoteAddress = $answer.RemoteAddress
            TlsProtocol   = $answer.TlsProtocol
            Headers       = $headers
            Timings       = [ordered]@{ dnsMs = $answer.DnsMs; connectMs = $answer.ConnectMs; tlsMs = $answer.TlsMs; ttfbMs = $answer.TtfbMs; totalMs = $answer.TotalMs }
            Error         = $null
        }
    }
    catch {
        $base = $_.Exception.GetBaseException()
        $message = if ($base -is [System.TimeoutException] -or $base -is [System.Threading.Tasks.TaskCanceledException] -or $base -is [System.OperationCanceledException]) {
            "Geen antwoord binnen $([int]($TimeoutMs / 1000)) seconden."
        }
        elseif ($base -is [System.Security.Authentication.AuthenticationException]) { "De TLS-verbinding mislukte: $($base.Message)" }
        else { $base.Message }
        @{ Status = 0; Reason = $null; Version = $null; RemoteAddress = $null; TlsProtocol = $null; Headers = [ordered]@{}; Timings = $null; Error = $message }
    }
}

function Invoke-JorHttpProbe {
    <#
    .SYNOPSIS
        Requests a URL and follows its redirects one step at a time, with the time of each phase.
    .DESCRIPTION
        Checks the URL as destination first. Every redirect is one hop with its status, headers
        and the time for DNS, connect, TLS and the first byte (ms). A redirect is followed when
        its host is the host of the URL, a subdomain of it or its parent domain (contoso.nl and
        www.contoso.nl), or a destination of the manifest; otherwise the chain stops there and
        StoppedReason says why. At most MaxRedirects redirects, and never the same URL twice.
        No proxy is used: the probe measures the direct connection.
    .OUTPUTS
        PSCustomObject with url, hops (url, status, reason, httpVersion, remoteAddress,
        tlsProtocol, headers, timings, location, error) and stoppedReason.
    .EXAMPLE
        Invoke-JorHttpProbe -JorContext $JorContext -Url http://contoso.nl
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $Url,

        [ValidateSet('GET', 'HEAD')]
        [string]
        $Method = 'GET',

        [ValidateRange(0, 20)]
        [int]
        $MaxRedirects = 10,

        [ValidateRange(1, 60)]
        [int]
        $TimeoutSeconds = 10
    )

    $origin = Assert-JorToolDestination -JorContext $JorContext -Destination $Url
    $current = ([uri]$Url).AbsoluteUri
    $visited = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $hops = [System.Collections.Generic.List[object]]::new()
    $stopped = $null
    while ($true) {
        $null = $visited.Add($current)
        $answer = Send-JorHttpRequest -Url $current -Method $Method -TimeoutMs ($TimeoutSeconds * 1000)
        $location = if ($answer.Headers.Contains('location')) { [string]$answer.Headers['location'] } else { $null }
        $hops.Add([pscustomobject][ordered]@{
                url           = $current
                status        = $answer.Status
                reason        = $answer.Reason
                httpVersion   = $answer.Version
                remoteAddress = $answer.RemoteAddress
                tlsProtocol   = $answer.TlsProtocol
                headers       = $answer.Headers
                timings       = $answer.Timings
                location      = $location
                error         = $answer.Error
            })
        if ($answer.Error -or $answer.Status -notin $script:JorRedirectCodes -or -not $location) { break }
        if ($hops.Count -gt $MaxRedirects) {
            $stopped = "Meer dan $MaxRedirects doorverwijzingen: de keten is gestopt."
            break
        }
        $next = $null
        if (-not [uri]::TryCreate([uri]$current, $location, [ref]$next) -or $next.Scheme -notin 'http', 'https' -or $next.UserInfo) {
            $stopped = "De doorverwijzing naar '$location' is geen geldig http- of https-adres en is niet gevolgd."
            break
        }
        $nextHost = $next.IdnHost.Trim('[', ']').ToLowerInvariant()
        $related = $nextHost -eq $origin -or ($nextHost.Contains('.') -and ($nextHost.EndsWith(".$origin") -or $origin.EndsWith(".$nextHost")))
        if (-not $related) {
            try { $null = Assert-JorToolDestination -JorContext $JorContext -Destination $next.AbsoluteUri }
            catch {
                $stopped = "De doorverwijzing gaat naar een ander domein ($nextHost) en is niet gevolgd. Test dat adres apart als je het wilt controleren."
                break
            }
        }
        if ($visited.Contains($next.AbsoluteUri)) {
            $stopped = "De doorverwijzing gaat terug naar $($next.AbsoluteUri): een lus."
            break
        }
        $current = $next.AbsoluteUri
    }
    [pscustomobject][ordered]@{ url = ([uri]$Url).AbsoluteUri; hops = $hops.ToArray(); stoppedReason = $stopped }
}
