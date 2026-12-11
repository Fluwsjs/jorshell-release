<#
.SYNOPSIS
    Lists inbox rules and marks the ones that forward outside the organization or hide mail.
.DESCRIPTION
    Suspicious: the usual signs of a compromised mailbox (see Get-ActionRuleInfo).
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
        $info = Get-ActionRuleInfo -Rule $rule -Domains $domains
        if ($info.Reasons.Count) { $suspiciousCount++ }
        if ($SuspiciousOnly -and $info.Reasons.Count -eq 0) { continue }
        [pscustomobject]@{
            Mailbox     = $address
            Rule        = $rule.Name
            Enabled     = [bool]$rule.Enabled
            Actions     = ($info.Actions -join '; ')
            ForwardsTo  = ($info.Targets -join ', ')
            External    = $info.External.Count -gt 0
            Suspicious  = ($info.Reasons -join '; ')
            Description = ([string]$rule.Description -replace '\s+', ' ').Trim()
        }
    }
}
if ($suspiciousCount) {
    Write-JorLog -Level Warn -Message "$suspiciousCount verdachte regel(s) gevonden."
}
