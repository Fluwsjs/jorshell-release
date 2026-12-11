<#
.SYNOPSIS
    Searches mail of the last 10 days by sender, recipient, subject and status.
.DESCRIPTION
    Uses Get-MessageTraceV2 when the ExchangeOnlineManagement module offers it, otherwise
    Get-MessageTrace. At most 5000 messages; narrow the search when the log says the limit was hit.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'The Exchange cmdlets use the connection JorShell opened for this context.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [string]
    $SenderAddress,

    [string]
    $RecipientAddress,

    [string]
    $Subject,

    [ValidateRange(1, 10)]
    [int]
    $Days = 2,

    [ValidateSet('All', 'Delivered', 'Failed', 'Pending', 'Quarantined', 'FilteredAsSpam')]
    [string]
    $Status = 'All'
)

$statusLabels = @{ Delivered = 'Afgeleverd'; Failed = 'Mislukt'; Pending = 'In behandeling'; Quarantined = 'In quarantaine'; FilteredAsSpam = 'Als spam gefilterd'; Expanded = 'Uitgevouwen (groep)'; GettingStatus = 'Status ophalen' }
$limit = 5000
$request = @{ StartDate = [datetime]::UtcNow.AddDays(-$Days); EndDate = [datetime]::UtcNow; ErrorAction = 'Stop' }
if ($SenderAddress -and $SenderAddress.Trim()) { $request.SenderAddress = $SenderAddress.Trim() }
if ($RecipientAddress -and $RecipientAddress.Trim()) { $request.RecipientAddress = $RecipientAddress.Trim() }
if ($Status -ne 'All') { $request.Status = $Status }

$useV2 = [bool](Get-Command Get-MessageTraceV2 -ErrorAction SilentlyContinue)
if ($useV2) {
    $request.ResultSize = $limit
    if ($Subject -and $Subject.Trim()) {
        $request.Subject = $Subject.Trim()
        $request.SubjectFilterType = 'Contains'
    }
    $messages = @(Get-MessageTraceV2 @request)
}
else {
    $request.PageSize = $limit
    $messages = @(Get-MessageTrace @request)
    if ($Subject -and $Subject.Trim()) {
        $messages = @($messages | Where-Object { [string]$_.Subject -like "*$($Subject.Trim())*" })
    }
}
Write-JorLog -Message "$($messages.Count) bericht(en) gevonden."
if ($messages.Count -ge $limit) {
    Write-JorLog -Level Warn -Message "Het maximum van $limit berichten is bereikt: maak de zoekopdracht kleiner (afzender, ontvanger of minder dagen)."
}

foreach ($message in $messages) {
    $state = [string]$message.Status
    [pscustomobject]@{
        Received  = if ($message.Received) { ([datetime]$message.Received).ToUniversalTime() } else { $null }
        Sender    = [string]$message.SenderAddress
        Recipient = [string]$message.RecipientAddress
        Subject   = [string]$message.Subject
        Status    = if ($statusLabels.ContainsKey($state)) { $statusLabels[$state] } else { $state }
        SizeKB    = if ($message.Size) { [Math]::Round([double]$message.Size / 1KB, 1) } else { $null }
        FromIP    = [string]$message.FromIP
        MessageId = [string]$message.MessageId
    }
}
