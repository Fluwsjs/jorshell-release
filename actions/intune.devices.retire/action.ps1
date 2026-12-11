<#
.SYNOPSIS
    Retires Intune devices (removes company data) or wipes them (factory reset).
.DESCRIPTION
    Retire removes company data, apps and profiles and takes the device out of Intune; personal
    data stays. Wipe resets the device to factory settings and cannot be undone. A name that
    matches more than one device is skipped: use the Intune device id.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Devices,

    [ValidateSet('Retire', 'Wipe')]
    [string]
    $Action = 'Retire',

    [bool]
    $KeepEnrollmentData = $true
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$ownership = @{ company = 'Bedrijf'; personal = 'Persoonlijk'; unknown = 'Onbekend' }
foreach ($name in (Get-ActionNameList -Value $Devices -Maximum 25 -What 'apparaat/apparaten')) {
    $found = @(Resolve-ActionDevice -JorContext $JorContext -Name $name)
    if ($found.Count -ne 1) {
        $result = if ($found.Count -eq 0) { 'Niet gevonden' } else { "Overgeslagen: $($found.Count) apparaten met deze naam, gebruik het Intune-ID" }
        [pscustomobject]@{ Device = $name; User = $null; Ownership = $null; OperatingSystem = $null; Result = $result }
        continue
    }
    $device = $found[0]
    $row = [ordered]@{
        Device          = $device.deviceName
        User            = $device.userPrincipalName
        Ownership       = $ownership[[string]$device.managedDeviceOwnerType]
        OperatingSystem = "$($device.operatingSystem) $($device.osVersion)".Trim()
        Result          = $null
    }
    if ($Action -eq 'Wipe') {
        $keep = $KeepEnrollmentData -and [string]$device.operatingSystem -eq 'Windows'
        $operation = if ($keep) { 'Wissen (inschrijving behouden)' } else { 'Wissen (fabrieksinstellingen)' }
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target "$($device.deviceName) ($($device.id))" -Operation $operation -PassThru -ScriptBlock {
            $null = Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "deviceManagement/managedDevices/$($device.id)/wipe" -Body @{ keepEnrollmentData = $keep; keepUserData = $false }
        }
    }
    else {
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target "$($device.deviceName) ($($device.id))" -Operation 'Buiten gebruik stellen' -PassThru -ScriptBlock {
            $null = Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "deviceManagement/managedDevices/$($device.id)/retire"
        }
    }
    $row.Result = $change.Label
    [pscustomobject]$row
}
