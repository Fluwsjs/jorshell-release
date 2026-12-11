<#
.SYNOPSIS
    Turns the automatic reply of a mailbox on, on a schedule, or off.
.DESCRIPTION
    The messages are plain text: line breaks are kept and special characters escaped. The
    schedule runs from 00:00 on the start date to 23:59 on the end date, in the time zone of
    the computer running JorShell.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Mailbox,

    [ValidateSet('Enabled', 'Scheduled', 'Disabled')]
    [string]
    $Mode = 'Enabled',

    [string]
    $StartDate,

    [string]
    $EndDate,

    [string]
    $InternalMessage,

    [string]
    $ExternalMessage,

    [ValidateSet('All', 'Known', 'None')]
    [string]
    $ExternalAudience = 'All'
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$stateLabels = @{ Enabled = 'Aan'; Scheduled = 'Gepland'; Disabled = 'Uit' }
$box = Get-ActionMailbox -Identity $Mailbox
$address = [string]$box.PrimarySmtpAddress
$current = Get-MailboxAutoReplyConfiguration -Identity $address -ErrorAction Stop
$before = $stateLabels[[string]$current.AutoReplyState]
if ([string]$current.AutoReplyState -eq 'Scheduled') {
    $before += " ($(([datetime]$current.StartTime).ToString('yyyy-MM-dd HH:mm')) tot $(([datetime]$current.EndTime).ToString('yyyy-MM-dd HH:mm')))"
}

$settings = @{ Identity = $address; AutoReplyState = $Mode; Confirm = $false; ErrorAction = 'Stop' }
$after = $stateLabels[$Mode]
if ($Mode -ne 'Disabled') {
    if (-not ($InternalMessage -and $InternalMessage.Trim())) {
        throw 'Vul het bericht voor collega''s in.'
    }
    $external = if ($ExternalMessage -and $ExternalMessage.Trim()) { $ExternalMessage } else { $InternalMessage }
    $settings.InternalMessage = ConvertTo-ActionHtml -Text $InternalMessage
    $settings.ExternalMessage = ConvertTo-ActionHtml -Text $external
    $settings.ExternalAudience = $ExternalAudience
}
if ($Mode -eq 'Scheduled') {
    if (-not $StartDate -or -not $EndDate) {
        throw 'Geef bij Gepland een begin- en einddatum op.'
    }
    $start = [datetime]::ParseExact($StartDate, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture)
    $end = [datetime]::ParseExact($EndDate, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture).AddDays(1).AddMinutes(-1)
    if ($end -lt $start) {
        throw 'De einddatum ligt voor de begindatum.'
    }
    if ($end -lt [datetime]::Now) {
        throw 'De einddatum ligt in het verleden.'
    }
    $settings.StartTime = $start
    $settings.EndTime = $end
    $after += " ($StartDate tot en met $EndDate)"
}

$row = [ordered]@{ Mailbox = $address; Before = $before; After = $after; Audience = if ($Mode -ne 'Disabled') { $ExternalAudience } else { $null }; Result = $null }
if ($Mode -eq 'Disabled' -and [string]$current.AutoReplyState -eq 'Disabled') {
    $row.Result = 'Stond al uit'
}
else {
    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $address -Operation "Automatisch antwoord: $($after.ToLowerInvariant())" -PassThru -ScriptBlock {
        Set-MailboxAutoReplyConfiguration @settings
    }
    $row.Result = $change.Label
}
[pscustomobject]$row
