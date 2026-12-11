<#
.SYNOPSIS
    Lists inbox rules and marks the ones that forward outside the organization or hide mail.
.DESCRIPTION
    Suspicious, the usual signs of a compromised mailbox: forwarding or redirecting to an
    address outside the accepted domains, deleting messages, moving them to RSS Feeds,
    Conversation History or Archive, marking them as read, or a name of only punctuation.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'The Exchange cmdlets use the connection JorShell opened for this context.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [string]
    $Mailbox,

    [bool]
    $SuspiciousOnly = $false
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$domains = @(Get-AcceptedDomain -ErrorAction Stop | ForEach-Object { ([string]$_.DomainName).ToLowerInvariant() })
$mailboxes = if ($Mailbox -and $Mailbox.Trim()) {
    @(Get-ActionMailbox -Identity $Mailbox -Properties RecipientTypeDetails)
}
else {
    @(Get-EXOMailbox -RecipientTypeDetails UserMailbox -ResultSize Unlimited -ErrorAction Stop)
}
Write-JorLog -Message "$($mailboxes.Count) mailbox(en) te controleren."
$hiddenFolders = 'RSS Feeds|RSS-feeds|Conversation History|Gespreksgeschiedenis|Archive|Archief'

function Get-RuleAddress($Value) {
    foreach ($entry in @($Value)) {
        $text = [string]$entry
        if ($text -match '\[SMTP:([^\]]+)\]') { $Matches[1] }
        elseif ($text) { $text }
    }
}

$index = 0
$suspiciousCount = 0
foreach ($box in $mailboxes) {
    $index++
    if ($index % 25 -eq 0) { Write-JorLog -Message "Regels gelezen van $index van $($mailboxes.Count) mailboxen..." }
    $address = [string]$box.PrimarySmtpAddress
    $rules = @()
    try {
        $rules = @(Get-InboxRule -Mailbox $address -ErrorAction Stop)
    }
    catch {
        Write-JorLog -Level Warn -Message "Regels van $address niet gelezen: $($_.Exception.Message)"
        continue
    }
    foreach ($rule in $rules) {
        $targets = @(Get-RuleAddress $rule.ForwardTo) + @(Get-RuleAddress $rule.ForwardAsAttachmentTo) + @(Get-RuleAddress $rule.RedirectTo) | Where-Object { $_ }
        $external = @($targets | Where-Object { $_ -match '@([^@]+)$' -and $domains -notcontains $Matches[1].ToLowerInvariant() })
        $actions = [System.Collections.Generic.List[string]]::new()
        $reasons = [System.Collections.Generic.List[string]]::new()
        if ($targets) { $actions.Add("doorsturen naar $($targets -join ', ')") }
        if ($external) { $reasons.Add('stuurt extern door') }
        if ($rule.DeleteMessage) { $actions.Add('verwijderen'); $reasons.Add('verwijdert mail') }
        if ($rule.MoveToFolder) {
            $folder = ([string]$rule.MoveToFolder) -replace '^.*:\\', ''
            $actions.Add("verplaatsen naar $folder")
            if ($folder -match "^($hiddenFolders)$") { $reasons.Add("verbergt mail in $folder") }
        }
        if ($rule.MarkAsRead) { $actions.Add('markeren als gelezen'); if ($rule.MoveToFolder -or $rule.DeleteMessage) { $reasons.Add('markeert als gelezen') } }
        if ([string]$rule.Name -match '^[\W_]*$') { $reasons.Add('naam zonder letters') }
        if ($reasons.Count) { $suspiciousCount++ }
        if ($SuspiciousOnly -and $reasons.Count -eq 0) { continue }
        [pscustomobject]@{
            Mailbox     = $address
            Rule        = $rule.Name
            Enabled     = [bool]$rule.Enabled
            Actions     = ($actions -join '; ')
            ForwardsTo  = ($targets -join ', ')
            External    = $external.Count -gt 0
            Suspicious  = ($reasons -join '; ')
            Description = ([string]$rule.Description -replace '\s+', ' ').Trim()
        }
    }
}
if ($suspiciousCount) {
    Write-JorLog -Level Warn -Message "$suspiciousCount verdachte regel(s) gevonden."
}
