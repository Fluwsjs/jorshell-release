function Write-JorLog {
    <#
    .SYNOPSIS
        Writes a structured log entry for JorShell actions and modules.
    .DESCRIPTION
        Actions never use Write-Host. They log through Write-JorLog, which:
        - passes a structured entry (timestamp, level, message, data) to every registered
          log handler (see Register-JorLogHandler), for example the live log of a run;
        - writes a readable line to the Information stream (tags 'JorLog' and the level),
          so console users see it with -InformationAction Continue.
        Values in -Data whose key looks like a secret are masked before any handler sees them.
    .PARAMETER Message
        The log text. Shown to the user, so write it in Dutch.
    .PARAMETER Level
        Info, Warn or Error.
    .PARAMETER Data
        Optional structured context. Secret-looking keys are masked.
    .EXAMPLE
        Write-JorLog -Level Warn -Message "Gebruiker $upn heeft geen licentie."
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [AllowEmptyString()]
        [string]
        $Message,

        [ValidateSet('Info', 'Warn', 'Error')]
        [string]
        $Level = 'Info',

        [System.Collections.IDictionary]
        $Data
    )

    # camelCase keys: entries are serialized as-is to JSONL and to the web UI.
    $entry = [pscustomobject]@{
        timestamp = [datetime]::UtcNow.ToString('o')
        level     = $Level
        message   = $Message
        data      = if ($Data) { ConvertTo-JorRedactedValue -InputObject $Data } else { $null }
    }

    $rank = @{ Info = 0; Warn = 1; Error = 2 }
    foreach ($handler in @($script:JorLogHandlers.Values)) {
        if ($rank[$Level] -lt $rank[$handler.MinimumLevel]) {
            continue
        }
        try {
            if ($handler.Kind -eq 'Path') {
                Add-JorJsonLine -Path $handler.Path -Line ($entry | ConvertTo-Json -Compress -Depth 10) -MutexName $handler.MutexName
            }
            else {
                & $handler.ScriptBlock $entry
            }
        }
        catch {
            Write-Warning ("Loghandler '{0}' gaf een fout: {1}" -f $handler.Name, $_.Exception.Message)
        }
    }

    $line = '[{0}] {1,-5} {2}' -f [datetime]::Now.ToString('HH:mm:ss'), $Level.ToUpperInvariant(), $Message
    Write-Information -MessageData $line -Tags @('JorLog', $Level)
}
