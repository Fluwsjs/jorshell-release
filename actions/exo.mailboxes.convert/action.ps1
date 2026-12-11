<#
.SYNOPSIS
    Converts user mailboxes to shared mailboxes, or shared mailboxes to user mailboxes.
.DESCRIPTION
    A shared mailbox needs a licence when it is larger than 50 GB, has an archive or is on
    litigation hold: the Note column says so, so you keep the licence. A user mailbox needs a
    licence with Exchange Online within 30 days; the account must be able to sign in.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Mailboxes,

    [ValidateSet('Shared', 'Regular')]
    [string]
    $To = 'Shared'
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$typeLabels = @{ UserMailbox = 'Gebruiker'; SharedMailbox = 'Gedeeld'; RoomMailbox = 'Ruimte'; EquipmentMailbox = 'Apparatuur' }
$target = if ($To -eq 'Shared') { 'SharedMailbox' } else { 'UserMailbox' }
foreach ($name in (Get-ActionNameList -Value $Mailboxes -Maximum 50 -What 'mailbox(en)')) {
    $box = @(Get-EXOMailbox -Identity $name -Properties RecipientTypeDetails, ArchiveStatus, LitigationHoldEnabled -ErrorAction SilentlyContinue) | Select-Object -First 1
    if (-not $box) {
        Write-JorLog -Level Warn -Message "Mailbox '$name' niet gevonden."
        [pscustomobject]@{ Mailbox = $name; Before = $null; SizeGB = $null; Result = 'Niet gevonden'; Note = $null }
        continue
    }
    $address = [string]$box.PrimarySmtpAddress
    $type = [string]$box.RecipientTypeDetails
    $sizeGb = $null
    $statistics = @(Get-EXOMailboxStatistics -Identity $address -ErrorAction SilentlyContinue) | Select-Object -First 1
    if ($statistics -and [string]$statistics.TotalItemSize -match '\(([\d,.\s]+) bytes\)') {
        $sizeGb = [Math]::Round([long]($Matches[1] -replace '[^\d]', '') / 1GB, 2)
    }
    $notes = [System.Collections.Generic.List[string]]::new()
    if ($To -eq 'Shared') {
        if ($sizeGb -gt 50) { $notes.Add('groter dan 50 GB: houd een licentie') }
        if ([string]$box.ArchiveStatus -eq 'Active') { $notes.Add('heeft een archief: houd een licentie') }
        if ($box.LitigationHoldEnabled) { $notes.Add('litigation hold: houd een licentie') }
    }
    else {
        $notes.Add('wijs binnen 30 dagen een licentie met Exchange Online toe')
    }
    $row = [ordered]@{ Mailbox = $address; Before = if ($typeLabels.ContainsKey($type)) { $typeLabels[$type] } else { $type }; SizeGB = $sizeGb; Result = $null; Note = ($notes -join '; ') }
    if ($type -eq $target) {
        $row.Result = 'Was al zo'
        $row.Note = $null
    }
    elseif ($type -notin 'UserMailbox', 'SharedMailbox') {
        $row.Result = 'Overgeslagen: alleen gebruikers- en gedeelde mailboxen'
        $row.Note = $null
    }
    else {
        $label = if ($To -eq 'Shared') { 'gedeelde mailbox' } else { 'gebruikersmailbox' }
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $address -Operation "Omzetten naar $label" -PassThru -ScriptBlock {
            Set-Mailbox -Identity $address -Type $To -Confirm:$false -ErrorAction Stop
        }
        $row.Result = $change.Label
    }
    [pscustomobject]$row
}
