function Get-JorTenantConnectionStatus {
    <#
    .SYNOPSIS
        Returns the last connection test of a tenant, summarized per service.
    .DESCRIPTION
        Reads data/<tenant>/connection.json. Per service the worst status over all tested
        roles is reported (ok, warning, error, skipped) with the test time. Returns status
        'untested' for every service when no test has been run yet.
    .PARAMETER Tenant
        Tenant profile id.
    .PARAMETER Full
        Return the complete stored test result instead of the summary.
    .EXAMPLE
        Get-JorTenantConnectionStatus -Tenant contoso-test
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])$')]
        [string]
        $Tenant,

        [switch]
        $Full
    )

    $path = Join-Path (Get-JorTenantDataPath -Tenant $Tenant) 'connection.json'
    $stored = $null
    if (Test-Path -LiteralPath $path) {
        try {
            $stored = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -DateKind String
        }
        catch {
            Write-Warning "Verbindingsresultaat van '$Tenant' is beschadigd en wordt genegeerd."
        }
    }
    if ($Full) {
        return $stored
    }

    $rank = @{ untested = 0; skipped = 1; ok = 2; warning = 3; error = 4 }
    $summary = [ordered]@{}
    foreach ($name in 'graph', 'exchange', 'teams') {
        $worst = $null
        foreach ($role in @(if ($stored) { $stored.roles })) {
            $item = Get-JorMemberValue -InputObject $role.services -Name $name
            if ($item -and (-not $worst -or $rank[[string]$item.status] -gt $rank[[string]$worst.status])) {
                $worst = $item
            }
            # A certificate problem explains a Graph problem better: it wins on equal severity.
            if ($name -eq 'graph' -and $role.certificate -and $role.certificate.status -in 'warning', 'error' -and
                (-not $worst -or $rank[[string]$role.certificate.status] -ge $rank[[string]$worst.status])) {
                $worst = $role.certificate
            }
        }
        $summary[$name] = [pscustomobject]@{
            status   = if ($worst) { [string]$worst.status } else { 'untested' }
            message  = if ($worst) { [string]$worst.message } else { 'Nog niet getest.' }
            testedAt = if ($stored) { [string]$stored.testedAt } else { $null }
        }
    }
    $ad = if ($stored) { Get-JorMemberValue -InputObject $stored -Name 'ad' } else { $null }
    $summary['ad'] = [pscustomobject]@{
        status   = if ($ad) { [string]$ad.status } else { 'untested' }
        message  = if ($ad) { [string]$ad.message } else { 'Nog niet getest.' }
        testedAt = if ($stored) { [string]$stored.testedAt } else { $null }
    }
    # Results from before authMode existed recorded 'interactive' instead.
    $authMode = $null
    if ($stored) {
        $authMode = [string](Get-JorMemberValue -InputObject $stored -Name 'authMode')
        if (-not $authMode) {
            $authMode = if (ConvertTo-JorBool (Get-JorMemberValue -InputObject $stored -Name 'interactive')) { 'delegated' } else { 'app' }
        }
    }
    [pscustomobject]@{
        tenant   = $Tenant
        testedAt = if ($stored) { [string]$stored.testedAt } else { $null }
        overall  = if ($stored) { [string]$stored.overall } else { 'untested' }
        authMode = $authMode
        account  = if ($stored) { [string](Get-JorMemberValue -InputObject $stored -Name 'account') } else { $null }
        services = [pscustomobject]$summary
    }
}
