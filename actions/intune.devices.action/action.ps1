<#
.SYNOPSIS
    Asks Intune devices to synchronize now, or restarts them remotely.
.DESCRIPTION
    A name that matches more than one device is skipped: use the Intune device id. Restart
    works on Windows and on supervised iOS/iPadOS; the user gets no chance to save work.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Devices,

    [ValidateSet('Sync', 'Reboot')]
    [string]
    $Action = 'Sync'
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$endpoint = if ($Action -eq 'Sync') { 'syncDevice' } else { 'rebootNow' }
$operation = if ($Action -eq 'Sync') { 'Synchroniseren' } else { 'Herstarten' }
foreach ($name in (Get-ActionNameList -Value $Devices -Maximum 100 -What 'apparaat/apparaten')) {
    $found = @(Resolve-ActionDevice -JorContext $JorContext -Name $name)
    if ($found.Count -ne 1) {
        $result = if ($found.Count -eq 0) { 'Niet gevonden' } else { "Overgeslagen: $($found.Count) apparaten met deze naam, gebruik het Intune-ID" }
        [pscustomobject]@{ Device = $name; User = $null; OperatingSystem = $null; LastSync = $null; Result = $result }
        continue
    }
    $device = $found[0]
    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target "$($device.deviceName) ($($device.id))" -Operation $operation -PassThru -ScriptBlock {
        $null = Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "deviceManagement/managedDevices/$($device.id)/$endpoint"
    }
    [pscustomobject]@{
        Device          = $device.deviceName
        User            = $device.userPrincipalName
        OperatingSystem = "$($device.operatingSystem) $($device.osVersion)".Trim()
        LastSync        = $device.lastSyncDateTime
        Result          = $change.Label
    }
}
