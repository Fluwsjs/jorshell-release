function Invoke-JorChildProcess {
    <#
    .SYNOPSIS
        Runs one JorShell operation in a separate pwsh process and returns its result.
    .DESCRIPTION
        Every run gets a fresh process (Runner/JorShell.Runner.ps1), so Graph/Exchange sessions,
        tokens and loaded modules are never shared between runs or tenants. The request goes
        over stdin (no temp files); log lines are streamed back and passed to -OnLog. The
        process tree is killed when the timeout expires.

        With -UseSession the run gets fresh access tokens from your JorShell sign-in session for
        the tenant in Parameters.Tenant (see Connect-JorTenantSession). They travel over stdin
        only, never on the command line, in a file or in a log.
    .PARAMETER Operation
        Whitelisted operation: Test-JorTenantConnection or Invoke-JorActionCore (one action run).
    .PARAMETER Parameters
        Parameters for the operation (JSON-serializable values only).
    .PARAMETER TimeoutSeconds
        Maximum run time. Default 180.
    .PARAMETER UseSession
        Hand the run access tokens of your own-account sign-in for Parameters.Tenant.
    .PARAMETER OnLog
        Script block called with every log entry ({timestamp, level, message, data}).
    .PARAMETER OnSecret
        Script block called with every value the run shows once ({target, name, value}, see
        Write-JorSecret). Such values are not part of Logs or Output; keep them in memory only.
    .PARAMETER OnFile
        Script block called with every file the run publishes ({path, name}, see Publish-JorRunFile).
    .PARAMETER CancellationToken
        Stops the process tree when cancelled; the result then has Cancelled = true.
    .PARAMETER OnStart
        Script block called with the process id once the process has started.
    .OUTPUTS
        PSCustomObject with Success, Result, Error, ExitCode, TimedOut, Cancelled, DurationMs, Logs, Output.
    .EXAMPLE
        Invoke-JorChildProcess -Operation Test-JorTenantConnection -Parameters @{ Tenant = 'contoso-test' }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Test-JorTenantConnection', 'Invoke-JorActionCore')]
        [string]
        $Operation,

        [hashtable]
        $Parameters = @{},

        [ValidateRange(5, 3600)]
        [int]
        $TimeoutSeconds = 180,

        [switch]
        $UseSession,

        [scriptblock]
        $OnLog,

        [scriptblock]
        $OnSecret,

        [scriptblock]
        $OnFile,

        [System.Threading.CancellationToken]
        $CancellationToken = [System.Threading.CancellationToken]::None,

        [scriptblock]
        $OnStart
    )

    $request = @{ operation = $Operation; parameters = $Parameters }
    if ($UseSession) {
        $tenant = [string](Get-JorMemberValue -InputObject $Parameters -Name 'Tenant')
        if (-not $tenant) {
            throw '-UseSession vereist Parameters.Tenant.'
        }
        $session = Get-JorSessionAccessToken -Tenant $tenant
        $request.session = @{ account = $session.Account; tokens = $session.Tokens }
    }

    $runner = Join-Path $script:JorModuleRoot 'Runner' 'JorShell.Runner.ps1'
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new([System.Environment]::ProcessPath)
    foreach ($argument in @('-NoLogo', '-NoProfile', '-NonInteractive')) { $startInfo.ArgumentList.Add($argument) }
    $startInfo.ArgumentList.Add('-File')
    $startInfo.ArgumentList.Add($runner)
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $startInfo.StandardErrorEncoding = [System.Text.UTF8Encoding]::new($false)
    $startInfo.StandardInputEncoding = [System.Text.UTF8Encoding]::new($false)
    $startInfo.Environment['JORSHELL_CHILD'] = '1'

    $logs = [System.Collections.Generic.List[object]]::new()
    $output = [System.Collections.Generic.List[string]]::new()
    $result = $null
    $errorMessage = $null
    $timedOut = $false
    $cancelled = $false
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    $process = [System.Diagnostics.Process]::Start($startInfo)
    try {
        if ($OnStart) {
            try { & $OnStart $process.Id } catch { Write-Verbose "OnStart-handler faalde: $($_.Exception.Message)" }
        }
        $stderrTask = $process.StandardError.ReadToEndAsync()
        $process.StandardInput.WriteLine((ConvertTo-Json -InputObject $request -Depth 10 -Compress))
        $process.StandardInput.Close()
        $request = $null

        $deadline = [datetime]::UtcNow.AddSeconds($TimeoutSeconds)
        $pending = $process.StandardOutput.ReadLineAsync()
        while ($true) {
            $remaining = [int]($deadline - [datetime]::UtcNow).TotalMilliseconds
            if ($remaining -le 0) {
                $timedOut = $true
                break
            }
            if ($CancellationToken.IsCancellationRequested) {
                $cancelled = $true
                break
            }
            if (-not $pending.Wait([Math]::Min($remaining, 500))) {
                continue
            }
            $line = $pending.Result
            if ($null -eq $line) {
                break
            }
            if ($line -match '^##JOR:(LOG|RESULT|ERROR|SECRET|FILE) (.*)$') {
                $kind = $Matches[1]
                $payload = $null
                try {
                    $payload = $Matches[2] | ConvertFrom-Json -DateKind String
                }
                catch {
                    # A secret never goes into Output, not even when its line is damaged.
                    if ($kind -ne 'SECRET') {
                        $output.Add($line)
                    }
                }
                if ($null -ne $payload) {
                    switch ($kind) {
                        'LOG' {
                            $logs.Add($payload)
                            if ($OnLog) {
                                try { & $OnLog $payload } catch { Write-Verbose "OnLog-handler faalde: $($_.Exception.Message)" }
                            }
                        }
                        'SECRET' {
                            if ($OnSecret) {
                                try { & $OnSecret $payload } catch { Write-Verbose "OnSecret-handler faalde: $($_.Exception.Message)" }
                            }
                        }
                        'FILE' {
                            if ($OnFile) {
                                try { & $OnFile $payload } catch { Write-Verbose "OnFile-handler faalde: $($_.Exception.Message)" }
                            }
                        }
                        'RESULT' { $result = $payload }
                        'ERROR' { $errorMessage = [string](Get-JorMemberValue -InputObject $payload -Name 'message') }
                    }
                }
            }
            elseif ($line.Trim().Length -gt 0) {
                $output.Add($line)
            }
            $pending = $process.StandardOutput.ReadLineAsync()
        }

        if ($cancelled) {
            try { $process.Kill($true) } catch { Write-Verbose "Proces stoppen mislukt: $($_.Exception.Message)" }
            $errorMessage = 'Gestopt.'
        }
        if ($timedOut) {
            try { $process.Kill($true) } catch { Write-Verbose "Proces stoppen mislukt: $($_.Exception.Message)" }
            $errorMessage = "Time-out: de bewerking duurde langer dan $TimeoutSeconds seconden en is gestopt."
        }
        if (-not $process.WaitForExit(10000)) {
            try { $process.Kill($true) } catch { Write-Verbose "Proces stoppen mislukt: $($_.Exception.Message)" }
        }
        $stderr = if ($stderrTask.Wait(2000)) { $stderrTask.Result } else { '' }
        $exitCode = if ($process.HasExited) { $process.ExitCode } else { -1 }
        if (-not $errorMessage -and $exitCode -ne 0) {
            $errorMessage = if ($stderr.Trim()) { $stderr.Trim().Substring(0, [Math]::Min(2000, $stderr.Trim().Length)) } else { "Het proces stopte met code $exitCode." }
        }
    }
    finally {
        $process.Dispose()
    }

    [pscustomobject]@{
        Success    = -not $timedOut -and -not $cancelled -and -not $errorMessage -and $exitCode -eq 0
        Result     = $result
        Error      = $errorMessage
        ExitCode   = $exitCode
        TimedOut   = $timedOut
        Cancelled  = $cancelled
        DurationMs = [int]$stopwatch.ElapsedMilliseconds
        Logs       = $logs.ToArray()
        Output     = $output.ToArray()
    }
}
