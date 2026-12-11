function Find-JorFreePort {
    <#
    .SYNOPSIS
        Returns the first free TCP port on 127.0.0.1, starting at the preferred port.
    .DESCRIPTION
        Start-JorShell.ps1 uses this when the configured port is taken, for example by a second
        JorShell. Only 127.0.0.1 is checked: JorShell never listens on another address.
    .PARAMETER PreferredPort
        Port to try first.
    .PARAMETER MaxAttempts
        Number of consecutive ports to try. Default 20.
    .EXAMPLE
        Find-JorFreePort -PreferredPort 8765
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        [ValidateRange(1024, 65535)]
        [int]
        $PreferredPort,

        [ValidateRange(1, 200)]
        [int]
        $MaxAttempts = 20
    )

    $last = [Math]::Min(65535, $PreferredPort + $MaxAttempts - 1)
    foreach ($port in $PreferredPort..$last) {
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $port)
        try {
            $listener.Start()
            return $port
        }
        catch [System.Net.Sockets.SocketException] {
            continue
        }
        finally {
            $listener.Stop()
        }
    }
    throw "Geen vrije poort gevonden tussen $PreferredPort en $last."
}
