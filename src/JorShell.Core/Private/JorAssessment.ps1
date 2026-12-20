# Tenant assessment: categories, scoring, comparison and storage.

# Categories in report order: collector file (assessment/collectors/<key>.ps1), label and id prefix.
$script:JorAssessmentCategories = [ordered]@{
    'identity'           = @{ Label = 'Identiteit'; Prefix = 'ID' }
    'conditional-access' = @{ Label = 'Conditional Access'; Prefix = 'CA' }
    'apps'               = @{ Label = 'Apps'; Prefix = 'APP' }
    'licenses'           = @{ Label = 'Licenties'; Prefix = 'LIC' }
    'exchange'           = @{ Label = 'Exchange'; Prefix = 'EXO' }
    'intune'             = @{ Label = 'Intune'; Prefix = 'INT' }
    'sharepoint'         = @{ Label = 'SharePoint'; Prefix = 'SPO' }
    'other'              = @{ Label = 'Overig'; Prefix = 'OTH' }
}
$script:JorFindingSeverities = @('Critical', 'High', 'Medium', 'Low', 'Info')
# Statuses of a finding (docs/adr/0009-statusmodel.md). Pass, Fail and Warning count in the score, Partial counts
# as Warning (reserved, not set yet); the rest do not count. Old assessments only have the first five.
$script:JorFindingStatuses = @('Pass', 'Fail', 'Warning', 'Partial', 'NotApplicable', 'NotLicensed', 'PermissionDenied', 'Skipped', 'Unsupported', 'Error')
# Statuses that mean the check could not judge the tenant: a gap in the coverage.
$script:JorNotAssessedStatuses = @('NotLicensed', 'PermissionDenied', 'Skipped', 'Unsupported', 'Error')
# Weight of a check in the score. Info checks inform and do not count.
$script:JorSeverityWeight = @{ Critical = 10; High = 5; Medium = 3; Low = 1; Info = 0 }
# Dutch names of the effort of a finding; the frontend has its own copy.
$script:JorEffortLabels = [ordered]@{ QuickWin = 'Snelle winst'; ShortTerm = 'Korte termijn'; Project = 'Project' }
$script:JorAssessmentIdPattern = '^\d{4}-\d{2}-\d{2}_\d{6}(-\d{1,2})?$'
# ConvertFrom-Json -DateKind exists from PowerShell 7.5.
$script:JorJsonDateKind = (Get-Command -Name ConvertFrom-Json).Parameters.ContainsKey('DateKind')

# Licence features a check can require: the service plans that switch them on.
$script:JorAssessmentFeatures = [ordered]@{
    EntraP1      = @{ Label = 'Microsoft Entra ID P1'; Plans = @('AAD_PREMIUM', 'AAD_PREMIUM_P2') }
    EntraP2      = @{ Label = 'Microsoft Entra ID P2'; Plans = @('AAD_PREMIUM_P2') }
    Intune       = @{ Label = 'Microsoft Intune'; Plans = @('INTUNE_A', 'INTUNE_A_VL', 'INTUNE_EDU', 'INTUNE_SMBIZ', 'INTUNE_P2') }
    DefenderO365 = @{ Label = 'Microsoft Defender for Office 365'; Plans = @('ATP_ENTERPRISE', 'THREAT_INTELLIGENCE') }
}

function Get-JorAssessmentSetting {
    <#
    .SYNOPSIS
        Thresholds of the assessment: built-in defaults, overridden by config/assessment.json.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $settings = @{
        # Users and guests without a sign-in for this many days count as inactive.
        inactiveDays          = 90
        guestInactiveDays     = 90
        # Secrets and certificates of app registrations that expire within this many days.
        credentialWarningDays = 30
        # Devices that have not synced with Intune for this many days.
        deviceStaleDays       = 30
        # Share of compliant devices (%) that counts as good.
        complianceTarget      = 95
        # Oldest operating system versions still supported by their vendor (December 2026).
        minWindowsBuild       = 26100
        minIOSVersion         = '18.0'
        minMacOSVersion       = '15.0'
        minAndroidVersion     = '14.0'
        # Recommended number of Global Administrators.
        globalAdminMin        = 2
        globalAdminMax        = 4
        # Hours after which Entra Connect sync counts as stopped.
        syncMaxHours          = 3
        # Secure Score (%) below which it is a point of attention.
        secureScoreTarget     = 60
        # Names that mark a break-glass (emergency access) account.
        breakGlassPattern     = 'break.?glass|emergency|noodaccount|nood-?toegang'
        # Users plus groups a Conditional Access policy may exclude before it counts as broad.
        caExclusionMax        = 5
        # Microsoft Graph application permissions that give broad control of the tenant.
        highRiskPermissions   = @(
            'Directory.ReadWrite.All', 'RoleManagement.ReadWrite.Directory', 'AppRoleAssignment.ReadWrite.All',
            'Application.ReadWrite.All', 'User.ReadWrite.All', 'Group.ReadWrite.All', 'GroupMember.ReadWrite.All',
            'Mail.ReadWrite', 'Mail.Send', 'MailboxSettings.ReadWrite', 'Files.ReadWrite.All', 'Sites.ReadWrite.All',
            'Sites.FullControl.All', 'Policy.ReadWrite.ConditionalAccess', 'UserAuthenticationMethod.ReadWrite.All',
            'DeviceManagementManagedDevices.PrivilegedOperations.All', 'full_access_as_app'
        )
        # Objects listed per finding; the count is always complete.
        maxAffectedObjects    = 500
        # Debug: also store the data of every dataset in the snapshot folder (<dataset>.json).
        keepRawData           = $false
    }
    $file = Join-Path (Get-JorConfig).ConfigPath 'assessment.json'
    if (Test-Path -LiteralPath $file) {
        try {
            $fromFile = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
        }
        catch {
            throw "Configuratiebestand '$file' bevat geen geldige JSON: $($_.Exception.Message)"
        }
        foreach ($key in @($fromFile.Keys)) {
            if (([string]$key).StartsWith('_')) { continue }
            if (-not $settings.ContainsKey($key)) {
                Write-Warning "Onbekende instelling '$key' in $file wordt genegeerd."
                continue
            }
            $settings[$key] = $fromFile[$key]
        }
    }
    $settings
}

function Get-JorAssessmentFeature {
    <#
    .SYNOPSIS
        Which licence features the tenant has, from its subscriptions. $null per feature when
        the subscriptions cannot be read (then no check is skipped for licence reasons).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        $Assessment
    )

    $features = @{}
    try {
        $skus = @(Get-JorAssessmentData -Assessment $Assessment -Name 'skus' -ScriptBlock {
                Invoke-JorGraph -JorContext $Assessment.Context -Uri 'subscribedSkus?$select=skuId,skuPartNumber,capabilityStatus,consumedUnits,prepaidUnits,servicePlans' -All
            })
    }
    catch {
        Write-JorLog -Level Warn -Message "Abonnementen konden niet worden gelezen; licentiecontroles worden niet overgeslagen: $($_.Exception.Message)"
        foreach ($name in $script:JorAssessmentFeatures.Keys) { $features[$name] = $null }
        return $features
    }
    $plans = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($sku in $skus) {
        if ([string]$sku.capabilityStatus -notin 'Enabled', 'Warning') { continue }
        foreach ($plan in @($sku.servicePlans)) {
            if ($plan -and [string]$plan.provisioningStatus -ne 'Disabled') {
                $null = $plans.Add([string]$plan.servicePlanName)
            }
        }
    }
    foreach ($name in $script:JorAssessmentFeatures.Keys) {
        $features[$name] = [bool](@($script:JorAssessmentFeatures[$name].Plans | Where-Object { $plans.Contains($_) }).Count)
    }
    $features
}

function Resolve-JorCheckError {
    <#
    .SYNOPSIS
        Status and Dutch text for an error inside a check: a missing licence is NotLicensed, a
        missing permission or role PermissionDenied, anything else Error.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Message
    )

    $kind = Get-JorCheckErrorKind -Message $Message
    if ($kind -eq 'NotLicensed') {
        return @{ Status = 'NotLicensed'; Detail = "Vereist een licentie die deze tenant niet heeft. ($Message)" }
    }
    if ($kind -eq 'NoAccess') {
        return @{ Status = 'PermissionDenied'; Detail = "Geen toegang tot deze gegevens: het account of de Reader-app mist een recht of rol. ($Message)" }
    }
    @{ Status = 'Error'; Detail = "De controle kon niet worden uitgevoerd: $Message" }
}

function Measure-JorAssessmentScore {
    <#
    .SYNOPSIS
        Score (0-100) per category and in total, plus counts per status.
    .DESCRIPTION
        A check weighs by severity (Critical 10, High 5, Medium 3, Low 1, Info 0). Pass counts
        fully, Warning and Partial half, Fail not. The other statuses do not count, and neither does an
        accepted risk that has not expired. A category without checks that count has no score
        ($null). Counts stay per status; accepted and acceptedByStatus count the accepted risks.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Findings
    )

    $score = {
        param($Items)
        $total = 0.0
        $earned = 0.0
        foreach ($finding in @($Items | Where-Object { -not (Test-JorFindingAccepted -Finding $_) })) {
            $weight = $script:JorSeverityWeight[[string]$finding.severity]
            switch ([string]$finding.status) {
                'Pass' { $total += $weight; $earned += $weight }
                { $_ -in 'Warning', 'Partial' } { $total += $weight; $earned += $weight / 2 }
                'Fail' { $total += $weight }
            }
        }
        if ($total -le 0) { $null } else { [int][Math]::Round(100 * $earned / $total) }
    }
    $counts = {
        param($Items)
        $result = [ordered]@{}
        foreach ($status in $script:JorFindingStatuses) {
            $result[$status] = @($Items | Where-Object { $_.status -eq $status }).Count
        }
        $result
    }

    $categories = [System.Collections.Generic.List[object]]::new()
    foreach ($key in $script:JorAssessmentCategories.Keys) {
        $label = $script:JorAssessmentCategories[$key].Label
        $items = @($Findings | Where-Object { $_.category -eq $label })
        if ($items.Count -eq 0) { continue }
        $categories.Add([ordered]@{ key = $key; name = $label; score = & $score $items; counts = & $counts $items })
    }
    $accepted = @($Findings | Where-Object { Test-JorFindingAccepted -Finding $_ })
    [ordered]@{
        score            = & $score $Findings
        counts           = & $counts $Findings
        accepted         = $accepted.Count
        acceptedByStatus = [ordered]@{
            Fail    = @($accepted | Where-Object { $_.status -eq 'Fail' }).Count
            Warning = @($accepted | Where-Object { $_.status -eq 'Warning' }).Count
        }
        categories       = $categories.ToArray()
    }
}

function Measure-JorAssessmentCoverage {
    <#
    .SYNOPSIS
        Which part of the checks judged the tenant, per category and in total.
    .DESCRIPTION
        assessed = Pass + Fail + Warning + Partial + NotApplicable (a deliberate verdict);
        percent = assessed / total, rounded down. notAssessed counts the gaps per reason:
        NotLicensed, PermissionDenied, Skipped, Unsupported and Error. $null without findings.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Findings
    )

    $measure = {
        param($Items)
        $gaps = [ordered]@{}
        foreach ($status in $script:JorNotAssessedStatuses) { $gaps[$status] = @($Items | Where-Object { $_.status -eq $status }).Count }
        $total = @($Items).Count
        $assessed = @($Items | Where-Object { $_.status -notin $script:JorNotAssessedStatuses }).Count
        [ordered]@{ total = $total; assessed = $assessed; percent = $(if ($total -gt 0) { [int][Math]::Floor(100 * $assessed / $total) } else { $null }); notAssessed = $gaps }
    }
    if (@($Findings).Count -eq 0) { return $null }
    $categories = [System.Collections.Generic.List[object]]::new()
    foreach ($key in $script:JorAssessmentCategories.Keys) {
        $label = $script:JorAssessmentCategories[$key].Label
        $items = @($Findings | Where-Object { $_.category -eq $label })
        if ($items.Count -eq 0) { continue }
        $entry = [ordered]@{ key = $key; name = $label }
        $measured = & $measure $items
        foreach ($name in $measured.Keys) { $entry[$name] = $measured[$name] }
        $categories.Add($entry)
    }
    $result = & $measure $Findings
    $result['categories'] = $categories.ToArray()
    $result
}

function Test-JorFindingAccepted {
    <#
    .SYNOPSIS
        Whether a finding is an accepted risk that has not expired (it then does not count).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        $Finding
    )

    $exception = Get-JorMemberValue -InputObject $Finding -Name 'exception'
    [bool]($exception -and -not (Get-JorMemberValue -InputObject $exception -Name 'expired'))
}

function Measure-JorFrameworkScore {
    <#
    .SYNOPSIS
        Per framework (CIS, SCuBA) how many of its checked points pass: total is the findings with
        a tag of the framework and status Pass, Warning or Fail (accepted risks left out), passed
        those with Pass. A framework without such findings is left out.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Findings
    )

    foreach ($framework in @(@{ Key = 'CIS'; Label = 'CIS Microsoft 365 v7.0.0' }, @{ Key = 'SCuBA'; Label = 'CISA SCuBA' })) {
        $counted = @($Findings | Where-Object {
                $_.status -in 'Pass', 'Warning', 'Partial', 'Fail' -and -not (Test-JorFindingAccepted -Finding $_) -and
                @(@(Get-JorMemberValue -InputObject $_ -Name 'tags') | Where-Object { ([string]$_).StartsWith("$($framework.Key):") }).Count -gt 0
            })
        if ($counted.Count -eq 0) { continue }
        [ordered]@{ key = $framework.Key; label = $framework.Label; passed = @($counted | Where-Object { $_.status -eq 'Pass' }).Count; total = $counted.Count }
    }
}

function Get-JorAssessmentTrend {
    <#
    .SYNOPSIS
        The scores of the last 6 complete assessments, old to new, ending with this one. Empty for
        a partial assessment.
    .PARAMETER History
        The stored assessments of the tenant (summaries, newest first), without this one.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [AllowEmptyCollection()]
        [object[]]
        $History = @(),

        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $StartedAt,

        [AllowNull()]
        $Score,

        [Parameter(Mandatory)]
        [bool]
        $Partial
    )

    if ($Partial) { return }
    $earlier = @($History | Where-Object { -not (Get-JorMemberValue -InputObject $_ -Name 'partial') } | Select-Object -First 5)
    [array]::Reverse($earlier)
    foreach ($item in $earlier) { [ordered]@{ id = [string]$item.id; startedAt = [string]$item.startedAt; score = Get-JorMemberValue -InputObject (Get-JorMemberValue -InputObject $item -Name 'summary') -Name 'score' } }
    [ordered]@{ id = $Id; startedAt = $StartedAt; score = $Score }
}

function Get-JorFindingRank {
    <#
    .SYNOPSIS
        Sort key of a finding for "top risks": severity first, then Fail before Warning.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        $Finding
    )

    $severity = [array]::IndexOf($script:JorFindingSeverities, [string]$Finding.severity)
    $status = if ($Finding.status -eq 'Fail') { 0 } else { 1 }
    $severity * 2 + $status
}

function Compare-JorAssessmentFinding {
    <#
    .SYNOPSIS
        New, resolved and unchanged findings compared with an earlier assessment.
    .DESCRIPTION
        A finding is open when its status is Fail, Warning or Partial. New: open now, not open before.
        Resolved: open before, Pass now. Unchanged: open in both. Checks that only ran in one
        of the two, or did not judge the tenant now (NotApplicable, Error and the like), are left out.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Current,

        [Parameter(Mandatory)]
        $Previous
    )

    $open = @('Fail', 'Warning', 'Partial')
    $before = @{}
    foreach ($finding in @($Previous.findings)) { $before[[string]$finding.id] = $finding }
    $entry = {
        param($Now, $Then)
        [ordered]@{
            id            = [string]$Now.id
            title         = [string]$Now.title
            category      = [string]$Now.category
            severity      = [string]$Now.severity
            before        = if ($Then) { [string]$Then.status } else { $null }
            after         = [string]$Now.status
            affectedDelta = [int]$Now.affectedCount - $(if ($Then) { [int]$Then.affectedCount } else { 0 })
            accepted      = Test-JorFindingAccepted -Finding $Now
        }
    }
    $new = [System.Collections.Generic.List[object]]::new()
    $resolved = [System.Collections.Generic.List[object]]::new()
    $unchanged = [System.Collections.Generic.List[object]]::new()
    foreach ($finding in $Current) {
        $then = $before[[string]$finding.id]
        $isOpen = $finding.status -in $open
        $wasOpen = $then -and $then.status -in $open
        if ($isOpen -and $wasOpen) { $unchanged.Add((& $entry $finding $then)) }
        elseif ($isOpen) { $new.Add((& $entry $finding $then)) }
        elseif ($wasOpen -and $finding.status -eq 'Pass') { $resolved.Add((& $entry $finding $then)) }
    }
    [ordered]@{
        previousId    = [string]$Previous.id
        previousAt    = [string]$Previous.startedAt
        previousScore = $Previous.summary.score
        new           = $new.ToArray()
        resolved      = $resolved.ToArray()
        unchanged     = $unchanged.ToArray()
    }
}

function Get-JorAssessmentFolder {
    <#
    .SYNOPSIS
        The folder of the assessments of a tenant (data/<tenant>/assessments).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [switch]
        $Create
    )

    Get-JorTenantDataPath -Tenant $Tenant -ChildPath 'assessments' -Create:$Create
}

function Get-JorKeptAssessmentId {
    <#
    .SYNOPSIS
        The newest complete assessment of a folder: never removed (cleanup or by hand), because the
        next assessment compares with it. $null when there is none.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $AssessmentsPath
    )

    if (-not (Test-Path -LiteralPath $AssessmentsPath)) {
        return $null
    }
    foreach ($item in @(Get-ChildItem -LiteralPath $AssessmentsPath -Directory | Sort-Object Name -Descending)) {
        $summary = Read-JorAssessmentFile -Path (Join-Path $item.FullName 'summary.json')
        if ($summary -and -not (Get-JorMemberValue -InputObject $summary -Name 'partial')) { return $item.Name }
    }
    $null
}

function Read-JorAssessmentFile {
    <#
    .SYNOPSIS
        Reads assessment.json or summary.json of a stored assessment; $null when it is missing or unreadable.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }
    try {
        $text = Get-Content -LiteralPath $Path -Raw -Encoding utf8
        # Keep dates as the ISO text they were written as (PowerShell 7.5+); on 7.4 put them back.
        if ($script:JorJsonDateKind) {
            $record = $text | ConvertFrom-Json -Depth 20 -DateKind String
        }
        else {
            $record = $text | ConvertFrom-Json -Depth 20
            foreach ($item in @($record, $record.comparison) | Where-Object { $_ }) {
                foreach ($name in 'startedAt', 'finishedAt', 'previousAt') {
                    $property = $item.PSObject.Properties[$name]
                    if ($property -and $property.Value -is [datetime]) {
                        $value = $property.Value
                        if ($value.Kind -eq [System.DateTimeKind]::Unspecified) { $value = [datetime]::SpecifyKind($value, [System.DateTimeKind]::Utc) }
                        $property.Value = $value.ToUniversalTime().ToString('o')
                    }
                }
            }
        }
        $record
    }
    catch {
        Write-JorLog -Level Warn -Message "Assessmentbestand $Path is onleesbaar: $($_.Exception.Message)"
        $null
    }
}

function Save-JorAssessment {
    <#
    .SYNOPSIS
        Writes assessment.json (the source), summary.json (for the list), rapport.html,
        rapport.xlsx and rapport.pdf to data/<tenant>/assessments/<id>/, each file atomically.
        A failing PDF (no Edge) is a warning: the assessment still succeeds. Returns the folder.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes JorShell data files only; the assessment itself reads.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Record
    )

    $root = Get-JorAssessmentFolder -Tenant $Record.tenant.id -Create
    $folder = Join-Path $root $Record.id
    $null = New-Item -ItemType Directory -Path $folder -Force
    $Record['reportVersion'] = $script:JorReportVersion
    Write-JorFileAtomic -Path (Join-Path $folder 'assessment.json') -Text ($Record | ConvertTo-Json -Depth 20)
    $summary = ConvertTo-JorAssessmentSummary -Record $Record
    Write-JorFileAtomic -Path (Join-Path $folder 'summary.json') -Text ($summary | ConvertTo-Json -Depth 10)
    $context = Get-JorReportContext -Record $Record
    Write-JorFileAtomic -Path (Join-Path $folder 'rapport.html') -Text (ConvertTo-JorAssessmentHtml -Record $Record -Context $context)
    Write-JorFileAtomic -Path (Join-Path $folder 'rapport.xlsx') -Bytes (ConvertTo-JorAssessmentExcel -Record $Record -Context $context)
    try {
        ConvertTo-JorAssessmentPdf -Record $Record -Path (Join-Path $folder 'rapport.pdf') -Context $context
    }
    catch {
        Write-JorLog -Level Warn -Message "$($_.Exception.Message) HTML en Excel zijn wel gemaakt."
    }
    $folder
}

function Save-JorAssessmentSnapshot {
    <#
    .SYNOPSIS
        Writes the snapshot manifest of an assessment to data/<tenant>/snapshots/<id>/snapshot.json:
        what was read, with which result (docs/adr/0008-snapshot-opslag.md). With keepRawData the
        data of every dataset that was read as well (<dataset>.json). Returns the folder.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes JorShell data files only; the assessment itself reads.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $Assessment,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]
        $Scope,

        [Parameter(Mandatory)]
        [datetime]
        $StartedAt,

        [Parameter(Mandatory)]
        [datetime]
        $FinishedAt,

        [Parameter(Mandatory)]
        [string]
        $Version
    )

    $folder = Get-JorTenantDataPath -Tenant $Assessment.Tenant.id -ChildPath (Join-Path 'snapshots' $Assessment.Id) -Create
    $manifest = [ordered]@{
        schemaVersion   = 1
        snapshotId      = $Assessment.Id
        tenantId        = $Assessment.Tenant.id
        tenantGuid      = $Assessment.Tenant.tenantId
        startedAt       = $StartedAt.ToString('o')
        finishedAt      = $FinishedAt.ToString('o')
        jorshellVersion = $Version
        scope           = @($Scope)
        services        = @($Assessment.Context.Services.Keys | ForEach-Object { [string]$_ })
        licences        = $Assessment.Features
        rawData         = [bool]$Assessment.Settings.keepRawData
        datasets        = @($Assessment.Datasets)
    }
    Write-JorJsonFile -Path (Join-Path $folder 'snapshot.json') -Value $manifest -Depth 10
    if ($Assessment.Settings.keepRawData) {
        foreach ($name in @($Assessment.Cache.Keys)) {
            $entry = $Assessment.Cache[$name]
            if ($entry.Error) { continue }
            $file = ($name -replace '[^A-Za-z0-9_-]', '_') + '.json'
            Write-JorJsonFile -Path (Join-Path $folder $file) -Value @($entry.Value) -Depth 20
        }
    }
    $folder
}

function ConvertTo-JorAssessmentSummary {
    <#
    .SYNOPSIS
        The light-weight part of an assessment for lists: no findings.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        $Record
    )

    $comparison = $Record.comparison
    [ordered]@{
        id         = [string]$Record.id
        tenant     = [string]$Record.tenant.id
        startedAt  = [string]$Record.startedAt
        finishedAt = [string]$Record.finishedAt
        durationMs = [long]$Record.durationMs
        user       = [string]$Record.user
        account    = [string]$Record.account
        runId      = [string]$Record.runId
        partial    = [bool]$Record.partial
        version    = [string]$Record.version
        summary    = $Record.summary
        comparison = if ($comparison) {
            [ordered]@{
                previousId    = [string]$comparison.previousId
                previousAt    = [string]$comparison.previousAt
                previousScore = $comparison.previousScore
                new           = @($comparison.new).Count
                resolved      = @($comparison.resolved).Count
                unchanged     = @($comparison.unchanged).Count
            }
        }
        else { $null }
    }
}

function Get-JorAssessmentFeatureLabel {
    <#
    .SYNOPSIS
        Readable name of a licence feature (EntraP1 -> Microsoft Entra ID P1).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Name
    )

    $script:JorAssessmentFeatures[$Name].Label
}
