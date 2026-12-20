function Assert-JorToolDestination {
    <#
    .SYNOPSIS
        Stops a tool that wants to connect to a host its manifest does not allow.
    .DESCRIPTION
        A tool may only connect to what network.destinations in its manifest names: "target" means
        only the targets the user filled in (its host, ip, cidr or url parameters), a list means
        only those host names, plus the targets when the list holds "target" too. Tools call this before every connection they make; the helpers for
        DNS, TCP and HTTP of the Toolbox do it for them. This is a guard rail, not a sandbox
        (docs/adr/0004-manifest-v2.md).
    .PARAMETER JorContext
        The context of the tool run.
    .PARAMETER Destination
        Host name, IP address or URL the tool wants to reach.
    .OUTPUTS
        The normalized host name or IP address, when allowed.
    .EXAMPLE
        $hostName = Assert-JorToolDestination -JorContext $JorContext -Destination $Target
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $Destination
    )

    $hostOf = {
        param([string]$Value)
        $url = ConvertTo-JorTargetValue -Type url -Value $Value
        if (-not $url.Problem) { return ([uri]$url.Value).IdnHost.Trim('[', ']').ToLowerInvariant() }
        $cidr = ConvertTo-JorTargetValue -Type cidr -Value $Value
        if (-not $cidr.Problem) { return $cidr.Value.Split('/')[0] }
        $hostName = ConvertTo-JorTargetValue -Type host -Value $Value
        if (-not $hostName.Problem) { return $hostName.Value }
        $null
    }

    $wanted = & $hostOf $Destination
    if (-not $wanted) {
        throw "Ongeldige bestemming '$Destination'."
    }
    $allowed = @(if ($JorContext.PSObject.Properties['Destinations']) {
            # "target", alone or in a list with host names, stands for the targets the user filled in.
            $list = @($JorContext.Destinations)
            $list | Where-Object { $_ -cne 'target' }
            if ($list -ccontains 'target') { $JorContext.Targets | ForEach-Object { & $hostOf $_ } }
        })
    if ($allowed -notcontains $wanted) {
        throw "Deze tool mag geen verbinding maken met '$wanted': die bestemming staat niet in het manifest (network.destinations)."
    }
    $wanted
}
