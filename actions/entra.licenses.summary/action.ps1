<#
.SYNOPSIS
    Lists the subscriptions (SKUs) of the tenant with total, assigned and available licences.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [bool]
    $IncludeFree = $false
)

# Readable names for common SKUs. Unknown SKUs show their part number.
$names = @{
    'SPE_E3'                             = 'Microsoft 365 E3'
    'SPE_E5'                             = 'Microsoft 365 E5'
    'SPE_F1'                             = 'Microsoft 365 F3'
    'SPB'                                = 'Microsoft 365 Business Premium'
    'O365_BUSINESS_PREMIUM'              = 'Microsoft 365 Business Standard'
    'O365_BUSINESS_ESSENTIALS'           = 'Microsoft 365 Business Basic'
    'O365_BUSINESS'                      = 'Microsoft 365 Apps for business'
    'OFFICESUBSCRIPTION'                 = 'Microsoft 365 Apps for enterprise'
    'ENTERPRISEPACK'                     = 'Office 365 E3'
    'ENTERPRISEPREMIUM'                  = 'Office 365 E5'
    'STANDARDPACK'                       = 'Office 365 E1'
    'DESKLESSPACK'                       = 'Office 365 F3'
    'EXCHANGESTANDARD'                   = 'Exchange Online (Plan 1)'
    'EXCHANGEENTERPRISE'                 = 'Exchange Online (Plan 2)'
    'EXCHANGEARCHIVE_ADDON'              = 'Exchange Online Archiving'
    'AAD_PREMIUM'                        = 'Microsoft Entra ID P1'
    'AAD_PREMIUM_P2'                     = 'Microsoft Entra ID P2'
    'EMS'                                = 'Enterprise Mobility + Security E3'
    'EMSPREMIUM'                         = 'Enterprise Mobility + Security E5'
    'INTUNE_A'                           = 'Microsoft Intune Plan 1'
    'ATP_ENTERPRISE'                     = 'Microsoft Defender for Office 365 (Plan 1)'
    'THREAT_INTELLIGENCE'                = 'Microsoft Defender for Office 365 (Plan 2)'
    'DEFENDER_ENDPOINT_P1'               = 'Microsoft Defender for Endpoint P1'
    'WIN_DEF_ATP'                        = 'Microsoft Defender for Endpoint P2'
    'MCOEV'                              = 'Teams Phone Standard'
    'MCOPSTN1'                           = 'Teams Domestic Calling Plan'
    'PHONESYSTEM_VIRTUALUSER'            = 'Teams Phone Resource Account'
    'Microsoft_Teams_Rooms_Pro'          = 'Teams Rooms Pro'
    'POWER_BI_PRO'                       = 'Power BI Pro'
    'POWER_BI_STANDARD'                  = 'Power BI (gratis)'
    'FLOW_FREE'                          = 'Power Automate Free'
    'POWERAPPS_VIRAL'                  = 'Power Apps Plan 2 Trial'
    'POWERAPPS_DEV'                      = 'Power Apps Developer'
    'TEAMS_EXPLORATORY'                  = 'Teams Exploratory'
    'Microsoft_Teams_Exploratory_Dept'   = 'Teams Exploratory (afdeling)'
    'PROJECTPROFESSIONAL'                = 'Project Plan 3'
    'VISIOCLIENT'                        = 'Visio Plan 2'
    'WINDOWS_STORE'                      = 'Windows Store for Business'
    'RIGHTSMANAGEMENT_ADHOC'             = 'Rights Management Adhoc'
    'STREAM'                             = 'Microsoft Stream Trial'
    'CCIBOTS_PRIVPREV_VIRAL'             = 'Power Virtual Agents Viral Trial'
    'MICROSOFT_BUSINESS_CENTER'          = 'Microsoft Business Center'
    'Microsoft_365_Copilot'              = 'Microsoft 365 Copilot'
}
# Free, viral or self-service SKUs, hidden unless IncludeFree.
$free = @(
    'FLOW_FREE', 'POWER_BI_STANDARD', 'POWERAPPS_VIRAL', 'POWERAPPS_DEV', 'TEAMS_EXPLORATORY', 'Microsoft_Teams_Exploratory_Dept',
    'WINDOWS_STORE', 'RIGHTSMANAGEMENT_ADHOC', 'STREAM', 'CCIBOTS_PRIVPREV_VIRAL', 'MICROSOFT_BUSINESS_CENTER', 'FLOW_PER_USER_VIRAL'
)

$skus = @(Invoke-JorGraph -JorContext $JorContext -Uri 'subscribedSkus')
Write-JorLog -Message "$($skus.Count) abonnement(en) gelezen."

$rows = foreach ($sku in $skus) {
    $part = [string]$sku.skuPartNumber
    if (-not $IncludeFree -and $free -contains $part) { continue }
    $total = [int]$sku.prepaidUnits.enabled
    $assigned = [int]$sku.consumedUnits
    [pscustomobject]@{
        License       = if ($names.ContainsKey($part)) { $names[$part] } else { $part }
        SkuPartNumber = $part
        Total         = $total
        Assigned      = $assigned
        Available     = $total - $assigned
        Warning       = [int]$sku.prepaidUnits.warning
        Suspended     = [int]$sku.prepaidUnits.suspended
        Status        = [string]$sku.capabilityStatus
        AppliesTo     = [string]$sku.appliesTo
        SkuId         = [string]$sku.skuId
    }
}
$rows | Sort-Object -Property @{ Expression = 'Assigned'; Descending = $true }, License
