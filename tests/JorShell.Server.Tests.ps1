[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force
}

Describe 'Test-JorApiRequest' {
    BeforeAll {
        $base = @{
            ExpectedToken = 'secret-token'
            AllowedHosts  = @('127.0.0.1:8765', 'localhost:8765')
        }
    }

    It 'rejects a foreign Host header (DNS rebinding)' {
        $result = Test-JorApiRequest @base -Method GET -Path '/api/health' -HostHeader 'evil.example:8765' -TokenHeader 'secret-token'
        $result.Allowed | Should -BeFalse
        $result.StatusCode | Should -Be 403
    }

    It 'rejects a missing Host header' {
        (Test-JorApiRequest @base -Method GET -Path '/' -HostHeader '').StatusCode | Should -Be 403
    }

    It 'accepts localhost and is case-insensitive for the host' {
        (Test-JorApiRequest @base -Method GET -Path '/api/health' -HostHeader 'LOCALHOST:8765' -TokenHeader 'secret-token').Allowed | Should -BeTrue
    }

    It 'serves non-API paths without a token' {
        (Test-JorApiRequest @base -Method GET -Path '/assets/app.js' -HostHeader '127.0.0.1:8765').Allowed | Should -BeTrue
    }

    It 'requires the token for /api' {
        (Test-JorApiRequest @base -Method GET -Path '/api/tenants' -HostHeader '127.0.0.1:8765').StatusCode | Should -Be 401
    }

    It 'rejects a wrong token' {
        (Test-JorApiRequest @base -Method GET -Path '/api/tenants' -HostHeader '127.0.0.1:8765' -TokenHeader 'nope').StatusCode | Should -Be 401
    }

    It 'accepts the token from the session cookie' {
        (Test-JorApiRequest @base -Method GET -Path '/api/tenants' -HostHeader '127.0.0.1:8765' -SessionCookie 'secret-token').Allowed | Should -BeTrue
    }

    It 'treats /api without trailing slash as API' {
        (Test-JorApiRequest @base -Method GET -Path '/api' -HostHeader '127.0.0.1:8765').StatusCode | Should -Be 401
    }

    It 'blocks state-changing requests without X-Requested-With (CSRF)' {
        $result = Test-JorApiRequest @base -Method POST -Path '/api/runs' -HostHeader '127.0.0.1:8765' -SessionCookie 'secret-token'
        $result.StatusCode | Should -Be 403
    }

    It 'allows state-changing requests with X-Requested-With: JorShell' {
        (Test-JorApiRequest @base -Method POST -Path '/api/runs' -HostHeader '127.0.0.1:8765' -SessionCookie 'secret-token' -RequestedWith 'JorShell').Allowed | Should -BeTrue
    }
}

Describe 'Session tokens' {
    It 'creates long, URL-safe, unique tokens' {
        $tokens = 1..20 | ForEach-Object { New-JorSessionToken }
        $tokens | ForEach-Object { $_ | Should -Match '^[A-Za-z0-9_-]{43,}$' }
        ($tokens | Select-Object -Unique).Count | Should -Be 20
    }

    It 'compares tokens' {
        Test-JorSessionToken -Expected 'abc' -Actual 'abc' | Should -BeTrue
        Test-JorSessionToken -Expected 'abc' -Actual 'abd' | Should -BeFalse
        Test-JorSessionToken -Expected 'abc' -Actual '' | Should -BeFalse
        Test-JorSessionToken -Expected 'abc' -Actual $null | Should -BeFalse
    }
}

Describe 'Find-JorFreePort' {
    It 'skips a port that is in use' {
        $blocker = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $blocker.Start()
        try {
            $busy = ([System.Net.IPEndPoint]$blocker.LocalEndpoint).Port
            if ($busy -lt 1024 -or $busy -gt 65000) {
                Set-ItResult -Skipped -Because "OS assigned port $busy outside the testable range"
                return
            }
            $port = Find-JorFreePort -PreferredPort $busy
            $port | Should -Not -Be $busy
            $port | Should -BeGreaterThan $busy
        }
        finally {
            $blocker.Stop()
        }
    }
}

Describe 'App window' {
    BeforeAll {
        # Open-JorAppWindow waits until the server takes connections: a listener stands in for it.
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $listener.Start()
        $url = 'http://127.0.0.1:{0}/auth?token=x' -f $listener.LocalEndpoint.Port
        $profilePath = Join-Path $TestDrive 'browser'
        $recordFile = Join-Path $profilePath 'jorshell-window.json'
        $self = Get-Process -Id $PID
        $selfRecord = @{ id = $PID; started = $self.StartTime.ToUniversalTime().Ticks } | ConvertTo-Json -Compress
    }

    AfterAll {
        $listener.Stop()
    }

    BeforeEach {
        Remove-Item -LiteralPath $profilePath -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'opens the default browser without Edge or Chrome, and then has nothing to watch' {
        Mock -ModuleName JorShell.Server Find-JorAppBrowser { }
        Mock -ModuleName JorShell.Server Start-Process { }
        Open-JorAppWindow -Url $url -ProfilePath $profilePath | Should -BeNullOrEmpty
        Should -Invoke -ModuleName JorShell.Server Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq $url }
    }

    It 'opens an app window with its own profile, without browser sign-in, and records its process' {
        Mock -ModuleName JorShell.Server Find-JorAppBrowser { 'C:\Edge\msedge.exe' }
        Mock -ModuleName JorShell.Server Start-Process { Get-Process -Id $PID }
        (Open-JorAppWindow -Url $url -ProfilePath $profilePath).Id | Should -Be $PID
        Should -Invoke -ModuleName JorShell.Server Start-Process -Times 1 -Exactly -ParameterFilter {
            $FilePath -eq 'C:\Edge\msedge.exe' -and $PassThru -and $ArgumentList -contains "--app=$url" -and $ArgumentList -contains '--disable-sync'
        }
        (Get-Content -LiteralPath (Join-Path $profilePath 'Default' 'Preferences') -Raw | ConvertFrom-Json).signin.allowed | Should -BeFalse
        (Get-Content -LiteralPath $recordFile -Raw | ConvertFrom-Json).id | Should -Be $PID
    }

    It 'keeps watching the browser that already runs the profile (a second JorShell or a restart)' {
        $null = New-Item -ItemType Directory -Path $profilePath -Force
        Set-Content -LiteralPath $recordFile -Value $selfRecord
        Mock -ModuleName JorShell.Server Find-JorAppBrowser { 'C:\Edge\msedge.exe' }
        Mock -ModuleName JorShell.Server Start-Process { [pscustomobject]@{ Id = 1; StartTime = Get-Date } }
        (Open-JorAppWindow -Url $url -ProfilePath $profilePath).Id | Should -Be $PID
        Get-Content -LiteralPath $recordFile -Raw | Should -BeLike "*$PID*"
        InModuleScope JorShell.Server -Parameters @{ ProfilePath = $profilePath } {
            (Get-JorAppWindow -ProfilePath $ProfilePath).Id | Should -Be $PID
        }
    }

    It 'ignores a recorded window whose process id now belongs to another program' {
        $null = New-Item -ItemType Directory -Path $profilePath -Force
        Set-Content -LiteralPath $recordFile -Value (@{ id = $PID; started = 0 } | ConvertTo-Json -Compress)
        InModuleScope JorShell.Server -Parameters @{ ProfilePath = $profilePath } {
            Get-JorAppWindow -ProfilePath $ProfilePath | Should -BeNullOrEmpty
        }
    }
}

Describe 'Sign-ins and the server lifetime' {
    It 'signs out of every tenant when the server starts and when it stops' {
        # Ctrl+C stops the server but not the PowerShell window: sign-ins must not survive into a next start.
        Mock -ModuleName JorShell.Server Start-PodeServer { }
        Mock -ModuleName JorShell.Server Disconnect-JorTenantSession { }
        Mock -ModuleName JorShell.Server Repair-JorInterruptedRun { }
        Mock -ModuleName JorShell.Server Close-JorActiveRun { }
        Mock -ModuleName JorShell.Server Clear-JorRunHistory { }
        Start-JorShellServer -Port 18799 -Token (New-JorSessionToken) -Confirm:$false
        Should -Invoke -ModuleName JorShell.Server Disconnect-JorTenantSession -Times 2 -Exactly -ParameterFilter { $All }
        Should -Invoke -ModuleName JorShell.Server Clear-JorRunHistory -Times 1 -Exactly
    }

    It 'closes runs left behind at start and stops busy runs when it stops' {
        Mock -ModuleName JorShell.Server Start-PodeServer { throw 'Pode stopte onverwacht' }
        Mock -ModuleName JorShell.Server Disconnect-JorTenantSession { }
        Mock -ModuleName JorShell.Server Repair-JorInterruptedRun { }
        Mock -ModuleName JorShell.Server Close-JorActiveRun { }
        Mock -ModuleName JorShell.Server Clear-JorRunHistory { }
        { Start-JorShellServer -Port 18799 -Token (New-JorSessionToken) -Confirm:$false } | Should -Throw '*onverwacht*'
        Should -Invoke -ModuleName JorShell.Server Repair-JorInterruptedRun -Times 1 -Exactly -ParameterFilter { $IncludeCurrentProcess }
        Should -Invoke -ModuleName JorShell.Server Close-JorActiveRun -Times 1 -Exactly
    }
}

Describe 'Run API handlers' {
    It 'refuses malformed ids before touching the disk' {
        (Invoke-JorApiHandler -Name RunGet -Id 'contoso' -RunId '..\x').StatusCode | Should -Be 400
        (Invoke-JorApiHandler -Name RunResult -Id 'contoso' -RunId '').StatusCode | Should -Be 400
        (Invoke-JorApiHandler -Name RunExport -Id 'bad id!' -RunId '20261209-101010-abcdef' -Format csv).StatusCode | Should -Be 400
    }

    It 'refuses to stop a run that is not running' {
        (Invoke-JorApiHandler -Name RunCancel -Id 'contoso' -RunId '20261209-101010-abcdef').StatusCode | Should -Be 409
    }

    It 'lists the running runs of all tenants, newest first' {
        Mock -ModuleName JorShell.Server Get-JorTenant { [pscustomobject]@{ id = 'contoso' }, [pscustomobject]@{ id = 'Fabrikam' } }
        Mock -ModuleName JorShell.Server Get-JorRun {
            switch ($Tenant) {
                'contoso' {
                    [pscustomobject]@{ runId = '20261211-100000-aaaaaa'; tenant = 'contoso'; status = 'running'; startedAt = '2026-12-11T10:00:00Z' }
                    [pscustomobject]@{ runId = '20261211-090000-bbbbbb'; tenant = 'contoso'; status = 'success'; startedAt = '2026-12-11T09:00:00Z' }
                }
                'fabrikam' { [pscustomobject]@{ runId = '20261211-110000-cccccc'; tenant = 'fabrikam'; status = 'running'; startedAt = '2026-12-11T11:00:00Z' } }
            }
        }
        $result = Invoke-JorApiHandler -Name RunningList
        $result.StatusCode | Should -Be 200
        @($result.Body.runs.runId) | Should -Be @('20261211-110000-cccccc', '20261211-100000-aaaaaa')
        Should -Invoke -ModuleName JorShell.Server Get-JorRun -ParameterFilter { $Tenant -ceq 'fabrikam' } -Times 1 -Exactly
    }

    It 'lists no running runs as an empty array' {
        Mock -ModuleName JorShell.Server Get-JorTenant { [pscustomobject]@{ id = 'contoso' } }
        Mock -ModuleName JorShell.Server Get-JorRun { }
        $result = Invoke-JorApiHandler -Name RunningList
        ConvertTo-Json -InputObject $result.Body -Compress | Should -Be '{"runs":[]}'
    }
}

Describe 'Expiring items API handler' {
    BeforeEach {
        [System.AppDomain]::CurrentDomain.SetData('JorShell.ExpiringCache', $null)
        Mock -ModuleName JorShell.Server Find-JorTenantProfile { if ($Id -eq 'contoso') { [pscustomobject]@{ id = 'contoso'; displayName = 'Contoso'; authMode = 'delegated' } } }
        Mock -ModuleName JorShell.Server Get-JorTenantSession { [pscustomobject]@{ state = 'signed-in' } }
        Mock -ModuleName JorShell.Server Get-JorExpiringItem { [ordered]@{ days = 30; readAt = '2026-12-11T10:00:00Z'; items = @(); problems = @() } }
    }

    It 'asks for a sign-in first and knows no other tenants' {
        Mock -ModuleName JorShell.Server Get-JorTenantSession { $null }
        $result = Invoke-JorApiHandler -Name ExpiringList -Id 'contoso'
        $result.StatusCode | Should -Be 409
        $result.Body.code | Should -Be 'sign-in'
        (Invoke-JorApiHandler -Name ExpiringList -Id 'fabrikam').StatusCode | Should -Be 404
        (Invoke-JorApiHandler -Name ExpiringList -Id 'bad id!').StatusCode | Should -Be 400
        Should -Invoke -ModuleName JorShell.Server Get-JorExpiringItem -Times 0 -Exactly
    }

    It 'reads Graph once an hour per tenant' {
        (Invoke-JorApiHandler -Name ExpiringList -Id 'contoso').StatusCode | Should -Be 200
        (Invoke-JorApiHandler -Name ExpiringList -Id 'contoso').Body.readAt | Should -Be '2026-12-11T10:00:00Z'
        Should -Invoke -ModuleName JorShell.Server Get-JorExpiringItem -Times 1 -Exactly
    }

    It 'does not keep a partly failed read' {
        Mock -ModuleName JorShell.Server Get-JorExpiringItem { [ordered]@{ days = 30; readAt = 'x'; items = @(); problems = @('Licentie-abonnementen konden niet worden gelezen.') } }
        $null = Invoke-JorApiHandler -Name ExpiringList -Id 'contoso'
        $null = Invoke-JorApiHandler -Name ExpiringList -Id 'contoso'
        Should -Invoke -ModuleName JorShell.Server Get-JorExpiringItem -Times 2 -Exactly
    }
}

Describe 'Workflow API handlers (phase 6)' {
    BeforeEach {
        Mock -ModuleName JorShell.Server Write-JorAudit { }
    }

    It 'hands out a value a run shows once, then never again, and audits without the value' {
        $runId = '20261210-101010-abcdef'
        & (Get-Module JorShell.Server) { param($RunId) Add-JorRunSecret -RunId $RunId -Tenant 'Contoso' -Item @{ target = 'jan@contoso.example'; name = 'Tijdelijk wachtwoord'; value = 'Geheim-123!' } } $runId
        & (Get-Module JorShell.Server) { param($RunId) Get-JorRunSecretCount -RunId $RunId } $runId | Should -Be 1
        (Invoke-JorApiHandler -Name RunSecret -Id 'fabrikam' -RunId $runId).StatusCode | Should -Be 410 -Because 'another tenant gets nothing'
        $first = Invoke-JorApiHandler -Name RunSecret -Id 'contoso' -RunId $runId
        $first.StatusCode | Should -Be 200
        $first.Body.secrets[0].value | Should -Be 'Geheim-123!'
        $first.Body.secrets[0].target | Should -Be 'jan@contoso.example'
        (Invoke-JorApiHandler -Name RunSecret -Id 'contoso' -RunId $runId).StatusCode | Should -Be 410
        & (Get-Module JorShell.Server) { param($RunId) Get-JorRunSecretCount -RunId $RunId } $runId | Should -Be 0
        Should -Invoke -ModuleName JorShell.Server Write-JorAudit -Times 1 -Exactly -ParameterFilter { $Action -eq 'jorshell.run.secret' -and "$Detail $($Parameters | ConvertTo-Json)" -notmatch 'Geheim' }
    }

    It 'serves only files that belong to the run' {
        $runId = '20261210-101010-abcdef'
        $folder = Join-Path $TestDrive 'runs' $runId 'files'
        $null = New-Item -ItemType Directory -Path $folder -Force
        Set-Content -LiteralPath (Join-Path $folder 'rapport.html') -Value '<p>ok</p>'
        Set-Content -LiteralPath (Join-Path $folder 'ander.html') -Value '<p>niet van de run</p>'
        Mock -ModuleName JorShell.Server Get-JorRun { [pscustomobject]@{ runId = $RunId; files = @([pscustomobject]@{ name = 'rapport.html'; size = 10 }) } }
        Mock -ModuleName JorShell.Server Get-JorTenantDataPath { Join-Path $TestDrive $ChildPath }
        $result = Invoke-JorApiHandler -Name RunFile -Id 'contoso' -RunId $runId -FileName 'rapport.html'
        $result.StatusCode | Should -Be 200
        $result.File.ContentType | Should -Be 'text/html'
        [Text.Encoding]::UTF8.GetString($result.File.Bytes) | Should -Match '<p>ok</p>'
        (Invoke-JorApiHandler -Name RunFile -Id 'contoso' -RunId $runId -FileName 'ander.html').StatusCode | Should -Be 404
        (Invoke-JorApiHandler -Name RunFile -Id 'contoso' -RunId $runId -FileName '..\config.json').StatusCode | Should -Be 400
        (Invoke-JorApiHandler -Name RunFile -Id 'contoso' -RunId $runId -FileName '.hidden').StatusCode | Should -Be 400
        Should -Invoke -ModuleName JorShell.Server Write-JorAudit -Times 1 -Exactly -ParameterFilter { $Action -eq 'jorshell.run.file' }
    }

    It 'lists the job profiles of a tenant for the onboarding form' {
        Mock -ModuleName JorShell.Server Find-JorTenantProfile { if ($Id -eq 'contoso') { [pscustomobject]@{ id = 'contoso' } } }
        Mock -ModuleName JorShell.Server Get-JorRoleTemplate {
            [pscustomobject]@{
                Profiles = @([pscustomobject]@{ id = 'verkoop'; name = 'Verkoop'; description = $null; department = 'Verkoop'; jobTitle = $null; groups = @('SG'); licenses = @('SPB'); adGroups = @(); distributionLists = @(); sharedMailboxes = @([pscustomobject]@{ mailbox = 'info@x'; sendAs = $false }); teams = @(); checklist = @('CRM') })
                Defaults = [ordered]@{ usageLocation = 'NL' }
                Problems = @('Profiel 2: id ontbreekt')
            }
        }
        $result = Invoke-JorApiHandler -Name RoleTemplateList -Id 'contoso'
        $result.StatusCode | Should -Be 200
        $result.Body.profiles[0].id | Should -Be 'verkoop'
        $result.Body.profiles[0].sharedMailboxes[0].mailbox | Should -Be 'info@x'
        @($result.Body.profiles[0].licenses) | Should -Be @('SPB')
        $result.Body.defaults.usageLocation | Should -Be 'NL'
        @($result.Body.problems) | Should -Be @('Profiel 2: id ontbreekt')
        (Invoke-JorApiHandler -Name RoleTemplateList -Id 'fabrikam').StatusCode | Should -Be 404
    }
}

Describe 'Start-JorShellServer' -Tag 'Integration' {
    BeforeAll {
        $port = Find-JorFreePort -PreferredPort 18765
        $token = New-JorSessionToken
        $baseUrl = "http://127.0.0.1:$port"
        $dataPath = Join-Path $TestDrive 'data'
        $configPath = Join-Path $TestDrive 'config'
        $actionsPath = Join-Path $TestDrive 'actions'
        $actionScript = @'
[CmdletBinding()]
param([Parameter(Mandatory)]$JorContext, [int]$Count = 3, [int]$SleepSeconds = 0)
Write-JorLog -Message "Maak $Count rijen"
if ($SleepSeconds) { Start-Sleep -Seconds $SleepSeconds }
for ($i = 1; $i -le $Count; $i++) { [pscustomobject]@{ Name = "Rij $i"; Number = $i } }
'@
        $testParameters = @(
            @{ name = 'Count'; type = 'int'; label = 'Aantal'; default = 3 }
            @{ name = 'SleepSeconds'; type = 'int'; label = 'Wacht'; default = 0 }
        )
        $testActions = @{
            'test.demo.rows'  = @{ services = @(); parameters = $testParameters }
            'test.demo.graph' = @{ services = @('Graph'); parameters = $testParameters }
            'test.bad.action' = @{ services = @('Fax'); parameters = $testParameters }
        }
        foreach ($id in $testActions.Keys) {
            $folder = New-Item -ItemType Directory -Path (Join-Path $actionsPath $id) -Force
            $manifest = [ordered]@{ id = $id; name = "Test $id"; description = 'Test'; product = 'Entra ID'; category = 'Test'; risk = 'read'; supportsWhatIf = $false }
            foreach ($key in $testActions[$id].Keys) { $manifest[$key] = $testActions[$id][$key] }
            ConvertTo-Json -InputObject $manifest -Depth 6 | Set-Content -LiteralPath (Join-Path $folder 'action.json')
            Set-Content -LiteralPath (Join-Path $folder 'action.ps1') -Value $actionScript
        }
        # A destructive action that creates files in a folder instead of changing a tenant.
        $folder = New-Item -ItemType Directory -Path (Join-Path $actionsPath 'test.files.wipe') -Force
        ConvertTo-Json -Depth 6 -InputObject ([ordered]@{
                id = 'test.files.wipe'; name = 'Bestanden wissen'; description = 'Test'; product = 'Entra ID'; category = 'Test'; risk = 'destructive'; supportsWhatIf = $true; services = @()
                parameters = @(@{ name = 'Names'; type = 'string'; label = 'Namen'; required = $true }, @{ name = 'Box'; type = 'string'; label = 'Map'; required = $true })
            }) | Set-Content -LiteralPath (Join-Path $folder 'action.json')
        Set-Content -LiteralPath (Join-Path $folder 'action.ps1') -Value @'
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)]$JorContext, [Parameter(Mandatory)][string]$Names, [Parameter(Mandatory)][string]$Box)
foreach ($name in @($Names -split ',')) {
    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $name -Operation 'Bestand maken' -PassThru -ScriptBlock {
        Set-Content -LiteralPath (Join-Path $Box $name) -Value 'x'
    }
    [pscustomobject]@{ Name = $name; Result = $change.Label }
}
'@
        $box = (New-Item -ItemType Directory -Path (Join-Path $TestDrive 'box') -Force).FullName
        $script = @"
`$env:JORSHELL_DATA_PATH = '$dataPath'
`$env:JORSHELL_CONFIG_PATH = '$configPath'
`$env:JORSHELL_ACTIONS_PATH = '$actionsPath'
Import-Module '$((Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1'))'
Start-JorShellServer -Port $port -Token '$token'
"@
        $scriptFile = Join-Path $TestDrive 'start-server.ps1'
        Set-Content -LiteralPath $scriptFile -Value $script
        $process = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList '-NoProfile', '-NonInteractive', '-File', $scriptFile -PassThru -WindowStyle Hidden `
            -RedirectStandardOutput (Join-Path $TestDrive 'server.out') -RedirectStandardError (Join-Path $TestDrive 'server.err')

        $ready = $false
        foreach ($attempt in 1..60) {
            try {
                $null = Invoke-WebRequest -Uri "$baseUrl/api/health" -Headers @{ 'X-JorShell-Token' = $token } -TimeoutSec 1
                $ready = $true
                break
            }
            catch {
                Start-Sleep -Milliseconds 500
            }
        }
        if (-not $ready) {
            throw "Testserver startte niet: $(Get-Content -LiteralPath (Join-Path $TestDrive 'server.err') -Raw)"
        }

        function Invoke-Probe([string]$Path, [hashtable]$Headers = @{}) {
            Invoke-WebRequest -Uri "$baseUrl$Path" -Headers $Headers -SkipHttpErrorCheck -MaximumRedirection 0 -TimeoutSec 5
        }

        function Invoke-Api([string]$Method, [string]$Path, $Body, [switch]$NoCsrfHeader) {
            $headers = @{ 'X-JorShell-Token' = $token }
            if (-not $NoCsrfHeader) { $headers['X-Requested-With'] = 'JorShell' }
            $request = @{ Uri = "$baseUrl$Path"; Method = $Method; Headers = $headers; SkipHttpErrorCheck = $true; TimeoutSec = 60 }
            if ($null -ne $Body) {
                $request.Body = [System.Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 10))
                $request.ContentType = 'application/json; charset=utf-8'
            }
            $response = Invoke-WebRequest @request
            $content = if ($response.Content -is [byte[]]) { [System.Text.Encoding]::UTF8.GetString($response.Content) } else { $response.Content }
            [pscustomobject]@{ Status = [int]$response.StatusCode; Json = if ($content) { $content | ConvertFrom-Json } else { $null } }
        }

        # Reads a Server-Sent Events stream until the server closes it.
        function Read-Sse([string]$Path) {
            $client = [System.Net.Http.HttpClient]::new()
            $client.Timeout = [timespan]::FromSeconds(60)
            try {
                $request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, "$baseUrl$Path")
                $request.Headers.Add('X-JorShell-Token', $token)
                $request.Headers.Add('Accept', 'text/event-stream')
                $response = $client.SendAsync($request).GetAwaiter().GetResult()
                $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
            }
            finally {
                $client.Dispose()
            }
        }

        $tenantBody = @{
            id            = 'contoso-test'
            displayName   = 'Contoso (test)'
            tenantId      = '11111111-2222-3333-4444-555555555555'
            primaryDomain = 'contoso.example'
            initialDomain = 'contosotest.onmicrosoft.com'
            accentColor   = '#3B82F6'
            isHybrid      = $false
        }
    }

    AfterAll {
        if ($process -and -not $process.HasExited) {
            Stop-Process -Id $process.Id -Force
        }
    }

    It 'answers /api/health with the token header' {
        $response = Invoke-Probe '/api/health' @{ 'X-JorShell-Token' = $token }
        $response.StatusCode | Should -Be 200
        ($response.Content | ConvertFrom-Json).status | Should -Be 'ok'
    }

    It 'refuses the API without a token' {
        (Invoke-Probe '/api/tenants').StatusCode | Should -Be 401
    }

    It 'refuses a foreign Host header' {
        (Invoke-Probe '/api/health' @{ 'X-JorShell-Token' = $token; Host = "evil.example:$port" }).StatusCode | Should -Be 403
    }

    It 'exchanges the sign-in link for an HttpOnly SameSite=Strict cookie' {
        # HttpClient without auto-redirect, so the redirect response itself can be inspected.
        $handler = [System.Net.Http.HttpClientHandler]::new()
        $handler.AllowAutoRedirect = $false
        $handler.UseCookies = $false
        $client = [System.Net.Http.HttpClient]::new($handler)
        try {
            $response = $client.GetAsync("$baseUrl/auth?token=$token").GetAwaiter().GetResult()
            [int]$response.StatusCode | Should -BeIn 301, 302
            $response.Headers.Location.OriginalString | Should -Be '/'
            $cookie = $response.Headers.GetValues('Set-Cookie') -join '; '
            $cookie | Should -Match 'jorshell_session='
            $cookie | Should -Match 'HttpOnly'
            $cookie | Should -Match 'SameSite=Strict'
        }
        finally {
            $client.Dispose()
        }
    }

    It 'refuses a wrong sign-in link' {
        (Invoke-Probe '/auth?token=fout').StatusCode | Should -Be 403
    }

    It 'accepts the session cookie on the API' {
        (Invoke-Probe '/api/session' @{ Cookie = "jorshell_session=$token" }).StatusCode | Should -Be 200
    }

    It 'sends security headers and no-store on API responses' {
        $response = Invoke-Probe '/api/health' @{ 'X-JorShell-Token' = $token }
        [string]$response.Headers['Content-Security-Policy'] | Should -Match "default-src 'self'"
        [string]$response.Headers['X-Frame-Options'] | Should -Be 'DENY'
        [string]$response.Headers['X-Content-Type-Options'] | Should -Be 'nosniff'
        [string]$response.Headers['Cache-Control'] | Should -Be 'no-store'
    }

    It 'starts with an empty tenant list' {
        $response = Invoke-Api GET '/api/tenants'
        $response.Status | Should -Be 200
        @($response.Json.tenants).Count | Should -Be 0
    }

    It 'refuses to add a tenant without the CSRF header' {
        (Invoke-Api POST '/api/tenants' $tenantBody -NoCsrfHeader).Status | Should -Be 403
    }

    It 'returns field problems for an invalid tenant' {
        $response = Invoke-Api POST '/api/tenants' @{ id = 'X'; displayName = 'Bad'; tenantId = 'nope'; primaryDomain = 'x'; accentColor = 'red'; clientSecret = 'abc' }
        $response.Status | Should -Be 400
        $response.Json.problems.field | Should -Contain 'tenantId'
        $response.Json.problems.field | Should -Contain 'clientSecret'
    }

    It 'adds a tenant and lists it with an untested connection' {
        $response = Invoke-Api POST '/api/tenants' $tenantBody
        $response.Status | Should -Be 201
        $response.Json.tenant.id | Should -Be 'contoso-test'

        $list = Invoke-Api GET '/api/tenants'
        @($list.Json.tenants).Count | Should -Be 1
        $list.Json.tenants[0].connection.services.graph.status | Should -Be 'untested'
        $list.Json.tenants[0].authMode | Should -Be 'delegated'
        $list.Json.tenants[0].session | Should -BeNullOrEmpty
        Test-Path (Join-Path $configPath 'tenants.json') | Should -BeTrue
    }

    It 'refuses a duplicate tenant id' {
        (Invoke-Api POST '/api/tenants' $tenantBody).Status | Should -Be 409
    }

    It 'updates a tenant but never its id' {
        $changed = $tenantBody.Clone()
        $changed.accentColor = '#22C55E'
        $response = Invoke-Api PUT '/api/tenants/contoso-test' $changed
        $response.Status | Should -Be 200
        $response.Json.tenant.accentColor | Should -Be '#22C55E'

        $changed.id = 'other-id'
        (Invoke-Api PUT '/api/tenants/contoso-test' $changed).Status | Should -Be 400
        (Invoke-Api PUT '/api/tenants/missing' $tenantBody).Status | Should -Be 404
    }

    It 'asks to sign in first before testing an own-account tenant' {
        $response = Invoke-Api POST '/api/tenants/contoso-test/test' @{}
        $response.Status | Should -Be 409
        $response.Json.error | Should -Match 'Meld je eerst aan'
    }

    It 'validates a sign-in request before opening the browser' {
        (Invoke-Api POST '/api/tenants/contoso-test/session' @{ services = @('graph', 'sharepoint') }).Status | Should -Be 400
        (Invoke-Api POST '/api/tenants/contoso-test/session' @{ access = 'admin' }).Status | Should -Be 400
        (Invoke-Api POST '/api/tenants/missing/session' @{}).Status | Should -Be 404
        (Invoke-Api POST '/api/tenants/contoso-test/session' @{} -NoCsrfHeader).Status | Should -Be 403
    }

    It 'validates a sign-in for a new tenant before opening the browser' {
        $response = Invoke-Api POST '/api/tenant-discovery' @{ domain = 'geen domein' }
        $response.Status | Should -Be 400
        $response.Json.problems.field | Should -Contain 'domain'
        (Invoke-Api POST '/api/tenant-discovery' @{ services = @('graph', 'sharepoint') }).Status | Should -Be 400
        (Invoke-Api POST '/api/tenant-discovery' @{} -NoCsrfHeader).Status | Should -Be 403
    }

    It 'cancels a sign-in for a new tenant even when none is running' {
        $response = Invoke-Api DELETE '/api/tenant-discovery'
        $response.Status | Should -Be 200
        $response.Json.cancelled | Should -BeTrue
    }

    It 'signs out (or cancels) even when not signed in' {
        $response = Invoke-Api DELETE '/api/tenants/contoso-test/session'
        $response.Status | Should -Be 200
        $response.Json.tenant.session | Should -BeNullOrEmpty
    }

    It 'lists the actions and the ones it skipped' {
        $response = Invoke-Api GET '/api/actions'
        $response.Status | Should -Be 200
        $response.Json.actions.id | Should -Contain 'test.demo.rows'
        $response.Json.actions[0].PSObject.Properties.Name | Should -Not -Contain 'ScriptPath'
        $response.Json.actions[0].PSObject.Properties.Name | Should -Not -Contain 'Path'
        $response.Json.errors.id | Should -Contain 'test.bad.action'
    }

    It 'checks a run before it starts' {
        $bad = Invoke-Api POST '/api/tenants/contoso-test/runs' @{ action = 'test.demo.rows'; parameters = @{ Count = 'veel' } }
        $bad.Status | Should -Be 400
        $bad.Json.problems.field | Should -Contain 'Count'
        $own = Invoke-Api POST '/api/tenants/contoso-test/runs' @{ action = 'test.demo.graph' }
        $own.Status | Should -Be 409
        $own.Json.error | Should -Match 'Meld je eerst aan'
        (Invoke-Api POST '/api/tenants/contoso-test/runs' @{ action = 'test.demo.none' }).Status | Should -Be 404
        (Invoke-Api POST '/api/tenants/missing/runs' @{ action = 'test.demo.rows' }).Status | Should -Be 404
        (Invoke-Api POST '/api/tenants/contoso-test/runs' @{ action = 'test.demo.rows' } -NoCsrfHeader).Status | Should -Be 403
        (Invoke-Api GET '/api/tenants/contoso-test/runs/not-a-run').Status | Should -Be 400
    }

    It 'runs an action, streams its live log and exports the result' {
        $start = Invoke-Api POST '/api/tenants/contoso-test/runs' @{ action = 'test.demo.rows'; parameters = @{ Count = 3; SleepSeconds = 2 } }
        $start.Status | Should -Be 202
        $start.Json.run.status | Should -Be 'running'
        $start.Json.run.active | Should -BeTrue
        $runId = $start.Json.run.runId

        # Follow the run while it is busy: the stream ends after the 'end' event.
        $stream = Read-Sse "/api/tenants/contoso-test/runs/$runId/events"
        $stream | Should -Match 'event: log'
        $stream | Should -Match 'Maak 3 rijen'
        $stream | Should -Match 'event: end'
        $stream | Should -Match '"status":"success"'

        $run = Invoke-Api GET "/api/tenants/contoso-test/runs/$runId"
        $run.Json.run.status | Should -Be 'success'
        $run.Json.run.rowCount | Should -Be 3
        $run.Json.run.active | Should -BeFalse
        @($run.Json.events).Count | Should -BeGreaterThan 2

        $result = Invoke-Api GET "/api/tenants/contoso-test/runs/$runId/result"
        $result.Json.columns[0] | Should -Be 'Name'
        @($result.Json.rows).Count | Should -Be 3

        $csv = Invoke-Probe "/api/tenants/contoso-test/runs/$runId/export?format=csv" @{ 'X-JorShell-Token' = $token }
        $csv.StatusCode | Should -Be 200
        [string]$csv.Headers['Content-Disposition'] | Should -Match 'attachment; filename="contoso-test_test\.demo\.rows_\d{8}-\d{4}\.csv"'
        $xlsx = Invoke-Probe "/api/tenants/contoso-test/runs/$runId/export?format=xlsx" @{ 'X-JorShell-Token' = $token }
        [string]$xlsx.Headers['Content-Type'] | Should -Match 'spreadsheetml'
        (Invoke-Probe "/api/tenants/contoso-test/runs/$runId/export?format=pdf" @{ 'X-JorShell-Token' = $token }).StatusCode | Should -Be 400

        # A finished run replays its log and ends the stream at once.
        Read-Sse "/api/tenants/contoso-test/runs/$runId/events" | Should -Match 'event: end'
        (Invoke-Api POST "/api/tenants/contoso-test/runs/$runId/cancel").Status | Should -Be 409
        (Invoke-Api GET '/api/tenants/contoso-test/runs').Json.runs.runId | Should -Contain $runId
    }

    It 'stops a running run' {
        $start = Invoke-Api POST '/api/tenants/contoso-test/runs' @{ action = 'test.demo.rows'; parameters = @{ SleepSeconds = 40 } }
        $runId = $start.Json.run.runId
        Start-Sleep -Seconds 2
        (Invoke-Api POST "/api/tenants/contoso-test/runs/$runId/cancel").Status | Should -Be 202
        $status = $null
        foreach ($attempt in 1..60) {
            $status = (Invoke-Api GET "/api/tenants/contoso-test/runs/$runId").Json.run.status
            if ($status -ne 'running') { break }
            Start-Sleep -Milliseconds 500
        }
        $status | Should -Be 'cancelled'
    }

    It 'previews a destructive action, executes it after typing the tenant name and audits every step' {
        $body = @{ action = 'test.files.wipe'; parameters = @{ Names = 'a.txt,b.txt'; Box = $box } }
        $direct = Invoke-Api POST '/api/tenants/contoso-test/runs' $body
        $direct.Status | Should -Be 409
        $direct.Json.code | Should -Be 'preview-required'

        $start = Invoke-Api POST '/api/tenants/contoso-test/runs' ($body + @{ preview = $true })
        $start.Status | Should -Be 202
        $start.Json.run.whatIf | Should -BeTrue
        $previewId = $start.Json.run.runId
        $stream = Read-Sse "/api/tenants/contoso-test/runs/$previewId/events"
        $stream | Should -Match '"status":"planned"'
        $stream | Should -Match '"planned":2'
        @(Get-ChildItem -LiteralPath $box).Count | Should -Be 0

        $wrong = Invoke-Api POST '/api/tenants/contoso-test/runs' ($body + @{ previewRunId = $previewId; confirmation = 'contoso-test' })
        $wrong.Status | Should -Be 400
        $wrong.Json.code | Should -Be 'confirmation'

        $execute = Invoke-Api POST '/api/tenants/contoso-test/runs' ($body + @{ previewRunId = $previewId; confirmation = 'Contoso (test)' })
        $execute.Status | Should -Be 202
        $execute.Json.run.previewRunId | Should -Be $previewId
        $stream = Read-Sse "/api/tenants/contoso-test/runs/$($execute.Json.run.runId)/events"
        $stream | Should -Match '"done":2'
        (Get-ChildItem -LiteralPath $box).Name | Should -Be @('a.txt', 'b.txt')
        (Invoke-Api POST '/api/tenants/contoso-test/runs' ($body + @{ previewRunId = $previewId; confirmation = 'Contoso (test)' })).Json.code | Should -Be 'preview-used'

        $audit = Invoke-Api GET '/api/audit?tenant=contoso-test&kind=change,preview'
        $audit.Status | Should -Be 200
        $entries = @($audit.Json.entries | Where-Object action -EQ 'test.files.wipe')
        $entries.result | Should -Be @('Blocked', 'Success', 'Blocked', 'Success', 'Blocked')
        $entries[1].previewRunId | Should -Be $previewId
        $entries[3].whatIf | Should -BeTrue
        $entries[3].kind | Should -Be 'Preview'
        (Invoke-Api GET '/api/audit?result=blocked&search=wissen').Json.entries.result | Sort-Object -Unique | Should -Be 'Blocked'
        $limited = Invoke-Api GET '/api/audit?limit=1'
        @($limited.Json.entries).Count | Should -Be 1
        $limited.Json.truncated | Should -BeTrue
        (Invoke-Api GET '/api/audit?kind=geheim').Status | Should -Be 400
        (Invoke-Api GET '/api/audit?from=gisteren').Status | Should -Be 400
        (Invoke-Api GET '/api/audit?tenant=../x').Status | Should -Be 400
    }

    It 'asks for change permissions for one action only' {
        (Invoke-Api POST '/api/tenants/contoso-test/session' @{ access = 'change' }).Status | Should -Be 400
        (Invoke-Api POST '/api/tenants/contoso-test/session' @{ access = 'change'; action = 'test.demo.rows' }).Status | Should -Be 400
        (Invoke-Api POST '/api/tenants/contoso-test/session' @{ access = 'change'; action = 'test.demo.none' }).Status | Should -Be 404
    }

    It 'searches users and groups only with a sign-in, and checks the query' {
        $response = Invoke-Api GET '/api/tenants/contoso-test/directory?kind=group&q=sales'
        $response.Status | Should -Be 409
        $response.Json.code | Should -Be 'sign-in'
        $response.Json.error | Should -Match 'Meld je aan'
        (Invoke-Api GET '/api/tenants/contoso-test/directory?kind=device&q=sales').Status | Should -Be 400
        (Invoke-Api GET '/api/tenants/contoso-test/directory?kind=user&q=s').Status | Should -Be 400
        (Invoke-Api GET "/api/tenants/contoso-test/directory?kind=user&q=$('x' * 101)").Status | Should -Be 400
        (Invoke-Api GET '/api/tenants/onbekend/directory?kind=user&q=sales').Status | Should -Be 404
    }

    It 'shows a user overview only with a sign-in, and checks the user' {
        $response = Invoke-Api GET "/api/tenants/contoso-test/users/$([uri]::EscapeDataString('anna@contoso.example'))/overview"
        $response.Status | Should -Be 409
        $response.Json.code | Should -Be 'sign-in'
        (Invoke-Api GET '/api/tenants/contoso-test/users/anna/overview').Status | Should -Be 400
        (Invoke-Api GET "/api/tenants/contoso-test/users/$([uri]::EscapeDataString('a@b.example?x=1'))/overview").Status | Should -Be 400
        (Invoke-Api GET "/api/tenants/contoso-test/users/$([uri]::EscapeDataString('anna@contoso.example'))/overview?days=90").Status | Should -Be 400
        (Invoke-Api GET "/api/tenants/onbekend/users/$([uri]::EscapeDataString('anna@contoso.example'))/overview").Status | Should -Be 404
    }

    It 'lists the package library and refuses to remove an unknown package' {
        $list = Invoke-Api GET '/api/packages'
        $list.Status | Should -Be 200
        @($list.Json.packages).Count | Should -Be 0
        (Invoke-Api DELETE '/api/tenants/contoso-test/packages/bestaat-niet-1.0').Status | Should -Be 404
        (Invoke-Api DELETE '/api/tenants/onbekend/packages/x-1.0').Status | Should -Be 404
    }

    It 'tests an app-registration tenant in a child process' {
        $appTenant = $tenantBody.Clone()
        $appTenant.id = 'contoso-app'
        $appTenant.displayName = 'Contoso (apps)'
        $appTenant.tenantId = '22222222-2222-3333-4444-555555555555'
        $appTenant.authMode = 'app'
        $appTenant.apps = @{ reader = @{ appId = '22222222-0000-0000-0000-000000000001'; certThumbprint = ('C' * 40) } }
        (Invoke-Api POST '/api/tenants' $appTenant).Status | Should -Be 201

        (Invoke-Api POST '/api/tenants/contoso-app/session' @{}).Status | Should -Be 400
        $response = Invoke-Api POST '/api/tenants/contoso-app/test' @{ role = 'reader' }
        $response.Status | Should -Be 200
        $response.Json.ok | Should -BeTrue
        $response.Json.result.authMode | Should -Be 'app'
        $response.Json.result.roles[0].certificate.message | Should -Match 'staat niet in Cert'
        $response.Json.connection.services.graph.status | Should -Be 'error'
        # Searching uses the Reader app in the server process; its certificate is missing here.
        $search = Invoke-Api GET '/api/tenants/contoso-app/directory?kind=user&q=jan'
        $search.Status | Should -Be 502
        $search.Json.error | Should -Match 'staat niet in Cert'
        (Invoke-Api DELETE '/api/tenants/contoso-app' @{ confirm = 'Contoso (apps)' }).Status | Should -Be 200
    }

    It 'lists assessments and serves their reports as downloads' {
        $folder = New-Item -ItemType Directory -Path (Join-Path $dataPath 'contoso-test' 'assessments' '2026-12-10_101500') -Force
        $finding = [ordered]@{ id = 'ID-02'; category = 'Identiteit'; title = 'Beheerders zonder MFA'; severity = 'Critical'; status = 'Fail'; detail = '1 van de 2'; recommendation = 'MFA'; affectedObjects = @('Anna'); affectedCount = 1; reference = $null }
        $summary = [ordered]@{ score = 0; counts = [ordered]@{ Pass = 0; Fail = 1; Warning = 0; NotApplicable = 0; Error = 0 }; categories = @() }
        [ordered]@{ id = '2026-12-10_101500'; tenant = [ordered]@{ id = 'contoso-test' }; startedAt = '2026-12-10T09:15:00Z'; summary = $summary; comparison = $null; findings = @($finding) } |
            ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $folder 'assessment.json')
        [ordered]@{ id = '2026-12-10_101500'; tenant = 'contoso-test'; startedAt = '2026-12-10T09:15:00Z'; summary = $summary; comparison = $null } |
            ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $folder 'summary.json')
        Set-Content -LiteralPath (Join-Path $folder 'rapport.html') -Value '<!DOCTYPE html><title>x</title>'

        $list = Invoke-Api GET '/api/tenants/contoso-test/assessments'
        $list.Status | Should -Be 200
        @($list.Json.assessments).id | Should -Be @('2026-12-10_101500')
        $one = Invoke-Api GET '/api/tenants/contoso-test/assessments/2026-12-10_101500'
        $one.Status | Should -Be 200
        $one.Json.findings[0].id | Should -Be 'ID-02'

        $download = Invoke-WebRequest -Uri "$baseUrl/api/tenants/contoso-test/assessments/2026-12-10_101500/report?format=html" -Headers @{ 'X-JorShell-Token' = $token } -SkipHttpErrorCheck
        $download.StatusCode | Should -Be 200
        $download.Headers['Content-Disposition'] | Should -Match 'attachment; filename="contoso-test-assessment-2026-12-10_101500.html"'
        (Invoke-Api GET '/api/tenants/contoso-test/assessments/2026-12-10_101500/report?format=xlsx').Status | Should -Be 404
        (Invoke-Api GET '/api/tenants/contoso-test/assessments/2026-12-10_101500/report?format=exe').Status | Should -Be 400
        (Invoke-Api GET '/api/tenants/contoso-test/assessments/2026-12-10_10150x').Status | Should -Be 400
        (Invoke-Probe '/api/tenants/contoso-test/assessments/..%2F..%2Fx' @{ 'X-JorShell-Token' = $token }).StatusCode | Should -BeIn 400, 404
        (Invoke-Api GET '/api/tenants/contoso-test/assessments/2026-12-10_999999').Status | Should -Be 404
        (Invoke-Api GET '/api/tenants/onbekend/assessments').Status | Should -Be 404
        $audit = Invoke-Api GET '/api/audit?tenant=contoso-test&kind=admin&search=assessment'
        @($audit.Json.entries | Where-Object action -EQ 'jorshell.assessment.export').Count | Should -Be 1
    }

    It 'lists certificates without key material' {
        $response = Invoke-Api GET '/api/certificates'
        $response.Status | Should -Be 200
        foreach ($certificate in @($response.Json.certificates)) {
            $certificate.PSObject.Properties.Name | Should -Not -Contain 'PrivateKey'
            $certificate.PSObject.Properties.Name | Should -Not -Contain 'RawData'
        }
    }

    It 'only removes a tenant after typing its name' {
        (Invoke-Api DELETE '/api/tenants/contoso-test' @{ confirm = 'contoso' }).Status | Should -Be 400
        (Invoke-Api DELETE '/api/tenants/contoso-test' @{ confirm = 'Contoso (test)' }).Status | Should -Be 200
        @((Invoke-Api GET '/api/tenants').Json.tenants).Count | Should -Be 0
    }

    It 'only listens on the loopback address' {
        $listeners = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() |
            Where-Object Port -EQ $port
        $listeners | Should -Not -BeNullOrEmpty
        $listeners | ForEach-Object { [System.Net.IPAddress]::IsLoopback($_.Address) | Should -BeTrue }
    }
}
