function Find-JorAppBrowser {
    <#
    .SYNOPSIS
        Path of a browser that can show JorShell as an app window (Edge, else Chrome), or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    foreach ($name in 'msedge.exe', 'chrome.exe') {
        foreach ($root in 'HKCU:', 'HKLM:') {
            $key = Get-Item -LiteralPath "$root\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$name" -ErrorAction SilentlyContinue
            $path = if ($key) { ([string]$key.GetValue('')).Trim('"') }
            if ($path -and (Test-Path -LiteralPath $path -PathType Leaf)) {
                return $path
            }
        }
    }
}

function Get-JorAppWindow {
    <#
    .SYNOPSIS
        The browser process of the JorShell app window that is open now, or nothing.
    .DESCRIPTION
        Open-JorAppWindow records the browser process of its profile in jorshell-window.json.
        The process only counts while it still runs with the same start time: Windows reuses
        process ids.
    #>
    [CmdletBinding()]
    [OutputType([System.Diagnostics.Process])]
    param(
        [Parameter(Mandatory)]
        [string]
        $ProfilePath
    )

    $file = Join-Path $ProfilePath 'jorshell-window.json'
    if (-not (Test-Path -LiteralPath $file)) {
        return
    }
    try {
        $record = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
        $process = Get-Process -Id ([int]$record.id) -ErrorAction Stop
        if ($process.StartTime.ToUniversalTime().Ticks -eq [long]$record.started) {
            return $process
        }
    }
    catch {
        Write-Verbose "Geen open JorShell-venster: $($_.Exception.Message)"
    }
}
