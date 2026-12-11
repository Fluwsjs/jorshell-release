<#
.SYNOPSIS
    Forwards the mail of a mailbox to a colleague or an external address, or turns forwarding off.
.DESCRIPTION
    A recipient in the organization is set as ForwardingAddress; any other address as
    ForwardingSmtpAddress (external, with a warning in the log).
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Mailbox,

    [ValidateSet('Set', 'Remove')]
    [string]
    $Mode = 'Set',

    [string]
    $ForwardTo,

    [bool]
    $KeepCopy = $true
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$box = Get-ActionMailbox -Identity $Mailbox
$address = [string]$box.PrimarySmtpAddress
$currentTarget = @([string]$box.ForwardingSmtpAddress, [string]$box.ForwardingAddress) | Where-Object { $_ } | Select-Object -First 1
$before = if ($currentTarget) { "Naar $($currentTarget -replace '^smtp:', '')$(if ($box.DeliverToMailboxAndForward) { ' (met kopie)' })" } else { 'Uit' }

if ($Mode -eq 'Remove') {
    $row = [ordered]@{ Mailbox = $address; Before = $before; After = 'Uit'; Result = $null }
    if (-not $currentTarget) {
        $row.Result = 'Stond al uit'
    }
    else {
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $address -Operation 'Doorsturen uitzetten' -PassThru -ScriptBlock {
            Set-Mailbox -Identity $address -ForwardingAddress $null -ForwardingSmtpAddress $null -DeliverToMailboxAndForward $false -Confirm:$false -ErrorAction Stop
        }
        $row.Result = $change.Label
    }
    return [pscustomobject]$row
}

if (-not ($ForwardTo -and $ForwardTo.Trim())) {
    throw 'Vul in naar wie doorgestuurd wordt.'
}
$recipient = Get-ActionRecipient -Identity $ForwardTo
$settings = @{ Identity = $address; DeliverToMailboxAndForward = $KeepCopy; Confirm = $false; ErrorAction = 'Stop' }
if ($recipient) {
    $target = [string]$recipient.PrimarySmtpAddress
    if ([string]::Equals($target, $address, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw 'Een mailbox kan niet naar zichzelf doorsturen.'
    }
    $settings.ForwardingAddress = $target
    $settings.ForwardingSmtpAddress = $null
}
elseif ($ForwardTo.Trim() -match '^[^@\s]+@[^@\s]+\.[^@\s]+$') {
    $target = $ForwardTo.Trim()
    $settings.ForwardingSmtpAddress = "smtp:$target"
    $settings.ForwardingAddress = $null
    Write-JorLog -Level Warn -Message "$target is een extern adres. Controleer of het uitgaande spambeleid extern doorsturen toestaat; anders komt de mail niet aan."
}
else {
    throw "'$ForwardTo' is geen ontvanger in deze organisatie en geen e-mailadres."
}
$after = "Naar $target$(if ($KeepCopy) { ' (met kopie)' })"
$row = [ordered]@{ Mailbox = $address; Before = $before; After = $after; Result = $null }
if ($before -eq $after) {
    $row.Result = 'Was al zo ingesteld'
}
else {
    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $address -Operation "Doorsturen: $($after.ToLowerInvariant())" -PassThru -ScriptBlock {
        Set-Mailbox @settings
    }
    $row.Result = $change.Label
}
[pscustomobject]$row
