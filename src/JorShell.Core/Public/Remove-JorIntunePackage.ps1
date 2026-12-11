function Remove-JorIntunePackage {
    <#
    .SYNOPSIS
        Removes a package from the package library. Apps already published in Intune stay.
    .DESCRIPTION
        Deletes data/packages/<id> and writes an audit record under the given tenant (the tenant you
        were working in; the library itself is shared).
    .PARAMETER Id
        Id of the package.
    .PARAMETER Tenant
        Tenant id for the audit record.
    .EXAMPLE
        Remove-JorIntunePackage -Id 7-zip-23.01 -Tenant contoso
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9][a-z0-9.-]{0,63}$')]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Tenant
    )

    $package = Get-JorIntunePackage -Id $Id
    $folder = Split-Path -Parent $package.path
    if (-not $PSCmdlet.ShouldProcess("data/packages/$Id", 'Pakket verwijderen')) {
        return
    }
    Remove-Item -LiteralPath $folder -Recurse -Force
    Write-JorAudit -Tenant $Tenant -Action 'jorshell.packages.remove' -Result Success `
        -Parameters @{ package = $Id } -Detail "Pakket '$($package.displayName) $($package.version)' uit de bibliotheek verwijderd."
}
