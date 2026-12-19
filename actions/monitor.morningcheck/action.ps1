<#
.SYNOPSIS
    Morning check of one tenant: five signals that need attention today. Reads only.
.DESCRIPTION
    Returns exactly five check results, in a fixed order: forwarding, risky users, expiring items,
    non-compliant devices and licences. A check that cannot run (no licence, no permission, no
    Exchange) is Info with notChecked; another error is Error for that check only. A refused
    sign-in (401) stops the run.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext
)

$domain = $JorContext.Tenant.primaryDomain
$maxItems = 50
$maxPages = 20

function New-MorningResult {
    <#
    .SYNOPSIS
        One check result with the evidence the morning check screen reads.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory object only.')]
    [CmdletBinding()]
    param(
        [string]$Check, [string]$Status, [string]$Summary, [object[]]$Items = @(), [int]$Total = 0,
        [bool]$Truncated = $false, [string]$Reason, [string[]]$Problems
    )

    $evidence = [ordered]@{
        total      = $Total
        items      = @($Items | Select-Object -First $maxItems)
        truncated  = $Truncated
        notChecked = [bool]$Reason
        reason     = if ($Reason) { $Reason } else { $null }
    }
    if ($PSBoundParameters.ContainsKey('Problems')) { $evidence['problems'] = @($Problems) }
    New-JorCheckResult -Check $Check -Target $domain -Status $Status -Summary $Summary -Evidence $evidence
}

function Read-MorningList {
    <#
    .SYNOPSIS
        All items of a Graph list, following @odata.nextLink.
    #>
    [CmdletBinding()]
    param([string]$Uri)

    $items = [System.Collections.Generic.List[object]]::new()
    $path = $Uri
    $page = 0
    # shortcut: at most 20 pages per check, raise the limit when a tenant has more.
    while ($path -and $page -lt $maxPages) {
        $page++
        $body = Invoke-JorGraph -JorContext $JorContext -Uri $path -Raw
        $value = if ($body.PSObject.Properties['value']) { $body.value } else { @() }
        foreach ($item in @($value | Where-Object { $_ })) { $items.Add($item) }
        $next = if ($body.PSObject.Properties['@odata.nextLink']) { [string]$body.'@odata.nextLink' } else { '' }
        $path = $next -replace '^https://graph\.microsoft\.com/v1\.0/', ''
    }
    [pscustomobject]@{ Items = $items.ToArray(); Truncated = [bool]$path }
}

function Invoke-MorningCheck {
    <#
    .SYNOPSIS
        Runs one check; turns an error into Info (not checked) or Error, and stops on a 401.
    #>
    [CmdletBinding()]
    param([string]$Check, [string]$LicenseReason, [scriptblock]$ScriptBlock)

    try {
        & $ScriptBlock
    }
    catch {
        $message = $_.Exception.Message
        switch (Get-JorCheckErrorKind -Message $message) {
            'SignIn' { throw "Microsoft Graph weigerde de aanmelding voor $($JorContext.Tenant.displayName) (401). Meld je opnieuw aan." }
            'NotLicensed' { New-MorningResult -Check $Check -Status Info -Summary "Niet gecontroleerd: $LicenseReason" -Reason $LicenseReason }
            'NoAccess' {
                $reason = 'Geen leesrecht: het account of de Reader-app mist een recht of rol.'
                New-MorningResult -Check $Check -Status Info -Summary "Niet gecontroleerd: $reason" -Reason $reason
            }
            default {
                $text = "De controle kon niet worden uitgevoerd: $message"
                New-MorningResult -Check $Check -Status Error -Summary $(if ($text.Length -gt 1000) { $text.Substring(0, 997) + '...' } else { $text })
            }
        }
    }
}

$suffix = { param([bool]$Truncated) if ($Truncated) { ' (niet alles gelezen)' } else { '' } }

# 1. Mailboxes that forward to an external address.
if (-not $JorContext.Services.Contains('Exchange')) {
    $reason = 'Geen verbinding met Exchange Online.'
    New-MorningResult -Check 'morning.forwarding' -Status Info -Summary "Niet gecontroleerd: $reason" -Reason $reason
}
else {
    Invoke-MorningCheck -Check 'morning.forwarding' -LicenseReason 'Vraagt een licentie die deze tenant niet heeft.' -ScriptBlock {
        $accepted = @(Get-AcceptedDomain -ErrorAction Stop | ForEach-Object { [string]$_.DomainName })
        $found = @(Get-EXOMailbox -ResultSize Unlimited -Filter 'ForwardingSmtpAddress -ne $null' -Properties ForwardingSmtpAddress, DeliverToMailboxAndForward -ErrorAction Stop |
                Where-Object { Test-JorExternalAddress -Address $_.ForwardingSmtpAddress -AcceptedDomain $accepted } |
                ForEach-Object {
                    $target = ([string]$_.ForwardingSmtpAddress) -replace '^smtp:', ''
                    $upn = [string]$_.UserPrincipalName
                    [ordered]@{ key = "$upn|$target"; upn = $upn; displayName = [string]$_.DisplayName; target = $target; keepsCopy = [bool]$_.DeliverToMailboxAndForward }
                } | Sort-Object -Property { $_.upn })
        New-MorningResult -Check 'morning.forwarding' -Status $(if ($found.Count -gt 0) { 'Fail' } else { 'Pass' }) -Total $found.Count -Items $found `
            -Summary $(if ($found.Count -gt 0) { "$($found.Count) mailbox(en) sturen door naar buiten." } else { 'Niets gevonden.' })
    }
}

# 2. Users Identity Protection sees as a risk, or confirmed compromised.
Invoke-MorningCheck -Check 'morning.riskyusers' -LicenseReason 'Vraagt Entra ID P2.' -ScriptBlock {
    $list = Read-MorningList -Uri "identityProtection/riskyUsers?`$filter=riskState eq 'atRisk' or riskState eq 'confirmedCompromised'"
    $levels = @{ high = 0; medium = 1; low = 2 }
    $found = @($list.Items | ForEach-Object {
            [ordered]@{
                key = [string]$_.id; id = [string]$_.id; upn = [string]$_.userPrincipalName; displayName = [string]$_.userDisplayName
                riskLevel = [string]$_.riskLevel; riskState = [string]$_.riskState; riskLastUpdatedDateTime = [string]$_.riskLastUpdatedDateTime
            }
        } | Sort-Object -Property @{ Expression = { if ($_.riskState -eq 'confirmedCompromised') { 0 } else { 1 } } }, @{ Expression = { if ($levels.ContainsKey($_.riskLevel)) { $levels[$_.riskLevel] } else { 3 } } }, @{ Expression = { $_.upn } })
    $severe = @($found | Where-Object { $_.riskState -eq 'confirmedCompromised' -or $_.riskLevel -eq 'high' })
    $status = if ($severe.Count -gt 0) { 'Fail' } elseif ($found.Count -gt 0) { 'Warning' } else { 'Pass' }
    New-MorningResult -Check 'morning.riskyusers' -Status $status -Total $found.Count -Items $found -Truncated $list.Truncated `
        -Summary ($(if ($found.Count -gt 0) { "$($found.Count) gebruiker(s) met risico." } else { 'Niets gevonden.' }) + (& $suffix $list.Truncated))
}

# 3. Secrets, certificates and subscriptions that run out within 30 days.
Invoke-MorningCheck -Check 'morning.expiring' -LicenseReason 'Vraagt een licentie die deze tenant niet heeft.' -ScriptBlock {
    $data = Get-JorExpiringData -Days 30 -Reader { param([string]$Path) Invoke-JorGraph -JorContext $JorContext -Uri $Path -Raw }
    $problems = @($data.problems)
    $found = @($data.items | ForEach-Object {
            $key = if ($_.kind -eq 'subscription') { "subscription|$($_.name)|$($_.expiresAt)" } else { "$($_.kind)|$($_.name)|$($_.detail)|$($_.expiresAt)" }
            [ordered]@{ key = $key; kind = $_.kind; name = $_.name; detail = $_.detail; expiresAt = $_.expiresAt; daysLeft = $_.daysLeft }
        } | Sort-Object -Property @{ Expression = { $_.daysLeft } }, @{ Expression = { $_.name } })
    if ($found.Count -eq 0 -and $problems.Count -gt 0) {
        $text = $problems -join ' '
        return New-MorningResult -Check 'morning.expiring' -Status Error -Summary $(if ($text.Length -gt 1000) { $text.Substring(0, 997) + '...' } else { $text }) -Problems $problems
    }
    $status = if (@($found | Where-Object { $_.daysLeft -le 7 }).Count -gt 0) { 'Fail' } elseif ($found.Count -gt 0) { 'Warning' } else { 'Pass' }
    New-MorningResult -Check 'morning.expiring' -Status $status -Total $found.Count -Items $found -Problems $problems `
        -Summary $(if ($found.Count -gt 0) { "$($found.Count) item(s) verlopen binnen 30 dagen." } else { 'Niets gevonden.' })
}

# 4. Intune devices that are not compliant.
Invoke-MorningCheck -Check 'morning.noncompliant' -LicenseReason 'Deze tenant heeft geen Intune.' -ScriptBlock {
    $list = Read-MorningList -Uri "deviceManagement/managedDevices?`$filter=complianceState eq 'noncompliant'&`$select=id,deviceName,userPrincipalName,operatingSystem,lastSyncDateTime"
    $found = @($list.Items | ForEach-Object {
            [ordered]@{ key = [string]$_.id; id = [string]$_.id; deviceName = [string]$_.deviceName; upn = [string]$_.userPrincipalName; operatingSystem = [string]$_.operatingSystem; lastSyncDateTime = [string]$_.lastSyncDateTime }
        } | Sort-Object -Property { $_.deviceName })
    New-MorningResult -Check 'morning.noncompliant' -Status $(if ($found.Count -gt 0) { 'Warning' } else { 'Pass' }) -Total $found.Count -Items $found -Truncated $list.Truncated `
        -Summary ($(if ($found.Count -gt 0) { "$($found.Count) apparaat/apparaten niet compliant." } else { 'Niets gevonden.' }) + (& $suffix $list.Truncated))
}

# 5. Licences that are used up, nearly used up or over-assigned (free licences left out).
Invoke-MorningCheck -Check 'morning.licenses' -LicenseReason 'Vraagt een licentie die deze tenant niet heeft.' -ScriptBlock {
    $free = @(Get-JorFreeSku)
    $list = Read-MorningList -Uri 'subscribedSkus'
    $found = @($list.Items | Where-Object { [string]$_.capabilityStatus -eq 'Enabled' -and [string]$_.skuPartNumber -notin $free } | ForEach-Object {
            $enabled = [int]$_.prepaidUnits.enabled
            $consumed = [int]$_.consumedUnits
            $available = $enabled - $consumed
            if ($available -lt 0 -or ($available -eq 0 -and $consumed -ge 1) -or ($enabled -gt 0 -and $consumed / $enabled -gt 0.95)) {
                [ordered]@{ key = [string]$_.skuId; skuId = [string]$_.skuId; skuPartNumber = [string]$_.skuPartNumber; name = Get-JorSkuDisplayName -SkuPartNumber ([string]$_.skuPartNumber); enabled = $enabled; consumed = $consumed; available = $available }
            }
        } | Sort-Object -Property @{ Expression = { $_.available } }, @{ Expression = { $_.name } })
    $status = if (@($found | Where-Object { $_.available -lt 0 }).Count -gt 0) { 'Fail' } elseif ($found.Count -gt 0) { 'Warning' } else { 'Pass' }
    New-MorningResult -Check 'morning.licenses' -Status $status -Total $found.Count -Items $found -Truncated $list.Truncated `
        -Summary ($(if ($found.Count -gt 0) { "$($found.Count) licentie(s) op of bijna op." } else { 'Niets gevonden.' }) + (& $suffix $list.Truncated))
}
