@{
    # Pode settings for the JorShell server (loaded with Start-PodeServer -ConfigFile).
    Server = @{
        Request = @{
            # Pode stops a request after 30 seconds by default (HTTP 408). Signing in waits for
            # the browser (up to 300 s) and a connection test may take a few minutes.
            Timeout = 330
        }
    }
}
