function Add-JorTenant {
    <#
    .SYNOPSIS
        Adds a tenant profile to config/tenants.json.
    .DESCRIPTION
        Validates the profile (see Test-JorTenantProfile), refuses duplicate ids and tenant
        GUIDs, saves atomically and writes an audit record.
    .PARAMETER InputObject
        The profile as hashtable or object, in the schema of config/tenants.example.json.
    .OUTPUTS
        JorShell.TenantProfile
    .EXAMPLE
        Add-JorTenant -InputObject @{ id = 'contoso-test'; displayName = 'Contoso (test)'; tenantId = '...'; primaryDomain = 'contoso.nl'; accentColor = '#3B82F6' }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('JorShell.TenantProfile')]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        $InputObject
    )

    process {
        $problems = @(Test-JorTenantProfile -InputObject $InputObject)
        if ($problems.Count -gt 0) {
            throw ('Tenantprofiel ongeldig: ' + (($problems | ForEach-Object { "$($_.Field): $($_.Message)" }) -join ' '))
        }
        $tenantProfile = ConvertTo-JorTenantProfile -InputObject $InputObject

        # The lock runs this block in a nested scope: keep a reference to this cmdlet for -WhatIf/-Confirm.
        $caller = $PSCmdlet
        Invoke-JorTenantFileLock {
            $existing = @(Read-JorTenantFile | ForEach-Object { ConvertTo-JorTenantProfile -InputObject $_ })
            if ($existing | Where-Object { $_.id -eq $tenantProfile.id }) {
                throw "Er bestaat al een tenant met id '$($tenantProfile.id)'."
            }
            $sameTenant = $existing | Where-Object { $_.tenantId -eq $tenantProfile.tenantId } | Select-Object -First 1
            if ($sameTenant) {
                throw "Tenant-ID $($tenantProfile.tenantId) is al in gebruik door profiel '$($sameTenant.id)'."
            }
            if ($caller.ShouldProcess($tenantProfile.displayName, 'Tenantprofiel toevoegen')) {
                Save-JorTenantFile -Profiles @($existing + $tenantProfile) -Confirm:$false
                Write-JorAudit -Tenant $tenantProfile.id -Action 'jorshell.tenant.add' -Parameters $tenantProfile -Result Success
                Write-JorLog -Message "Tenantprofiel '$($tenantProfile.displayName)' toegevoegd."
                # Signed in with Find-JorTenant for this tenant? Then the new profile is signed in too.
                Move-JorDiscoveredSession -TenantProfile $tenantProfile
            }
        }
        ConvertTo-JorTenantObject -TenantProfile $tenantProfile
    }
}
