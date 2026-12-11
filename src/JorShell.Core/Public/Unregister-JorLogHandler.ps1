function Unregister-JorLogHandler {
    <#
    .SYNOPSIS
        Removes a log handler that was registered with Register-JorLogHandler.
    .DESCRIPTION
        Log handlers receive every Write-JorLog entry, for example for the live log of a run.
        Remove a handler when the run that registered it ends, so it stops receiving entries.
    .PARAMETER Name
        Name of the handler. Unknown names are ignored.
    .EXAMPLE
        Unregister-JorLogHandler -Name AppLog
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Name
    )

    $null = $script:JorLogHandlers.Remove($Name)
}
