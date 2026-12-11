<#
.SYNOPSIS
    Sets department, job title, company, office, manager or usage location of users.
.DESCRIPTION
    Only the fields you fill in are set, and only where they differ from the current value.
    For accounts synchronized from on-premises AD only the usage location can be set here; the
    other fields come from AD and are skipped with a note.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Users,

    [string]
    $Department,

    [string]
    $JobTitle,

    [string]
    $CompanyName,

    [string]
    $OfficeLocation,

    [string]
    $Manager,

    [string]
    $UsageLocation
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$names = Get-ActionNameList -Value $Users -Maximum 200
$wanted = [ordered]@{}
foreach ($pair in @(@('department', $Department, 'afdeling'), @('jobTitle', $JobTitle, 'functie'), @('companyName', $CompanyName, 'bedrijf'), @('officeLocation', $OfficeLocation, 'kantoor'))) {
    if ($pair[1] -and $pair[1].Trim()) { $wanted[$pair[0]] = @($pair[1].Trim(), $pair[2]) }
}
if ($UsageLocation -and $UsageLocation.Trim()) {
    if ($UsageLocation.Trim() -notmatch '^[A-Za-z]{2}$') {
        throw "Gebruikslocatie '$UsageLocation' is geen landcode van twee letters."
    }
    $wanted['usageLocation'] = @($UsageLocation.Trim().ToUpperInvariant(), 'gebruikslocatie')
}
$managerUser = $null
if ($Manager -and $Manager.Trim()) {
    $managerUser = Get-ActionUser -JorContext $JorContext -Identity $Manager
    if (-not $managerUser) {
        throw "Manager '$Manager' niet gevonden."
    }
}
if ($wanted.Count -eq 0 -and -not $managerUser) {
    throw 'Vul minstens één veld in om te wijzigen.'
}

$fields = 'id,displayName,userPrincipalName,onPremisesSyncEnabled,' + (@($wanted.Keys) -join ',')
foreach ($name in $names) {
    $user = Get-ActionUser -JorContext $JorContext -Identity $name -Select $fields.TrimEnd(',')
    if (-not $user) {
        Write-JorLog -Level Warn -Message "Gebruiker '$name' niet gevonden."
        [pscustomobject]@{ UserPrincipalName = $name; DisplayName = $null; Changes = $null; Result = 'Niet gevonden' }
        continue
    }
    $notes = [System.Collections.Generic.List[string]]::new()
    $body = [ordered]@{}
    $labels = [System.Collections.Generic.List[string]]::new()
    foreach ($key in $wanted.Keys) {
        $value = $wanted[$key][0]
        if ([string]$user.$key -ceq $value) { continue }
        if ($user.onPremisesSyncEnabled -and $key -ne 'usageLocation') {
            $notes.Add("$($wanted[$key][1]) komt uit on-prem AD")
            continue
        }
        $body[$key] = $value
        $labels.Add("$($wanted[$key][1]) '$value'")
    }
    $setManager = $false
    if ($managerUser) {
        if ($managerUser.id -eq $user.id) {
            $notes.Add('kan niet zijn eigen manager zijn')
        }
        elseif ($user.onPremisesSyncEnabled) {
            $notes.Add('manager komt uit on-prem AD')
        }
        else {
            $current = $null
            try {
                $current = Invoke-JorGraph -JorContext $JorContext -Uri "users/$($user.id)/manager?`$select=id"
            }
            catch {
                if ($_.Exception.Message -notmatch '^Graph-fout 404') { throw }
            }
            if (-not $current -or [string]$current.id -ne [string]$managerUser.id) {
                $setManager = $true
                $labels.Add("manager $($managerUser.userPrincipalName)")
            }
        }
    }

    $row = [ordered]@{ UserPrincipalName = $user.userPrincipalName; DisplayName = $user.displayName; Changes = ($labels -join ', '); Result = $null }
    if ($labels.Count -eq 0) {
        $row.Result = if ($notes.Count) { "Overgeslagen: $($notes -join '; ')" } else { 'Al zo ingesteld' }
        [pscustomobject]$row
        continue
    }
    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName -Operation "Gegevens wijzigen: $($labels -join ', ')" -PassThru -ScriptBlock {
        if ($body.Count) {
            Invoke-JorGraph -JorContext $JorContext -Method PATCH -Uri "users/$($user.id)" -Body $body
        }
        if ($setManager) {
            Invoke-JorGraph -JorContext $JorContext -Method PUT -Uri "users/$($user.id)/manager/`$ref" -Body @{ '@odata.id' = "https://graph.microsoft.com/v1.0/users/$($managerUser.id)" }
        }
    }
    $row.Result = if ($notes.Count) { "$($change.Label) (niet: $($notes -join '; '))" } else { $change.Label }
    [pscustomobject]$row
}
