function Get-JorSkuDisplayName {
    <#
    .SYNOPSIS
        Readable name of a license SKU (skuPartNumber); the part number itself when unknown.
    .DESCRIPTION
        Used by Gebruiker 360°, the expiring items and the morning check, so a licence has the
        same name everywhere.
    .PARAMETER SkuPartNumber
        The skuPartNumber of subscribedSkus, for example SPB.
    .EXAMPLE
        Get-JorSkuDisplayName -SkuPartNumber SPB
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyString()]
        [string]
        $SkuPartNumber
    )

    $names = @{
        SPE_E3 = 'Microsoft 365 E3'; SPE_E5 = 'Microsoft 365 E5'; SPE_F1 = 'Microsoft 365 F3'; SPB = 'Microsoft 365 Business Premium'
        O365_BUSINESS_PREMIUM = 'Microsoft 365 Business Standard'; O365_BUSINESS_ESSENTIALS = 'Microsoft 365 Business Basic'
        O365_BUSINESS = 'Microsoft 365 Apps for business'; OFFICESUBSCRIPTION = 'Microsoft 365 Apps for enterprise'
        ENTERPRISEPACK = 'Office 365 E3'; ENTERPRISEPREMIUM = 'Office 365 E5'; STANDARDPACK = 'Office 365 E1'; DESKLESSPACK = 'Office 365 F3'
        EXCHANGESTANDARD = 'Exchange Online (Plan 1)'; EXCHANGEENTERPRISE = 'Exchange Online (Plan 2)'; EXCHANGEARCHIVE_ADDON = 'Exchange Online Archiving'
        AAD_PREMIUM = 'Microsoft Entra ID P1'; AAD_PREMIUM_P2 = 'Microsoft Entra ID P2'; EMS = 'Enterprise Mobility + Security E3'
        EMSPREMIUM = 'Enterprise Mobility + Security E5'; INTUNE_A = 'Microsoft Intune Plan 1'
        ATP_ENTERPRISE = 'Microsoft Defender for Office 365 (Plan 1)'; THREAT_INTELLIGENCE = 'Microsoft Defender for Office 365 (Plan 2)'
        MCOEV = 'Teams Phone Standard'; POWER_BI_PRO = 'Power BI Pro'; POWER_BI_STANDARD = 'Power BI (gratis)'; FLOW_FREE = 'Power Automate Free'
        PROJECTPROFESSIONAL = 'Project Plan 3'; VISIOCLIENT = 'Visio Plan 2'; Microsoft_365_Copilot = 'Microsoft 365 Copilot'
    }
    if ($SkuPartNumber -and $names.ContainsKey($SkuPartNumber)) { $names[$SkuPartNumber] } else { $SkuPartNumber }
}
