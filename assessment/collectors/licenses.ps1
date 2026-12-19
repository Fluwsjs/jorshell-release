<#
.SYNOPSIS
    Assessment collector Licenties: unused licences, licences on disabled accounts and licensed
    users who do not sign in.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'Used by the helpers of _shared.ps1.')]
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

function Get-SkuName {
    <#
    .SYNOPSIS
        Part numbers of the subscriptions by sku id.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $names = @{}
    foreach ($sku in @(Get-AssessmentSku)) {
        $names[[string]$sku.skuId] = [string]$sku.skuPartNumber
    }
    $names
}

Invoke-JorCheck -Assessment $Assessment -Id 'LIC-01' -Title 'Ongebruikte licenties' -Severity Low `
    -Effort QuickWin -Impact 'Ongebruikte licenties kosten elke maand geld zonder dat iemand ze gebruikt.' `
    -Recommendation 'Verlaag bij de volgende verlenging het aantal licenties, of wijs ze toe. Proef- en gratis abonnementen zijn niet meegeteld.' `
    -Reference 'https://learn.microsoft.com/microsoft-365/commerce/licenses/buy-licenses' -ScriptBlock {
    $skus = @(Get-AssessmentSku)
    $lines = [System.Collections.Generic.List[string]]::new()
    $unused = 0
    foreach ($sku in $skus | Sort-Object skuPartNumber) {
        $enabled = [int]$sku.prepaidUnits.enabled
        $consumed = [int]$sku.consumedUnits
        # Free and viral subscriptions have thousands of units: not worth counting.
        if ($sku.capabilityStatus -ne 'Enabled' -or $enabled -le 0 -or $enabled -ge 10000 -or $sku.skuPartNumber -match 'FREE|TRIAL|VIRAL|DEVELOPER|EXPLORATORY') { continue }
        $lines.Add(('{0}: {1} van {2} in gebruik' -f $sku.skuPartNumber, $consumed, $enabled))
        if ($enabled -gt $consumed) { $unused += $enabled - $consumed }
    }
    @{
        Status          = if ($unused -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = "$unused betaalde licentie(s) niet toegewezen."
        AffectedObjects = $lines.ToArray()
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'LIC-02' -Title 'Licenties op uitgeschakelde accounts' -Severity Medium `
    -Effort QuickWin -Impact 'Licenties op uitgeschakelde accounts kosten geld voor mensen die er niet meer zijn.' `
    -Recommendation 'Haal licenties weg bij uitgeschakelde accounts. Uitzondering: gedeelde mailboxen boven 50 GB of met archief en accounts in een bewaarperiode hebben er soms een nodig.' `
    -Reference 'https://learn.microsoft.com/microsoft-365/admin/manage/remove-licenses-from-users' -ScriptBlock {
    $names = Get-SkuName
    $licensed = @((Get-AssessmentUser).Users | Where-Object { $_.accountEnabled -eq $false -and @($_.assignedLicenses | Where-Object { $_ }).Count -gt 0 } | Sort-Object displayName)
    @{
        Status          = if ($licensed.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} uitgeschakeld(e) account(s) met een licentie ({1} licentie(s)).' -f $licensed.Count, (@($licensed | ForEach-Object { @($_.assignedLicenses | Where-Object { $_ }).Count }) | Measure-Object -Sum).Sum
        AffectedObjects = @($licensed | ForEach-Object {
                '{0}: {1}' -f (Format-AssessmentPrincipal $_), ((@($_.assignedLicenses) | ForEach-Object { $id = [string]$_.skuId; if ($names.ContainsKey($id)) { $names[$id] } else { $id } }) -join ', ')
            })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'LIC-03' -Title 'Licenties van gebruikers die zich niet aanmelden' -Severity Low -Requires EntraP1 `
    -Effort QuickWin -Impact 'Licenties van gebruikers die zich niet aanmelden kosten geld en wijzen op accounts die weg kunnen.' `
    -Recommendation 'Ga na of deze gebruikers hun licentie nog nodig hebben; haal hem anders weg of schakel het account uit.' `
    -Reference 'https://learn.microsoft.com/entra/identity/monitoring-health/howto-manage-inactive-user-accounts' -ScriptBlock {
    $data = Get-AssessmentUser
    if (-not $data.HasSignIn) { return @{ Status = $data.SignInStatus; Detail = 'Aanmeldgegevens zijn niet leesbaar (Entra ID P1 en het recht AuditLog.Read.All zijn nodig).' } }
    $limit = $now.AddDays(-[int]$settings.inactiveDays)
    $idle = @($data.Users | Where-Object {
            $_.accountEnabled -and @($_.assignedLicenses | Where-Object { $_ }).Count -gt 0 -and (ConvertTo-AssessmentDate $_.createdDateTime) -lt $limit -and -not ((Get-AssessmentLastSignIn $_) -gt $limit)
        } | Sort-Object displayName)
    $licensedCount = @($data.Users | Where-Object { $_.accountEnabled -and @($_.assignedLicenses | Where-Object { $_ }).Count -gt 0 }).Count
    @{
        Status          = if ($idle.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} van de {1} gelicentieerde gebruikers meldde zich de laatste {2} dagen niet aan.' -f $idle.Count, $licensedCount, $settings.inactiveDays
        AffectedObjects = @($idle | ForEach-Object { '{0}: laatst aangemeld {1}' -f (Format-AssessmentPrincipal $_), (Format-AssessmentDate (Get-AssessmentLastSignIn $_)) })
    }
}
