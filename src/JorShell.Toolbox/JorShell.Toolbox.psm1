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

function Invoke-JorPingProbe {
    # One echo request; a function of its own so tests can answer without a network.
    param([string]$HostName, [int]$TimeoutMs, [int]$Size, [int]$Ttl)

    $ping = [System.Net.NetworkInformation.Ping]::new()
    try {
        $options = [System.Net.NetworkInformation.PingOptions]::new($Ttl, $true)
        $reply = $ping.Send($HostName, $TimeoutMs, [byte[]]::new($Size), $options)
        @{ Status = [string]$reply.Status; Address = if ($reply.Address) { [string]$reply.Address } else { $null }; RoundtripMs = [int]$reply.RoundtripTime }
    }
    catch {
        @{ Status = 'Error'; Address = $null; RoundtripMs = 0; Message = $_.Exception.GetBaseException().Message }
    }
    finally {
        $ping.Dispose()
    }
}

function Send-JorPing {
    <#
    .SYNOPSIS
        Sends ICMP echo requests to one host, at most 100, at least 100 ms apart.
    .DESCRIPTION
        Checks the host as destination first. With -Ttl the packets stop after that many hops:
        the router there answers TtlExpired (that is how traceroute works, without admin rights).
        Stops when the run is cancelled (the run process ends).
    .OUTPUTS
        One PSCustomObject per packet: sequence, status (Success, TimedOut, TtlExpired, ...),
        address, rttMs, elapsedMs and message.
    .EXAMPLE
        Send-JorPing -JorContext $JorContext -HostName contoso.nl -Count 4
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

        [ValidateRange(1, 100)]
        [int]
        $Count = 4,

        [ValidateRange(0, 1472)]
        [int]
        $Size = 32,

        [ValidateRange(100, 5000)]
        [int]
        $IntervalMs = 1000,

        [ValidateRange(1, 255)]
        [int]
        $Ttl = 128,

        [ValidateRange(100, 5000)]
        [int]
        $TimeoutMs = 2000
    )

    $target = Assert-JorToolDestination -JorContext $JorContext -Destination $HostName
    for ($i = 1; $i -le $Count; $i++) {
        if ($i -gt 1) { Start-Sleep -Milliseconds $IntervalMs }
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $reply = Invoke-JorPingProbe -HostName $target -TimeoutMs $TimeoutMs -Size $Size -Ttl $Ttl
        [pscustomobject][ordered]@{
            sequence  = $i
            status    = [string]$reply.Status
            address   = $reply.Address
            rttMs     = if ($reply.Status -eq 'Success') { [int]$reply.RoundtripMs } else { $null }
            # A router that answers TtlExpired gives no round trip time of its own: measure it here.
            elapsedMs = [int]$watch.ElapsedMilliseconds
            message   = if ($reply.ContainsKey('Message')) { $reply.Message } else { $null }
        }
    }
}

function Invoke-JorTlsHandshake {
    # One TLS handshake; returns the certificate, the chain errors and the protocol, or an error.
    # Synchronous on purpose: the validation callback then runs on this thread, which has a runspace.
    param([string]$HostName, [int]$Port, [System.Security.Authentication.SslProtocols]$Protocol, [int]$TimeoutMs)

    $client = [System.Net.Sockets.TcpClient]::new()
    $state = @{ Errors = 'None'; Certificate = $null }
    try {
        if (-not $client.ConnectAsync($HostName, $Port).Wait($TimeoutMs)) { return @{ Ok = $false; Message = 'Geen antwoord binnen de tijdslimiet.' } }
        $client.ReceiveTimeout = $TimeoutMs
        $client.SendTimeout = $TimeoutMs
        $callback = [System.Net.Security.RemoteCertificateValidationCallback] {
            # Arguments: sender, certificate, chain, errors.
            $state.Errors = [string]$args[3]
            if ($args[1]) { $state.Certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($args[1]) }
            $true
        }
        $ssl = [System.Net.Security.SslStream]::new($client.GetStream(), $false, $callback)
        try {
            $ssl.AuthenticateAsClient($HostName, $null, $Protocol, $false)
            @{ Ok = $true; Protocol = [string]$ssl.SslProtocol; Errors = $state.Errors; Certificate = $state.Certificate }
        }
        finally { $ssl.Dispose() }
    }
    catch {
        @{ Ok = $false; Message = $_.Exception.GetBaseException().Message }
    }
    finally {
        $client.Dispose()
    }
}

function Get-JorTlsCertificate {
    <#
    .SYNOPSIS
        Reads the TLS certificate of a host and port, checks chain, host name and validity, and tries
        TLS 1.0 to 1.3 one by one.
    .DESCRIPTION
        Checks the host as destination first. The chain is built by .NET with revocation checked
        online where possible (OCSP/CRL); a revocation that cannot be checked is reported as such.
    .OUTPUTS
        PSCustomObject with host, port, ok, message, subject, issuer, notBefore, notAfter, daysLeft,
        names (SAN), hostnameMatch, chainOk, chainStatus, chain, protocols and durationMs.
    .EXAMPLE
        Get-JorTlsCertificate -JorContext $JorContext -HostName mail.contoso.nl -Port 443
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

        [ValidateRange(1, 65535)]
        [int]
        $Port = 443
    )

    $target = Assert-JorToolDestination -JorContext $JorContext -Destination $HostName
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $result = [ordered]@{ host = $target; port = $Port; ok = $false; message = $null; subject = $null; issuer = $null; notBefore = $null; notAfter = $null; daysLeft = $null
        names = @(); hostnameMatch = $false; chainOk = $false; chainStatus = @(); chain = @(); protocols = [ordered]@{}; durationMs = 0 }
    $first = Invoke-JorTlsHandshake -HostName $target -Port $Port -Protocol ([System.Security.Authentication.SslProtocols]::None) -TimeoutMs 8000
    if (-not $first.Ok -or -not $first.Certificate) {
        $result.message = if ($first.Message) { $first.Message } else { 'De server stuurde geen certificaat.' }
        $result.durationMs = [int]$watch.ElapsedMilliseconds
        return [pscustomobject]$result
    }
    $certificate = $first.Certificate
    $result.ok = $true
    $result.subject = $certificate.Subject
    $result.issuer = $certificate.Issuer
    $result.notBefore = $certificate.NotBefore.ToUniversalTime().ToString('o')
    $result.notAfter = $certificate.NotAfter.ToUniversalTime().ToString('o')
    $result.daysLeft = [int][math]::Floor(($certificate.NotAfter.ToUniversalTime() - [datetime]::UtcNow).TotalDays)
    $san = $certificate.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.17' } | Select-Object -First 1
    $result.names = @(if ($san) { ($san.Format($false) -split ',\s*') | ForEach-Object { $_ -replace '^(DNS[- ]Name|IP Address)=', '' } })
    $result.hostnameMatch = [bool]$certificate.MatchesHostname($target)
    $chain = [System.Security.Cryptography.X509Certificates.X509Chain]::new()
    try {
        $chain.ChainPolicy.RevocationMode = [System.Security.Cryptography.X509Certificates.X509RevocationMode]::Online
        $chain.ChainPolicy.UrlRetrievalTimeout = [timespan]::FromSeconds(5)
        $result.chainOk = $chain.Build($certificate)
        $result.chainStatus = @($chain.ChainStatus | ForEach-Object { [string]$_.Status } | Select-Object -Unique)
        $result.chain = @($chain.ChainElements | ForEach-Object { $_.Certificate.Subject })
    }
    finally { $chain.Dispose() }
    foreach ($protocol in @(@('TLS 1.0', 'Tls'), @('TLS 1.1', 'Tls11'), @('TLS 1.2', 'Tls12'), @('TLS 1.3', 'Tls13'))) {
        $answer = Invoke-JorTlsHandshake -HostName $target -Port $Port -Protocol ([System.Security.Authentication.SslProtocols]$protocol[1]) -TimeoutMs 5000
        $result.protocols[$protocol[0]] = [bool]$answer.Ok
    }
    $result.durationMs = [int]$watch.ElapsedMilliseconds
    [pscustomobject]$result
}

function Get-JorLocalNetwork {
    <#
    .SYNOPSIS
        The network of this computer: active adapters with addresses, gateway, DNS servers and MTU,
        VPN adapters, whether the gateways answer, whether DNS works, and the proxy.
    .DESCRIPTION
        Pings only the default gateways of this computer (not a destination of the user) and asks the
        system resolver for one well-known name. Reads the proxy that .NET uses for an https site.
    .OUTPUTS
        PSCustomObject with adapters, gateways (address, reachable, rttMs), dns (ok, message) and proxy.
    .EXAMPLE
        Get-JorLocalNetwork
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $adapters = @([System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
            Where-Object { $_.OperationalStatus -eq 'Up' -and $_.NetworkInterfaceType -ne 'Loopback' } | ForEach-Object {
                $properties = $_.GetIPProperties()
                $mtu = $null
                try { $mtu = $properties.GetIPv4Properties().Mtu } catch { $mtu = $null }
                [pscustomobject][ordered]@{
                    name      = $_.Name
                    type      = [string]$_.NetworkInterfaceType
                    speedMbps = [long]($_.Speed / 1000000)
                    addresses = @($properties.UnicastAddresses | ForEach-Object { "$($_.Address)/$($_.PrefixLength)" })
                    gateways  = @($properties.GatewayAddresses | ForEach-Object { [string]$_.Address } | Where-Object { $_ -and $_ -ne '0.0.0.0' -and $_ -ne '::' })
                    dns       = @($properties.DnsAddresses | ForEach-Object { [string]$_ })
                    mtu       = $mtu
                    vpn       = $_.NetworkInterfaceType -in 'Ppp', 'Tunnel' -or "$($_.Name) $($_.Description)" -match 'VPN|TAP-|WireGuard|AnyConnect|GlobalProtect|Fortinet|OpenVPN|Zscaler'
                }
            })
    $gateways = @($adapters.gateways | Select-Object -Unique | ForEach-Object {
            $reply = Invoke-JorPingProbe -HostName $_ -TimeoutMs 1500 -Size 32 -Ttl 64
            [pscustomobject][ordered]@{ address = $_; reachable = $reply.Status -eq 'Success'; rttMs = if ($reply.Status -eq 'Success') { [int]$reply.RoundtripMs } else { $null } }
        })
    $dns = try {
        $null = Resolve-DnsName -Name 'www.microsoft.com' -Type A -DnsOnly -QuickTimeout -ErrorAction Stop
        [pscustomobject]@{ ok = $true; message = 'www.microsoft.com is opgezocht via de DNS-servers van deze computer.' }
    }
    catch {
        [pscustomobject]@{ ok = $false; message = $_.Exception.Message }
    }
    $site = [uri]'https://www.microsoft.com/'
    $proxy = [System.Net.Http.HttpClient]::DefaultProxy.GetProxy($site)
    [pscustomobject][ordered]@{
        adapters = $adapters
        gateways = $gateways
        dns      = $dns
        proxy    = if ($proxy -and $proxy -ne $site) { [string]$proxy } else { $null }
    }
}

$script:JorWlanApi = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
namespace JorShell {
public static class WlanApi {
    [DllImport("wlanapi.dll")] static extern uint WlanOpenHandle(uint version, IntPtr reserved, out uint negotiated, out IntPtr handle);
    [DllImport("wlanapi.dll")] static extern uint WlanCloseHandle(IntPtr handle, IntPtr reserved);
    [DllImport("wlanapi.dll")] static extern uint WlanEnumInterfaces(IntPtr handle, IntPtr reserved, out IntPtr list);
    [DllImport("wlanapi.dll")] static extern uint WlanQueryInterface(IntPtr handle, ref Guid iface, int opCode, IntPtr reserved, out int size, out IntPtr data, IntPtr type);
    [DllImport("wlanapi.dll")] static extern uint WlanGetNetworkBssList(IntPtr handle, ref Guid iface, IntPtr ssid, int bssType, bool secure, IntPtr reserved, out IntPtr list);
    [DllImport("wlanapi.dll")] static extern void WlanFreeMemory(IntPtr memory);

    public class Status {
        public string Interface; public string State; public string Ssid; public string Bssid; public int SignalQuality;
        public int Rssi; public int Channel; public int FrequencyMHz; public string PhyType; public uint RxRateKbps; public uint TxRateKbps;
        public string Authentication; public string Cipher; public int NetworksOnChannel;
    }

    static readonly string[] States = { "niet gereed", "verbonden", "ad-hoc", "verbinding verbreken", "niet verbonden", "verbinden", "zoeken", "authenticeren" };
    static readonly Dictionary<int, string> Phy = new Dictionary<int, string> { {4, "802.11a"}, {5, "802.11b"}, {6, "802.11g"}, {7, "802.11n (Wi-Fi 4)"}, {8, "802.11ac (Wi-Fi 5)"}, {10, "802.11ax (Wi-Fi 6/6E)"}, {11, "802.11be (Wi-Fi 7)"} };
    static readonly Dictionary<int, string> Auth = new Dictionary<int, string> { {1, "Open"}, {2, "Gedeelde sleutel"}, {3, "WPA"}, {4, "WPA-PSK"}, {6, "WPA2"}, {7, "WPA2-PSK"}, {8, "WPA3"}, {9, "WPA3-SAE"}, {10, "OWE"} };
    static readonly Dictionary<int, string> Ciphers = new Dictionary<int, string> { {0, "Geen"}, {1, "WEP-40"}, {2, "TKIP"}, {4, "CCMP (AES)"}, {5, "WEP-104"}, {8, "GCMP (AES)"}, {9, "GCMP-256"} };

    static int ChannelOf(int mhz) {
        if (mhz >= 2412 && mhz <= 2472) return (mhz - 2407) / 5;
        if (mhz == 2484) return 14;
        if (mhz >= 5955) return (mhz - 5950) / 5;
        if (mhz >= 5000) return (mhz - 5000) / 5;
        return 0;
    }

    public static List<Status> Read() {
        var result = new List<Status>();
        IntPtr handle; uint negotiated;
        uint error = WlanOpenHandle(2, IntPtr.Zero, out negotiated, out handle);
        if (error != 0) throw new System.ComponentModel.Win32Exception((int)error);
        try {
            IntPtr list;
            error = WlanEnumInterfaces(handle, IntPtr.Zero, out list);
            if (error != 0) throw new System.ComponentModel.Win32Exception((int)error);
            try {
                int count = Marshal.ReadInt32(list);
                for (int i = 0; i < count; i++) {
                    // WLAN_INTERFACE_INFO: GUID (16), description (256 WCHAR), state (4).
                    IntPtr item = list + 8 + i * (16 + 512 + 4);
                    var guid = Marshal.PtrToStructure<Guid>(item);
                    var status = new Status { Interface = Marshal.PtrToStringUni(item + 16), State = States[Math.Min(Marshal.ReadInt32(item + 16 + 512), States.Length - 1)] };
                    result.Add(status);
                    int size; IntPtr data;
                    // wlan_intf_opcode_current_connection = 7
                    if (WlanQueryInterface(handle, ref guid, 7, IntPtr.Zero, out size, out data, IntPtr.Zero) != 0) continue;
                    try {
                        // WLAN_CONNECTION_ATTRIBUTES: state 4, mode 4, profile 512, then WLAN_ASSOCIATION_ATTRIBUTES.
                        IntPtr assoc = data + 4 + 4 + 512;
                        int ssidLength = Marshal.ReadInt32(assoc);
                        byte[] ssid = new byte[Math.Min(ssidLength, 32)];
                        Marshal.Copy(assoc + 4, ssid, 0, ssid.Length);
                        status.Ssid = System.Text.Encoding.UTF8.GetString(ssid);
                        IntPtr afterSsid = assoc + 36;
                        // bssType 4, then BSSID 6 bytes, then 2 bytes padding.
                        byte[] bssid = new byte[6];
                        Marshal.Copy(afterSsid + 4, bssid, 0, 6);
                        status.Bssid = BitConverter.ToString(bssid).Replace('-', ':').ToLowerInvariant();
                        int phy = Marshal.ReadInt32(afterSsid + 12);
                        status.PhyType = Phy.ContainsKey(phy) ? Phy[phy] : "type " + phy;
                        status.SignalQuality = Marshal.ReadInt32(afterSsid + 20);
                        status.RxRateKbps = (uint)Marshal.ReadInt32(afterSsid + 24);
                        status.TxRateKbps = (uint)Marshal.ReadInt32(afterSsid + 28);
                        // WLAN_SECURITY_ATTRIBUTES after the association: enabled 4, 802.1X 4, auth 4, cipher 4.
                        IntPtr security = afterSsid + 32;
                        int auth = Marshal.ReadInt32(security + 8);
                        int cipher = Marshal.ReadInt32(security + 12);
                        status.Authentication = Auth.ContainsKey(auth) ? Auth[auth] : "type " + auth;
                        status.Cipher = Ciphers.ContainsKey(cipher) ? Ciphers[cipher] : "type " + cipher;
                    }
                    finally { WlanFreeMemory(data); }
                    IntPtr bssList;
                    if (WlanGetNetworkBssList(handle, ref guid, IntPtr.Zero, 3, false, IntPtr.Zero, out bssList) != 0) continue;
                    try {
                        // WLAN_BSS_LIST: total size 4, count 4, then WLAN_BSS_ENTRY of 360 bytes each:
                        // SSID 36, PHY id 4, BSSID 6 at 40, BSS type at 48, PHY type 52, RSSI 56, ..., centre frequency (kHz) at 92.
                        int entries = Marshal.ReadInt32(bssList + 4);
                        var frequencies = new List<int>();
                        for (int e = 0; e < entries; e++) {
                            IntPtr entry = bssList + 8 + e * 360;
                            byte[] mac = new byte[6];
                            Marshal.Copy(entry + 40, mac, 0, 6);
                            int mhz = Marshal.ReadInt32(entry + 92) / 1000;
                            frequencies.Add(mhz);
                            if (BitConverter.ToString(mac).Replace('-', ':').ToLowerInvariant() == status.Bssid) {
                                status.Rssi = Marshal.ReadInt32(entry + 56);
                                status.FrequencyMHz = mhz;
                                status.Channel = ChannelOf(mhz);
                            }
                        }
                        foreach (int mhz in frequencies) if (status.Channel > 0 && ChannelOf(mhz) == status.Channel) status.NetworksOnChannel++;
                    }
                    finally { WlanFreeMemory(bssList); }
                }
            }
            finally { WlanFreeMemory(list); }
        }
        finally { WlanCloseHandle(handle, IntPtr.Zero); }
        return result;
    }
}
}
'@

function Get-JorWifiStatus {
    <#
    .SYNOPSIS
        The Wi-Fi adapters of this computer and their connection: network, signal (quality and
        RSSI), channel and band, standard, speeds, security, and networks on the same channel.
    .DESCRIPTION
        Reads the Native Wifi API (wlanapi.dll), the same in every Windows language. Throws a clear
        message when there is no Wi-Fi adapter or the WLAN service is off.
    .OUTPUTS
        One PSCustomObject per adapter.
    .EXAMPLE
        Get-JorWifiStatus
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    if (-not ('JorShell.WlanApi' -as [type])) { Add-Type -TypeDefinition $script:JorWlanApi -Language CSharp }
    try {
        $adapters = [JorShell.WlanApi]::Read()
    }
    catch {
        throw "Wi-Fi is niet uit te lezen: geen Wi-Fi-adapter, of de WLAN-service (WLAN AutoConfig) staat uit. ($($_.Exception.GetBaseException().Message))"
    }
    foreach ($adapter in $adapters) {
        [pscustomobject][ordered]@{
            adapter           = $adapter.Interface
            state             = $adapter.State
            ssid              = $adapter.Ssid
            bssid             = $adapter.Bssid
            signalQuality     = $adapter.SignalQuality
            rssi              = if ($adapter.Rssi) { $adapter.Rssi } else { $null }
            channel           = if ($adapter.Channel) { $adapter.Channel } else { $null }
            band              = if ($adapter.FrequencyMHz -ge 5925) { '6 GHz' } elseif ($adapter.FrequencyMHz -ge 4900) { '5 GHz' } elseif ($adapter.FrequencyMHz -gt 0) { '2,4 GHz' } else { $null }
            standard          = $adapter.PhyType
            receiveMbps       = [math]::Round($adapter.RxRateKbps / 1000, 1)
            transmitMbps      = [math]::Round($adapter.TxRateKbps / 1000, 1)
            authentication    = $adapter.Authentication
            cipher            = $adapter.Cipher
            networksOnChannel = $adapter.NetworksOnChannel
        }
    }
}

function Send-JorHttpTextRequest {
    # One GET without redirects that reads the body; a function of its own so tests can answer without a network.
    param([string]$Url, [string]$Accept, [int]$TimeoutMs, [int]$MaxBytes)

    $handler = [System.Net.Http.SocketsHttpHandler]::new()
    $handler.AllowAutoRedirect = $false
    $handler.UseCookies = $false
    $client = [System.Net.Http.HttpClient]::new($handler)
    $client.Timeout = [timespan]::FromMilliseconds($TimeoutMs)
    # The whole body is read within the time limit, and a larger body is an error, not a half answer.
    $client.MaxResponseContentBufferSize = $MaxBytes
    try {
        $request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, $Url)
        $null = $request.Headers.TryAddWithoutValidation('User-Agent', 'JorShell-Toolbox/1.0')
        if ($Accept) { $null = $request.Headers.TryAddWithoutValidation('Accept', $Accept) }
        $response = $client.SendAsync($request).GetAwaiter().GetResult()
        @{
            Status      = [int]$response.StatusCode
            ContentType = if ($response.Content.Headers.ContentType) { $response.Content.Headers.ContentType.MediaType } else { $null }
            Location    = if ($response.Headers.Location) { [string]$response.Headers.Location } else { $null }
            Body        = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
            Error       = $null
        }
    }
    catch {
        $base = $_.Exception.GetBaseException()
        $message = if ($base -is [System.TimeoutException] -or $base -is [System.Threading.Tasks.TaskCanceledException] -or $base -is [System.OperationCanceledException]) {
            "Geen antwoord binnen $([int]($TimeoutMs / 1000)) seconden."
        }
        elseif ($base.Message -match 'buffer') { "Het antwoord is groter dan $([int]($MaxBytes / 1KB)) kB en is niet gelezen." }
        else { $base.Message }
        @{ Status = 0; ContentType = $null; Location = $null; Body = $null; Error = $message }
    }
    finally {
        $client.Dispose()
    }
}

function Get-JorHttpText {
    <#
    .SYNOPSIS
        Reads the body of a URL (GET), for tools that need data such as JSON or plain text.
    .DESCRIPTION
        Checks the URL as destination first, and every redirect too: a redirect to a host the
        manifest does not allow is not followed. At most MaxRedirects redirects and MaxBytes bytes;
        the system proxy is used, like a browser. Never throws for an HTTP answer: Error says what
        went wrong.
    .OUTPUTS
        PSCustomObject with url (the last one asked), status, contentType, body, error and durationMs.
    .EXAMPLE
        Get-JorHttpText -JorContext $JorContext -Url https://rdap.sidn.nl/domain/sidn.nl -Accept application/rdap+json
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

        [string]
        $Accept,

        [ValidateRange(0, 5)]
        [int]
        $MaxRedirects = 3,

        [ValidateRange(1, 60)]
        [int]
        $TimeoutSeconds = 10,

        [ValidateRange(1KB, 4MB)]
        [int]
        $MaxBytes = 1MB
    )

    $null = Assert-JorToolDestination -JorContext $JorContext -Destination $Url
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $current = ([uri]$Url).AbsoluteUri
    $result = [ordered]@{ url = $current; status = 0; contentType = $null; body = $null; error = $null; durationMs = 0 }
    for ($hop = 0; ; $hop++) {
        $answer = Send-JorHttpTextRequest -Url $current -Accept $Accept -TimeoutMs ($TimeoutSeconds * 1000) -MaxBytes $MaxBytes
        $result.url = $current
        $result.status = $answer.Status
        $result.contentType = $answer.ContentType
        $result.body = $answer.Body
        $result.error = $answer.Error
        if ($answer.Error -or $answer.Status -notin $script:JorRedirectCodes -or -not $answer.Location) { break }
        $next = $null
        if ($hop -ge $MaxRedirects) {
            $result.error = "Meer dan $MaxRedirects doorverwijzingen."
            break
        }
        if (-not [uri]::TryCreate([uri]$current, $answer.Location, [ref]$next) -or $next.Scheme -notin 'http', 'https' -or $next.UserInfo) {
            $result.error = "De doorverwijzing naar '$($answer.Location)' is geen geldig http- of https-adres."
            break
        }
        try { $null = Assert-JorToolDestination -JorContext $JorContext -Destination $next.AbsoluteUri }
        catch {
            $result.error = "De doorverwijzing naar $($next.IdnHost) is niet gevolgd: die host staat niet in het manifest."
            break
        }
        $current = $next.AbsoluteUri
    }
    $result.durationMs = [int]$watch.ElapsedMilliseconds
    [pscustomobject]$result
}

function Send-JorWhoisQuery {
    # One WHOIS question on TCP port 43 (RFC 3912); a function of its own so tests can answer without a network.
    param([string]$Server, [string]$Query, [int]$TimeoutMs, [int]$MaxBytes)

    $client = [System.Net.Sockets.TcpClient]::new()
    try {
        if (-not $client.ConnectAsync($Server, 43).Wait($TimeoutMs)) { return @{ Text = $null; Error = "Geen verbinding met $Server binnen $([int]($TimeoutMs / 1000)) seconden." } }
        $stream = $client.GetStream()
        $stream.ReadTimeout = $TimeoutMs
        $bytes = [System.Text.Encoding]::ASCII.GetBytes("$Query`r`n")
        $stream.Write($bytes, 0, $bytes.Length)
        $buffer = [System.IO.MemoryStream]::new()
        $chunk = [byte[]]::new(4096)
        while ($buffer.Length -lt $MaxBytes -and ($read = $stream.Read($chunk, 0, $chunk.Length)) -gt 0) { $buffer.Write($chunk, 0, $read) }
        @{ Text = [System.Text.Encoding]::UTF8.GetString($buffer.ToArray()); Error = $null }
    }
    catch {
        @{ Text = $null; Error = "De WHOIS-vraag aan $Server mislukte: $($_.Exception.GetBaseException().Message)" }
    }
    finally {
        $client.Dispose()
    }
}

function Invoke-JorWhois {
    <#
    .SYNOPSIS
        Asks a WHOIS server (TCP port 43) about one domain name, for TLDs without RDAP.
    .DESCRIPTION
        Checks the server as destination first. The query is one domain name in ASCII (punycode),
        never free text: the server gets nothing else. Reads at most 64 kB.
    .OUTPUTS
        PSCustomObject with server, query, text, error and durationMs.
    .EXAMPLE
        Invoke-JorWhois -JorContext $JorContext -Server whois.eu -Query europa.eu
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $Server,

        [Parameter(Mandatory)]
        [ValidatePattern('^(?=.{1,253}$)[a-z0-9-]+(\.[a-z0-9-]+)+$')]
        [string]
        $Query,

        [ValidateRange(1, 30)]
        [int]
        $TimeoutSeconds = 10
    )

    $checked = Assert-JorToolDestination -JorContext $JorContext -Destination $Server
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    # DENIC answers only the status unless asked for the technical fields.
    $line = if ($checked -eq 'whois.denic.de') { "-T dn,ace $Query" } else { $Query }
    $answer = Send-JorWhoisQuery -Server $checked -Query $line -TimeoutMs ($TimeoutSeconds * 1000) -MaxBytes 64KB
    [pscustomobject][ordered]@{ server = $checked; query = $Query; text = $answer.Text; error = $answer.Error; durationMs = [int]$watch.ElapsedMilliseconds }
}

function Test-JorDnsBlocklist {
    <#
    .SYNOPSIS
        Asks one DNS blocklist (DNSBL, RFC 5782) whether an IPv4 address is listed.
    .DESCRIPTION
        Checks the zone as destination first; the question itself (the reversed address in front
        of the zone) is built here, so a tool cannot ask anything else. Uses the DNS servers of
        this computer: many lists refuse questions through public resolvers. An answer in
        127.255.255.0/24 means the list refused the question; that is no listing.
    .OUTPUTS
        PSCustomObject with zone, address, status (listed, clean, refused, timeout or error),
        codes, reason, message and durationMs.
    .EXAMPLE
        Test-JorDnsBlocklist -JorContext $JorContext -Zone bl.spamcop.net -Address 203.0.113.5
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $Zone,

        [Parameter(Mandatory)]
        [string]
        $Address,

        [ValidateRange(1, 30)]
        [int]
        $TimeoutSeconds = 5
    )

    $checked = Assert-JorToolDestination -JorContext $JorContext -Destination $Zone
    $ip = $null
    if (-not [System.Net.IPAddress]::TryParse($Address, [ref]$ip) -or $ip.AddressFamily -ne 'InterNetwork') {
        throw "Een blocklist kan alleen een IPv4-adres controleren, niet '$Address'."
    }
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $octets = $ip.GetAddressBytes()
    [array]::Reverse($octets)
    $question = "$($octets -join '.').$checked"
    $result = [ordered]@{ zone = $checked; address = $ip.ToString(); status = 'clean'; codes = @(); reason = $null; message = $null; durationMs = 0 }
    $answer = Invoke-JorDnsQuery -Name $question -Type A -Server $null -TimeoutMs ($TimeoutSeconds * 1000)
    $codes = @($answer.Records | Where-Object { [string]$_.Type -eq 'A' } | ForEach-Object { [string]$_.IP4Address })
    if ($answer.Error) {
        $text = if ($answer.Error -is [System.Management.Automation.ErrorRecord]) { "$($answer.Error.FullyQualifiedErrorId) $($answer.Error.Exception.Message)" } else { [string]$answer.Error }
        if ($text -match 'RCODE_NAME_ERROR|nxdomain|does not exist|NO_RECORDS|no records') { $result.status = 'clean' }
        elseif ($text -match 'timeout|TIMEOUT|timed out') {
            $result.status = 'timeout'
            $result.message = "Geen antwoord van $checked binnen $TimeoutSeconds seconden."
        }
        else {
            $result.status = 'error'
            $result.message = "De DNS-vraag mislukte: $(($text -split "`n")[0])"
        }
    }
    elseif ($codes.Count -gt 0) {
        $result.codes = $codes
        if (@($codes | Where-Object { $_ -like '127.255.255.*' }).Count -gt 0) {
            $result.status = 'refused'
            $result.message = "$checked weigert de vraag ($($codes -join ', ')): vaak omdat de vraag via een publieke resolver of zonder afspraak met de lijst binnenkomt."
        }
        elseif (@($codes | Where-Object { $_ -notlike '127.*' }).Count -gt 0) {
            # A resolver that answers every unknown name (NXDOMAIN hijacking) gives a normal address.
            $result.status = 'error'
            $result.message = "Onverwacht antwoord van $checked ($($codes -join ', ')): de DNS-server van deze computer lijkt onbekende namen om te leiden."
        }
        else {
            $result.status = 'listed'
            $txt = Invoke-JorDnsQuery -Name $question -Type TXT -Server $null -TimeoutMs ($TimeoutSeconds * 1000)
            $reason = @($txt.Records | Where-Object { [string]$_.Type -eq 'TXT' } | ForEach-Object { @($_.Strings) -join '' }) -join ' '
            if ($reason) { $result.reason = $reason.Substring(0, [math]::Min(300, $reason.Length)) }
        }
    }
    $result.durationMs = [int]$watch.ElapsedMilliseconds
    [pscustomobject]$result
}
