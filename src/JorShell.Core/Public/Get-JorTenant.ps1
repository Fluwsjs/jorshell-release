function Get-JorTenant {
    <#
    .SYNOPSIS
        Returns tenant profiles from config/tenants.json.
    .DESCRIPTION
        Every profile is validated on load. An invalid profile is skipped with a warning that
        names the problems, so one bad entry never takes the others down.
    .PARAMETER Id
        Profile id. When given, returns that profile or throws when it does not exist.
    .OUTPUTS
        JorShell.TenantProfile
    .EXAMPLE
        Get-JorTenant

        Lists all valid tenant profiles.
    .EXAMPLE
        Get-JorTenant -Id contoso-test
    #>
    [CmdletBinding()]
    [OutputType('JorShell.TenantProfile')]
    param(
        [ValidateNotNullOrEmpty()]
        [string]
        $Id
    )

    $found = $false
    foreach ($raw in (Read-JorTenantFile)) {
        $tenantProfile = ConvertTo-JorTenantProfile -InputObject $raw
        if ($Id -and $tenantProfile.id -ne $Id.ToLowerInvariant()) {
            continue
        }
        $problems = @(Test-JorTenantProfile -InputObject $raw)
        if ($problems.Count -gt 0) {
            $label = if ($tenantProfile.id) { $tenantProfile.id } else { '(zonder id)' }
            Write-Warning ("Tenantprofiel '{0}' overgeslagen: {1}" -f $label, (($problems | ForEach-Object { "$($_.Field): $($_.Message)" }) -join ' '))
            continue
        }
        $found = $true
        ConvertTo-JorTenantObject -TenantProfile $tenantProfile
    }

    if ($Id -and -not $found) {
        throw "Tenant '$Id' bestaat niet of is ongeldig. Controleer config/tenants.json of voeg de tenant toe in JorShell."
    }
}
