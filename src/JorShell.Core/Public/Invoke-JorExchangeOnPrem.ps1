function Invoke-JorExchangeOnPrem {
    <#
    .SYNOPSIS
        Runs Exchange Management Shell commands on the on-premises Exchange server of a hybrid tenant.
    .DESCRIPTION
        For tenants with exchangeHybrid: recipients of synchronized users are managed on the
        on-premises Exchange server (Enable-RemoteMailbox, Set-RemoteMailbox). Runs the script
        block over PowerShell remoting on http://<exchangeServer>/PowerShell/ (configuration
        Microsoft.Exchange, Kerberos, with the AD credential of the tenant when one is set).
        The remote session only lives for this call. Wrap changes in Invoke-JorChange.
    .PARAMETER JorContext
        The context of the run, connected to AD.
    .PARAMETER ScriptBlock
        Commands to run on the Exchange server. Pass values with -ArgumentList and param().
    .PARAMETER ArgumentList
        Arguments for the script block.
    .EXAMPLE
        Invoke-JorExchangeOnPrem -JorContext $JorContext -ArgumentList $upn, $routing -ScriptBlock {
            param($Identity, $Routing)
            Enable-RemoteMailbox -Identity $Identity -RemoteRoutingAddress $Routing
        }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [scriptblock]
        $ScriptBlock,

        [object[]]
        $ArgumentList = @()
    )

    $tenantProfile = $JorContext.Tenant
    if (-not $tenantProfile.exchangeHybrid -or -not $tenantProfile.exchangeServer) {
        throw "Tenant '$($tenantProfile.displayName)' heeft geen Exchange-hybride server ingesteld (exchangeHybrid en exchangeServer in het tenantprofiel)."
    }
    $ad = Get-JorAdParameter -JorContext $JorContext
    $remoting = @{
        ConfigurationName = 'Microsoft.Exchange'
        ConnectionUri     = "http://$($tenantProfile.exchangeServer)/PowerShell/"
        Authentication    = 'Kerberos'
        ScriptBlock       = $ScriptBlock
        ArgumentList      = $ArgumentList
        ErrorAction       = 'Stop'
    }
    if ($ad.Contains('Credential')) {
        $remoting['Credential'] = $ad['Credential']
    }
    try {
        Invoke-Command @remoting
    }
    catch {
        throw "Exchange-server $($tenantProfile.exchangeServer): $($_.Exception.Message)"
    }
}
