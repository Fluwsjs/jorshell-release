<#
.SYNOPSIS
    Removes Full Access, Send As and/or Send on Behalf of users on a mailbox.
.DESCRIPTION
    Only rights the user actually has are planned; with 'All' a user without any right gets
    one row 'Had geen rechten'.
#>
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

    [ValidateSet('All', 'FullAccess', 'SendAs', 'SendOnBehalf')]
    [string]
    $Rights = 'All'
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$names = Get-ActionNameList -Value $Users -Maximum 100
$box = Get-ActionMailbox -Identity $Mailbox
$address = [string]$box.PrimarySmtpAddress
$wanted = if ($Rights -eq 'All') { 'FullAccess', 'SendAs', 'SendOnBehalf' } else { $Rights }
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
    $any = $false
    foreach ($right in $wanted) {
        $current = switch ($right) {
            'FullAccess' { @($fullAccess | Where-Object { Test-ActionSameRecipient -Value ([string]$_.User) -Recipient $recipient } | ForEach-Object { [string]$_.User }) }
            'SendAs' { @($sendAs | Where-Object { Test-ActionSameRecipient -Value ([string]$_.Trustee) -Recipient $recipient } | ForEach-Object { [string]$_.Trustee }) }
            'SendOnBehalf' { @(@($box.GrantSendOnBehalfTo) | Where-Object { Test-ActionSameRecipient -Value ([string]$_) -Recipient $recipient } | ForEach-Object { [string]$_ }) }
        }
        if (@($current).Count -eq 0) {
            if ($Rights -ne 'All') {
                [pscustomobject]@{ User = $user; Mailbox = $address; Right = $labels[$right]; Result = 'Had dit recht niet' }
            }
            continue
        }
        $any = $true
        $identity = @($current)[0]
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user -Operation "$($labels[$right]) weghalen op $address" -PassThru -ScriptBlock {
            switch ($right) {
                'FullAccess' { Remove-MailboxPermission -Identity $address -User $identity -AccessRights FullAccess -InheritanceType All -Confirm:$false -ErrorAction Stop }
                'SendAs' { Remove-RecipientPermission -Identity $address -Trustee $identity -AccessRights SendAs -Confirm:$false -ErrorAction Stop }
                'SendOnBehalf' { Set-Mailbox -Identity $address -GrantSendOnBehalfTo @{ Remove = $identity } -Confirm:$false -ErrorAction Stop }
            }
        }
        [pscustomobject]@{ User = $user; Mailbox = $address; Right = $labels[$right]; Result = $change.Label }
    }
    if (-not $any -and $Rights -eq 'All') {
        [pscustomobject]@{ User = $user; Mailbox = $address; Right = $null; Result = 'Had geen rechten' }
    }
}
