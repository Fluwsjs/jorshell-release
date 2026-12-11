function Register-JorLogHandler {
    <#
    .SYNOPSIS
        Registers a destination for Write-JorLog entries in the current runspace.
    .DESCRIPTION
        A handler is either a script block that receives each log entry as its first argument,
        or a file path to which every entry is appended as one JSON line. Registering a handler
        with an existing name replaces it.
    .PARAMETER Name
        Unique handler name, for example 'RunLog' or 'AppLog'.
    .PARAMETER ScriptBlock
        Script block invoked as: & $ScriptBlock $entry
    .PARAMETER Path
        JSONL file to append entries to. The folder is created when needed.
    .PARAMETER MinimumLevel
        Lowest level passed to this handler. Default Info.
    .EXAMPLE
        Register-JorLogHandler -Name AppLog -Path (Join-Path (Get-JorConfig).LogPath 'jorshell.jsonl')
    .EXAMPLE
        Register-JorLogHandler -Name Collect -ScriptBlock { param($Entry) $script:entries.Add($Entry) }
    #>
    [CmdletBinding(DefaultParameterSetName = 'ScriptBlock')]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[\w.-]+$')]
        [string]
        $Name,

        [Parameter(Mandatory, ParameterSetName = 'ScriptBlock')]
        [scriptblock]
        $ScriptBlock,

        [Parameter(Mandatory, ParameterSetName = 'Path')]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path,

        [ValidateSet('Info', 'Warn', 'Error')]
        [string]
        $MinimumLevel = 'Info'
    )

    $filePath = $null
    $mutexName = $null
    if ($PSCmdlet.ParameterSetName -eq 'Path') {
        # File handlers are written by Write-JorLog itself (no closure), so they can use the
        # module's private, process-safe JSONL writer.
        $filePath = [System.IO.Path]::GetFullPath($Path)
        $hash = [System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($filePath.ToLowerInvariant()))
        $mutexName = 'JorShell.Log.' + [System.Convert]::ToHexString($hash).Substring(0, 16)
    }

    $script:JorLogHandlers[$Name] = [pscustomobject]@{
        Name         = $Name
        Kind         = $PSCmdlet.ParameterSetName
        ScriptBlock  = $ScriptBlock
        Path         = $filePath
        MutexName    = $mutexName
        MinimumLevel = $MinimumLevel
    }
}
