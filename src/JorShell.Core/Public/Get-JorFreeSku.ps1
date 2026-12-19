function Get-JorFreeSku {
    <#
    .SYNOPSIS
        The skuPartNumbers of free, viral or self-service licences.
    .DESCRIPTION
        These do not count as licences that run out (morning check) and are hidden in the
        licence overview unless asked for.
    .EXAMPLE
        Get-JorFreeSku
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    'FLOW_FREE', 'POWER_BI_STANDARD', 'POWERAPPS_VIRAL', 'POWERAPPS_DEV', 'TEAMS_EXPLORATORY', 'Microsoft_Teams_Exploratory_Dept',
    'WINDOWS_STORE', 'RIGHTSMANAGEMENT_ADHOC', 'STREAM', 'CCIBOTS_PRIVPREV_VIRAL', 'MICROSOFT_BUSINESS_CENTER', 'FLOW_PER_USER_VIRAL'
}
