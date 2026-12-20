function Start-JorShellServer {
    <#
    .SYNOPSIS
        Starts the JorShell web server on 127.0.0.1 and blocks until it is stopped (Ctrl+C).
    .DESCRIPTION
        The server is only a shell around the JorShell modules: it exposes a local REST API,
        serves the built frontend and enforces the request checks of Test-JorApiRequest.
        It never binds to anything other than 127.0.0.1.
    .PARAMETER Port
        TCP port on 127.0.0.1.
    .PARAMETER Token
        Session token for this server run (see New-JorSessionToken).
    .PARAMETER FrontendPath
        Folder with the built frontend (index.html). When missing, a notice page is served.
    .PARAMETER OpenBrowser
        Open JorShell in its own app window (Open-JorAppWindow) once the server is listening.
        Closing that window stops the server.
    .PARAMETER KeepWindow
        Without OpenBrowser: keep the app window an earlier server opened and stop when it
        closes (JorShell.ps1 restarts the server after an update; the window carries on).
    .PARAMETER Threads
        Number of Pode request threads. Default 4.
    .EXAMPLE
        Start-JorShellServer -Port 8765 -Token (New-JorSessionToken) -FrontendPath .\frontend\dist -OpenBrowser
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [ValidateRange(1024, 65535)]
        [int]
        $Port,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Token,

        [string]
        $FrontendPath,

        [switch]
        $OpenBrowser,

        [switch]
        $KeepWindow,

        [ValidateRange(1, 32)]
        [int]
        $Threads = 4
    )

    $moduleBase = $MyInvocation.MyCommand.Module.ModuleBase
    $serverManifest = Join-Path $moduleBase 'JorShell.Server.psd1'
    $coreManifest = [System.IO.Path]::GetFullPath((Join-Path $moduleBase '..' 'JorShell.Core' 'JorShell.Core.psd1'))
    $config = Get-JorConfig
    $authUrl = 'http://127.0.0.1:{0}/auth?token={1}' -f $Port, $Token
    $hasFrontend = -not [string]::IsNullOrEmpty($FrontendPath) -and (Test-Path -LiteralPath (Join-Path $FrontendPath 'index.html'))
    $openBrowserOnStart = $OpenBrowser.IsPresent
    $windowProfile = Join-Path $config.DataPath 'browser'
    $keptWindow = if ($KeepWindow -and -not $OpenBrowser) { Get-JorAppWindow -ProfilePath $windowProfile }

    if (-not $PSCmdlet.ShouldProcess("http://127.0.0.1:$Port", 'JorShell-server starten')) {
        return
    }

    # Never carry sign-ins over from an earlier server in this PowerShell process, and finish
    # runs that an earlier server left behind when it was stopped.
    Disconnect-JorTenantSession -All
    $null = @(Repair-JorInterruptedRun -IncludeCurrentProcess)
    # Remove run history older than the retention of config/jorshell.json; never blocks the start.
    try {
        $cleaned = @(Clear-JorRunHistory -Confirm:$false)
        if ($cleaned.Count -gt 0) {
            Write-JorLog -Message "Opgeruimd bij het starten: $($cleaned.Count) oude run(s), snapshot(s) en logbestand(en)."
        }
    }
    catch {
        Write-JorLog -Level Warn -Message "Opruimen van oude runs is mislukt: $($_.Exception.Message)"
    }
    $podeConfig = Join-Path $moduleBase 'pode.server.psd1'
    try {
        Start-PodeServer -Name 'JorShell' -Threads $Threads -RootPath $config.RootPath -ConfigFile $podeConfig -ScriptBlock {
            Add-PodeEndpoint -Address 127.0.0.1 -Port $Port -Protocol Http -Name 'JorShell'
            # New-PodeLoggingMethod -Terminal is deprecated in newer Pode 2.14 releases.
            $terminalLog = if (Get-Command -Name New-PodeLogTerminalMethod -ErrorAction SilentlyContinue) { New-PodeLogTerminalMethod } else { New-PodeLoggingMethod -Terminal }
            $terminalLog | Enable-PodeErrorLogging

            # Route script blocks run in Pode's own runspaces: load the JorShell modules there.
            Import-PodeModule -Path $coreManifest
            Import-PodeModule -Path $serverManifest

            $null = Set-PodeState -Name 'JorToken' -Value $Token
            $null = Set-PodeState -Name 'JorAllowedHosts' -Value @("127.0.0.1:$Port", "localhost:$Port")
            $null = Set-PodeState -Name 'JorStartedAt' -Value ([datetime]::UtcNow.ToString('o'))

            # Security headers on every response, static files included.
            Set-PodeSecurityContentTypeOptions
            Set-PodeSecurityFrameOptions -Type Deny
            Set-PodeSecurityReferrerPolicy -Type No-Referrer
            Set-PodeSecurityContentSecurityPolicy -Default 'self' -Image 'self', 'data:' -Style 'self', 'unsafe-inline' -Connect 'self' -Object 'none' -BaseUri 'self' -FormAction 'self' -FrameAncestor 'none'

            Add-PodeMiddleware -Name 'JorGuard' -ScriptBlock {
                $cookie = Get-PodeCookie -Name 'jorshell_session'
                $check = Test-JorApiRequest `
                    -Method $WebEvent.Method.ToUpperInvariant() `
                    -Path $WebEvent.Path `
                    -HostHeader (Get-PodeHeader -Name 'Host') `
                    -SessionCookie $(if ($cookie) { [string]$cookie.Value } else { '' }) `
                    -TokenHeader (Get-PodeHeader -Name 'X-JorShell-Token') `
                    -RequestedWith (Get-PodeHeader -Name 'X-Requested-With') `
                    -ExpectedToken (Get-PodeState -Name 'JorToken') `
                    -AllowedHosts (Get-PodeState -Name 'JorAllowedHosts')

                if (-not $check.Allowed) {
                    Write-PodeJsonResponse -StatusCode $check.StatusCode -Value @{ error = $check.Reason }
                    return $false
                }
                if ($WebEvent.Path.StartsWith('/api', [System.StringComparison]::OrdinalIgnoreCase)) {
                    Add-PodeHeader -Name 'Cache-Control' -Value 'no-store'
                    # Each Pode runspace has its own module instance: point its log at today's app log.
                    Register-JorLogHandler -Name 'AppLog' -Path (Join-Path (Get-JorConfig).LogPath ('jorshell-{0}.jsonl' -f (Get-Date -Format 'yyyy-MM-dd')))
                }
                return $true
            }

            # One-time sign-in link: exchanges the token for an HttpOnly, SameSite=Strict cookie.
            Add-PodeRoute -Method Get -Path '/auth' -ScriptBlock {
                $expected = Get-PodeState -Name 'JorToken'
                if (Test-JorSessionToken -Expected $expected -Actual ([string]$WebEvent.Query['token'])) {
                    Add-PodeHeader -Name 'Set-Cookie' -Value "jorshell_session=$expected; Path=/; HttpOnly; SameSite=Strict"
                    Move-PodeResponseUrl -Url '/'
                }
                else {
                    $html = '<!doctype html><html lang="nl"><meta charset="utf-8"><title>JorShell</title>' +
                    '<body style="background:#101216;color:#F1F5F9;font-family:Segoe UI,system-ui,sans-serif;padding:48px">' +
                    '<h1 style="color:#60A5FA">Ongeldige of verlopen aanmeldlink</h1>' +
                    '<p>Start JorShell opnieuw met <code>.\Start-JorShell.ps1</code>; de browser opent dan met een nieuwe link.</p></body></html>'
                    Write-PodeTextResponse -StatusCode 403 -ContentType 'text/html; charset=utf-8' -Value $html
                }
            }

            Add-PodeRoute -Method Get -Path '/api/health' -ScriptBlock {
                Write-PodeJsonResponse -Value @{
                    status    = 'ok'
                    version   = (Get-JorConfig).Version
                    startedAt = Get-PodeState -Name 'JorStartedAt'
                }
            }

            Add-PodeRoute -Method Get -Path '/api/session' -ScriptBlock {
                $identity = Get-JorIdentity
                $config = Get-JorConfig
                Write-PodeJsonResponse -Value @{
                    user     = $identity.User
                    computer = $identity.Computer
                    version  = $config.Version
                    phase    = 4
                    # Feature flags (docs/adr/0003-feature-flags.md): name -> on or off.
                    features = $config.Features
                    # Release channel of the updater; null for a repository checkout (no updates).
                    updateChannel = if ($config.Release) { $config.Updates.Channel } else { $null }
                }
            }

            # Tenant profiles and connection tests. Handlers live in Invoke-JorApiHandler.
            Add-PodeRoute -Method Get -Path '/api/tenants' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name TenantList
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Post -Path '/api/tenants' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name TenantCreate -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Put -Path '/api/tenants/:id' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name TenantUpdate -Id $WebEvent.Parameters['id'] -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Delete -Path '/api/tenants/:id' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name TenantRemove -Id $WebEvent.Parameters['id'] -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Post -Path '/api/tenants/:id/test' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name TenantTest -Id $WebEvent.Parameters['id'] -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            # Add a tenant by signing in first: returns its details (waits for the browser) / cancel.
            Add-PodeRoute -Method Post -Path '/api/tenant-discovery' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name TenantDiscover -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Delete -Path '/api/tenant-discovery' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name TenantDiscoverCancel
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            # Sign in with your own account (waits for the browser) and sign out / cancel.
            Add-PodeRoute -Method Post -Path '/api/tenants/:id/session' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name TenantSignIn -Id $WebEvent.Parameters['id'] -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Delete -Path '/api/tenants/:id/session' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name TenantSignOut -Id $WebEvent.Parameters['id']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/connection' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name TenantConnection -Id $WebEvent.Parameters['id']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            # User and group pickers: live search in the tenant with its read access (not audited).
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/directory' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name DirectorySearch -Id $WebEvent.Parameters['id'] -Query $WebEvent.Query
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 6
            }
            Add-PodeRoute -Method Get -Path '/api/certificates' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name CertificateList
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }

            # Actions and runs. A run executes in a Pode task, in its own pwsh process.
            Set-PodeTaskConcurrency -Maximum 6
            Add-PodeTask -Name 'JorRun' -ScriptBlock {
                param($RunId)
                Register-JorLogHandler -Name 'AppLog' -Path (Join-Path (Get-JorConfig).LogPath ('jorshell-{0}.jsonl' -f (Get-Date -Format 'yyyy-MM-dd')))
                Invoke-JorRunWorker -RunId $RunId
            }
            # Audit log viewer: filters in the query string, newest first.
            Add-PodeRoute -Method Get -Path '/api/audit' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name AuditList -Query $WebEvent.Query
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/actions' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name ActionList
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/runs/running' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name RunningList
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/runs' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name RunList -Id $WebEvent.Parameters['id']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Post -Path '/api/tenants/:id/runs' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name RunStart -Id $WebEvent.Parameters['id'] -Body $WebEvent.Data
                $result = Start-JorRunTask -Result $result
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/runs/:runId' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name RunGet -Id $WebEvent.Parameters['id'] -RunId $WebEvent.Parameters['runId']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/runs/:runId/result' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name RunResult -Id $WebEvent.Parameters['id'] -RunId $WebEvent.Parameters['runId']
                if ($result.PSObject.Properties['RawJson']) {
                    Write-PodeTextResponse -ContentType 'application/json; charset=utf-8' -Value $result.RawJson
                }
                else {
                    Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
                }
            }
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/runs/:runId/export' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name RunExport -Id $WebEvent.Parameters['id'] -RunId $WebEvent.Parameters['runId'] -Format ([string]$WebEvent.Query['format'])
                if ($result.PSObject.Properties['File']) {
                    Set-PodeHeader -Name 'Content-Disposition' -Value ('attachment; filename="{0}"' -f $result.File.FileName)
                    Write-PodeTextResponse -Bytes $result.File.Bytes -ContentType $result.File.ContentType
                }
                else {
                    Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
                }
            }
            # Tenant assessment: stored assessments and their reports.
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/assessments' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name AssessmentList -Id $WebEvent.Parameters['id']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/assessments/:assessmentId' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name AssessmentGet -Id $WebEvent.Parameters['id'] -AssessmentId $WebEvent.Parameters['assessmentId']
                if ($result.PSObject.Properties['RawJson']) {
                    Write-PodeTextResponse -ContentType 'application/json; charset=utf-8' -Value $result.RawJson
                }
                else {
                    Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
                }
            }
            # Removing an assessment by hand (Remove-JorAssessment: audited; the newest complete one stays).
            Add-PodeRoute -Method Delete -Path '/api/tenants/:id/assessments/:assessmentId' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name AssessmentRemove -Id $WebEvent.Parameters['id'] -AssessmentId $WebEvent.Parameters['assessmentId']
                if ($result.StatusCode -eq 204) { Set-PodeResponseStatus -Code 204 -NoErrorPage }
                else { Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12 }
            }
            # Assessment exceptions per tenant (validated and audited in Set/Remove-JorAssessmentException).
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/assessment-exceptions' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name AssessmentExceptionList -Id $WebEvent.Parameters['id']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Put -Path '/api/tenants/:id/assessment-exceptions/:checkId' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name AssessmentExceptionSave -Id $WebEvent.Parameters['id'] -CheckId $WebEvent.Parameters['checkId'] -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Delete -Path '/api/tenants/:id/assessment-exceptions/:checkId' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name AssessmentExceptionRemove -Id $WebEvent.Parameters['id'] -CheckId $WebEvent.Parameters['checkId']
                if ($result.StatusCode -eq 204) { Set-PodeResponseStatus -Code 204 -NoErrorPage }
                else { Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12 }
            }
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/assessments/:assessmentId/report' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name AssessmentReport -Id $WebEvent.Parameters['id'] -AssessmentId $WebEvent.Parameters['assessmentId'] -Format ([string]$WebEvent.Query['format'])
                if ($result.PSObject.Properties['File']) {
                    Set-PodeHeader -Name 'Content-Disposition' -Value ('attachment; filename="{0}"' -f $result.File.FileName)
                    Write-PodeTextResponse -Bytes $result.File.Bytes -ContentType $result.File.ContentType
                }
                else {
                    Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
                }
            }
            # Workflows: job profiles, values a run shows once, files of a run.
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/roletemplates' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name RoleTemplateList -Id $WebEvent.Parameters['id']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Put -Path '/api/tenants/:id/roletemplates' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name RoleTemplateSave -Id $WebEvent.Parameters['id'] -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            # On- and offboarding dossiers (local data, no tenant changes; audited as jorshell.dossier.*).
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/dossiers' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name DossierList -Id $WebEvent.Parameters['id']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Post -Path '/api/tenants/:id/dossiers' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name DossierCreate -Id $WebEvent.Parameters['id'] -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Patch -Path '/api/tenants/:id/dossiers/:dossierId' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name DossierUpdate -Id $WebEvent.Parameters['id'] -DossierId $WebEvent.Parameters['dossierId'] -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Delete -Path '/api/tenants/:id/dossiers/:dossierId' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name DossierRemove -Id $WebEvent.Parameters['id'] -DossierId $WebEvent.Parameters['dossierId']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            # User 360: one user with sign-ins and diagnosis (read only, audited as jorshell.users.view).
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/expiring' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name ExpiringList -Id $WebEvent.Parameters['id']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/users/:user/overview' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name UserOverview -Id $WebEvent.Parameters['id'] -UserId ([string]$WebEvent.Parameters['user']) -Query $WebEvent.Query
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            # Package library (shared by all tenants); removal is audited under the active tenant.
            Add-PodeRoute -Method Get -Path '/api/update' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name UpdateStatus -Query $WebEvent.Query
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 6
            }
            Add-PodeRoute -Method Post -Path '/api/update' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name UpdateInstall
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 6
            }
            Add-PodeRoute -Method Put -Path '/api/update/channel' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name UpdateChannel -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 6
            }
            Add-PodeRoute -Method Post -Path '/api/restart' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name Restart
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 6
                if ($result.StatusCode -eq 202) {
                    # Start-JorShell.ps1 sees restart.flag and exits with 75; JorShell.ps1 starts the new version.
                    Close-PodeServer
                }
            }
            Add-PodeRoute -Method Get -Path '/api/packages' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name PackageList
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Post -Path '/api/packages/pick' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name PackagePick
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Post -Path '/api/packages/inspect' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name PackageInspect -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Delete -Path '/api/tenants/:id/packages/:packageId' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name PackageRemove -Id $WebEvent.Parameters['id'] -PackageId ([string]$WebEvent.Parameters['packageId'])
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Post -Path '/api/tenants/:id/runs/:runId/secrets' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name RunSecret -Id $WebEvent.Parameters['id'] -RunId $WebEvent.Parameters['runId']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/runs/:runId/files/:name' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name RunFile -Id $WebEvent.Parameters['id'] -RunId $WebEvent.Parameters['runId'] -FileName ([string]$WebEvent.Parameters['name'])
                if ($result.PSObject.Properties['File']) {
                    Set-PodeHeader -Name 'Content-Disposition' -Value ('attachment; filename="{0}"' -f $result.File.FileName)
                    Write-PodeTextResponse -Bytes $result.File.Bytes -ContentType $result.File.ContentType
                }
                else {
                    Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
                }
            }
            Add-PodeRoute -Method Post -Path '/api/tenants/:id/runs/:runId/cancel' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name RunCancel -Id $WebEvent.Parameters['id'] -RunId $WebEvent.Parameters['runId']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            # Live log of a run (Server-Sent Events): the log so far, then new lines as they arrive,
            # then 'end'. Every event carries its line number (seq), so the browser drops doubles.
            $runEvents = {
                # The same stream for the runs of a tenant and the tool runs of this computer ('_local').
                if ($WebEvent.Path.StartsWith('/api/tools/')) {
                    if (-not (Test-JorFeature -Name toolbox)) {
                        Write-PodeJsonResponse -StatusCode 404 -Value @{ error = 'De Toolbox staat uit.'; code = 'feature-off' }
                        return
                    }
                    $tenant = '_local'
                }
                else {
                    $tenant = ([string]$WebEvent.Parameters['id']).ToLowerInvariant()
                }
                $runId = [string]$WebEvent.Parameters['runId']
                if (($tenant -cne '_local' -and $tenant -notmatch '^[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])$') -or $runId -notmatch '^\d{8}-\d{6}-[0-9a-f]{6}$') {
                    Write-PodeJsonResponse -StatusCode 400 -Value @{ error = 'Ongeldige run.' }
                    return
                }
                $snapshot = Get-JorRunStreamSnapshot -Tenant $tenant -RunId $runId
                if (-not $snapshot.Found) {
                    Write-PodeJsonResponse -StatusCode 404 -Value @{ error = 'Deze run bestaat niet (meer).' }
                    return
                }
                # An active run keeps the connection open for the run task; a finished one only needs its log.
                ConvertTo-PodeSseConnection -Name 'JorRun' -Group $runId -Scope $(if ($snapshot.Active) { 'Global' } else { 'Local' })
                if ($snapshot.Active) {
                    $snapshot = Get-JorRunStreamSnapshot -Tenant $tenant -RunId $runId
                }
                foreach ($runEvent in $snapshot.Events) {
                    Send-PodeSseEvent -FromEvent -EventType 'log' -Id ([string]$runEvent.seq) -Data (ConvertTo-Json -InputObject $runEvent -Compress)
                }
                if ($snapshot.Final) {
                    Send-PodeSseEvent -FromEvent -EventType 'end' -Data (ConvertTo-Json -InputObject $snapshot.Final -Compress)
                }
            }
            Add-PodeRoute -Method Get -Path '/api/tenants/:id/runs/:runId/events' -ScriptBlock $runEvents

            # Toolbox (feature flag toolbox; docs/adr/0004-manifest-v2.md): tools and their runs on this computer.
            Add-PodeRoute -Method Get -Path '/api/tools' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name ToolList
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/tools/runs' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name ToolRunList
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Post -Path '/api/tools/runs' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name ToolRunStart -Body $WebEvent.Data
                $result = Start-JorRunTask -Result $result
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/tools/runs/:runId' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name ToolRunGet -RunId $WebEvent.Parameters['runId']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/tools/runs/:runId/result' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name ToolRunResult -RunId $WebEvent.Parameters['runId']
                if ($result.PSObject.Properties['RawJson']) {
                    Write-PodeTextResponse -ContentType 'application/json; charset=utf-8' -Value $result.RawJson
                }
                else {
                    Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
                }
            }
            Add-PodeRoute -Method Get -Path '/api/tools/runs/:runId/export' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name ToolRunExport -RunId $WebEvent.Parameters['runId'] -Format ([string]$WebEvent.Query['format'])
                if ($result.PSObject.Properties['File']) {
                    Set-PodeHeader -Name 'Content-Disposition' -Value ('attachment; filename="{0}"' -f $result.File.FileName)
                    Write-PodeTextResponse -Bytes $result.File.Bytes -ContentType $result.File.ContentType
                }
                else {
                    Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
                }
            }
            Add-PodeRoute -Method Post -Path '/api/tools/runs/:runId/cancel' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name ToolRunCancel -RunId $WebEvent.Parameters['runId']
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/tools/runs/:runId/events' -ScriptBlock $runEvents

            # Dossiers (feature flag cases): one case per ticket.
            Add-PodeRoute -Method Get -Path '/api/cases' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name CaseList -Query $WebEvent.Query
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Post -Path '/api/cases' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name CaseCreate -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Get -Path '/api/cases/:caseId' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name CaseGet -CaseId ([string]$WebEvent.Parameters['caseId'])
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Patch -Path '/api/cases/:caseId' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name CaseUpdate -CaseId ([string]$WebEvent.Parameters['caseId']) -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Post -Path '/api/cases/:caseId/notes' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name CaseNote -CaseId ([string]$WebEvent.Parameters['caseId']) -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }
            Add-PodeRoute -Method Post -Path '/api/cases/:caseId/links' -ScriptBlock {
                $result = Invoke-JorApiHandler -Name CaseLink -CaseId ([string]$WebEvent.Parameters['caseId']) -Body $WebEvent.Data
                Write-PodeJsonResponse -StatusCode $result.StatusCode -Value $result.Body -Depth 12
            }

            if ($hasFrontend) {
                Add-PodeStaticRoute -Path '/' -Source $FrontendPath -Defaults @('index.html')
            }
            else {
                Add-PodeRoute -Method Get -Path '/' -ScriptBlock {
                    $html = '<!doctype html><html lang="nl"><meta charset="utf-8"><title>JorShell</title>' +
                    '<body style="background:#101216;color:#F1F5F9;font-family:Segoe UI,system-ui,sans-serif;padding:48px">' +
                    '<h1 style="color:#60A5FA">Frontend is nog niet gebouwd</h1>' +
                    '<p>Start JorShell met <code>.\Start-JorShell.ps1 -Build</code> (Node.js vereist).</p></body></html>'
                    Write-PodeTextResponse -ContentType 'text/html; charset=utf-8' -Value $html
                }
            }

            # The app window is JorShell for the user, who has no console to stop it in: closing
            # the window stops the server.
            $null = Set-PodeState -Name 'JorWindow' -Value @{ Process = $keptWindow; Seen = $false; Missing = 0 }
            if ($openBrowserOnStart) {
                # Not a Start event: Pode raises that before it listens. Timers run once it does.
                Add-PodeTimer -Name 'JorOpenWindow' -Interval 1 -Limit 1 -OnStart -ArgumentList $authUrl, $windowProfile -ScriptBlock {
                    param($Url, $ProfilePath)
                    $process = Open-JorAppWindow -Url $Url -ProfilePath $ProfilePath
                    (Get-PodeState -Name 'JorWindow').Process = $process
                    # The loading screen of JorShell.ps1 closes once this window shows.
                    if ($env:JORSHELL_STARTUP_STATUS) {
                        Set-Content -LiteralPath $env:JORSHELL_STARTUP_STATUS -Value ("ready $(if ($process) { $process.Id })".Trim()) -Encoding utf8 -ErrorAction SilentlyContinue
                    }
                }
            }
            Add-PodeTimer -Name 'JorWindowWatch' -Interval 2 -ScriptBlock {
                $window = Get-PodeState -Name 'JorWindow'
                if (-not $window.Process) {
                    return
                }
                $window.Process.Refresh()
                if ($window.Process.HasExited) {
                    Close-PodeServer
                    return
                }
                if ($window.Process.MainWindowHandle -ne [IntPtr]::Zero) {
                    $window.Seen = $true
                    $window.Missing = 0
                    return
                }
                # A browser can outlive its last window (background mode); count only after a window was seen.
                if ($window.Seen) {
                    $window.Missing++
                    if ($window.Missing -ge 2) {
                        Close-PodeServer
                    }
                }
            }
        }
    }
    finally {
        # Runs still busy stop with the server; their records are finished as interrupted.
        Close-JorActiveRun
        # Sign-ins live in the memory of this PowerShell process, which can outlive the server
        # (Ctrl+C, then start again in the same window): stopping JorShell always signs out.
        Disconnect-JorTenantSession -All
    }
}
