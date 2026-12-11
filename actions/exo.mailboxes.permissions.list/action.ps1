<#
.SYNOPSIS
    Lists Full Access, Send As and Send on Behalf rights on one mailbox or on all shared mailboxes.
.DESCRIPTION
    Inherited rights and system accounts (NT AUTHORITY, S-1-5-...) are left out.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'The Exchange cmdlets use the connection JorShell opened for this context.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [string]
    $Mailbox,

    [string]
    $User
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$typeLabels = @{ UserMailbox = 'Gebruiker'; SharedMailbox = 'Gedeeld'; RoomMailbox = 'Ruimte'; EquipmentMailbox = 'Apparatuur' }
$properties = @('RecipientTypeDetails', 'GrantSendOnBehalfTo')
$mailboxes = if ($Mailbox -and $Mailbox.Trim()) {
    @(Get-ActionMailbox -Identity $Mailbox -Properties $properties)
}
else {
    @(Get-EXOMailbox -RecipientTypeDetails SharedMailbox -ResultSize Unlimited -Properties $properties -ErrorAction Stop)
}
Write-JorLog -Message "$($mailboxes.Count) mailbox(en) te controleren."
$filterUser = $null
if ($User -and $User.Trim()) {
    $filterUser = Get-ActionRecipient -Identity $User
    if (-not $filterUser) { throw "Gebruiker '$User' niet gevonden in Exchange Online." }
}
$system = '^(NT AUTHORITY\\|S-1-5-|.*\\Discovery Management$)'

$index = 0
foreach ($box in $mailboxes) {
    $index++
    if ($index % 25 -eq 0) { Write-JorLog -Message "Rechten gelezen van $index van $($mailboxes.Count) mailboxen..." }
    $address = [string]$box.PrimarySmtpAddress
    $type = [string]$box.RecipientTypeDetails
    $typeLabel = if ($typeLabels.ContainsKey($type)) { $typeLabels[$type] } else { $type }
    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($permission in @(Get-EXOMailboxPermission -Identity $address -ErrorAction SilentlyContinue)) {
        if ($permission.IsInherited -or [string]$permission.User -match $system -or [string]$permission.User -eq 'NT AUTHORITY\SELF') { continue }
        if (@($permission.AccessRights) -notcontains 'FullAccess') { continue }
        $entries.Add(@([string]$permission.User, 'Volledige toegang'))
    }
    foreach ($permission in @(Get-EXORecipientPermission -Identity $address -ErrorAction SilentlyContinue)) {
        if ($permission.IsInherited -or [string]$permission.Trustee -match $system) { continue }
        if (@($permission.AccessRights) -notcontains 'SendAs') { continue }
        $entries.Add(@([string]$permission.Trustee, 'Verzenden als'))
    }
    foreach ($delegate in @($box.GrantSendOnBehalfTo)) {
        if ($delegate) { $entries.Add(@([string]$delegate, 'Verzenden namens')) }
    }
    foreach ($entry in $entries) {
        if ($filterUser -and -not (Test-ActionSameRecipient -Value $entry[0] -Recipient $filterUser)) { continue }
        [pscustomobject]@{ Mailbox = $address; DisplayName = $box.DisplayName; MailboxType = $typeLabel; User = $entry[0]; Right = $entry[1] }
    }
}
