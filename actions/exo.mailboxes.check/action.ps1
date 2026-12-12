<#
.SYNOPSIS
    One mailbox at a glance: forwarding, inbox rules, delegates, automatic reply and size.
.DESCRIPTION
    Read only. Forwarding to an address outside the accepted domains and suspicious inbox rules
    (see Get-ActionRuleInfo) get Attention = true. Gebruiker 360 shows these rows as its Mailbox
    block.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'The Exchange cmdlets use the connection JorShell opened for this context.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Mailbox
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$row = {
    param([string]$Item, [string]$Value, [bool]$Attention = $false)
    [pscustomobject]@{ Item = $Item; Value = $Value; Attention = $Attention }
}
$typeLabels = @{ UserMailbox = 'Gebruiker'; SharedMailbox = 'Gedeeld'; RoomMailbox = 'Ruimte'; EquipmentMailbox = 'Apparatuur' }
$system = '^(NT AUTHORITY\\|S-1-5-|.*\\Discovery Management$)'

$domains = @(Get-AcceptedDomain -ErrorAction Stop | ForEach-Object { ([string]$_.DomainName).ToLowerInvariant() })
$box = Get-ActionMailbox -Identity $Mailbox -Properties RecipientTypeDetails, GrantSendOnBehalfTo, ForwardingAddress, ForwardingSmtpAddress, DeliverToMailboxAndForward, ArchiveStatus
$address = [string]$box.PrimarySmtpAddress

$type = [string]$box.RecipientTypeDetails
& $row 'Soort' $(if ($typeLabels.ContainsKey($type)) { $typeLabels[$type] } else { $type })

$statistics = @(Get-EXOMailboxStatistics -Identity $address -ErrorAction SilentlyContinue) | Select-Object -First 1
$size = if ($statistics) { ([string]$statistics.TotalItemSize -replace '\s*\(.*$', '').Trim() } else { '' }
$archive = if ([string]$box.ArchiveStatus -eq 'Active') { ', met archief' } else { '' }
& $row 'Grootte' $(if ($size) { "$size$archive" } else { 'Onbekend' })

$smtp = [string]$box.ForwardingSmtpAddress -replace '^smtp:', ''
$forwardTo = if ($smtp) { $smtp } elseif ($box.ForwardingAddress) { [string]$box.ForwardingAddress } else { '' }
if (-not $forwardTo) {
    & $row 'Doorsturen' 'Uit'
}
else {
    $external = $smtp -match '@([^@]+)$' -and $domains -notcontains $Matches[1].ToLowerInvariant()
    $copy = if ($box.DeliverToMailboxAndForward) { ' (met kopie)' } else { ' (zonder kopie)' }
    & $row 'Doorsturen' "Naar $forwardTo$copy$(if ($external) { ', extern adres' })" $external
}

try {
    $rules = @(Get-InboxRule -Mailbox $address -ErrorAction Stop)
    $suspicious = @(foreach ($rule in $rules) {
            $info = Get-ActionRuleInfo -Rule $rule -Domains $domains
            if ($info.Reasons.Count) { [pscustomobject]@{ Rule = $rule; Info = $info } }
        })
    $summary = if ($rules.Count -eq 0) { 'Geen' } else { "$($rules.Count) regel(s), waarvan $($suspicious.Count) verdacht" }
    & $row 'Inboxregels' $summary ($suspicious.Count -gt 0)
    foreach ($item in $suspicious) {
        $off = if ($item.Rule.Enabled) { '' } else { ' (staat uit)' }
        & $row "Inboxregel '$($item.Rule.Name)'" "$($item.Info.Reasons -join '; ')$off" $true
    }
}
catch {
    Write-JorLog -Level Warn -Message "Inboxregels van $address niet gelezen: $($_.Exception.Message)"
    & $row 'Inboxregels' 'Niet gelezen'
}

$fullAccess = @(Get-EXOMailboxPermission -Identity $address -ErrorAction SilentlyContinue | Where-Object {
        -not $_.IsInherited -and [string]$_.User -notmatch $system -and @($_.AccessRights) -contains 'FullAccess'
    } | ForEach-Object { [string]$_.User })
$sendAs = @(Get-EXORecipientPermission -Identity $address -ErrorAction SilentlyContinue | Where-Object {
        -not $_.IsInherited -and [string]$_.Trustee -notmatch $system -and @($_.AccessRights) -contains 'SendAs'
    } | ForEach-Object { [string]$_.Trustee })
$onBehalf = @($box.GrantSendOnBehalfTo | Where-Object { $_ } | ForEach-Object { [string]$_ })
& $row 'Volledige toegang' $(if ($fullAccess.Count) { $fullAccess -join ', ' } else { 'Niemand' })
& $row 'Verzenden als' $(if ($sendAs.Count) { $sendAs -join ', ' } else { 'Niemand' })
if ($onBehalf.Count) { & $row 'Verzenden namens' ($onBehalf -join ', ') }

$reply = @(Get-MailboxAutoReplyConfiguration -Identity $address -ErrorAction SilentlyContinue) | Select-Object -First 1
$state = if ($reply) { [string]$reply.AutoReplyState } else { '' }
$replyText = switch ($state) {
    'Enabled' { 'Aan' }
    'Scheduled' { if ($reply.EndTime) { "Gepland, tot $(([datetime]$reply.EndTime).ToString('d-M-yyyy HH:mm', [cultureinfo]::InvariantCulture))" } else { 'Gepland' } }
    'Disabled' { 'Uit' }
    default { 'Onbekend' }
}
& $row 'Automatisch antwoord' $replyText
