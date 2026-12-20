[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# API contracts of every route of the server, on the real server with fixture data. Recorded is the
# shape of each response (field names and JSON types), not the values: tests/contracts/api.json.
# A deliberate change to the API is recorded with:
#   $env:JORSHELL_UPDATE_CONTRACTS = '1'; Invoke-Pester tests/JorShell.Contract.Tests.ps1; Remove-Item Env:\JORSHELL_UPDATE_CONTRACTS
# and shows in the diff of api.json. Routes that would open a window (a file dialog) are recorded
# from their handler.

BeforeDiscovery {
    $serverFile = Join-Path (Split-Path -Parent $PSScriptRoot) 'src' 'JorShell.Server' 'Public' 'Start-JorShellServer.ps1'
    $routes = @([regex]::Matches((Get-Content -LiteralPath $serverFile -Raw), "Add-PodeRoute -Method (\w+) -Path '([^']+)'") |
            ForEach-Object { '{0} {1}' -f $_.Groups[1].Value.ToUpperInvariant(), $_.Groups[2].Value } | Sort-Object -Unique)
}

Describe 'API contracts' -Tag 'Integration' {
    BeforeAll {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
        Import-Module (Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force
        . (Join-Path $PSScriptRoot 'support' 'JorTestServer.ps1')
        . (Join-Path $PSScriptRoot 'support' 'JorContract.ps1')

        $contractFile = Join-Path $PSScriptRoot 'contracts' 'api.json'
        $serverFile = Join-Path $repoRoot 'src' 'JorShell.Server' 'Public' 'Start-JorShellServer.ps1'
        $routeList = @([regex]::Matches((Get-Content -LiteralPath $serverFile -Raw), "Add-PodeRoute -Method (\w+) -Path '([^']+)'") |
                ForEach-Object { '{0} {1}' -f $_.Groups[1].Value.ToUpperInvariant(), $_.Groups[2].Value } | Sort-Object -Unique)
        $frontend = Join-Path $repoRoot 'frontend' 'dist'
        $environment = Initialize-JorTestEnvironment -Path $TestDrive -Seed -Features @{ toolbox = $true; cases = $true }
        $server = Open-JorTestServer -Environment $environment -PreferredPort 18865 -FrontendPath $(if (Test-Path -LiteralPath (Join-Path $frontend 'index.html')) { $frontend })
        $token = $server.Token
        $baseUrl = $server.BaseUrl
        $tenant = 'contoso-test'

        # Route -> "<status> <scenario>" -> request/response shape; every response body, to search for secrets.
        $actual = [ordered]@{}
        $bodies = [System.Collections.Generic.List[string]]::new()

        function Add-Contract([string]$Route, [string]$Scenario, $Response, $Body, [switch]$MayHoldSecret) {
            $entry = [ordered]@{}
            if ($null -ne $Body) { $entry.request = ConvertFrom-JorJsonShape ($Body | ConvertTo-Json -Depth 10 -Compress) }
            $type = ([string]$Response.ContentType -split ';')[0].Trim()
            if ($type -eq 'application/json') {
                $entry.response = ConvertFrom-JorJsonShape $Response.Raw
            }
            else {
                $entry.contentType = $type
                $disposition = [string]$Response.Headers['Content-Disposition']
                if ($disposition) { $entry.disposition = $disposition -replace '"[^"]*(\.[a-z0-9]+)"', '"*$1"' }
            }
            if (-not $MayHoldSecret -and $Response.Raw) { $bodies.Add([string]$Response.Raw) }
            if (-not $actual.Contains($Route)) { $actual[$Route] = [ordered]@{} }
            $actual[$Route]["$($Response.Status) $Scenario"] = $entry
        }
        function Invoke-Contract([string]$Route, [string]$Scenario, [string]$Method, [string]$Path, $Body, [switch]$MayHoldSecret) {
            $response = Invoke-Api $Method $Path $Body
            Add-Contract -Route $Route -Scenario $Scenario -Response $response -Body $Body -MayHoldSecret:$MayHoldSecret
            $response
        }
        function Wait-Run([string]$RunId, [string]$Base = "/api/tenants/$tenant/runs") {
            $stream = Read-Sse "$Base/$RunId/events"
            $bodies.Add($stream)
            $stream
        }
        function Add-SseContract([string]$Scenario, [string]$Stream, [string]$Route = 'GET /api/tenants/:id/runs/:runId/events') {
            $route = $Route
            if (-not $actual.Contains($route)) { $actual[$route] = [ordered]@{} }
            # pode.open and pode.close belong to Pode, not to the JorShell API, and pode.close only
            # comes when the run was still busy when the stream opened: timing, so left out.
            $events = ConvertFrom-JorSseShape $Stream
            foreach ($name in @($events.Keys | Where-Object { $_ -like 'pode.*' })) { $events.Remove($name) }
            $actual[$route]["200 $Scenario"] = [ordered]@{ contentType = 'text/event-stream'; events = $events }
        }

        # --- Sign-in link, health, session, the page --------------------------------------------
        $handler = [System.Net.Http.HttpClientHandler]::new()
        $handler.AllowAutoRedirect = $false
        $client = [System.Net.Http.HttpClient]::new($handler)
        try {
            $response = $client.GetAsync("$baseUrl/auth?token=$token").GetAwaiter().GetResult()
            $actual['GET /auth'] = [ordered]@{
                "$([int]$response.StatusCode) geldige link" = [ordered]@{ location = $response.Headers.Location.OriginalString; cookie = (($response.Headers.GetValues('Set-Cookie') -join '; ') -replace 'jorshell_session=[^;]+', 'jorshell_session=*') }
            }
        }
        finally {
            $client.Dispose()
        }
        Add-Contract 'GET /auth' 'ongeldige link' (Invoke-Api GET '/auth?token=fout')
        $null = Invoke-Contract 'GET /api/health' 'ok' GET '/api/health'
        $null = Invoke-Contract 'GET /api/session' 'ok' GET '/api/session'
        $null = Invoke-Contract 'GET /' 'pagina' GET '/'

        # --- Tenants ----------------------------------------------------------------------------
        $null = Invoke-Contract 'GET /api/tenants' 'lijst' GET '/api/tenants'
        $northwind = Get-JorTestTenantBody -Id 'northwind-test' -DisplayName 'Northwind (test)' -TenantId '44444444-2222-3333-4444-555555555555' -Domain 'northwind.example'
        $null = Invoke-Contract 'POST /api/tenants' 'toegevoegd' POST '/api/tenants' $northwind
        $null = Invoke-Contract 'POST /api/tenants' 'ongeldig' POST '/api/tenants' @{ id = 'X'; displayName = 'Bad'; tenantId = 'nope'; primaryDomain = 'x'; accentColor = 'red' }
        $null = Invoke-Contract 'POST /api/tenants' 'bestaat al' POST '/api/tenants' $northwind
        $changed = $northwind.Clone()
        $changed.accentColor = '#22C55E'
        $null = Invoke-Contract 'PUT /api/tenants/:id' 'gewijzigd' PUT '/api/tenants/northwind-test' $changed
        $null = Invoke-Contract 'PUT /api/tenants/:id' 'onbekend' PUT '/api/tenants/onbekend' $changed
        $null = Invoke-Contract 'POST /api/tenants/:id/test' 'eerst aanmelden' POST "/api/tenants/$tenant/test" @{}
        $appTenant = Get-JorTestTenantBody -Id 'contoso-app' -DisplayName 'Contoso (apps)' -TenantId '22222222-2222-3333-4444-555555555555'
        $appTenant.authMode = 'app'
        $appTenant.apps = @{ reader = @{ appId = '22222222-0000-0000-0000-000000000001'; certThumbprint = ('C' * 40) } }
        $null = Invoke-Api POST '/api/tenants' $appTenant
        $null = Invoke-Contract 'POST /api/tenants/:id/test' 'app-registratie' POST '/api/tenants/contoso-app/test' @{ role = 'reader' }
        $null = Invoke-Contract 'POST /api/tenant-discovery' 'ongeldig domein' POST '/api/tenant-discovery' @{ domain = 'geen domein' }
        $null = Invoke-Contract 'DELETE /api/tenant-discovery' 'geannuleerd' DELETE '/api/tenant-discovery'
        $null = Invoke-Contract 'POST /api/tenants/:id/session' 'ongeldige diensten' POST "/api/tenants/$tenant/session" @{ services = @('graph', 'sharepoint') }
        $null = Invoke-Contract 'DELETE /api/tenants/:id/session' 'afgemeld' DELETE "/api/tenants/$tenant/session"
        $null = Invoke-Contract 'GET /api/tenants/:id/connection' 'status' GET "/api/tenants/$tenant/connection"
        $null = Invoke-Contract 'GET /api/tenants/:id/directory' 'eerst aanmelden' GET "/api/tenants/$tenant/directory?kind=user&q=jan"
        $null = Invoke-Contract 'GET /api/tenants/:id/directory' 'ongeldige vraag' GET "/api/tenants/$tenant/directory?kind=device&q=jan"
        $null = Invoke-Contract 'GET /api/certificates' 'lijst' GET '/api/certificates'
        $null = Invoke-Contract 'GET /api/tenants/:id/expiring' 'eerst aanmelden' GET "/api/tenants/$tenant/expiring"
        $user = [uri]::EscapeDataString('anna@contoso.example')
        $null = Invoke-Contract 'GET /api/tenants/:id/users/:user/overview' 'eerst aanmelden' GET "/api/tenants/$tenant/users/$user/overview"

        # --- Toolbox (feature flag toolbox on in this environment) -------------------------------
        $null = Invoke-Contract 'GET /api/tools' 'lijst' GET '/api/tools'
        $null = Invoke-Contract 'POST /api/tools/runs' 'ongeldig doel' POST '/api/tools/runs' @{ action = 'tool.demo.reach'; parameters = @{ Target = 'contoso.nl; calc' } }
        $null = Invoke-Contract 'POST /api/tools/runs' 'actie van een tenant' POST '/api/tools/runs' @{ action = 'test.demo.rows' }
        $toolStart = Invoke-Contract 'POST /api/tools/runs' 'tool' POST '/api/tools/runs' @{ action = 'tool.demo.reach'; parameters = @{ Target = 'Mail.Contoso.nl' } }
        $toolRunId = $toolStart.Json.run.runId
        Add-SseContract 'tool' (Wait-Run $toolRunId '/api/tools/runs') 'GET /api/tools/runs/:runId/events'
        $null = Invoke-Contract 'GET /api/tools/runs/:runId' 'klaar' GET "/api/tools/runs/$toolRunId"
        $null = Invoke-Contract 'GET /api/tools/runs/:runId/result' 'checks' GET "/api/tools/runs/$toolRunId/result"
        $null = Invoke-Contract 'GET /api/tools/runs/:runId/export' 'csv' GET "/api/tools/runs/$toolRunId/export?format=csv"
        $null = Invoke-Contract 'POST /api/tools/runs/:runId/cancel' 'al klaar' POST "/api/tools/runs/$toolRunId/cancel"
        $null = Invoke-Contract 'GET /api/tools/runs' 'lijst' GET '/api/tools/runs'
        $null = Invoke-Contract 'POST /api/tenants/:id/runs' 'tool bij een tenant' POST "/api/tenants/$tenant/runs" @{ action = 'tool.demo.reach'; parameters = @{ Target = 'contoso.nl' } }
        $null = Invoke-Contract 'GET /api/tenants/:id/runs' 'pseudo-tenant' GET '/api/tenants/_local/runs'

        # --- Dossiers (feature flag cases on in this environment) --------------------------------
        $caseStart = Invoke-Contract 'POST /api/cases' 'aangemaakt' POST '/api/cases' @{ title = 'Outlook start niet'; ticket = 'INC-12345'; tenant = $tenant; user = 'anna@contoso.example'; device = 'LAPTOP-01' }
        $caseId = $caseStart.Json.case.id
        $null = Invoke-Contract 'POST /api/cases' 'ongeldig' POST '/api/cases' @{ title = '' }
        $null = Invoke-Contract 'GET /api/cases' 'lijst' GET '/api/cases?status=open'
        $null = Invoke-Contract 'GET /api/cases/:caseId' 'een' GET "/api/cases/$caseId"
        $null = Invoke-Contract 'GET /api/cases/:caseId' 'onbekend' GET '/api/cases/20990101-000000-abcdef'
        $null = Invoke-Contract 'PATCH /api/cases/:caseId' 'gesloten' PATCH "/api/cases/$caseId" @{ status = 'closed' }
        $null = Invoke-Contract 'PATCH /api/cases/:caseId' 'ongeldige status' PATCH "/api/cases/$caseId" @{ status = 'weg' }
        $null = Invoke-Contract 'POST /api/cases/:caseId/notes' 'toegevoegd' POST "/api/cases/$caseId/notes" @{ text = 'Gebruiker gebeld.' }
        $null = Invoke-Contract 'POST /api/cases/:caseId/links' 'tool-run' POST "/api/cases/$caseId/links" @{ kind = 'toolRun'; id = $toolRunId }
        $null = Invoke-Contract 'POST /api/cases/:caseId/links' 'onbekend item' POST "/api/cases/$caseId/links" @{ kind = 'run'; tenant = $tenant; id = '20990101-000000-abcdef' }

        # --- Actions and runs -------------------------------------------------------------------
        $null = Invoke-Contract 'GET /api/actions' 'lijst' GET '/api/actions'
        $null = Invoke-Contract 'POST /api/tenants/:id/runs' 'ongeldige parameter' POST "/api/tenants/$tenant/runs" @{ action = 'test.demo.rows'; parameters = @{ Count = 'veel' } }
        $null = Invoke-Contract 'POST /api/tenants/:id/runs' 'eerst aanmelden' POST "/api/tenants/$tenant/runs" @{ action = 'test.demo.graph' }
        $start = Invoke-Contract 'POST /api/tenants/:id/runs' 'leesactie' POST "/api/tenants/$tenant/runs" @{ action = 'test.demo.rows'; parameters = @{ Count = 3; SleepSeconds = 2 } }
        $runId = $start.Json.run.runId
        $null = Invoke-Contract 'GET /api/runs/running' 'bezig' GET '/api/runs/running'
        Add-SseContract 'leesactie' (Wait-Run $runId)
        $null = Invoke-Contract 'GET /api/tenants/:id/runs/:runId' 'klaar' GET "/api/tenants/$tenant/runs/$runId"
        $null = Invoke-Contract 'GET /api/tenants/:id/runs/:runId' 'ongeldig' GET "/api/tenants/$tenant/runs/geen-run"
        $null = Invoke-Contract 'GET /api/tenants/:id/runs/:runId/result' 'tabel' GET "/api/tenants/$tenant/runs/$runId/result"
        $null = Invoke-Contract 'GET /api/tenants/:id/runs/:runId/export' 'csv' GET "/api/tenants/$tenant/runs/$runId/export?format=csv"
        $null = Invoke-Contract 'GET /api/tenants/:id/runs/:runId/export' 'xlsx' GET "/api/tenants/$tenant/runs/$runId/export?format=xlsx"
        $null = Invoke-Contract 'GET /api/tenants/:id/runs/:runId/export' 'json' GET "/api/tenants/$tenant/runs/$runId/export?format=json"
        $null = Invoke-Contract 'GET /api/tenants/:id/runs/:runId/export' 'onbekend formaat' GET "/api/tenants/$tenant/runs/$runId/export?format=pdf"
        $null = Invoke-Contract 'POST /api/tenants/:id/runs/:runId/cancel' 'al klaar' POST "/api/tenants/$tenant/runs/$runId/cancel"
        $null = Invoke-Contract 'GET /api/tenants/:id/runs' 'lijst' GET "/api/tenants/$tenant/runs"
        $events = Invoke-Api GET "/api/tenants/$tenant/runs/20991231-235959-abcdef/events"
        Add-Contract 'GET /api/tenants/:id/runs/:runId/events' 'onbekende run' $events

        $long = Invoke-Api POST "/api/tenants/$tenant/runs" @{ action = 'test.demo.rows'; parameters = @{ SleepSeconds = 40 } }
        Start-Sleep -Seconds 2
        $null = Invoke-Contract 'POST /api/tenants/:id/runs/:runId/cancel' 'gestopt' POST "/api/tenants/$tenant/runs/$($long.Json.run.runId)/cancel"
        $null = Wait-Run $long.Json.run.runId

        # Preview, then execute: the safety flow.
        $wipe = @{ action = 'test.files.wipe'; parameters = @{ Names = 'a.txt,b.txt'; Box = $environment.Box } }
        $null = Invoke-Contract 'POST /api/tenants/:id/runs' 'preview verplicht' POST "/api/tenants/$tenant/runs" $wipe
        $preview = Invoke-Contract 'POST /api/tenants/:id/runs' 'preview' POST "/api/tenants/$tenant/runs" ($wipe + @{ preview = $true })
        Add-SseContract 'preview' (Wait-Run $preview.Json.run.runId)
        $null = Invoke-Contract 'GET /api/tenants/:id/runs/:runId' 'preview klaar' GET "/api/tenants/$tenant/runs/$($preview.Json.run.runId)"
        $null = Invoke-Contract 'POST /api/tenants/:id/runs' 'verkeerde bevestiging' POST "/api/tenants/$tenant/runs" ($wipe + @{ previewRunId = $preview.Json.run.runId; confirmation = 'contoso' })
        $execute = Invoke-Contract 'POST /api/tenants/:id/runs' 'uitvoeren' POST "/api/tenants/$tenant/runs" ($wipe + @{ previewRunId = $preview.Json.run.runId; confirmation = 'Contoso (test)' })
        Add-SseContract 'uitvoeren' (Wait-Run $execute.Json.run.runId)

        # A run with a value shown once and a file.
        $secretRun = Invoke-Api POST "/api/tenants/$tenant/runs" @{ action = 'test.demo.secret' }
        $secretRunId = $secretRun.Json.run.runId
        $null = Wait-Run $secretRunId
        $null = Invoke-Contract 'POST /api/tenants/:id/runs/:runId/secrets' 'eenmalig' POST "/api/tenants/$tenant/runs/$secretRunId/secrets" -MayHoldSecret
        $null = Invoke-Contract 'POST /api/tenants/:id/runs/:runId/secrets' 'al getoond' POST "/api/tenants/$tenant/runs/$secretRunId/secrets"
        $null = Invoke-Contract 'GET /api/tenants/:id/runs/:runId/files/:name' 'bestand' GET "/api/tenants/$tenant/runs/$secretRunId/files/rapport.html"
        $null = Invoke-Contract 'GET /api/tenants/:id/runs/:runId/files/:name' 'onbekend' GET "/api/tenants/$tenant/runs/$secretRunId/files/geen.html"
        $null = Invoke-Contract 'GET /api/tenants/:id/runs/:runId' 'met geheim en bestand' GET "/api/tenants/$tenant/runs/$secretRunId"
        $null = Invoke-Contract 'GET /api/audit' 'lijst' GET "/api/audit?tenant=$tenant"
        $null = Invoke-Contract 'GET /api/audit' 'ongeldig filter' GET '/api/audit?kind=geheim'

        # --- Assessment, job profiles, dossiers -------------------------------------------------
        $null = Invoke-Contract 'GET /api/tenants/:id/assessments' 'lijst' GET "/api/tenants/$tenant/assessments"
        $null = Invoke-Contract 'GET /api/tenants/:id/assessments/:assessmentId' 'een' GET "/api/tenants/$tenant/assessments/2026-12-13_154453"
        $null = Invoke-Contract 'GET /api/tenants/:id/assessments/:assessmentId' 'onbekend' GET "/api/tenants/$tenant/assessments/2026-12-10_999999"
        $null = Invoke-Contract 'GET /api/tenants/:id/assessments/:assessmentId/report' 'html' GET "/api/tenants/$tenant/assessments/2026-12-13_154453/report?format=html"
        # A 0.26 assessment: its Excel is made in the current style on the first request.
        $null = Invoke-Contract 'GET /api/tenants/:id/assessments/:assessmentId/report' 'opnieuw gemaakt' GET "/api/tenants/$tenant/assessments/2026-12-13_154453/report?format=xlsx"
        $null = Invoke-Contract 'GET /api/tenants/:id/assessments/:assessmentId/report' 'onbekend formaat' GET "/api/tenants/$tenant/assessments/2026-12-13_154453/report?format=docx"
        # The only (so the newest complete) assessment stays; removing one that may go: JorShell.Server.Tests.ps1.
        $null = Invoke-Contract 'DELETE /api/tenants/:id/assessments/:assessmentId' 'bewaard' DELETE "/api/tenants/$tenant/assessments/2026-12-13_154453"
        $null = Invoke-Contract 'DELETE /api/tenants/:id/assessments/:assessmentId' 'onbekend' DELETE "/api/tenants/$tenant/assessments/2026-12-10_999999"
        $until = [datetime]::Today.AddMonths(6).ToString('yyyy-MM-dd')
        $null = Invoke-Contract 'PUT /api/tenants/:id/assessment-exceptions/:checkId' 'opgeslagen' PUT "/api/tenants/$tenant/assessment-exceptions/CA-03" @{ severity = 'Low'; accepted = $true; until = $until; reason = 'Oude scanner, vervanging in Q2' }
        $null = Invoke-Contract 'PUT /api/tenants/:id/assessment-exceptions/:checkId' 'ongeldig' PUT "/api/tenants/$tenant/assessment-exceptions/CA-03" @{ accepted = $true; reason = 'x'; extra = 1 }
        $null = Invoke-Contract 'GET /api/tenants/:id/assessment-exceptions' 'lijst' GET "/api/tenants/$tenant/assessment-exceptions"
        $null = Invoke-Contract 'DELETE /api/tenants/:id/assessment-exceptions/:checkId' 'verwijderd' DELETE "/api/tenants/$tenant/assessment-exceptions/CA-03"
        $null = Invoke-Contract 'DELETE /api/tenants/:id/assessment-exceptions/:checkId' 'onbekend' DELETE "/api/tenants/$tenant/assessment-exceptions/CA-03"
        $templates = Invoke-Contract 'GET /api/tenants/:id/roletemplates' 'lijst' GET "/api/tenants/$tenant/roletemplates"
        $save = @{ defaults = $templates.Json.defaults; profiles = @($templates.Json.profiles) }
        $null = Invoke-Contract 'PUT /api/tenants/:id/roletemplates' 'opgeslagen' PUT "/api/tenants/$tenant/roletemplates" $save
        $null = Invoke-Contract 'PUT /api/tenants/:id/roletemplates' 'ongeldig' PUT "/api/tenants/$tenant/roletemplates" @{ profiles = 'geen lijst' }
        $null = Invoke-Contract 'GET /api/tenants/:id/dossiers' 'lijst' GET "/api/tenants/$tenant/dossiers"
        $dossier = Invoke-Contract 'POST /api/tenants/:id/dossiers' 'ingepland' POST "/api/tenants/$tenant/dossiers" @{ kind = 'offboarding'; values = @{ User = 'piet@contoso.example'; LastWorkingDay = '2027-01-31'; Ticket = 'INC-8' } }
        $null = Invoke-Contract 'POST /api/tenants/:id/dossiers' 'ongeldig' POST "/api/tenants/$tenant/dossiers" @{ kind = 'verhuizing'; values = @{} }
        $dossierId = $dossier.Json.dossier.id
        $taskId = @($dossier.Json.dossier.tasks)[0].id
        $null = Invoke-Contract 'PATCH /api/tenants/:id/dossiers/:dossierId' 'taak af' PATCH "/api/tenants/$tenant/dossiers/$dossierId" @{ taskId = $taskId; done = $true }
        $null = Invoke-Contract 'PATCH /api/tenants/:id/dossiers/:dossierId' 'taak erbij' PATCH "/api/tenants/$tenant/dossiers/$dossierId" @{ text = 'Sleutel innemen'; due = '2027-01-31' }
        $null = Invoke-Contract 'DELETE /api/tenants/:id/dossiers/:dossierId' 'verwijderd' DELETE "/api/tenants/$tenant/dossiers/$dossierId"

        # --- Updates, restart, packages ---------------------------------------------------------
        $null = Invoke-Contract 'GET /api/update' 'ontwikkelversie' GET '/api/update'
        $null = Invoke-Contract 'POST /api/update' 'ontwikkelversie' POST '/api/update'
        $null = Invoke-Contract 'PUT /api/update/channel' 'ongeldig kanaal' PUT '/api/update/channel' @{ channel = 'nightly' }
        $null = Invoke-Contract 'PUT /api/update/channel' 'ontwikkelversie' PUT '/api/update/channel' @{ channel = 'beta' }
        $null = Invoke-Contract 'POST /api/restart' 'ontwikkelversie' POST '/api/restart'
        $null = Invoke-Contract 'GET /api/packages' 'lijst' GET '/api/packages'
        $installer = Join-Path $TestDrive 'Install-App.ps1'
        Set-Content -LiteralPath $installer -Value '# installer'
        $null = Invoke-Contract 'POST /api/packages/inspect' 'script' POST '/api/packages/inspect' @{ path = $installer }
        $null = Invoke-Contract 'POST /api/packages/inspect' 'geen pad' POST '/api/packages/inspect' @{ path = '' }
        $null = Invoke-Contract 'DELETE /api/tenants/:id/packages/:packageId' 'onbekend' DELETE "/api/tenants/$tenant/packages/bestaat-niet-1.0"

        # The file dialog: from the handler, with the dialog replaced.
        foreach ($pick in @(@{ Scenario = 'niets gekozen'; Path = $null }, @{ Scenario = 'gekozen'; Path = $installer })) {
            $env:JORSHELL_TEST_PICK = $pick.Path
            Mock -ModuleName JorShell.Server Show-JorOpenFileDialog { if ($env:JORSHELL_TEST_PICK) { $env:JORSHELL_TEST_PICK } }
            $result = Invoke-JorApiHandler -Name PackagePick
            Add-Contract 'POST /api/packages/pick' $pick.Scenario ([pscustomobject]@{
                    Status = $result.StatusCode; ContentType = 'application/json'; Headers = @{}; Raw = (ConvertTo-Json -InputObject $result.Body -Depth 12 -Compress)
                })
        }

        Remove-Item Env:\JORSHELL_TEST_PICK -ErrorAction SilentlyContinue

        $null = Invoke-Contract 'DELETE /api/tenants/:id' 'verkeerde naam' DELETE '/api/tenants/northwind-test' @{ confirm = 'northwind' }
        $null = Invoke-Contract 'DELETE /api/tenants/:id' 'verwijderd' DELETE '/api/tenants/northwind-test' @{ confirm = 'Northwind (test)' }

        $contracts = ConvertTo-JorOrderedShape $actual
        if ($env:JORSHELL_UPDATE_CONTRACTS -eq '1') {
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $contractFile) -Force
            ConvertTo-Json -InputObject $contracts -Depth 64 | Set-Content -LiteralPath $contractFile -Encoding utf8
        }
        $expected = if (Test-Path -LiteralPath $contractFile) { ConvertFrom-JorShapeFile $contractFile } else { [ordered]@{} }
    }

    AfterAll {
        Close-JorTestServer -Server $server
    }

    It 'has a contract scenario for every route of the server' {
        $missing = @($routeList | Where-Object { -not $actual.Contains($_) })
        $missing | Should -BeNullOrEmpty -Because 'elke route heeft minstens een scenario in deze test'
        $stale = @($expected.Keys | Where-Object { $_ -notin $routeList })
        $stale | Should -BeNullOrEmpty -Because 'api.json beschrijft geen routes die niet meer bestaan'
        $routeList.Count | Should -Be 65
    }

    It 'keeps the contract of <_>' -ForEach $routes {
        $route = $_
        $expected.Contains($route) | Should -BeTrue -Because "api.json heeft nog geen contract voor $route (zie bovenaan dit bestand)"
        $problems = foreach ($scenario in $actual[$route].Keys) {
            if (-not $expected[$route].Contains($scenario)) {
                "scenario '$scenario' staat niet in api.json"
                continue
            }
            $was = $expected[$route][$scenario]
            $now = $actual[$route][$scenario]
            foreach ($part in @(@($was.Keys) + @($now.Keys) | Sort-Object -Unique)) {
                if (-not $now.Contains($part)) { "${scenario}: '$part' ontbreekt"; continue }
                if (-not $was.Contains($part)) { "${scenario}: '$part' is nieuw"; continue }
                if ($part -in 'request', 'response', 'events') {
                    Compare-JorShape $was[$part] $now[$part] "$scenario $part"
                }
                elseif ([string]$was[$part] -ne [string]$now[$part]) {
                    "${scenario}: ${part} was '$($was[$part])', is nu '$($now[$part])'"
                }
            }
        }
        foreach ($scenario in $expected[$route].Keys) {
            if (-not $actual[$route].Contains($scenario)) { $problems += "scenario '$scenario' is niet meer getest" }
        }
        $problems | Should -BeNullOrEmpty
    }

    It 'never puts the one-time secret or the session token in a response, log or data file' {
        foreach ($body in $bodies) {
            $body.Contains($environment.SecretValue) | Should -BeFalse
            $body.Contains($token) | Should -BeFalse
        }
        $files = @(Get-ChildItem -LiteralPath $environment.DataPath -Recurse -File) + @(Get-ChildItem -LiteralPath $environment.Root -Filter 'server.*' -File)
        $files.Count | Should -BeGreaterThan 5
        foreach ($file in $files) {
            # The server still writes its own log: read it without locking it.
            $stream = [System.IO.FileStream]::new($file.FullName, 'Open', 'Read', 'ReadWrite')
            try { $text = [System.IO.StreamReader]::new($stream).ReadToEnd() } finally { $stream.Dispose() }
            $text.Contains($environment.SecretValue) | Should -BeFalse -Because "$($file.Name) mag het geheim niet bevatten"
            $text.Contains($token) | Should -BeFalse -Because "$($file.Name) mag het sessietoken niet bevatten"
        }
    }

    It 'hands out the secret exactly once' {
        $actual['POST /api/tenants/:id/runs/:runId/secrets'].Keys | Should -Be @('200 eenmalig', '410 al getoond')
    }
}

Describe 'Contract shapes' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'support' 'JorContract.ps1')
        $contract = ConvertFrom-JorJsonShape '{"id":"a","items":[{"name":"x","note":null},{"name":"y"}],"tags":[],"session":null}'
    }

    It 'records field names and JSON types, and fields only some items have' {
        ConvertTo-Json -InputObject $contract -Depth 10 -Compress |
            Should -Be '{"id":"string","items":{"[]":{"name":"string","note?":"null"}},"session":"null","tags":"[]"}'
    }

    It 'accepts the same shape with other values and with items in an array that was empty' {
        Compare-JorShape $contract (ConvertFrom-JorJsonShape '{"id":"b","items":[{"name":"z"}],"tags":["t"],"session":null}') | Should -BeNullOrEmpty
    }

    It 'reports a new field, a missing field and a changed type' {
        $problems = @(Compare-JorShape $contract (ConvertFrom-JorJsonShape '{"id":1,"items":[],"extra":true,"session":null}'))
        $problems | Should -Contain "`$.extra: nieuw veld, staat niet in het contract"
        $problems | Should -Contain '$.tags: veld ontbreekt'
        $problems | Should -Contain "`$.id: type 'number' staat niet in het contract ('string')"
    }

    It 'reports a value that the contract only knew as null' {
        Compare-JorShape $contract (ConvertFrom-JorJsonShape '{"id":"a","items":[],"tags":[],"session":{"user":"u"}}') |
            Should -Be '$.session: was ''null'', is nu object'
    }

    It 'reads the events of a Server-Sent Events stream' {
        $events = ConvertFrom-JorSseShape "event: log`ndata: {""seq"":1}`n`nevent: end`ndata: {""status"":""success""}`n`nevent: pode.close`ndata: `n`n"
        ConvertTo-Json -InputObject $events -Compress | Should -Be '{"end":{"status":"string"},"log":{"seq":"number"},"pode.close":"empty"}'
    }
}

# Console commands: every exported command of JorShell.Core and JorShell.Server with its
# parameters (type, and whether it is required). A script that uses them keeps working only if
# none disappears or changes; a deliberate change is recorded as for api.json.
Describe 'Console commands' {
    BeforeAll {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
        Import-Module (Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force
        Import-Module (Join-Path $repoRoot 'src' 'JorShell.Cases' 'JorShell.Cases.psd1') -Force
        Import-Module (Join-Path $repoRoot 'src' 'JorShell.Toolbox' 'JorShell.Toolbox.psd1') -Force
        $commandFile = Join-Path $PSScriptRoot 'contracts' 'console-commands.json'
        $common = [System.Management.Automation.PSCmdlet]::CommonParameters + [System.Management.Automation.PSCmdlet]::OptionalCommonParameters
        $now = [ordered]@{}
        foreach ($module in 'JorShell.Core', 'JorShell.Server', 'JorShell.Cases', 'JorShell.Toolbox') {
            foreach ($command in Get-Command -Module $module | Sort-Object Name) {
                $parameters = [ordered]@{}
                foreach ($parameter in $command.Parameters.Values | Where-Object Name -NotIn $common | Sort-Object Name) {
                    $required = @($parameter.Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] -and $_.Mandatory }).Count -gt 0
                    $parameters[$parameter.Name] = '{0}{1}' -f $parameter.ParameterType.FullName, $(if ($required) { ' (verplicht)' })
                }
                $now["$module\$($command.Name)"] = $parameters
            }
        }
        if ($env:JORSHELL_UPDATE_CONTRACTS -eq '1') {
            ConvertTo-Json -InputObject $now -Depth 5 | Set-Content -LiteralPath $commandFile -Encoding utf8
        }
        $was = Get-Content -LiteralPath $commandFile -Raw | ConvertFrom-Json -AsHashtable
    }

    It 'keeps every command with its parameters' {
        $problems = foreach ($name in @($was.Keys | Sort-Object)) {
            if (-not $now.Contains($name)) { "$name bestaat niet meer"; continue }
            foreach ($parameter in @($was[$name].Keys | Sort-Object)) {
                if (-not $now[$name].Contains($parameter)) { "${name}: parameter -$parameter bestaat niet meer"; continue }
                if ($now[$name][$parameter] -ne $was[$name][$parameter]) { "${name} -${parameter}: was '$($was[$name][$parameter])', is nu '$($now[$name][$parameter])'" }
            }
            foreach ($parameter in @($now[$name].Keys | Where-Object { -not $was[$name].ContainsKey($_) })) { "${name}: nieuwe parameter -$parameter (werk het contract bij)" }
        }
        $problems += @($now.Keys | Where-Object { -not $was.ContainsKey($_) } | ForEach-Object { "nieuw commando $_ (werk het contract bij)" })
        $problems | Should -BeNullOrEmpty
        $was.Count | Should -BeGreaterThan 60
    }
}

# The 38 actions that ship with JorShell, as the loader normalizes them. Manifest v2 (phase 1) may
# add fields with a default, but no existing field may change: every field in actions.json must
# keep its value. A deliberate change is recorded as for api.json.
Describe 'Action manifests' {
    BeforeAll {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
        $savedActions = $env:JORSHELL_ACTIONS_PATH
        $env:JORSHELL_ACTIONS_PATH = Join-Path $repoRoot 'actions'
        $manifestFile = Join-Path $PSScriptRoot 'contracts' 'actions.json'
        $now = [ordered]@{}
        foreach ($action in Get-JorAction) {
            $entry = [ordered]@{}
            foreach ($property in $action.PSObject.Properties | Where-Object Name -NotIn 'Path', 'ScriptPath', 'Valid', 'Problems') {
                $entry[$property.Name] = $property.Value
            }
            $now[$action.id] = $entry
        }
        $nowJson = [ordered]@{}
        foreach ($id in $now.Keys) { $nowJson[$id] = ConvertTo-Json -InputObject $now[$id] -Depth 20 | ConvertFrom-Json -AsHashtable }
        if ($env:JORSHELL_UPDATE_CONTRACTS -eq '1') {
            ConvertTo-Json -InputObject $now -Depth 20 | Set-Content -LiteralPath $manifestFile -Encoding utf8
        }
        $was = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json -AsHashtable
    }

    AfterAll {
        $env:JORSHELL_ACTIONS_PATH = $savedActions
    }

    It 'loads every action that ships with JorShell, with every recorded field unchanged' {
        $problems = foreach ($id in @($was.Keys | Sort-Object)) {
            if (-not $nowJson.Contains($id)) { "$id laadt niet meer"; continue }
            foreach ($field in @($was[$id].Keys | Sort-Object)) {
                $before = ConvertTo-Json -InputObject $was[$id][$field] -Depth 20 -Compress
                $after = ConvertTo-Json -InputObject $nowJson[$id][$field] -Depth 20 -Compress
                if (-not $nowJson[$id].ContainsKey($field)) { "${id}: veld '$field' ontbreekt" }
                elseif ($before -cne $after) { "${id}.${field}: was $before, is nu $after" }
            }
        }
        $problems += @($nowJson.Keys | Where-Object { -not $was.ContainsKey($_) } | ForEach-Object { "nieuwe actie $_ (werk actions.json bij)" })
        $problems | Should -BeNullOrEmpty
        $was.Count | Should -Be 38
    }

    It 'keeps the shipped actions on manifest v1 with the defaults of before' {
        foreach ($id in $nowJson.Keys) {
            $nowJson[$id]['manifestVersion'] | Should -Be 1 -Because $id
            $nowJson[$id]['kind'] | Should -Be 'action' -Because $id
            @($nowJson[$id]['target']) | Should -Be @('tenant') -Because $id
            $nowJson[$id]['elevation'] | Should -Be 'none' -Because $id
        }
    }
}
