function Get-JorExpiringItem {
    <#
    .SYNOPSIS
        What runs out soon in a tenant: secrets and certificates of app registrations, and
        licence subscriptions whose term ends within -Days days, soonest first.
    .DESCRIPTION
        Reads only, with the read access of the tenant (your own account in memory, or the
        Reader app). A part that Graph refuses is reported in 'problems' and left out; the rest
        still shows. Items that already expired are not listed. Graph does not know when a
        domain registration or a website certificate expires, so those are not read.
    .PARAMETER Tenant
        Id of the tenant profile.
    .PARAMETER Days
        How far ahead to look: 1 to 365 days, default 30.
    .OUTPUTS
        Ordered dictionary with days, readAt, items (kind, name, detail, expiresAt, daysLeft) and
        problems. kind is secret, certificate or subscription.
    .EXAMPLE
        Connect-JorTenantSession -Tenant contoso-test
        (Get-JorExpiringItem -Tenant contoso-test).items | Format-Table kind, name, detail, expiresAt
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9-]{1,40}$')]
        [string]
        $Tenant,

        [ValidateRange(1, 365)]
        [int]
        $Days = 30
    )

    $tenantProfile = Get-JorTenant -Id $Tenant
    $token = Get-JorDirectoryToken -TenantProfile $tenantProfile
    # Your own account in memory or the Reader app; 401 stops it all, another status is a problem.
    $reader = {
        param([string]$Path)
        $response = Invoke-JorDirectoryRequest -Token $token -Path $Path
        if ($response.Status -eq 401) {
            throw "Microsoft Graph weigerde de aanmelding voor $($tenantProfile.displayName) (401). Meld je opnieuw aan."
        }
        if ($response.Status -ne 200) {
            $exception = [System.InvalidOperationException]::new("Graph-fout $($response.Status)")
            $exception.Data['JorStatus'] = $response.Status
            $exception.Data['JorMessage'] = [string](Get-JorMemberValue -InputObject (Get-JorMemberValue -InputObject $response.Body -Name 'error') -Name 'message')
            throw $exception
        }
        $response.Body
    }
    Get-JorExpiringData -Reader $reader -Days $Days
}
