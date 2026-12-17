function Clear-JorRunHistory {
    <#
    .SYNOPSIS
        Removes old run history, offboarding snapshots and application logs from the data folder.
    .DESCRIPTION
        JorShell keeps every run (data/<tenant>/runs/<runId>: parameters, live log, result and
        published files). This removes what is older than the retention of config/jorshell.json:

            "retention": { "runDays": 90, "offboardingDays": 365 }

        - runs that finished more than runDays ago (a run that is still busy is never removed);
        - the daily application logs (data/logs) older than runDays;
        - offboarding snapshots and reports (data/<tenant>/offboarding) older than offboardingDays.

        0 days means: never remove. The audit log, assessments, tenant profiles and connection
        results are never removed. The server runs this at every start. Every tenant with removed
        items gets one audit record (jorshell.retention.cleanup).
    .PARAMETER Tenant
        Only this tenant. Default: every tenant in the data folder.
    .PARAMETER RunDays
        Retention of runs and logs in days. Default: retention.runDays (90).
    .PARAMETER OffboardingDays
        Retention of offboarding snapshots in days. Default: retention.offboardingDays (365).
    .OUTPUTS
        One PSCustomObject per removed item: Tenant, Kind (Run, Offboarding, Log), Name, Date.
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
        $OffboardingDays = -1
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
