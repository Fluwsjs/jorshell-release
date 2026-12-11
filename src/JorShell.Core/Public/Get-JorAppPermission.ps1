function Get-JorAppPermission {
    <#
    .SYNOPSIS
        Returns the permissions a JorShell app registration should have (config/app-permissions.json).
    .DESCRIPTION
        Reads config/app-permissions.json: the Graph permissions, Exchange role and directory
        roles that setup/New-JorShellTenantApp.ps1 grants, and that the manifest loader checks the
        graphScopes of an action against.
    .PARAMETER Role
        Reader or Operator. The Operator includes the Reader's Graph permissions when
        includeReader is set in the file.
    .OUTPUTS
        PSCustomObject with Role, Graph, Exchange and DirectoryRoles (string arrays).
    .EXAMPLE
        (Get-JorAppPermission -Role Reader).Graph
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Reader', 'Operator')]
        [string]
        $Role
    )

    $file = (Get-JorConfig).AppPermissionsFile
    if (-not (Test-Path -LiteralPath $file)) {
        throw "Rechtenbestand '$file' ontbreekt."
    }
    $document = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
    $section = $document[$Role.ToLowerInvariant()]
    if (-not $section) {
        throw "Rechtenbestand bevat geen sectie '$($Role.ToLowerInvariant())'."
    }

    $graph = [System.Collections.Generic.List[string]]::new()
    if ($Role -eq 'Operator' -and (ConvertTo-JorBool $section['includeReader'])) {
        foreach ($name in @($document['reader']['graph'])) { if ($name -and -not $graph.Contains($name)) { $graph.Add($name) } }
    }
    foreach ($name in @($section['graph'])) { if ($name -and -not $graph.Contains($name)) { $graph.Add($name) } }

    [pscustomobject]@{
        Role           = $Role
        Graph          = $graph.ToArray()
        Exchange       = @($section['exchange'] | Where-Object { $_ })
        DirectoryRoles = @($section['directoryRoles'] | Where-Object { $_ })
    }
}
