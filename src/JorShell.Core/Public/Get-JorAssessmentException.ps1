function Get-JorAssessmentException {
    <#
    .SYNOPSIS
        The assessment exceptions of a tenant.
    .DESCRIPTION
        Per check: another severity and/or an accepted risk with its end date, the reason and who
        changed it when. Throws when the file is broken (it is never overwritten then).
    .PARAMETER Tenant
        Tenant id.
    .EXAMPLE
        Get-JorAssessmentException -Tenant contoso
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-zA-Z0-9-]{1,40}$')]
        [string]
        $Tenant
    )

    $items = Read-JorAssessmentExceptionFile -Tenant $Tenant.ToLowerInvariant()
    foreach ($key in @($items.Keys | Sort-Object)) {
        if ($items[$key] -is [System.Collections.IDictionary]) {
            ConvertTo-JorAssessmentExceptionItem -CheckId $key -Item $items[$key]
        }
    }
}
