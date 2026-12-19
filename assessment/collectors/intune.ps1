<#
.SYNOPSIS
    Assessment collector Intune: compliance, outdated operating systems, stale devices,
    Autopilot coverage and the baseline policies for BitLocker, Defender and Windows Update.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'Used inside the script blocks of the checks and by the helpers of _shared.ps1.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Assessment')]
    $Assessment
)

. (Join-Path $PSScriptRoot '_shared.ps1')
$settings = $Assessment.Settings
$now = [datetime]::UtcNow

function Get-ManagedDevice {
    <#
    .SYNOPSIS
        All Intune devices. Read once.
    #>
    [CmdletBinding()]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'intune-devices' -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Uri 'deviceManagement/managedDevices?$select=id,deviceName,operatingSystem,osVersion,complianceState,lastSyncDateTime,managedDeviceOwnerType,serialNumber,userPrincipalName&$top=999' -All
    }
}

function Get-ConfigurationPolicy {
    <#
    .SYNOPSIS
        Settings catalog and endpoint security policies (beta) and the classic device
        configurations. Read once.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    Get-JorAssessmentData -Assessment $Assessment -Name 'intune-policies' -ScriptBlock {
        [pscustomobject]@{
            Catalog = @(Invoke-JorGraph -JorContext $JorContext -Uri 'deviceManagement/configurationPolicies?$select=id,name,templateReference,isAssigned&$top=100' -ApiVersion beta -All)
            Classic = @(Invoke-JorGraph -JorContext $JorContext -Uri 'deviceManagement/deviceConfigurations?$top=100' -All)
            Intents = @(Invoke-JorGraph -JorContext $JorContext -Uri 'deviceManagement/intents?$select=id,displayName,templateId,isAssigned' -ApiVersion beta -All)
        }
    }
}

function Format-Device {
    <#
    .SYNOPSIS
        A device as one line.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $Device,

        [string]
        $Extra
    )

    '{0} ({1} {2}){3}{4}' -f $Device.deviceName, $Device.operatingSystem, $Device.osVersion, $(if ($Device.userPrincipalName) { ", $($Device.userPrincipalName)" }), $(if ($Extra) { ": $Extra" })
}

function Get-WindowsDevice {
    <#
    .SYNOPSIS
        The Windows devices among the Intune devices.
    #>
    [CmdletBinding()]
    param()

    @(Get-ManagedDevice | Where-Object { [string]$_.operatingSystem -eq 'Windows' })
}

function Get-BaselineResult {
    <#
    .SYNOPSIS
        Shared result of a baseline check: Pass when an assigned policy is found, Warning when
        it exists but is not assigned, Fail when there is none.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Found,

        [Parameter(Mandatory)]
        [string]
        $What
    )

    $windows = @(Get-WindowsDevice)
    if ($windows.Count -eq 0) { return @{ Status = 'NotApplicable'; Detail = 'Geen Windows-apparaten in Intune.' } }
    $assigned = @($Found | Where-Object { $_.Assigned -ne $false })
    $lines = @($Found | ForEach-Object { '{0} ({1}){2}' -f $_.Name, $_.Kind, $(if ($_.Assigned -eq $false) { ', niet toegewezen' } else { '' }) })
    if ($assigned.Count -gt 0) { return @{ Status = 'Pass'; Detail = "$($assigned.Count) beleid voor $What gevonden."; AffectedObjects = $lines } }
    if ($Found.Count -gt 0) { return @{ Status = 'Warning'; Detail = "Er is beleid voor $What, maar het is aan niemand toegewezen."; AffectedObjects = $lines } }
    @{ Status = 'Fail'; Detail = "Geen Intune-beleid voor $What gevonden, terwijl er $($windows.Count) Windows-apparaten zijn." }
}

Invoke-JorCheck -Assessment $Assessment -Id 'INT-01' -Title 'Compliance van apparaten' -Severity High -Requires Intune `
    -Effort ShortTerm -Impact 'Apparaten die niet aan het beleid voldoen, kunnen onveilig zijn en toch bij bedrijfsgegevens.' `
    -Recommendation 'Los de oorzaken van niet-compliant apparaten op en blokkeer toegang vanaf niet-compliant apparaten met Conditional Access ("Compliant apparaat vereisen").' `
    -Reference 'https://learn.microsoft.com/intune/intune-service/protect/device-compliance-get-started' -ScriptBlock {
    $devices = @(Get-ManagedDevice)
    if ($devices.Count -eq 0) { return @{ Status = 'NotApplicable'; Detail = 'Geen apparaten in Intune.' } }
    $compliant = @($devices | Where-Object { $_.complianceState -eq 'compliant' })
    $other = @($devices | Where-Object { $_.complianceState -ne 'compliant' } | Sort-Object deviceName)
    $percent = Get-AssessmentPercent -Part $compliant.Count -Whole $devices.Count
    $target = [int]$settings.complianceTarget
    @{
        Status          = if ($percent -ge $target) { 'Pass' } elseif ($percent -ge $target - 20) { 'Warning' } else { 'Fail' }
        Detail          = '{0}% van de {1} apparaten is compliant (doel {2}%).' -f $percent, $devices.Count, $target
        AffectedObjects = @($other | ForEach-Object { Format-Device $_ -Extra $_.complianceState })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'INT-02' -Title 'Verouderde besturingssystemen' -Severity Medium -Requires Intune `
    -Effort Project -Impact 'Verouderde besturingssystemen krijgen geen beveiligingsupdates meer.' `
    -Recommendation 'Werk deze apparaten bij naar een ondersteunde versie of vervang ze. Gebruik update-ringen of updatebeleid om ze bij te houden.' `
    -Reference 'https://learn.microsoft.com/windows/release-health/windows11-release-information' -ScriptBlock {
    $minimum = @{
        iOS     = [version]$settings.minIOSVersion
        iPadOS  = [version]$settings.minIOSVersion
        macOS   = [version]$settings.minMacOSVersion
        Android = [version]$settings.minAndroidVersion
    }
    $old = [System.Collections.Generic.List[string]]::new()
    $devices = @(Get-ManagedDevice)
    foreach ($device in $devices) {
        $os = [string]$device.operatingSystem
        $text = ([string]$device.osVersion) -replace '[^\d.].*$', ''
        $version = $null
        if (-not [version]::TryParse($(if ($text -notmatch '\.') { "$text.0" } else { $text }), [ref]$version)) { continue }
        if ($os -eq 'Windows') {
            # 10.0.<build>.<revision>: the build tells the release.
            if ($version.Major -eq 10 -and $version.Build -gt 0 -and $version.Build -lt [int]$settings.minWindowsBuild) {
                $old.Add((Format-Device $device -Extra "build $($version.Build), minimaal $($settings.minWindowsBuild)"))
            }
        }
        elseif ($minimum.ContainsKey($os) -and $version -lt $minimum[$os]) {
            $old.Add((Format-Device $device -Extra "minimaal $($minimum[$os])"))
        }
    }
    @{
        Status          = if ($old.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} van de {1} apparaten draait een verouderde versie (Windows onder build {2}, iOS onder {3}, macOS onder {4}, Android onder {5}).' -f $old.Count, $devices.Count, $settings.minWindowsBuild, $settings.minIOSVersion, $settings.minMacOSVersion, $settings.minAndroidVersion
        AffectedObjects = @($old | Sort-Object)
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'INT-03' -Title 'Apparaten die lang niet gezien zijn' -Severity Low -Requires Intune `
    -Effort QuickWin -Impact 'Apparaten die lang niet gezien zijn, kunnen kwijt of gestolen zijn en vertekenen het overzicht.' `
    -Recommendation 'Ga na of deze apparaten nog in gebruik zijn; trek ze anders in of verwijder ze, en stel een opschoonregel in voor apparaten die lang niet inchecken.' `
    -Reference 'https://learn.microsoft.com/intune/intune-service/fundamentals/device-cleanup-rules' -ScriptBlock {
    $limit = $now.AddDays(-[int]$settings.deviceStaleDays)
    $stale = @(Get-ManagedDevice | Where-Object { $sync = ConvertTo-AssessmentDate $_.lastSyncDateTime; -not $sync -or $sync -lt $limit } | Sort-Object lastSyncDateTime)
    @{
        Status          = if ($stale.Count -gt 0) { 'Warning' } else { 'Pass' }
        Detail          = '{0} apparaat/apparaten hebben langer dan {1} dagen niet gesynchroniseerd.' -f $stale.Count, $settings.deviceStaleDays
        AffectedObjects = @($stale | ForEach-Object { Format-Device $_ -Extra "laatst gezien $(Format-AssessmentDate $_.lastSyncDateTime)" })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'INT-04' -Title 'Autopilot-dekking' -Severity Low -Requires Intune `
    -Effort ShortTerm -Impact 'Zonder Autopilot kost het opnieuw inrichten van een laptop meer tijd en is het resultaat minder voorspelbaar.' `
    -Recommendation 'Registreer zakelijke Windows-apparaten in Windows Autopilot (via de leverancier of met de hardware-hash), zodat ze na een reset automatisch weer ingericht en beheerd worden.' `
    -Reference 'https://learn.microsoft.com/autopilot/overview' -ScriptBlock {
    $corporate = @(Get-WindowsDevice | Where-Object { $_.managedDeviceOwnerType -eq 'company' -and $_.serialNumber })
    if ($corporate.Count -eq 0) { return @{ Status = 'NotApplicable'; Detail = 'Geen zakelijke Windows-apparaten in Intune.' } }
    $serials = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($identity in @(Invoke-JorGraph -JorContext $JorContext -Uri 'deviceManagement/windowsAutopilotDeviceIdentities?$select=serialNumber' -All)) {
        $null = $serials.Add([string]$identity.serialNumber)
    }
    $missing = @($corporate | Where-Object { -not $serials.Contains([string]$_.serialNumber) } | Sort-Object deviceName)
    $percent = Get-AssessmentPercent -Part ($corporate.Count - $missing.Count) -Whole $corporate.Count
    @{
        Status          = if ($missing.Count -eq 0) { 'Pass' } else { 'Warning' }
        Detail          = '{0}% van de {1} zakelijke Windows-apparaten staat in Autopilot ({2} Autopilot-registraties in totaal).' -f $percent, $corporate.Count, $serials.Count
        AffectedObjects = @($missing | ForEach-Object { Format-Device $_ -Extra "serienummer $($_.serialNumber)" })
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'INT-05' -Title 'Basisbeleid BitLocker' -Severity High -Requires Intune `
    -Effort ShortTerm -Impact 'Zonder versleuteling zijn de gegevens op een verloren of gestolen laptop direct leesbaar.' `
    -Recommendation 'Maak een Endpoint Security-beleid voor schijfversleuteling (BitLocker) met sleutelback-up naar Entra ID en wijs het toe aan alle Windows-apparaten.' `
    -Reference 'https://learn.microsoft.com/intune/intune-service/protect/encrypt-devices' -ScriptBlock {
    $policies = Get-ConfigurationPolicy
    $found = @(
        $policies.Catalog | Where-Object { [string]$_.templateReference.templateFamily -eq 'endpointSecurityDiskEncryption' } | ForEach-Object { [pscustomobject]@{ Name = $_.name; Kind = 'Endpoint Security'; Assigned = $_.isAssigned } }
        $policies.Classic | Where-Object { [string]$_.'@odata.type' -eq '#microsoft.graph.windows10EndpointProtectionConfiguration' -and $_.bitLockerEncryptDevice } | ForEach-Object { [pscustomobject]@{ Name = $_.displayName; Kind = 'Endpoint protection-profiel'; Assigned = $null } }
        $policies.Intents | Where-Object { [string]$_.displayName -match 'BitLocker|encrypt|versleutel' } | ForEach-Object { [pscustomobject]@{ Name = $_.displayName; Kind = 'Endpoint Security (oud)'; Assigned = $_.isAssigned } }
    )
    Get-BaselineResult -Found $found -What 'BitLocker'
}

Invoke-JorCheck -Assessment $Assessment -Id 'INT-06' -Title 'Basisbeleid Microsoft Defender Antivirus' -Severity High -Requires Intune `
    -Effort ShortTerm -Impact 'Zonder centraal antivirusbeleid is niet zeker dat elk apparaat goed beschermd is tegen malware.' `
    -Recommendation 'Maak een Endpoint Security-beleid voor antivirus (Microsoft Defender Antivirus) met realtime-bescherming, cloudbescherming en manipulatiebeveiliging, en wijs het toe.' `
    -Reference 'https://learn.microsoft.com/intune/intune-service/protect/endpoint-security-antivirus-policy' -ScriptBlock {
    $policies = Get-ConfigurationPolicy
    $found = @(
        $policies.Catalog | Where-Object { [string]$_.templateReference.templateFamily -in 'endpointSecurityAntivirus', 'baseline' } | ForEach-Object { [pscustomobject]@{ Name = $_.name; Kind = $(if ($_.templateReference.templateFamily -eq 'baseline') { 'Beveiligingsbasislijn' } else { 'Endpoint Security' }); Assigned = $_.isAssigned } }
        $policies.Intents | Where-Object { [string]$_.displayName -match 'Defender|Antivirus|baseline|basislijn' } | ForEach-Object { [pscustomobject]@{ Name = $_.displayName; Kind = 'Endpoint Security / basislijn (oud)'; Assigned = $_.isAssigned } }
    )
    Get-BaselineResult -Found $found -What 'Defender Antivirus'
}

Invoke-JorCheck -Assessment $Assessment -Id 'INT-07' -Title 'Update-ringen voor Windows' -Severity Medium -Requires Intune `
    -Effort ShortTerm -Impact 'Zonder update-ringen worden beveiligingsupdates niet gecontroleerd en op tijd uitgerold.' `
    -Recommendation 'Maak ten minste twee update-ringen (test en productie) voor Windows Update for Business en wijs ze toe aan alle Windows-apparaten.' `
    -Reference 'https://learn.microsoft.com/intune/intune-service/protect/windows-10-update-rings' -ScriptBlock {
    $policies = Get-ConfigurationPolicy
    $found = @(
        $policies.Classic | Where-Object { [string]$_.'@odata.type' -eq '#microsoft.graph.windowsUpdateForBusinessConfiguration' } | ForEach-Object { [pscustomobject]@{ Name = $_.displayName; Kind = 'Update-ring'; Assigned = $null } }
    )
    Get-BaselineResult -Found $found -What 'Windows Update'
}

Invoke-JorCheck -Assessment $Assessment -Id 'INT-08' -Title 'Windows LAPS' -Severity High -Requires Intune `
    -Effort ShortTerm -Impact 'Zonder LAPS hebben apparaten vaak hetzelfde lokale beheerderswachtwoord, zodat één gelekt wachtwoord alle apparaten opent.' `
    -Recommendation 'Maak een Endpoint Security-beleid voor accountbeveiliging met het profiel Windows LAPS, met back-up naar Entra ID, en wijs het toe aan alle Windows-apparaten.' `
    -Reference 'https://learn.microsoft.com/intune/intune-service/protect/windows-laps-policy' -ScriptBlock {
    # Learn names the profile but no template id; the id is the one Intune uses for the LAPS profile.
    $found = @(
        (Get-ConfigurationPolicy).Catalog | Where-Object {
            $reference = $_.templateReference
            [string]$reference.templateFamily -eq 'endpointSecurityAccountProtection' -and
            ([string]$reference.templateId -like 'adc46e5a-f4aa-4ff6-aeff-4f27bc525796*' -or [string]$reference.templateDisplayName -match 'LAPS')
        } | ForEach-Object { [pscustomobject]@{ Name = $_.name; Kind = 'Endpoint Security'; Assigned = $_.isAssigned } }
    )
    Get-BaselineResult -Found $found -What 'Windows LAPS'
}

Invoke-JorCheck -Assessment $Assessment -Id 'INT-09' -Title 'App-beveiliging op iOS en Android' -Severity Medium -Requires Intune `
    -Effort ShortTerm -Impact 'Zonder app-beveiliging kunnen bedrijfsgegevens op telefoons zonder controle naar privé-apps worden gekopieerd.' `
    -Recommendation 'Maak een app-beveiligingsbeleid (MAM) voor iOS en voor Android en wijs het toe aan alle gebruikers met Microsoft 365-apps op hun telefoon.' `
    -Reference 'https://learn.microsoft.com/intune/intune-service/apps/app-protection-policies' -ScriptBlock {
    $missing = [System.Collections.Generic.List[string]]::new()
    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($platform in @(@{ Name = 'iOS'; Uri = 'iosManagedAppProtections' }, @{ Name = 'Android'; Uri = 'androidManagedAppProtections' })) {
        $assigned = @(Invoke-JorGraph -JorContext $JorContext -Uri "deviceAppManagement/$($platform.Uri)?`$select=id,displayName,isAssigned" -All | Where-Object { $_.isAssigned })
        if ($assigned.Count -eq 0) { $missing.Add($platform.Name) }
        $lines.Add("$($platform.Name): $(if ($assigned.Count -gt 0) { @($assigned.displayName) -join ', ' } else { 'geen toegewezen beleid' })")
    }
    @{
        Status          = if ($missing.Count -eq 2) { 'Fail' } elseif ($missing.Count -eq 1) { 'Warning' } else { 'Pass' }
        Detail          = if ($missing.Count -gt 0) { "Geen toegewezen app-beveiligingsbeleid voor: $($missing -join ', ')." } else { 'Toegewezen app-beveiligingsbeleid voor iOS en Android.' }
        AffectedObjects = $lines.ToArray()
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'INT-10' -Title 'Apparaten zonder compliancebeleid' -Severity Medium -Requires Intune `
    -Effort QuickWin -Impact 'Apparaten zonder compliancebeleid tellen nu als compliant, en komen zo langs Conditional Access.' `
    -Recommendation 'Zet in de instellingen voor compliancebeleid "Apparaten zonder toegewezen compliancebeleid markeren als" op "Niet compliant".' `
    -Reference 'https://learn.microsoft.com/intune/intune-service/protect/device-compliance-get-started' -ScriptBlock {
    $management = Invoke-JorGraph -JorContext $JorContext -Uri 'deviceManagement?$select=settings'
    if ($management.settings.secureByDefault) {
        @{ Status = 'Pass'; Detail = 'Apparaten zonder compliancebeleid tellen als niet compliant.' }
    }
    else {
        @{ Status = 'Fail'; Detail = 'Apparaten zonder compliancebeleid tellen als compliant.' }
    }
}

Invoke-JorCheck -Assessment $Assessment -Id 'INT-11' -Title 'Persoonlijke Windows-apparaten inschrijven' -Severity Low -Requires Intune `
    -Effort QuickWin -Impact 'Medewerkers kunnen privélaptops inschrijven, waarop het bedrijf minder grip heeft dan op eigen apparaten.' `
    -Recommendation 'Blokkeer in de standaardbeperking voor apparaattypen de inschrijving van persoonlijke Windows-apparaten, tenzij dat bewust is toegestaan.' `
    -Reference 'https://learn.microsoft.com/intune/intune-service/enrollment/enrollment-restrictions-set' -ScriptBlock {
    $restriction = @(Invoke-JorGraph -JorContext $JorContext -Uri 'deviceManagement/deviceEnrollmentConfigurations' -All |
            Where-Object { [string]$_.'@odata.type' -eq '#microsoft.graph.deviceEnrollmentPlatformRestrictionsConfiguration' }) | Select-Object -First 1
    if (-not $restriction) { throw 'de standaardbeperking voor apparaattypen is niet gevonden.' }
    $windows = $restriction.windowsRestriction
    if ($windows.platformBlocked -or $windows.personalDeviceEnrollmentBlocked) {
        @{ Status = 'Pass'; Detail = 'Persoonlijke Windows-apparaten kunnen zich niet inschrijven (standaardbeperking).' }
    }
    else {
        @{ Status = 'Warning'; Detail = 'Persoonlijke Windows-apparaten mogen zich inschrijven (standaardbeperking).' }
    }
}
