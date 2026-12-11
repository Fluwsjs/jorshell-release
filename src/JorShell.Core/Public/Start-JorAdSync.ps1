function Start-JorAdSync {
    <#
    .SYNOPSIS
        Starts a delta synchronization of Entra Connect (Start-ADSyncSyncCycle) on the sync server.
    .DESCRIPTION
        Runs Start-ADSyncSyncCycle -PolicyType Delta on the server over PowerShell remoting
        (WinRM), with the AD credential of the tenant when one is set. A cycle that is already
        running counts as started. Call it inside Invoke-JorChange: it changes the tenant.
    .PARAMETER JorContext
        The context of the run, connected to AD.
    .PARAMETER Server
        The Entra Connect server (defaults.onPrem.syncServer in config/roletemplates.json).
    .EXAMPLE
        Start-JorAdSync -JorContext $JorContext -Server 'aadc01.contoso.local'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Called inside Invoke-JorChange, which handles WhatIf and confirmation.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Server
    )

    $ad = Get-JorAdParameter -JorContext $JorContext
    $remoting = @{ ComputerName = $Server; ErrorAction = 'Stop' }
    if ($ad.Contains('Credential')) {
        $remoting['Credential'] = $ad['Credential']
    }
    try {
        $null = Invoke-Command @remoting -ScriptBlock { Start-ADSyncSyncCycle -PolicyType Delta }
        Write-JorLog -Message "Synchronisatie (delta) gestart op $Server."
    }
    catch {
        if ($_.Exception.Message -match 'busy|bezig|already') {
            Write-JorLog -Message "Op $Server loopt al een synchronisatie; die neemt de wijzigingen mee."
            return
        }
        throw "Synchronisatie starten op $Server lukte niet: $($_.Exception.Message)"
    }
}
