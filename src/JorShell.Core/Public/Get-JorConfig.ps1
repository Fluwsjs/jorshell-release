function Get-JorConfig {
    <#
    .SYNOPSIS
        Returns the effective JorShell configuration.
    .DESCRIPTION
        Combines built-in defaults with config/jorshell.json and returns paths and settings.
        The config, data and actions folders can be redirected with the JORSHELL_CONFIG_PATH,
        JORSHELL_DATA_PATH, JORSHELL_ACTIONS_PATH and JORSHELL_COLLECTORS_PATH environment variables, for tests or headless hosts such as a
        scheduled task. No secrets are ever read from or written to these files.

        An installed release (a release.json next to Start-JorShell.ps1) keeps its configuration
        and data outside the program folder, so an update never touches them: in JORSHELL_HOME,
        or else %LOCALAPPDATA%\JorShell (config and data subfolders). A repository checkout
        keeps using its own config and data folders.
    .OUTPUTS
        PSCustomObject with Version, RootPath, Release, InstallHome, ConfigPath, DataPath, ActionsPath, CollectorsPath, AuditPath, ActiveRunsPath, RoleTemplatesFile,
        LogPath, TempPath, TenantsFile, AppPermissionsFile, Server settings, Retention (RunDays, OffboardingDays),
        Updates (Channel: stable or beta) and Features (flag name -> bool, see Test-JorFeature).
    .EXAMPLE
        (Get-JorConfig).AuditPath

        Returns the folder that holds the monthly audit log files.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $root = $script:JorRepoRoot
    $release = Get-JorReleaseInfo
    $installHome = if ($release) { Get-JorInstallHome } else { $null }
    $defaultConfig = if ($installHome) { Join-Path $installHome 'config' } else { Join-Path $root 'config' }
    $defaultData = if ($installHome) { Join-Path $installHome 'data' } else { Join-Path $root 'data' }
    $configPath = if ($env:JORSHELL_CONFIG_PATH) { $env:JORSHELL_CONFIG_PATH } else { $defaultConfig }
    $dataPath = if ($env:JORSHELL_DATA_PATH) { $env:JORSHELL_DATA_PATH } else { $defaultData }
    $actionsPath = if ($env:JORSHELL_ACTIONS_PATH) { $env:JORSHELL_ACTIONS_PATH } else { Join-Path $root 'actions' }
    $collectorsPath = if ($env:JORSHELL_COLLECTORS_PATH) { $env:JORSHELL_COLLECTORS_PATH } else { Join-Path $root 'assessment' 'collectors' }

    $settings = @{
        server    = @{
            port = 8765
        }
        # Days before Clear-JorRunHistory removes runs and logs, and offboarding snapshots; months for
        # assessments and their snapshots (0 = never).
        retention = @{
            runDays          = 90
            offboardingDays  = 365
            assessmentMonths = 12
        }
        # Release channel of the updater (docs/adr/0001-releasekanalen.md).
        updates   = @{
            channel = 'stable'
        }
        # Overrides of feature flags (docs/adr/0003-feature-flags.md): name -> true or false.
        features  = @{}
    }

    $settingsFile = Join-Path $configPath 'jorshell.json'
    if (Test-Path -LiteralPath $settingsFile) {
        try {
            $fromFile = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json -AsHashtable
        }
        catch {
            throw "Configuratiebestand '$settingsFile' bevat geen geldige JSON: $($_.Exception.Message)"
        }
        if ($fromFile -is [System.Collections.IDictionary]) {
            $settings = Merge-JorHashtable -Base $settings -Override $fromFile
        }
    }

    $port = 0
    if (-not [int]::TryParse([string]$settings.server.port, [ref]$port) -or $port -lt 1024 -or $port -gt 65535) {
        throw "Ongeldige poort '$($settings.server.port)' in '$settingsFile'. Gebruik een waarde tussen 1024 en 65535."
    }

    $retention = @{}
    foreach ($key in 'runDays', 'offboardingDays') {
        $days = 0
        if (-not [int]::TryParse([string]$settings.retention[$key], [ref]$days) -or $days -lt 0 -or $days -gt 3650) {
            throw "Ongeldige waarde retention.$key '$($settings.retention[$key])' in '$settingsFile'. Gebruik 0 (nooit opruimen) tot en met 3650 dagen."
        }
        $retention[$key] = $days
    }
    $months = 0
    if (-not [int]::TryParse([string]$settings.retention['assessmentMonths'], [ref]$months) -or $months -lt 0 -or $months -gt 120) {
        throw "Ongeldige waarde retention.assessmentMonths '$($settings.retention['assessmentMonths'])' in '$settingsFile'. Gebruik 0 (nooit opruimen) tot en met 120 maanden."
    }

    $channel = if ($settings.updates -is [System.Collections.IDictionary]) { [string]$settings.updates['channel'] } else { '' }
    if ($channel -notin 'stable', 'beta') {
        throw "Ongeldig updatekanaal '$channel' in '$settingsFile'. Gebruik 'stable' of 'beta'."
    }
    $channel = $channel.ToLowerInvariant()
    if ($null -ne $settings.features -and $settings.features -isnot [System.Collections.IDictionary]) {
        throw "Ongeldige waarde features in '$settingsFile'. Gebruik een object met per flag true of false."
    }
    # A repository checkout has no release channel: it gets the flags of the beta channel.
    $features = Resolve-JorFeature -Channel $(if ($release) { $channel } else { 'beta' }) -Override $settings.features -SettingsFile $settingsFile

    [pscustomobject]@{
        Version     = $MyInvocation.MyCommand.Module.Version.ToString()
        RootPath    = $root
        # Installed release: where it came from (release.json); $null for a repository checkout.
        Release     = $release
        InstallHome = $installHome
        ConfigPath  = $configPath
        DataPath    = $dataPath
        ActionsPath = $actionsPath
        # Collectors of the tenant assessment (Invoke-JorAssessment).
        CollectorsPath = $collectorsPath
        AuditPath   = Join-Path $dataPath 'audit'
        LogPath     = Join-Path $dataPath 'logs'
        TempPath    = Join-Path $dataPath 'tmp'
        # Markers of runs that have not finished yet (see Repair-JorInterruptedRun).
        ActiveRunsPath = Join-Path $dataPath 'runs-active'
        TenantsFile = Join-Path $configPath 'tenants.json'
        # Job profiles of the onboarding workflow, per tenant (see Get-JorRoleTemplate).
        RoleTemplatesFile = Join-Path $configPath 'roletemplates.json'
        # Part of the product, not of the local configuration: never redirected.
        AppPermissionsFile = Join-Path $root 'config' 'app-permissions.json'
        Server      = [pscustomobject]@{
            Address = '127.0.0.1'
            Port    = $port
        }
        Retention   = [pscustomobject]@{
            RunDays         = $retention.runDays
            OffboardingDays = $retention.offboardingDays
            AssessmentMonths = $months
        }
        Updates     = [pscustomobject]@{
            Channel = $channel
        }
        Features    = $features
        # Branding of the assessment report (companyName, accentColor), passed on unchecked:
        # a typo must not block the app; the report checks it (Get-JorReportStyle).
        Report      = $settings['report']
    }
}
