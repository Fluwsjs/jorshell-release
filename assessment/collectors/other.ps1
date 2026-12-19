<#
.SYNOPSIS
    Assessment collector Overig: Microsoft Secure Score with its top open recommendations, and
    the Entra Connect sync status of hybrid tenants.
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
$settings = $Assessment.Settings
$now = [datetime]::UtcNow

function Get-SecureScore {
    <#
    .SYNOPSIS
        The latest Secure Score. Read once.
    #>
    [CmdletBinding()]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'secure-score' -ScriptBlock {
        $score = @(Invoke-JorGraph -JorContext $JorContext -Uri 'security/secureScores?$top=1')[0]
        if (-not $score) { throw 'er is nog geen Secure Score berekend voor deze tenant.' }
        $score
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'OTH-01' -Title 'Microsoft Secure Score' -Severity Medium `
    -Effort Project -Impact 'De Secure Score laat zien hoe de beveiliging zich verhoudt tot de aanbevelingen van Microsoft.' `
    -Recommendation 'Werk de openstaande verbeteracties in het Microsoft Defender-portal af, te beginnen met de acties die de meeste punten opleveren.' `
    -Reference 'https://learn.microsoft.com/defender-xdr/microsoft-secure-score' -ScriptBlock {
    $score = Get-SecureScore
    $current = [double]$score.currentScore
    $max = [double]$score.maxScore
    $percent = Get-AssessmentPercent -Part $current -Whole $max
    $target = [int]$settings.secureScoreTarget
    $average = @($score.averageComparativeScores | Where-Object { $_.basis -eq 'AllTenants' })[0]
    @{
        Status = if ($percent -ge $target) { 'Pass' } elseif ($percent -ge $target - 20) { 'Warning' } else { 'Fail' }
        Detail = 'Secure Score {0:N0} van {1:N0} punten ({2}%, doel {3}%){4}. Berekend op {5}.' -f $current, $max, $percent, $target, $(if ($average) { ('; gemiddelde van alle tenants {0:N0}' -f [double]$average.averageScore) } else { '' }), (Format-AssessmentDate $score.createdDateTime)
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'OTH-02' -Title 'Top openstaande Secure Score-aanbevelingen' -Severity Info `
    -Reference 'https://learn.microsoft.com/defender-xdr/microsoft-secure-score-improvement-actions' -ScriptBlock {
    $score = Get-SecureScore
    $profiles = @{}
    foreach ($controlProfile in @(Invoke-JorGraph -JorContext $JorContext -Uri 'security/secureScoreControlProfiles?$top=500' -All)) {
        $profiles[[string]$controlProfile.id] = $controlProfile
    }
    $open = foreach ($control in @($score.controlScores)) {
        $controlProfile = $profiles[[string]$control.controlName]
        if (-not $controlProfile -or $controlProfile.deprecated) { continue }
        $max = [double]$controlProfile.maxScore
        $gap = $max - [double]$control.score
        if ($gap -le 0) { continue }
        [pscustomobject]@{ Title = [string]$controlProfile.title; Gap = $gap; Category = [string]$controlProfile.controlCategory }
    }
    $top = @($open | Sort-Object -Property Gap -Descending | Select-Object -First 10)
    @{
        Status          = if ($top.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} openstaande verbeteractie(s); hieronder de tien die het meeste opleveren.' -f @($open).Count
        AffectedObjects = @($top | ForEach-Object { '{0} (+{1:N1} punten, {2})' -f $_.Title, $_.Gap, $_.Category })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'OTH-03' -Title 'Synchronisatie Entra Connect' -Severity High `
    -Effort QuickWin -Impact 'Als de synchronisatie stilstaat, komen wijzigingen zoals iemand uit dienst niet door in Microsoft 365.' `
    -Recommendation 'Controleer de Entra Connect- of Cloud Sync-server: draait de synchronisatieservice, zijn er fouten in Synchronization Service Manager, en is de versie nog ondersteund?' `
    -Reference 'https://learn.microsoft.com/entra/identity/hybrid/connect/how-to-connect-health-sync' -ScriptBlock {
    $organization = @(Invoke-JorGraph -JorContext $JorContext -Uri 'organization?$select=id,onPremisesSyncEnabled,onPremisesLastSyncDateTime')[0]
    if (-not $organization.onPremisesSyncEnabled) {
        return @{ Status = 'NotApplicable'; Detail = 'Cloud-only tenant: synchronisatie met on-premises AD staat niet aan.' }
    }
    $last = ConvertTo-AssessmentDate $organization.onPremisesLastSyncDateTime
    if (-not $last) { return @{ Status = 'Fail'; Detail = 'Synchronisatie staat aan, maar er is nog nooit gesynchroniseerd.' } }
    $hours = [Math]::Round(($now - $last).TotalHours, 1)
    @{
        Status = if ($hours -gt [double]$settings.syncMaxHours) { 'Fail' } else { 'Pass' }
        Detail = 'Laatste synchronisatie {0} ({1} uur geleden; normaal elke 30 minuten).' -f $last.ToLocalTime().ToString('yyyy-MM-dd HH:mm'), $hours
    }
}
