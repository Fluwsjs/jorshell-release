[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
param()

# Feature flags (docs/adr/0003-feature-flags.md) and the update channel in jorshell.json.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CONFIG_PATH = Join-Path $TestDrive 'config'
    $env:JORSHELL_DATA_PATH = Join-Path $TestDrive 'data'
    $null = New-Item -ItemType Directory -Path $env:JORSHELL_CONFIG_PATH -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    $settingsFile = Join-Path $env:JORSHELL_CONFIG_PATH 'jorshell.json'

    function Write-TestSetting([hashtable]$Settings) {
        ConvertTo-Json -InputObject $Settings -Depth 5 | Set-Content -LiteralPath $settingsFile
    }
}

AfterAll {
    Remove-Item Env:\JORSHELL_CONFIG_PATH, Env:\JORSHELL_DATA_PATH -ErrorAction SilentlyContinue
}

Describe 'Feature flags' {
    BeforeEach {
        InModuleScope JorShell.Core {
            $script:JorFeatureRegistry = [ordered]@{
                toolbox  = @{ Description = 'Werkruimte Toolbox'; Stable = $false; Beta = $true }
                runbooks = @{ Description = 'Werkruimte Runbooks'; Stable = $false; Beta = $false }
            }
            $script:JorFeatureWarned = @{}
        }
        Remove-Item -LiteralPath $settingsFile -ErrorAction SilentlyContinue
        Mock Write-JorLog { } -ModuleName JorShell.Core
    }

    AfterAll {
        InModuleScope JorShell.Core { $script:JorFeatureRegistry = [ordered]@{} }
    }

    It 'gives a repository checkout the defaults of the beta channel' {
        $config = Get-JorConfig
        $config.Updates.Channel | Should -Be 'stable'
        $config.Features['toolbox'] | Should -BeTrue
        $config.Features['runbooks'] | Should -BeFalse
        Test-JorFeature -Name toolbox | Should -BeTrue
    }

    It 'follows the update channel of an installed release' -ForEach @(
        @{ Channel = 'stable'; Toolbox = $false }
        @{ Channel = 'beta'; Toolbox = $true }
    ) {
        Mock Get-JorReleaseInfo { [pscustomobject]@{ version = '0.27.0' } } -ModuleName JorShell.Core
        Mock Get-JorInstallHome { $TestDrive } -ModuleName JorShell.Core
        Write-TestSetting @{ updates = @{ channel = $Channel } }
        $config = Get-JorConfig
        $config.Updates.Channel | Should -Be $Channel
        $config.Features['toolbox'] | Should -Be $Toolbox
    }

    It 'takes an override from jorshell.json' {
        Write-TestSetting @{ features = @{ toolbox = $false; runbooks = $true } }
        Test-JorFeature -Name toolbox | Should -BeFalse
        Test-JorFeature -Name runbooks | Should -BeTrue
    }

    It 'skips an unknown flag with one warning in the log' {
        Write-TestSetting @{ features = @{ later = $true } }
        $null = Get-JorConfig
        $features = (Get-JorConfig).Features
        @($features.Keys) | Should -Be @('toolbox', 'runbooks')
        Should -Invoke Write-JorLog -ModuleName JorShell.Core -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warn' -and $Message -like "*'later'*" }
    }

    It 'refuses <Name>' -ForEach @(
        @{ Name = 'a flag that is not true or false'; Settings = @{ features = @{ toolbox = 'ja' } }; Message = '*features.toolbox*true of false*' }
        @{ Name = 'features that are no object'; Settings = @{ features = 'toolbox' }; Message = '*features*object*' }
        @{ Name = 'an unknown update channel'; Settings = @{ updates = @{ channel = 'nightly' } }; Message = "*updatekanaal 'nightly'*" }
    ) {
        Write-TestSetting $Settings
        { Get-JorConfig } | Should -Throw -ExpectedMessage $Message
    }

    It 'refuses a flag that is not registered in Test-JorFeature' {
        { Test-JorFeature -Name onbekend } | Should -Throw -ExpectedMessage "*Onbekende feature flag 'onbekend'*"
    }

    It 'has no flags yet, so 0.26 settings give an empty set' {
        InModuleScope JorShell.Core { $script:JorFeatureRegistry = [ordered]@{} }
        (Get-JorConfig).Features.Count | Should -Be 0
    }
}
