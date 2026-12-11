function Import-JorDependency {
    <#
    .SYNOPSIS
        Imports a required module globally, or throws a clear message on how to install it.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Name
    )

    if (Get-Module -Name $Name) {
        return
    }
    if (-not (Get-Module -ListAvailable -Name $Name)) {
        throw "Module '$Name' is niet geïnstalleerd. Installeer met: Install-PSResource -Name $Name -Scope CurrentUser"
    }
    Import-Module -Name $Name -Global -ErrorAction Stop -Verbose:$false
}
