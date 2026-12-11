function Remove-JorTenant {
    <#
    .SYNOPSIS
        Removes a tenant profile from config/tenants.json.
    .DESCRIPTION
        Only the profile is removed. Run history and reports in data/<id>, the certificates in
        Cert:\CurrentUser\My and the app registrations in the tenant itself stay untouched.
    .PARAMETER Id
        Id of the profile to remove.
    .EXAMPLE
        Remove-JorTenant -Id contoso-test
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id
    )

    $Id = $Id.ToLowerInvariant()
    # The lock runs this block in a nested scope: keep a reference to this cmdlet for -WhatIf/-Confirm.
    $caller = $PSCmdlet
    Invoke-JorTenantFileLock {
        $existing = @(Read-JorTenantFile | ForEach-Object { ConvertTo-JorTenantProfile -InputObject $_ })
        $current = $existing | Where-Object { $_.id -eq $Id } | Select-Object -First 1
        if (-not $current) {
            throw "Tenant '$Id' bestaat niet."
        }
        if ($caller.ShouldProcess($current.displayName, 'Tenantprofiel verwijderen')) {
            Disconnect-JorTenantSession -Tenant $Id
            Save-JorTenantFile -Profiles @($existing | Where-Object { $_.id -ne $Id }) -Confirm:$false
            Write-JorAudit -Tenant $Id -Action 'jorshell.tenant.remove' -Parameters @{ displayName = $current.displayName } -Result Success
            Write-JorLog -Message "Tenantprofiel '$($current.displayName)' verwijderd. Gegevens in data/$Id en certificaten zijn behouden."
        }
    }
}
