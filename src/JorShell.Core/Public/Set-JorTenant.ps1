function Set-JorTenant {
    <#
    .SYNOPSIS
        Replaces an existing tenant profile in config/tenants.json.
    .DESCRIPTION
        The id of a profile never changes (run history and audit records refer to it). The
        new profile is validated, saved atomically and the change is audited.
    .PARAMETER Id
        Id of the profile to replace.
    .PARAMETER InputObject
        The complete new profile. Its id must equal -Id.
    .OUTPUTS
        JorShell.TenantProfile
    .EXAMPLE
        $t = Get-JorTenant -Id contoso-test; $t.accentColor = '#22C55E'; Set-JorTenant -Id contoso-test -InputObject $t
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('JorShell.TenantProfile')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id,

        [Parameter(Mandatory, ValueFromPipeline)]
        $InputObject
    )

    process {
        $problems = @(Test-JorTenantProfile -InputObject $InputObject)
        if ($problems.Count -gt 0) {
            throw ('Tenantprofiel ongeldig: ' + (($problems | ForEach-Object { "$($_.Field): $($_.Message)" }) -join ' '))
        }
        $tenantProfile = ConvertTo-JorTenantProfile -InputObject $InputObject
        $Id = $Id.ToLowerInvariant()
        if ($tenantProfile.id -ne $Id) {
            throw "Het id van een tenant kan niet worden gewijzigd ('$Id' -> '$($tenantProfile.id)'). Verwijder het profiel en voeg het opnieuw toe."
        }

        # The lock runs this block in a nested scope: keep a reference to this cmdlet for -WhatIf/-Confirm.
        $caller = $PSCmdlet
        Invoke-JorTenantFileLock {
            $existing = @(Read-JorTenantFile | ForEach-Object { ConvertTo-JorTenantProfile -InputObject $_ })
            $current = $existing | Where-Object { $_.id -eq $Id } | Select-Object -First 1
            if (-not $current) {
                throw "Tenant '$Id' bestaat niet."
            }
            $sameTenant = $existing | Where-Object { $_.id -ne $Id -and $_.tenantId -eq $tenantProfile.tenantId } | Select-Object -First 1
            if ($sameTenant) {
                throw "Tenant-ID $($tenantProfile.tenantId) is al in gebruik door profiel '$($sameTenant.id)'."
            }
            if ($caller.ShouldProcess($tenantProfile.displayName, 'Tenantprofiel bijwerken')) {
                $updated = foreach ($item in $existing) { if ($item.id -eq $Id) { $tenantProfile } else { $item } }
                Save-JorTenantFile -Profiles @($updated) -Confirm:$false
                Write-JorAudit -Tenant $Id -Action 'jorshell.tenant.update' -Parameters $tenantProfile -Result Success
                Write-JorLog -Message "Tenantprofiel '$($tenantProfile.displayName)' bijgewerkt."
                # A sign-in belongs to one tenant and one way of connecting: drop it when either changes.
                if ($current.tenantId -ne $tenantProfile.tenantId -or $tenantProfile.authMode -ne 'delegated') {
                    Disconnect-JorTenantSession -Tenant $Id
                }
            }
        }
        ConvertTo-JorTenantObject -TenantProfile $tenantProfile
    }
}
