function Get-JorTenantDataPath {
    <#
    .SYNOPSIS
        Returns (and optionally creates) the data folder of a tenant: data/<id>[/<ChildPath>].
    .DESCRIPTION
        Every file JorShell keeps for a tenant (runs, assessments, offboarding snapshots,
        connection results) lives under this folder. The tenant id is checked, so a path never
        leaves the data folder.
    .PARAMETER Tenant
        Tenant profile id.
    .PARAMETER ChildPath
        Optional sub folder, for example 'runs' or 'assessments'.
    .PARAMETER Create
        Create the folder when it does not exist.
    .EXAMPLE
        Get-JorTenantDataPath -Tenant contoso-test -ChildPath runs -Create
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        # A tenant id, or '_local' for the runs of tools on this computer.
        [ValidatePattern('^(?:_local|[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9]))$')]
        [string]
        $Tenant,

        [ValidatePattern('^[\w.-]+([\\/][\w.-]+)*$')]
        [string]
        $ChildPath,

        [switch]
        $Create
    )

    $path = Join-Path (Get-JorConfig).DataPath $Tenant
    if ($ChildPath) {
        if ($ChildPath -match '(^|[\\/])\.\.([\\/]|$)') {
            throw "Ongeldig pad '$ChildPath'."
        }
        $path = Join-Path $path $ChildPath
    }
    if ($Create -and -not (Test-Path -LiteralPath $path)) {
        $null = New-Item -ItemType Directory -Path $path -Force
    }
    $path
}
