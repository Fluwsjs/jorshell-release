<#
.SYNOPSIS
    Lists the Intune managed devices with OS, compliance, owner and last sync.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [ValidateSet('All', 'Windows', 'iOS', 'Android', 'macOS')]
    [string]
    $OperatingSystem = 'All',

    [ValidateSet('All', 'compliant', 'noncompliant', 'other')]
    [string]
    $Compliance = 'All',

    [ValidateRange(0, 3650)]
    [int]
    $NotSyncedDays = 0
)

$complianceLabels = @{
    compliant     = 'Compliant'
    noncompliant  = 'Niet compliant'
    inGracePeriod = 'In respijtperiode'
    conflict      = 'Conflict'
    error         = 'Fout'
    configManager = 'Configuration Manager'
    unknown       = 'Onbekend'
}
$ownerLabels = @{ company = 'Bedrijf'; personal = 'Persoonlijk'; unknown = 'Onbekend' }

$fields = 'id,deviceName,userPrincipalName,userDisplayName,operatingSystem,osVersion,complianceState,lastSyncDateTime,enrolledDateTime,managedDeviceOwnerType,model,manufacturer,serialNumber,isEncrypted,azureADDeviceId,deviceEnrollmentType'
$devices = @(Invoke-JorGraph -JorContext $JorContext -Uri "deviceManagement/managedDevices?`$select=$fields&`$top=1000" -All)
Write-JorLog -Message "$($devices.Count) apparaat/apparaten gelezen."

$now = [datetime]::UtcNow
foreach ($device in $devices) {
    $os = [string]$device.operatingSystem
    if ($OperatingSystem -ne 'All') {
        $match = switch ($OperatingSystem) {
            'iOS' { $os -match '^(iOS|iPadOS)' }
            'macOS' { $os -match '^(macOS|Mac)' }
            default { $os -like "$OperatingSystem*" }
        }
        if (-not $match) { continue }
    }
    $state = [string]$device.complianceState
    if ($Compliance -eq 'other' -and $state -in 'compliant', 'noncompliant') { continue }
    if ($Compliance -in 'compliant', 'noncompliant' -and $state -ne $Compliance) { continue }

    $lastSync = if ($device.lastSyncDateTime) { ([datetime]$device.lastSyncDateTime).ToUniversalTime() } else { $null }
    # Intune reports 0001-01-01 for devices that never synced.
    if ($lastSync -and $lastSync.Year -lt 2000) { $lastSync = $null }
    $days = if ($lastSync) { [int][Math]::Floor(($now - $lastSync).TotalDays) } else { $null }
    if ($NotSyncedDays -gt 0 -and $null -ne $days -and $days -lt $NotSyncedDays) { continue }

    $owner = [string]$device.managedDeviceOwnerType
    [pscustomobject]@{
        DeviceName      = $device.deviceName
        User            = $device.userPrincipalName
        UserName        = $device.userDisplayName
        OperatingSystem = $os
        OsVersion       = $device.osVersion
        Compliance      = if ($complianceLabels.ContainsKey($state)) { $complianceLabels[$state] } else { $state }
        LastSync        = $lastSync
        DaysSinceSync   = $days
        Ownership       = if ($ownerLabels.ContainsKey($owner)) { $ownerLabels[$owner] } else { $owner }
        Encrypted       = [bool]$device.isEncrypted
        Model           = $device.model
        Manufacturer    = $device.manufacturer
        SerialNumber    = $device.serialNumber
        Enrolled        = $device.enrolledDateTime
        EntraDeviceId   = $device.azureADDeviceId
        Id              = $device.id
    }
}
