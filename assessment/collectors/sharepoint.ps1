<#
.SYNOPSIS
    Assessment collector SharePoint: tenant-wide external sharing of SharePoint and OneDrive.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'Used inside the script blocks of the checks and by the helpers of _shared.ps1.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Assessment')]
    $Assessment
)

. (Join-Path $PSScriptRoot '_shared.ps1')

$capabilityLabels = @{
    disabled                        = 'Alleen mensen in de organisatie'
    existingExternalUserSharingOnly = 'Alleen bestaande gasten'
    externalUserSharingOnly         = 'Nieuwe en bestaande gasten (aanmelden verplicht)'
    externalUserAndGuestSharing     = 'Iedereen (anonieme koppelingen)'
}

function Get-SharePointSetting {
    <#
    .SYNOPSIS
        The tenant-wide SharePoint settings. Read once.
    #>
    [CmdletBinding()]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'spo-settings' -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Uri 'admin/sharepoint/settings'
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'SPO-01' -Title 'Extern delen (SharePoint en OneDrive)' -Severity High `
    -Effort QuickWin -Impact 'Met anonieme koppelingen kan iedereen met de link bedrijfsbestanden openen, zonder aan te melden.' `
    -Recommendation 'Beperk extern delen tot "Nieuwe en bestaande gasten", zodat elke externe zich moet aanmelden. Sta anonieme koppelingen alleen toe op losse sites die dat nodig hebben, met een vervaldatum.' `
    -Reference 'https://learn.microsoft.com/sharepoint/turn-external-sharing-on-or-off' -ScriptBlock {
    $settings = Get-SharePointSetting
    $capability = [string]$settings.sharingCapability
    $label = if ($capabilityLabels.ContainsKey($capability)) { $capabilityLabels[$capability] } else { $capability }
    @{
        Status = if ($capability -eq 'externalUserAndGuestSharing') { 'Warning' } else { 'Pass' }
        Detail = "Tenantbreed extern delen: $label. OneDrive kan niet ruimer staan dan SharePoint."
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'SPO-02' -Title 'Delen beperkt tot bepaalde domeinen' -Severity Low `
    -Effort ShortTerm -Impact 'Medewerkers kunnen bestanden delen met elk extern domein, ook met ongewenste.' `
    -Recommendation 'Overweeg extern delen te beperken tot de domeinen van vaste partners (lijst met toegestane domeinen), of blokkeer bekende ongewenste domeinen.' `
    -Reference 'https://learn.microsoft.com/sharepoint/restricted-domains-sharing' -ScriptBlock {
    $settings = Get-SharePointSetting
    if ([string]$settings.sharingCapability -eq 'disabled') { return @{ Status = 'NotApplicable'; Detail = 'Extern delen staat uit.' } }
    $mode = [string]$settings.sharingDomainRestrictionMode
    switch ($mode) {
        'allowList' { @{ Status = 'Pass'; Detail = 'Extern delen mag alleen met de toegestane domeinen.'; AffectedObjects = @($settings.sharingAllowedDomainList) } }
        'blockList' { @{ Status = 'Pass'; Detail = 'Extern delen met de geblokkeerde domeinen is niet toegestaan.'; AffectedObjects = @($settings.sharingBlockedDomainList) } }
        default { @{ Status = 'Warning'; Detail = 'Extern delen is met ieder domein toegestaan.' } }
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'SPO-03' -Title 'Gasten mogen verder delen' -Severity Low `
    -Effort QuickWin -Impact 'Gasten kunnen gedeelde bestanden verder delen met mensen die je niet kent.' `
    -Recommendation 'Zet uit dat gasten items die met hen gedeeld zijn opnieuw mogen delen.' `
    -Reference 'https://learn.microsoft.com/sharepoint/turn-external-sharing-on-or-off' -ScriptBlock {
    $settings = Get-SharePointSetting
    if ([string]$settings.sharingCapability -eq 'disabled') { return @{ Status = 'NotApplicable'; Detail = 'Extern delen staat uit.' } }
    if ($settings.isResharingByExternalUsersEnabled) {
        @{ Status = 'Warning'; Detail = 'Gasten mogen bestanden en mappen die met hen gedeeld zijn opnieuw delen.' }
    }
    else {
        @{ Status = 'Pass'; Detail = 'Gasten mogen niet verder delen.' }
    }
}
