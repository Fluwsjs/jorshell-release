function Disconnect-JorTenant {
    <#
    .SYNOPSIS
        Closes the service connections in a JorShell context.
    .DESCRIPTION
        Errors while disconnecting are ignored: the goal is to leave no session behind.
    .PARAMETER JorContext
        The context returned by Connect-JorTenant.
    .EXAMPLE
        Disconnect-JorTenant -JorContext $ctx
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [PSTypeName('JorShell.Context')]
        $JorContext
    )

    process {
        foreach ($name in @($JorContext.Services.Keys)) {
            try {
                switch ($name) {
                    'Graph' { $null = Disconnect-MgGraph -ErrorAction Stop }
                    'Exchange' { Disconnect-ExchangeOnline -ConnectionId $JorContext.Services['Exchange'].ConnectionId -Confirm:$false -ErrorAction Stop }
                    'Teams' { Disconnect-MicrosoftTeams -ErrorAction Stop }
                }
            }
            catch {
                Write-Verbose "Verbinding met $name verbreken mislukt: $($_.Exception.Message)"
            }
            $JorContext.Services.Remove($name)
        }
    }
}
