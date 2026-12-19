# Shared test server for the integration, contract and end-to-end tests. Dot-source this file.
#
# Initialize-JorTestEnvironment builds a throwaway config/data/actions tree with fixture actions that need
# no tenant; -Seed adds two tenants, job profiles, an assessment and a dossier. Open-JorTestServer
# runs the real Pode server on it in a child process. Invoke-Probe, Invoke-Api and Read-Sse take
# the address and token from $baseUrl and $token of the caller (the Pester BeforeAll scope), as the
# integration tests always did.

Set-StrictMode -Version 3.0

$script:JorTestRepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

# The value the fixture action test.demo.secret hands out once; it must never show up anywhere else.
$script:JorTestSecretValue = 'Fixture-Geheim-7319!x'

function Initialize-JorTestEnvironment {
    <#
    .SYNOPSIS
        Creates config, data and actions folders with fixture actions under Path.
    .PARAMETER Path
        Empty or new folder (for example $TestDrive).
    .PARAMETER Features
        Feature flags to switch on or off in config/jorshell.json, for example @{ toolbox = $true }.
    .PARAMETER Seed
        Also add two tenants (contoso-test, fabrikam-test), job profiles, an assessment and an
        onboarding dossier, written by the JorShell.Core commands themselves.
    .OUTPUTS
        PSCustomObject with Root, ConfigPath, DataPath, ActionsPath, Box (folder test.files.wipe writes to)
        and SecretValue.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path,

        [hashtable]
        $Features,

        [switch]
        $Seed
    )

    $environment = [pscustomobject]@{
        Root        = $Path
        ConfigPath  = Join-Path $Path 'config'
        DataPath    = Join-Path $Path 'data'
        ActionsPath = Join-Path $Path 'actions'
        Box         = Join-Path $Path 'box'
        SecretValue = $script:JorTestSecretValue
    }
    foreach ($folder in $environment.ConfigPath, $environment.DataPath, $environment.ActionsPath, $environment.Box) {
        $null = New-Item -ItemType Directory -Path $folder -Force
    }

    $rowsScript = @'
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
    $testActions = [ordered]@{
        'test.demo.rows'  = @{ services = @(); parameters = $testParameters }
        'test.demo.graph' = @{ services = @('Graph'); parameters = $testParameters }
        'test.bad.action' = @{ services = @('Fax'); parameters = $testParameters }
    }
    foreach ($id in $testActions.Keys) {
        $folder = New-Item -ItemType Directory -Path (Join-Path $environment.ActionsPath $id) -Force
        $manifest = [ordered]@{ id = $id; name = "Test $id"; description = 'Test'; product = 'Entra ID'; category = 'Test'; risk = 'read'; supportsWhatIf = $false }
        foreach ($key in $testActions[$id].Keys) { $manifest[$key] = $testActions[$id][$key] }
        ConvertTo-Json -InputObject $manifest -Depth 6 | Set-Content -LiteralPath (Join-Path $folder 'action.json')
        Set-Content -LiteralPath (Join-Path $folder 'action.ps1') -Value $rowsScript
    }

    # A destructive action that creates files in a folder instead of changing a tenant.
    $folder = New-Item -ItemType Directory -Path (Join-Path $environment.ActionsPath 'test.files.wipe') -Force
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

    # A read action that hands out a secret once and publishes a file with its run.
    $folder = New-Item -ItemType Directory -Path (Join-Path $environment.ActionsPath 'test.demo.secret') -Force
    ConvertTo-Json -Depth 6 -InputObject ([ordered]@{
            id = 'test.demo.secret'; name = 'Account met wachtwoord'; description = 'Test'; product = 'Entra ID'; category = 'Test'; risk = 'read'; supportsWhatIf = $false; services = @()
            parameters = @()
        }) | Set-Content -LiteralPath (Join-Path $folder 'action.json')
    Set-Content -LiteralPath (Join-Path $folder 'action.ps1') -Value (@'
[CmdletBinding()]
param([Parameter(Mandatory)]$JorContext)
Write-JorLog -Message 'Account aanmaken'
Write-JorSecret -Target 'jan@contoso.example' -Name 'Tijdelijk wachtwoord' -Value '{0}'
$report = Join-Path ([System.IO.Path]::GetTempPath()) ('rapport-{{0}}.html' -f [guid]::NewGuid().ToString('n'))
Set-Content -LiteralPath $report -Value '<!DOCTYPE html><title>Rapport</title>'
Publish-JorRunFile -Path $report -Name 'rapport.html'
[pscustomobject]@{{ Name = 'jan@contoso.example'; Result = 'Aangemaakt' }}
'@ -f $script:JorTestSecretValue)

    # A tool of the Toolbox (manifest v2): checks a host the user fills in, without any network.
    $folder = New-Item -ItemType Directory -Path (Join-Path $environment.ActionsPath 'tool.demo.reach') -Force
    ConvertTo-Json -Depth 6 -InputObject ([ordered]@{
            id = 'tool.demo.reach'; name = 'Bereikbaarheid'; description = 'Test'; product = 'Toolbox'; category = 'Netwerk'; risk = 'read'
            kind = 'tool'; target = @('network'); network = @{ destinations = 'target' }; output = @{ type = 'checks' }
            parameters = @(@{ name = 'Target'; type = 'host'; label = 'Doel'; required = $true })
        }) | Set-Content -LiteralPath (Join-Path $folder 'action.json')
    Set-Content -LiteralPath (Join-Path $folder 'action.ps1') -Value @'
[CmdletBinding()]
param([Parameter(Mandatory)]$JorContext, [Parameter(Mandatory)][string]$Target)
Write-JorLog -Message "Controleer $Target"
$hostName = Assert-JorToolDestination -JorContext $JorContext -Destination $Target
New-JorCheckResult -Check 'demo.reach' -Target $hostName -Status Pass -Summary "$hostName is bekend." -Evidence @{ host = $hostName } -DurationMs 5
'@

    # The morning check without a tenant: five fixed signals (Fail, Warning, Pass, not checked, 51 items).
    $folder = New-Item -ItemType Directory -Path (Join-Path $environment.ActionsPath 'monitor.morningcheck') -Force
    ConvertTo-Json -Depth 6 -InputObject ([ordered]@{
            id = 'monitor.morningcheck'; name = 'Ochtendcheck'; description = 'Test'; product = 'Assessment'; category = 'Ochtendcheck'; risk = 'read'
            supportsWhatIf = $false; services = @(); parameters = @(); output = @{ type = 'checks' }; assessment = $false
        }) | Set-Content -LiteralPath (Join-Path $folder 'action.json')
    Set-Content -LiteralPath (Join-Path $folder 'action.ps1') -Value @'
[CmdletBinding()]
param([Parameter(Mandatory)]$JorContext)
$target = $JorContext.Tenant.primaryDomain
$evidence = { param($Items, [int]$Total = 0, $Reason = $null) @{ total = $Total; items = @($Items); truncated = $false; notChecked = [bool]$Reason; reason = $Reason } }
New-JorCheckResult -Check 'morning.forwarding' -Target $target -Status Fail -Summary '1 mailbox(en) sturen door naar buiten.' -Evidence (& $evidence @(@{ key = 'piet@contoso.example|lek@extern.example'; upn = 'piet@contoso.example'; displayName = 'Piet'; target = 'lek@extern.example'; keepsCopy = $true }) 1)
New-JorCheckResult -Check 'morning.riskyusers' -Target $target -Status Info -Summary 'Niet gecontroleerd: Vraagt Entra ID P2.' -Evidence (& $evidence @() 0 'Vraagt Entra ID P2.')
New-JorCheckResult -Check 'morning.expiring' -Target $target -Status Pass -Summary 'Niets gevonden.' -Evidence ((& $evidence @() 0) + @{ problems = @() })
New-JorCheckResult -Check 'morning.noncompliant' -Target $target -Status Warning -Summary '51 apparaat/apparaten niet compliant.' -Evidence (& $evidence @(1..50 | ForEach-Object { @{ key = "d$_"; id = "d$_"; deviceName = ('PC-{0:D2}' -f $_); upn = 'piet@contoso.example'; operatingSystem = 'Windows'; lastSyncDateTime = '2026-12-01T08:00:00Z' } }) 51)
New-JorCheckResult -Check 'morning.licenses' -Target $target -Status Pass -Summary 'Niets gevonden.' -Evidence (& $evidence @() 0)
'@

    if ($Features) {
        ConvertTo-Json -InputObject @{ features = $Features } | Set-Content -LiteralPath (Join-Path $environment.ConfigPath 'jorshell.json')
    }
    if ($Seed) {
        Add-JorTestSeed -Environment $environment
    }
    $environment
}

function Add-JorTestSeed {
    <#
    .SYNOPSIS
        Writes tenants, job profiles, an assessment and a dossier with the JorShell.Core commands.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Environment
    )

    $saved = @{ Config = $env:JORSHELL_CONFIG_PATH; Data = $env:JORSHELL_DATA_PATH }
    $env:JORSHELL_CONFIG_PATH = $Environment.ConfigPath
    $env:JORSHELL_DATA_PATH = $Environment.DataPath
    try {
        if (-not (Get-Module -Name JorShell.Core)) {
            Import-Module (Join-Path $script:JorTestRepoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1')
        }
        foreach ($tenant in (Get-JorTestTenantBody), (Get-JorTestTenantBody -Id 'fabrikam-test' -DisplayName 'Fabrikam (test)' -TenantId '33333333-2222-3333-4444-555555555555' -Domain 'fabrikam.example' -Color '#22C55E')) {
            $null = Add-JorTenant -InputObject $tenant
        }

        [ordered]@{
            tenants = [ordered]@{
                'contoso-test' = [ordered]@{
                    defaults = [ordered]@{ onboardingChecklist = @('Laptop klaarzetten'); offboardingChecklist = @('Laptop innemen') }
                    profiles = @([ordered]@{ id = 'verkoop'; name = 'Verkoop'; checklist = @('CRM-account aanvragen') })
                }
            }
        } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $Environment.ConfigPath 'roletemplates.json')

        # A real assessment as 0.26 writes it (tests/fixtures/0.26), with a stand-in report.
        $assessments = Join-Path $Environment.DataPath 'contoso-test' 'assessments'
        $null = New-Item -ItemType Directory -Path $assessments -Force
        Copy-Item -LiteralPath (Join-Path $script:JorTestRepoRoot 'tests' 'fixtures' '0.26' 'data' 'contoso-test' 'assessments' '2026-12-13_154453') -Destination $assessments -Recurse
        Set-Content -LiteralPath (Join-Path $assessments '2026-12-13_154453' 'rapport.html') -Value '<!DOCTYPE html><title>Assessment</title>'

        $null = New-JorDossier -Tenant 'contoso-test' -Kind onboarding -Values @{ FirstName = 'Jan'; LastName = 'Jansen'; StartDate = '2027-01-04'; RoleTemplate = 'verkoop'; Ticket = 'INC-7' } -Confirm:$false
    }
    finally {
        $env:JORSHELL_CONFIG_PATH = $saved.Config
        $env:JORSHELL_DATA_PATH = $saved.Data
    }
}

function Get-JorTestTenantBody {
    <#
    .SYNOPSIS
        The body of a tenant profile as the frontend sends it (own-account sign-in).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$Id = 'contoso-test',
        [string]$DisplayName = 'Contoso (test)',
        [string]$TenantId = '11111111-2222-3333-4444-555555555555',
        [string]$Domain = 'contoso.example',
        [string]$Color = '#3B82F6'
    )

    @{
        id            = $Id
        displayName   = $DisplayName
        tenantId      = $TenantId
        primaryDomain = $Domain
        initialDomain = ('{0}.onmicrosoft.com' -f ($Id -replace '-', ''))
        accentColor   = $Color
        isHybrid      = $false
    }
}

function Open-JorTestServer {
    <#
    .SYNOPSIS
        Starts the real JorShell server on an environment in a child pwsh process and waits until it answers.
    .OUTPUTS
        PSCustomObject with Process, Port, Token, BaseUrl and Environment.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Environment,

        [int]
        $PreferredPort = 18765,

        [string]
        $FrontendPath
    )

    $port = Find-JorFreePort -PreferredPort $PreferredPort
    $token = New-JorSessionToken
    $frontend = if ($FrontendPath) { " -FrontendPath '$FrontendPath'" } else { '' }
    $script = @"
`$env:JORSHELL_DATA_PATH = '$($Environment.DataPath)'
`$env:JORSHELL_CONFIG_PATH = '$($Environment.ConfigPath)'
`$env:JORSHELL_ACTIONS_PATH = '$($Environment.ActionsPath)'
Import-Module '$((Join-Path $script:JorTestRepoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1'))'
Start-JorShellServer -Port $port -Token '$token'$frontend
"@
    $scriptFile = Join-Path $Environment.Root 'start-server.ps1'
    Set-Content -LiteralPath $scriptFile -Value $script
    $process = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList '-NoProfile', '-NonInteractive', '-File', $scriptFile -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $Environment.Root 'server.out') -RedirectStandardError (Join-Path $Environment.Root 'server.err')

    $baseUrl = "http://127.0.0.1:$port"
    $ready = $false
    foreach ($attempt in 1..120) {
        try {
            $null = Invoke-WebRequest -Uri "$baseUrl/api/health" -Headers @{ 'X-JorShell-Token' = $token } -TimeoutSec 1
            $ready = $true
            break
        }
        catch {
            if ($process.HasExited) { break }
            Start-Sleep -Milliseconds 500
        }
    }
    if (-not $ready) {
        Close-JorTestServer -Server ([pscustomobject]@{ Process = $process })
        throw "Testserver startte niet: $(Get-Content -LiteralPath (Join-Path $Environment.Root 'server.err') -Raw)"
    }
    [pscustomobject]@{ Process = $process; Port = $port; Token = $token; BaseUrl = $baseUrl; Environment = $Environment }
}

function Close-JorTestServer {
    <#
    .SYNOPSIS
        Stops a test server and the run processes it started.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        $Server
    )

    $process = $Server.Process
    if (-not $process -or $process.HasExited -or -not $PSCmdlet.ShouldProcess("testserver $($process.Id)", 'Stoppen')) {
        return
    }
    Get-CimInstance -ClassName Win32_Process -Filter "ParentProcessId=$($process.Id)" -ErrorAction SilentlyContinue |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
}

function Invoke-Probe {
    <#
    .SYNOPSIS
        A raw request to the test server ($baseUrl of the caller), without failing on an error status.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]
        $Path,

        [Parameter(Position = 1)]
        [hashtable]
        $Headers = @{},

        [string]
        $BaseUrl = $baseUrl
    )

    Invoke-WebRequest -Uri "$BaseUrl$Path" -Headers $Headers -SkipHttpErrorCheck -MaximumRedirection 0 -TimeoutSec 5
}

function Invoke-Api {
    <#
    .SYNOPSIS
        An API call with the session token and the CSRF header; returns Status, Json and Raw.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]
        $Method,

        [Parameter(Mandatory, Position = 1)]
        [string]
        $Path,

        [Parameter(Position = 2)]
        $Body,

        [switch]
        $NoCsrfHeader,

        [string]
        $BaseUrl = $baseUrl,

        [string]
        $Token = $token
    )

    $headers = @{ 'X-JorShell-Token' = $Token }
    if (-not $NoCsrfHeader) { $headers['X-Requested-With'] = 'JorShell' }
    $request = @{ Uri = "$BaseUrl$Path"; Method = $Method; Headers = $headers; SkipHttpErrorCheck = $true; TimeoutSec = 60 }
    if ($null -ne $Body) {
        $request.Body = [System.Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 10))
        $request.ContentType = 'application/json; charset=utf-8'
    }
    $response = Invoke-WebRequest @request
    $content = if ($response.Content -is [byte[]]) { [System.Text.Encoding]::UTF8.GetString($response.Content) } else { $response.Content }
    [pscustomobject]@{
        Status      = [int]$response.StatusCode
        Json        = if ($content -and [string]$response.Headers['Content-Type'] -match 'json') { $content | ConvertFrom-Json } else { $null }
        Raw         = $content
        ContentType = [string]$response.Headers['Content-Type']
        Headers     = $response.Headers
    }
}

function Read-Sse {
    <#
    .SYNOPSIS
        Reads a Server-Sent Events stream of the test server until the server closes it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]
        $Path,

        [string]
        $BaseUrl = $baseUrl,

        [string]
        $Token = $token
    )

    $client = [System.Net.Http.HttpClient]::new()
    $client.Timeout = [timespan]::FromSeconds(60)
    try {
        $request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, "$BaseUrl$Path")
        $request.Headers.Add('X-JorShell-Token', $Token)
        $request.Headers.Add('Accept', 'text/event-stream')
        $response = $client.SendAsync($request).GetAwaiter().GetResult()
        $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    }
    finally {
        $client.Dispose()
    }
}
