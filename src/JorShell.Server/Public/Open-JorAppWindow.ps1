function Open-JorAppWindow {
    <#
    .SYNOPSIS
        Opens JorShell in its own app window and returns the browser process to watch.
    .DESCRIPTION
        Starts Microsoft Edge (or Chrome) in app mode: a window of its own with its own taskbar
        button, without tabs or address bar. The browser uses a profile of its own under
        ProfilePath, so its process ends when the last JorShell window closes; the server
        watches that process and stops with it.
        When the browser of that profile already runs (a second JorShell, or a window left
        open), it opens the new window itself and that process is returned.
        Without Edge or Chrome the default browser opens the URL and nothing is returned.
    .PARAMETER Url
        The sign-in link of this server.
    .PARAMETER ProfilePath
        Folder for the browser profile of the app window.
    .OUTPUTS
        System.Diagnostics.Process, or nothing when the default browser was used.
    .EXAMPLE
        Open-JorAppWindow -Url 'http://127.0.0.1:8765/auth?token=...' -ProfilePath .\data\browser
    #>
    [CmdletBinding()]
    [OutputType([System.Diagnostics.Process])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^http://127\.0\.0\.1:\d+/')]
        [string]
        $Url,

        [Parameter(Mandatory)]
        [string]
        $ProfilePath
    )

    # The window must not open before the server takes connections (at most 10 seconds).
    $port = ([uri]$Url).Port
    foreach ($attempt in 1..40) {
        $client = [System.Net.Sockets.TcpClient]::new()
        try {
            $client.Connect([System.Net.IPAddress]::Loopback, $port)
            break
        }
        catch [System.Net.Sockets.SocketException] {
            Start-Sleep -Milliseconds 250
        }
        finally {
            $client.Dispose()
        }
    }

    $browser = Find-JorAppBrowser
    if (-not $browser) {
        # shortcut: a tab in the default browser cannot be watched, so the server runs until it is stopped; add other browsers when colleagues need them.
        Start-Process -FilePath $Url
        return
    }

    # A new profile would sign in to the Windows account and sync the JorShell history: no
    # browser sign-in in this profile.
    $preferences = Join-Path $ProfilePath 'Default' 'Preferences'
    if (-not (Test-Path -LiteralPath $preferences)) {
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $preferences) -Force
        Set-Content -LiteralPath $preferences -Value '{"signin":{"allowed":false},"browser":{"has_seen_welcome_page":true}}' -Encoding utf8NoBOM
    }
    $running = Get-JorAppWindow -ProfilePath $ProfilePath
    $arguments = @(
        "--user-data-dir=`"$ProfilePath`"", "--app=$Url", '--window-size=1440,900'
        '--no-first-run', '--no-default-browser-check', '--disable-sync'
    )
    $process = Start-Process -FilePath $browser -ArgumentList $arguments -PassThru
    if ($running) {
        return $running
    }
    $record = @{ id = $process.Id; started = $process.StartTime.ToUniversalTime().Ticks } | ConvertTo-Json -Compress
    Set-Content -LiteralPath (Join-Path $ProfilePath 'jorshell-window.json') -Value $record -Encoding utf8
    $process
}
