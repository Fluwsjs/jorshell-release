<#
.SYNOPSIS
    Lists the users of the tenant with their status, licences and last sign-in.
.DESCRIPTION
    The last sign-in (signInActivity) needs Entra ID P1 or P2 and AuditLog.Read.All. Without
    it the list is returned without sign-in dates and a warning is logged.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [string]
    $Search,

    [ValidateSet('All', 'Member', 'Guest')]
    [string]
    $UserType = 'All',

    [bool]
    $IncludeDisabled = $true
)

$fields = 'id,displayName,userPrincipalName,mail,department,jobTitle,accountEnabled,userType,createdDateTime,onPremisesSyncEnabled,assignedLicenses'
$filters = [System.Collections.Generic.List[string]]::new()
if ($Search) {
    $value = $Search.Replace("'", "''")
    $filters.Add("(startswith(displayName,'$value') or startswith(userPrincipalName,'$value'))")
}
$query = if ($filters.Count -gt 0) { '&$filter=' + [uri]::EscapeDataString($filters -join ' and ') } else { '' }

# Licence names: skuId -> skuPartNumber of this tenant.
$skuNames = @{}
foreach ($sku in @(Invoke-JorGraph -JorContext $JorContext -Uri 'subscribedSkus?$select=skuId,skuPartNumber')) {
    $skuNames[[string]$sku.skuId] = [string]$sku.skuPartNumber
}

$withSignIn = $true
try {
    # signInActivity limits the page size to 120.
    $users = @(Invoke-JorGraph -JorContext $JorContext -Uri "users?`$select=$fields,signInActivity&`$top=120$query" -All)
}
catch {
    if ($_.Exception.Message -notmatch '403|premium|B2C|signInActivity|Authorization_RequestDenied') {
        throw
    }
    Write-JorLog -Level Warn -Message 'Laatste aanmelding is niet beschikbaar (vereist Entra ID P1/P2 en het recht AuditLog.Read.All). De lijst wordt zonder aanmeldgegevens opgehaald.'
    $withSignIn = $false
    $users = @(Invoke-JorGraph -JorContext $JorContext -Uri "users?`$select=$fields&`$top=999$query" -All)
}
Write-JorLog -Message "$($users.Count) gebruiker(s) gelezen."

foreach ($user in $users) {
    if (-not $IncludeDisabled -and -not $user.accountEnabled) { continue }
    if ($UserType -ne 'All' -and [string]$user.userType -ne $UserType) { continue }

    $lastSignIn = $null
    if ($withSignIn -and $user.PSObject.Properties['signInActivity'] -and $user.signInActivity) {
        $activity = $user.signInActivity
        $dates = @(
            $activity.PSObject.Properties['lastSignInDateTime'], $activity.PSObject.Properties['lastNonInteractiveSignInDateTime'],
            $activity.PSObject.Properties['lastSuccessfulSignInDateTime']
        ) | Where-Object { $_ -and $_.Value } | ForEach-Object { [datetime]$_.Value }
        $lastSignIn = $dates | Sort-Object -Descending | Select-Object -First 1
    }
    $licenses = @($user.assignedLicenses | ForEach-Object {
            $name = $skuNames[[string]$_.skuId]
            if ($name) { $name } else { [string]$_.skuId }
        })

    [pscustomobject]@{
        DisplayName       = $user.displayName
        UserPrincipalName = $user.userPrincipalName
        Mail              = $user.mail
        Department        = $user.department
        JobTitle          = $user.jobTitle
        AccountEnabled    = [bool]$user.accountEnabled
        UserType          = $user.userType
        Licenses          = $licenses -join ', '
        LastSignIn        = $lastSignIn
        Created           = $user.createdDateTime
        OnPremisesSync    = [bool]$user.onPremisesSyncEnabled
        Id                = $user.id
    }
}
