function Clear-JorRunHistory {
    <#
    .SYNOPSIS
        Removes old run history, offboarding snapshots, assessments and application logs from the data folder.
    .DESCRIPTION
        JorShell keeps every run (data/<tenant>/runs/<runId>: parameters, live log, result and
        published files). This removes what is older than the retention of config/jorshell.json:

            "retention": { "runDays": 90, "offboardingDays": 365, "assessmentMonths": 12 }

        - runs that finished more than runDays ago (a run that is still busy is never removed);
        - the daily application logs (data/logs) older than runDays;
        - offboarding snapshots and reports (data/<tenant>/offboarding) older than offboardingDays;
        - assessments and their snapshots (data/<tenant>/assessments, data/<tenant>/snapshots) older
          than assessmentMonths, or retentionMonths of the tenant profile. The newest complete
          assessment of a tenant is always kept: the next assessment compares with it.

        0 means: never remove. The audit log, tenant profiles and connection results are never
        removed. The server runs this at every start. Every tenant with removed runs or offboarding
        snapshots gets one audit record (jorshell.retention.cleanup); every removed assessment its
        own (jorshell.retention.assessment).
    .PARAMETER Tenant
        Only this tenant. Default: every tenant in the data folder.
    .PARAMETER RunDays
        Retention of runs and logs in days. Default: retention.runDays (90).
    .PARAMETER OffboardingDays
        Retention of offboarding snapshots in days. Default: retention.offboardingDays (365).
    .PARAMETER AssessmentMonths
        Retention of assessments in months, for every tenant. Default: retentionMonths of the tenant
        profile, else retention.assessmentMonths (12).
    .OUTPUTS
        One PSCustomObject per removed item: Tenant, Kind (Run, Offboarding, Assessment, Log), Name, Date.
    .EXAMPLE
        Clear-JorRunHistory -WhatIf

        Shows what would be removed with the configured retention.
    .EXAMPLE
        Clear-JorRunHistory -Tenant contoso -RunDays 30 -Confirm:$false
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [ValidatePattern('^[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])?$')]
        [string]
        $Tenant,

        [ValidateRange(0, 3650)]
        [int]
        $RunDays = -1,

        [ValidateRange(0, 3650)]
        [int]
        $OffboardingDays = -1,

        [ValidateRange(0, 120)]
        [int]
        $AssessmentMonths = -1
    )

    $config = Get-JorConfig
    if ($RunDays -lt 0) { $RunDays = $config.Retention.RunDays }
    if ($OffboardingDays -lt 0) { $OffboardingDays = $config.Retention.OffboardingDays }
    $now = [datetime]::UtcNow
    $invariant = [System.Globalization.CultureInfo]::InvariantCulture
    $styles = [System.Globalization.DateTimeStyles]::AssumeUniversal -bor [System.Globalization.DateTimeStyles]::AdjustToUniversal
    if (-not (Test-Path -LiteralPath $config.DataPath -PathType Container)) {
        return
    }

    $reserved = 'audit', 'logs', 'tmp', 'runs-active', 'packages'
    $tenantFolders = @(Get-ChildItem -LiteralPath $config.DataPath -Directory | Where-Object {
            $_.Name -notin $reserved -and ($_.Name -ceq '_local' -or $_.Name -match '^[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])?$') -and (-not $Tenant -or $_.Name -eq $Tenant)
        })
    $tenantMonths = @{}
    if ($AssessmentMonths -lt 0) {
        try {
            foreach ($tenantProfile in @(Get-JorTenant)) {
                $months = Get-JorMemberValue -InputObject $tenantProfile -Name 'retentionMonths'
                if ($null -ne $months) { $tenantMonths[[string]$tenantProfile.id] = [int]$months }
            }
        }
        catch {
            Write-JorLog -Level Warn -Message "Opruimen: tenantprofielen niet leesbaar; de standaardbewaartermijn van assessments geldt: $($_.Exception.Message)"
        }
    }
    $active = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if (Test-Path -LiteralPath $config.ActiveRunsPath) {
        foreach ($marker in Get-ChildItem -LiteralPath $config.ActiveRunsPath -Filter '*.json' -File) {
            $null = $active.Add($marker.BaseName)
        }
    }

    $removeItem = {
        param($TenantId, $Kind, $Item, [datetime]$Date)
        if (-not $PSCmdlet.ShouldProcess($Item.FullName, "Verwijderen ($Kind van $($Date.ToString('yyyy-MM-dd')))")) {
            return
        }
        try {
            Remove-Item -LiteralPath $Item.FullName -Recurse -Force -ErrorAction Stop
            [pscustomobject]@{ Tenant = $TenantId; Kind = $Kind; Name = $Item.Name; Date = $Date }
        }
        catch {
            Write-JorLog -Level Warn -Message "Opruimen: '$($Item.FullName)' kon niet worden verwijderd: $($_.Exception.Message)"
        }
    }

    foreach ($folder in $tenantFolders) {
        $removed = [System.Collections.Generic.List[object]]::new()
        $runsPath = Join-Path $folder.FullName 'runs'
        if ($RunDays -gt 0 -and (Test-Path -LiteralPath $runsPath)) {
            $limit = $now.AddDays(-$RunDays)
            foreach ($run in Get-ChildItem -LiteralPath $runsPath -Directory) {
                if ($active.Contains($run.Name)) { continue }
                $date = $run.LastWriteTimeUtc
                $file = Join-Path $run.FullName 'run.json'
                if (Test-Path -LiteralPath $file) {
                    try {
                        $record = Get-Content -LiteralPath $file -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
                        if ($record['status'] -eq 'running') { continue }
                        $stamp = if ($record['finishedAt']) { [string]$record['finishedAt'] } else { [string]$record['startedAt'] }
                        $parsed = [datetime]::MinValue
                        if ([datetime]::TryParse($stamp, $invariant, $styles, [ref]$parsed)) { $date = $parsed }
                    }
                    catch {
                        Write-JorLog -Level Warn -Message "Opruimen: run.json van '$($run.Name)' is onleesbaar; de mapdatum telt."
                    }
                }
                if ($date -lt $limit) {
                    $item = & $removeItem $folder.Name 'Run' $run $date
                    if ($item) { $removed.Add($item); $item }
                }
            }
        }
        $offboardingPath = Join-Path $folder.FullName 'offboarding'
        if ($OffboardingDays -gt 0 -and (Test-Path -LiteralPath $offboardingPath)) {
            $limit = $now.AddDays(-$OffboardingDays)
            foreach ($snapshot in Get-ChildItem -LiteralPath $offboardingPath -Directory) {
                $date = $snapshot.LastWriteTimeUtc
                $parsed = [datetime]::MinValue
                if ($snapshot.Name.Length -ge 17 -and [datetime]::TryParseExact($snapshot.Name.Substring(0, 17), 'yyyy-MM-dd_HHmmss', $invariant, [System.Globalization.DateTimeStyles]::AssumeLocal, [ref]$parsed)) {
                    $date = $parsed.ToUniversalTime()
                }
                if ($date -lt $limit) {
                    $item = & $removeItem $folder.Name 'Offboarding' $snapshot $date
                    if ($item) { $removed.Add($item); $item }
                }
            }
        }
        $months = if ($AssessmentMonths -ge 0) { $AssessmentMonths } elseif ($tenantMonths.ContainsKey($folder.Name)) { $tenantMonths[$folder.Name] } else { $config.Retention.AssessmentMonths }
        if ($months -gt 0) {
            $limit = $now.AddMonths(-$months)
            $assessmentsPath = Join-Path $folder.FullName 'assessments'
            $byId = @{}
            foreach ($path in $assessmentsPath, (Join-Path $folder.FullName 'snapshots')) {
                if (-not (Test-Path -LiteralPath $path)) { continue }
                foreach ($item in Get-ChildItem -LiteralPath $path -Directory) {
                    if (-not $byId.ContainsKey($item.Name)) { $byId[$item.Name] = [System.Collections.Generic.List[object]]::new() }
                    $byId[$item.Name].Add($item)
                }
            }
            # The newest complete assessment stays: it is the base of the next comparison.
            $keep = $null
            if (Test-Path -LiteralPath $assessmentsPath) {
                foreach ($item in @(Get-ChildItem -LiteralPath $assessmentsPath -Directory | Sort-Object Name -Descending)) {
                    $summary = Read-JorAssessmentFile -Path (Join-Path $item.FullName 'summary.json')
                    if ($summary -and -not (Get-JorMemberValue -InputObject $summary -Name 'partial')) { $keep = $item.Name; break }
                }
            }
            foreach ($id in @($byId.Keys | Sort-Object)) {
                $parsed = [datetime]::MinValue
                if ($id -eq $keep -or $id.Length -lt 17 -or -not [datetime]::TryParseExact($id.Substring(0, 17), 'yyyy-MM-dd_HHmmss', $invariant, [System.Globalization.DateTimeStyles]::AssumeLocal, [ref]$parsed)) { continue }
                $date = $parsed.ToUniversalTime()
                if ($date -ge $limit) { continue }
                $done = @(foreach ($item in $byId[$id]) { & $removeItem $folder.Name 'Assessment' $item $date })
                if ($done.Count -eq 0) { continue }
                [pscustomobject]@{ Tenant = $folder.Name; Kind = 'Assessment'; Name = $id; Date = $date }
                Write-JorAudit -Tenant $folder.Name -Action 'jorshell.retention.assessment' -Result Success `
                    -Parameters @{ assessmentId = $id; assessmentMonths = $months } `
                    -Detail "Assessment $id van $($parsed.ToString('yyyy-MM-dd')) opgeruimd (bewaartermijn $months maanden), met de snapshot."
            }
        }
        if ($removed.Count -gt 0) {
            $runs = @($removed | Where-Object Kind -EQ 'Run').Count
            $snapshots = @($removed | Where-Object Kind -EQ 'Offboarding').Count
            Write-JorAudit -Tenant $folder.Name -Action 'jorshell.retention.cleanup' -Result Success `
                -Parameters @{ runDays = $RunDays; offboardingDays = $OffboardingDays } `
                -Detail "Opgeruimd: $runs run(s) en $snapshots offboardingsnapshot(s)."
        }
    }

    if (-not $Tenant -and $RunDays -gt 0 -and (Test-Path -LiteralPath $config.LogPath)) {
        $limit = $now.Date.AddDays(-$RunDays)
        foreach ($log in Get-ChildItem -LiteralPath $config.LogPath -Filter 'jorshell-*.jsonl' -File) {
            $parsed = [datetime]::MinValue
            if ([datetime]::TryParseExact($log.BaseName.Substring(9), 'yyyy-MM-dd', $invariant, $styles, [ref]$parsed) -and $parsed -lt $limit) {
                & $removeItem $null 'Log' $log $parsed
            }
        }
    }
}
