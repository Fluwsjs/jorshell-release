#Requires -Version 7.4
<#
.SYNOPSIS
    Measures how long JorShell takes to start: cold and warm, several times, with the median.
.DESCRIPTION
    Starts Start-JorShell.ps1 -NoBrowser -SkipBuild against a copy of config and data (never the real
    folders) and times two moments from the process start:
    - ServerSec: /api/health answers 200;
    - UiDataSec: index.html, the JS bundle, /api/actions and /api/tenants are also served.
    Cold = a fresh PowerShell module analysis cache per run (PSModuleAnalysisCachePath); warm = one
    shared cache, primed by a run that is not counted. The Windows file cache cannot be emptied
    without a reboot, so cold here means PowerShell-cold, not boot-cold. The app window is not
    part of the measurement. Record the medians in docs/plans/PLATFORM_STATUS.md after each phase.
.PARAMETER Runs
    Runs per kind (cold, warm). Default 3.
.PARAMETER WorkPath
    Folder for the copy of config and data. Default tests/out/startup (ignored by git). An existing
    copy is reused, so every phase measures against the same data.
.PARAMETER BasePort
    First port to use; every run takes the next one.
.EXAMPLE
    .\tests\Measure-JorStartup.ps1

    Three cold and three warm starts, with the medians at the end.
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 20)]
    [int]
    $Runs = 3,

    [string]
    $WorkPath = (Join-Path $PSScriptRoot 'out' 'startup'),

    [ValidateRange(1024, 65000)]
    [int]
    $BasePort = 18900
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$config = Join-Path $WorkPath 'config'
$data = Join-Path $WorkPath 'data'
if (-not (Test-Path -LiteralPath $config)) {
    $null = New-Item -ItemType Directory -Path $data -Force
    Copy-Item -LiteralPath (Join-Path $repoRoot 'config') -Destination $config -Recurse
    # The app window profile is large and not read while the server starts.
    Get-ChildItem -LiteralPath (Join-Path $repoRoot 'data') -Force | Where-Object Name -NE 'browser' |
        Copy-Item -Destination $data -Recurse
}

function Measure-JorStartOnce {
    param([string]$AnalysisCache, [int]$Port)

    $token = [guid]::NewGuid().ToString('n') + [guid]::NewGuid().ToString('n')
    $environment = @{
        JORSHELL_CONFIG_PATH      = $config
        JORSHELL_DATA_PATH        = $data
        JORSHELL_SESSION_TOKEN    = $token
        PSModuleAnalysisCachePath = $AnalysisCache
    }
    $saved = @{}
    foreach ($name in $environment.Keys) {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name)
        [Environment]::SetEnvironmentVariable($name, $environment[$name])
    }
    $log = Join-Path $WorkPath "server-$Port"
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $process = Start-Process -FilePath (Get-Process -Id $PID).Path -PassThru -WindowStyle Hidden `
            -ArgumentList '-NoProfile', '-NonInteractive', '-File', (Join-Path $repoRoot 'Start-JorShell.ps1'), '-NoBrowser', '-SkipBuild', '-Port', $Port `
            -RedirectStandardOutput "$log.out" -RedirectStandardError "$log.err"
    }
    finally {
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
    }

    $base = "http://127.0.0.1:$Port"
    $headers = @{ 'X-JorShell-Token' = $token }
    try {
        $server = $null
        while ($watch.Elapsed.TotalSeconds -lt 120) {
            try {
                $null = Invoke-WebRequest -Uri "$base/api/health" -Headers $headers -TimeoutSec 2
                $server = $watch.Elapsed.TotalSeconds
                break
            }
            catch {
                Start-Sleep -Milliseconds 100
            }
        }
        if (-not $server) {
            throw "JorShell startte niet binnen 120 s: $(Get-Content -LiteralPath "$log.err" -Raw)"
        }
        $index = (Invoke-WebRequest -Uri "$base/" -TimeoutSec 30).Content
        $bundle = [regex]::Match($index, 'src="(/assets/[^"]+\.js)"').Groups[1].Value
        if ($bundle) { $null = Invoke-WebRequest -Uri "$base$bundle" -TimeoutSec 30 }
        $null = Invoke-WebRequest -Uri "$base/api/actions" -Headers $headers -TimeoutSec 60
        $null = Invoke-WebRequest -Uri "$base/api/tenants" -Headers $headers -TimeoutSec 60
        [pscustomobject]@{ ServerSec = [math]::Round($server, 2); UiDataSec = [math]::Round($watch.Elapsed.TotalSeconds, 2) }
    }
    finally {
        Get-CimInstance -ClassName Win32_Process -Filter "ParentProcessId=$($process.Id)" |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 500
    }
}

function Get-JorMedian([double[]]$Value) {
    $sorted = @($Value | Sort-Object)
    if ($sorted.Count % 2) { return $sorted[[int][math]::Floor($sorted.Count / 2)] }
    ($sorted[$sorted.Count / 2 - 1] + $sorted[$sorted.Count / 2]) / 2
}

$port = $BasePort
$results = [System.Collections.Generic.List[object]]::new()
foreach ($run in 1..$Runs) {
    $cache = Join-Path $WorkPath "cold-$([guid]::NewGuid().ToString('n')).cache"
    $measured = Measure-JorStartOnce -AnalysisCache $cache -Port ($port++)
    Remove-Item -LiteralPath $cache -Force -ErrorAction SilentlyContinue
    $results.Add([pscustomobject]@{ Kind = 'koud'; Run = $run; ServerSec = $measured.ServerSec; UiDataSec = $measured.UiDataSec })
}
$warmCache = Join-Path $WorkPath 'warm.cache'
$null = Measure-JorStartOnce -AnalysisCache $warmCache -Port ($port++)
foreach ($run in 1..$Runs) {
    $measured = Measure-JorStartOnce -AnalysisCache $warmCache -Port ($port++)
    $results.Add([pscustomobject]@{ Kind = 'warm'; Run = $run; ServerSec = $measured.ServerSec; UiDataSec = $measured.UiDataSec })
}

$results
foreach ($kind in 'koud', 'warm') {
    $set = @($results | Where-Object Kind -EQ $kind)
    [pscustomobject]@{
        Kind            = "$kind (mediaan)"
        Run             = $set.Count
        ServerSec       = Get-JorMedian $set.ServerSec
        UiDataSec       = Get-JorMedian $set.UiDataSec
    }
}
