<#
.SYNOPSIS
    Grants users Full Access, Send As or Send on Behalf on a mailbox.
.DESCRIPTION
    One change per user and right; rights a user already has are skipped. Full Access with
    AutoMapping adds the mailbox to Outlook of the user (this can take an hour).
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AutoMapping', Justification = 'Used inside the Invoke-JorChange script block.')]
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Mailbox,

    [Parameter(Mandatory)]
    [string]
    $Users,

    [ValidateSet('FullAccess', 'SendAs', 'Both', 'SendOnBehalf')]
    [string]
    $Rights = 'FullAccess',

    [bool]
    $AutoMapping = $true
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$names = Get-ActionNameList -Value $Users -Maximum 100
$box = Get-ActionMailbox -Identity $Mailbox
$address = [string]$box.PrimarySmtpAddress
$wanted = switch ($Rights) { 'Both' { 'FullAccess', 'SendAs' } default { $Rights } }
$labels = @{ FullAccess = 'Volledige toegang'; SendAs = 'Verzenden als'; SendOnBehalf = 'Verzenden namens' }
$fullAccess = @(Get-EXOMailboxPermission -Identity $address -ErrorAction SilentlyContinue | Where-Object { -not $_.IsInherited -and @($_.AccessRights) -contains 'FullAccess' })
$sendAs = @(Get-EXORecipientPermission -Identity $address -ErrorAction SilentlyContinue | Where-Object { @($_.AccessRights) -contains 'SendAs' })

foreach ($name in $names) {
    $recipient = Get-ActionRecipient -Identity $name
    if (-not $recipient) {
        Write-JorLog -Level Warn -Message "Gebruiker '$name' niet gevonden in Exchange Online."
        [pscustomobject]@{ User = $name; Mailbox = $address; Right = $null; Result = 'Niet gevonden' }
        continue
    }
    $user = [string]$recipient.PrimarySmtpAddress
    foreach ($right in $wanted) {
        $has = switch ($right) {
            'FullAccess' { @($fullAccess | Where-Object { Test-ActionSameRecipient -Value ([string]$_.User) -Recipient $recipient }).Count -gt 0 }
            'SendAs' { @($sendAs | Where-Object { Test-ActionSameRecipient -Value ([string]$_.Trustee) -Recipient $recipient }).Count -gt 0 }
            'SendOnBehalf' { @(@($box.GrantSendOnBehalfTo) | Where-Object { Test-ActionSameRecipient -Value ([string]$_) -Recipient $recipient }).Count -gt 0 }
        }
        if ($has) {
            [pscustomobject]@{ User = $user; Mailbox = $address; Right = $labels[$right]; Result = 'Had dit recht al' }
            continue
        }
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user -Operation "$($labels[$right]) geven op $address" -PassThru -ScriptBlock {
            switch ($right) {
                'FullAccess' { $null = Add-MailboxPermission -Identity $address -User $user -AccessRights FullAccess -InheritanceType All -AutoMapping $AutoMapping -Confirm:$false -ErrorAction Stop }
                'SendAs' { $null = Add-RecipientPermission -Identity $address -Trustee $user -AccessRights SendAs -Confirm:$false -ErrorAction Stop }
                'SendOnBehalf' { Set-Mailbox -Identity $address -GrantSendOnBehalfTo @{ Add = $user } -Confirm:$false -ErrorAction Stop }
            }
        }
        [pscustomobject]@{ User = $user; Mailbox = $address; Right = $labels[$right]; Result = $change.Label }
    }
}
