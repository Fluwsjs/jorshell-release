<#
.SYNOPSIS
    Lists the mailboxes of the tenant with type, archive, hold and forwarding; optionally the size.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'The Exchange cmdlets use the connection JorShell opened for this context.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [string]
    $Search,

    [ValidateSet('All', 'UserMailbox', 'SharedMailbox', 'RoomMailbox', 'EquipmentMailbox')]
    [string]
    $MailboxType = 'All',

    [bool]
    $IncludeSize = $false
)

$typeLabels = @{
    UserMailbox      = 'Gebruiker'
    SharedMailbox    = 'Gedeeld'
    RoomMailbox      = 'Ruimte'
    EquipmentMailbox = 'Apparatuur'
}

$request = @{
    ResultSize  = 'Unlimited'
    Properties  = @('LitigationHoldEnabled', 'ForwardingSmtpAddress', 'ForwardingAddress', 'DeliverToMailboxAndForward', 'HiddenFromAddressListsEnabled', 'WhenCreated', 'ArchiveStatus', 'RetentionPolicy')
    ErrorAction = 'Stop'
}
if ($MailboxType -ne 'All') {
    $request.RecipientTypeDetails = $MailboxType
}
if ($Search) {
    $request.Anr = $Search
}
$mailboxes = @(Get-EXOMailbox @request)
Write-JorLog -Message "$($mailboxes.Count) mailbox(en) gelezen."

$sizes = @{}
if ($IncludeSize -and $mailboxes.Count -gt 0) {
    $index = 0
    foreach ($mailbox in $mailboxes) {
        $index++
        if ($index % 50 -eq 0) {
            Write-JorLog -Message "Grootte gelezen van $index van $($mailboxes.Count) mailboxen..."
        }
        try {
            $statistics = Get-EXOMailboxStatistics -ExchangeGuid $mailbox.ExchangeGuid -ErrorAction Stop
            # TotalItemSize reads like "1.234 GB (1,325,000,000 bytes)": the byte count is exact.
            $bytes = 0L
            if ([string]$statistics.TotalItemSize -match '\(([\d,.\s]+) bytes\)') {
                $bytes = [long]($Matches[1] -replace '[^\d]', '')
            }
            $sizes[[string]$mailbox.ExchangeGuid] = [pscustomobject]@{ Bytes = $bytes; Items = [long]$statistics.ItemCount }
        }
        catch {
            Write-JorLog -Level Warn -Message "Grootte van $($mailbox.PrimarySmtpAddress) niet gelezen: $($_.Exception.Message)"
        }
    }
}

foreach ($mailbox in $mailboxes) {
    $type = [string]$mailbox.RecipientTypeDetails
    $forward = @([string]$mailbox.ForwardingSmtpAddress, [string]$mailbox.ForwardingAddress) | Where-Object { $_ } | Select-Object -First 1
    $size = $sizes[[string]$mailbox.ExchangeGuid]
    [pscustomobject]@{
        DisplayName        = $mailbox.DisplayName
        PrimarySmtpAddress = [string]$mailbox.PrimarySmtpAddress
        Type               = if ($typeLabels.ContainsKey($type)) { $typeLabels[$type] } else { $type }
        SizeGB             = if ($size) { [Math]::Round($size.Bytes / 1GB, 2) } else { $null }
        Items              = if ($size) { $size.Items } else { $null }
        Archive            = [string]$mailbox.ArchiveStatus -eq 'Active'
        LitigationHold     = [bool]$mailbox.LitigationHoldEnabled
        ForwardingTo       = ([string]$forward) -replace '^smtp:', ''
        KeepCopy           = if ($forward) { [bool]$mailbox.DeliverToMailboxAndForward } else { $null }
        HiddenFromGal      = [bool]$mailbox.HiddenFromAddressListsEnabled
        RetentionPolicy    = [string]$mailbox.RetentionPolicy
        Created            = $mailbox.WhenCreated
        Alias              = $mailbox.Alias
    }
}
