<#
.SYNOPSIS
    Deletes user accounts. Deleted users stay restorable for 30 days.
.DESCRIPTION
    Safety checks before a user is planned for deletion; the user is skipped when:
    - it is the account you are signed in with;
    - it is synchronized from on-premises AD (delete it there);
    - it holds an active or eligible (PIM) administrator role.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Users
)

$names = @($Users -split '[\r\n,;]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
if ($names.Count -eq 0) {
    throw 'Geef minstens één gebruiker op.'
}
if ($names.Count -gt 100) {
    throw "Maximaal 100 gebruikers per keer; je gaf er $($names.Count)."
}

$fields = 'id,displayName,userPrincipalName,accountEnabled,onPremisesSyncEnabled,assignedLicenses,createdDateTime'
$checkEligible = $true
foreach ($name in $names) {
    $user = $null
    try {
        $user = Invoke-JorGraph -JorContext $JorContext -Uri "users/$([uri]::EscapeDataString($name))?`$select=$fields"
    }
    catch {
        if ($_.Exception.Message -notmatch '^Graph-fout (400|404)') { throw }
    }
    if (-not $user) {
        Write-JorLog -Level Warn -Message "Gebruiker '$name' niet gevonden."
        [pscustomobject]@{ UserPrincipalName = $name; DisplayName = $null; AccountEnabled = $null; Licenses = $null; Created = $null; Result = 'Niet gevonden' }
        continue
    }
    $row = [ordered]@{
        UserPrincipalName = $user.userPrincipalName
        DisplayName       = $user.displayName
        AccountEnabled    = [bool]$user.accountEnabled
        Licenses          = @($user.assignedLicenses).Count
        Created           = $user.createdDateTime
        Result            = $null
    }

    $reason = $null
    if ($JorContext.Account -and [string]::Equals($JorContext.Account, $user.userPrincipalName, [System.StringComparison]::OrdinalIgnoreCase)) {
        $reason = 'Overgeslagen: dit is je eigen account'
    }
    elseif ($user.onPremisesSyncEnabled) {
        $reason = 'Overgeslagen: komt uit on-prem AD, verwijder het daar'
    }
    else {
        $roles = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($user.id)/memberOf/microsoft.graph.directoryRole?`$select=displayName" -All |
                ForEach-Object { $_.displayName })
        if ($checkEligible) {
            try {
                $filter = [uri]::EscapeDataString("principalId eq '$($user.id)'")
                $roles += @(Invoke-JorGraph -JorContext $JorContext -Uri "roleManagement/directory/roleEligibilityScheduleInstances?`$filter=$filter&`$expand=roleDefinition" -All |
                        ForEach-Object { "$($_.roleDefinition.displayName) (PIM)" })
            }
            catch {
                # Without Entra ID P2 or the permission there are no eligible roles to read.
                $checkEligible = $false
                Write-JorLog -Level Warn -Message "PIM-rollen konden niet worden gelezen; alleen actieve beheerdersrollen zijn gecontroleerd. ($($_.Exception.Message))"
            }
        }
        if ($roles.Count -gt 0) {
            $reason = 'Overgeslagen: heeft beheerdersrol {0}' -f (($roles | Select-Object -Unique) -join ', ')
        }
    }
    if ($reason) {
        Write-JorLog -Level Warn -Message "$($user.userPrincipalName): $reason."
        $row.Result = $reason
        [pscustomobject]$row
        continue
    }

    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName -Operation 'Gebruiker verwijderen' -PassThru -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Method DELETE -Uri "users/$($user.id)"
    }
    $row.Result = $change.Label
    [pscustomobject]$row
}
