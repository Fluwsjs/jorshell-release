<#
.SYNOPSIS
    Assigns a licence directly to users, or removes a direct assignment.
.DESCRIPTION
    Adding: users without a usage location are skipped (Microsoft refuses the licence), and the
    action stops before any change when there are fewer free licences than users to assign.
    Removing: a licence that only comes from a group is skipped; remove the user from the group.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Users,

    [Parameter(Mandatory)]
    [string]
    $License,

    [ValidateSet('Add', 'Remove')]
    [string]
    $Mode = 'Add'
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$names = Get-ActionNameList -Value $Users -Maximum 200
$License = $License.Trim()
$skus = @(Invoke-JorGraph -JorContext $JorContext -Uri 'subscribedSkus')
$sku = @($skus | Where-Object { [string]$_.skuPartNumber -eq $License -or [string]$_.skuId -eq $License }) | Select-Object -First 1
if (-not $sku) {
    $known = (@($skus | ForEach-Object { [string]$_.skuPartNumber } | Sort-Object) -join ', ')
    throw "Licentie '$License' niet gevonden in deze tenant. Beschikbaar: $known."
}
$skuName = [string]$sku.skuPartNumber
$skuId = [string]$sku.skuId
$free = [int]$sku.prepaidUnits.enabled - [int]$sku.consumedUnits
Write-JorLog -Message "Licentie $skuName : $free van $([int]$sku.prepaidUnits.enabled) vrij."

$fields = 'id,displayName,userPrincipalName,usageLocation,assignedLicenses,licenseAssignmentStates'
$plan = foreach ($name in $names) {
    $user = Get-ActionUser -JorContext $JorContext -Identity $name -Select $fields
    $row = [ordered]@{ UserPrincipalName = $name; DisplayName = $null; License = $skuName; UsageLocation = $null; Result = $null; User = $user }
    if (-not $user) {
        Write-JorLog -Level Warn -Message "Gebruiker '$name' niet gevonden."
        $row.Result = 'Niet gevonden'
        [pscustomobject]$row
        continue
    }
    $row.UserPrincipalName = $user.userPrincipalName
    $row.DisplayName = $user.displayName
    $row.UsageLocation = $user.usageLocation
    $has = @($user.assignedLicenses | Where-Object { [string]$_.skuId -eq $skuId }).Count -gt 0
    $states = @($user.licenseAssignmentStates | Where-Object { [string]$_.skuId -eq $skuId })
    $direct = @($states | Where-Object { -not $_.assignedByGroup }).Count -gt 0
    if ($Mode -eq 'Add') {
        if ($direct) { $row.Result = 'Had de licentie al' }
        elseif (-not $user.usageLocation) { $row.Result = 'Overgeslagen: gebruikslocatie ontbreekt' }
    }
    else {
        if (-not $has) { $row.Result = 'Had de licentie niet' }
        elseif (-not $direct) { $row.Result = 'Overgeslagen: komt via een groep, haal de gebruiker uit die groep' }
    }
    [pscustomobject]$row
}

if ($Mode -eq 'Add') {
    # Users who only had it through a group do not use an extra licence.
    $needed = @($plan | Where-Object { -not $_.Result -and @($_.User.assignedLicenses | Where-Object { [string]$_.skuId -eq $skuId }).Count -eq 0 }).Count
    if ($needed -gt $free) {
        throw "Er zijn $free licentie(s) $skuName vrij, maar $needed nodig. Er is niets gewijzigd."
    }
}

foreach ($row in $plan) {
    if (-not $row.Result) {
        $user = $row.User
        $operation = if ($Mode -eq 'Add') { "Licentie toewijzen: $skuName" } else { "Licentie verwijderen: $skuName" }
        $body = if ($Mode -eq 'Add') { @{ addLicenses = @(@{ skuId = $skuId; disabledPlans = @() }); removeLicenses = @() } } else { @{ addLicenses = @(); removeLicenses = @($skuId) } }
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName -Operation $operation -PassThru -ScriptBlock {
            $null = Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "users/$($user.id)/assignLicense" -Body $body
        }
        $row.Result = $change.Label
    }
    $row | Select-Object -Property * -ExcludeProperty User
}
