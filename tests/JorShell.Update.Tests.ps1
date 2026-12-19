[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The GitHub mock reads its files from a global variable.')]
param()

# Releases, signatures and the updater. GitHub is mocked: no test downloads anything.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CHILD = '1'
    $savedEnvironment = @{}
    foreach ($name in 'JORSHELL_CONFIG_PATH', 'JORSHELL_DATA_PATH', 'JORSHELL_HOME') {
        $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
        [Environment]::SetEnvironmentVariable($name, $null)
    }
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force
    Import-Module (Join-Path $repoRoot 'build' 'JorShell.Release.psm1') -Force

    $keys = New-JorReleaseKeyPair
    $otherKeys = New-JorReleaseKeyPair
    $runningVersion = (Get-Module JorShell.Core).Version.ToString()
    $nextVersion = ([version]$runningVersion).Major.ToString() + '.' + (([version]$runningVersion).Minor + 1) + '.0'

    # A small source tree with every part of a release, and things that must stay out.
    function Add-SourceTree([string]$Path, [string]$Version, [string]$PublicKey) {
        $files = @{
            'Start-JorShell.ps1'                 = '# start'
            'README.md'                          = '# JorShell'
            'CHANGELOG.md'                       = "# Wijzigingen`n`n## $Version`n`n- Nieuw scherm.`n`n## 0.1.0`n`n- Oud."
            'src/JorShell.Core/JorShell.Core.psd1' = "@{ ModuleVersion = '$Version' }"
            'actions/demo/action.json'           = '{}'
            'assessment/collectors/a.ps1'        = '# a'
            'setup/JorShell.Setup.psm1'          = '# setup'
            'install/JorShell.ps1'               = '# launcher'
            'install/JorShell.ico'               = 'icon'
            'install/JorShellSplash.ps1'         = '# splash'
            'install/Install-JorShell.ps1'       = "param(`$Repository = '__JORSHELL_REPOSITORY__', `$PublicKey = '__JORSHELL_PUBLIC_KEY__')"
            'install/JorShell-Setup.cmd'         = "@echo off`nset `"REPO=__JORSHELL_REPOSITORY__`""
            'config/app-permissions.json'        = '{}'
            'config/modules.json'                = '{ "modules": [] }'
            'config/release-key.json'            = (@{ publicKey = $PublicKey } | ConvertTo-Json)
            'config/tenants.example.json'        = '{}'
            'config/roletemplates.example.json'  = '{}'
            'config/tenants.json'                = '{ "klant": "geheim" }'
            'config/jorshell.json'               = '{}'
            'data/audit/2026-12.jsonl'           = '{}'
            'frontend/dist/index.html'           = '<html></html>'
            'frontend/src/main.tsx'              = '// source'
            'tests/Some.Tests.ps1'               = '# test'
        }
        foreach ($entry in $files.GetEnumerator()) {
            $file = Join-Path $Path $entry.Key
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $file) -Force
            Set-Content -LiteralPath $file -Value $entry.Value
        }
    }

    # Serves a built release as GitHub would: the API answer and the assets.
    function Publish-FakeRelease([string]$OutputPath, [string]$Repository = 'jorraah/jorshell') {
        $base = "https://github.com/$Repository/releases/download/v$nextVersion"
        $assets = @(Get-ChildItem -LiteralPath $OutputPath -File | ForEach-Object { [pscustomobject]@{ name = $_.Name; browser_download_url = "$base/$($_.Name)" } })
        $global:fakeGitHub = @{ "https://api.github.com/repos/$Repository/releases/latest" = [System.Text.Encoding]::UTF8.GetBytes((@{ tag_name = "v$nextVersion"; assets = $assets } | ConvertTo-Json -Depth 4)) }
        foreach ($file in Get-ChildItem -LiteralPath $OutputPath -File) {
            $global:fakeGitHub["$base/$($file.Name)"] = $file.FullName
        }
    }

    function Switch-RunningRelease([string]$Root) {
        InModuleScope JorShell.Core -Parameters @{ Root = $Root } {
            param($Root)
            $script:JorRepoRoot = $Root
            $script:JorReleaseInfoCache = @{}
        }
    }
    $originalRoot = InModuleScope JorShell.Core { $script:JorRepoRoot }
}

AfterAll {
    InModuleScope JorShell.Core -Parameters @{ Root = $originalRoot } {
        param($Root)
        $script:JorRepoRoot = $Root
        $script:JorReleaseInfoCache = @{}
    }
    foreach ($entry in $savedEnvironment.GetEnumerator()) {
        [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value)
    }
    Remove-Item Env:\JORSHELL_CHILD -ErrorAction SilentlyContinue
    Remove-Variable -Name fakeGitHub -Scope Global -ErrorAction SilentlyContinue
}

Describe 'Release package' {
    BeforeAll {
        $source = Join-Path $TestDrive 'source'
        Add-SourceTree -Path $source -Version $nextVersion -PublicKey $keys.PublicKey
        $output = Join-Path $TestDrive 'out'
        $built = New-JorReleasePackage -Root $source -OutputPath $output -Repository 'jorraah/jorshell' -Commit 'abc123' -PrivateKey $keys.PrivateKey
        $unpacked = Join-Path $TestDrive 'unpacked'
        Expand-Archive -LiteralPath $built.Package -DestinationPath $unpacked
    }

    It 'contains the program, a release.json and nothing of the local configuration or data' {
        Test-Path (Join-Path $unpacked 'frontend' 'dist' 'index.html') | Should -BeTrue
        Test-Path (Join-Path $unpacked 'install' 'JorShell.ps1') | Should -BeTrue
        Test-Path (Join-Path $unpacked 'install' 'JorShell.ico') | Should -BeTrue
        Test-Path (Join-Path $unpacked 'install' 'JorShellSplash.ps1') | Should -BeTrue
        Test-Path (Join-Path $unpacked 'config' 'release-key.json') | Should -BeTrue
        foreach ($secret in 'config/tenants.json', 'config/jorshell.json', 'data', 'tests', 'frontend/src', 'install/Install-JorShell.ps1', 'install/JorShell-Setup.cmd') {
            Test-Path (Join-Path $unpacked $secret) | Should -BeFalse -Because "$secret hoort niet in een release"
        }
        $release = Get-Content (Join-Path $unpacked 'release.json') -Raw | ConvertFrom-Json
        $release.version | Should -Be $nextVersion
        $release.repository | Should -Be 'jorraah/jorshell'
        $release.commit | Should -Be 'abc123'
    }

    It 'writes a signed manifest with size, SHA-256 and the changelog of this version' {
        $manifestBytes = [System.IO.File]::ReadAllBytes($built.Manifest)
        $manifest = [System.Text.Encoding]::UTF8.GetString($manifestBytes) | ConvertFrom-Json
        $manifest.sha256 | Should -Be (Get-FileHash $built.Package -Algorithm SHA256).Hash.ToLowerInvariant()
        $manifest.size | Should -Be (Get-Item $built.Package).Length
        $manifest.notes | Should -Be '- Nieuw scherm.'
        $signature = Get-Content $built.Signature -Raw
        InModuleScope JorShell.Core -Parameters @{ Data = $manifestBytes; Signature = $signature; Key = $keys.PublicKey; Other = $otherKeys.PublicKey } {
            param($Data, $Signature, $Key, $Other)
            Test-JorReleaseSignature -Data $Data -Signature $Signature -PublicKey $Key | Should -BeTrue
            Test-JorReleaseSignature -Data $Data -Signature $Signature -PublicKey $Other | Should -BeFalse
            $tampered = [byte[]]$Data.Clone()
            $tampered[10] = $tampered[10] -bxor 1
            Test-JorReleaseSignature -Data $tampered -Signature $Signature -PublicKey $Key | Should -BeFalse
            Test-JorReleaseSignature -Data $Data -Signature 'geen-handtekening' -PublicKey $Key | Should -BeFalse
        }
    }

    It 'fills in the repository and public key of the installer' {
        $installer = Get-Content $built.Installer -Raw
        $installer | Should -Match ([regex]::Escape("'jorraah/jorshell'"))
        $installer | Should -Match ([regex]::Escape($keys.PublicKey))
        $installer | Should -Not -Match '__JORSHELL_'
        $setup = [System.IO.File]::ReadAllText($built.Setup)
        $setup | Should -Match 'REPO=jorraah/jorshell'
        $setup | Should -Not -Match '__JORSHELL_'
        $setup | Should -Not -Match '[^\r]\n'
    }

    It 'refuses to build without a public key' {
        $noKey = Join-Path $TestDrive 'nokey'
        Add-SourceTree -Path $noKey -Version $nextVersion -PublicKey 'x'
        Remove-Item (Join-Path $noKey 'config' 'release-key.json')
        { New-JorReleasePackage -Root $noKey -OutputPath (Join-Path $TestDrive 'out2') -Repository 'jorraah/jorshell' } | Should -Throw '*release-key.json*'
    }
}

Describe 'Installed release' {
    BeforeAll {
        # The running version, installed in <home>\app\<version> by Install-JorShell.ps1.
        $installHome = Join-Path $TestDrive 'home'
        $env:JORSHELL_HOME = $installHome
        $running = Join-Path $installHome 'app' $runningVersion
        $null = New-Item -ItemType Directory -Path (Join-Path $running 'config') -Force
        Set-Content (Join-Path $running 'release.json') (@{ version = $runningVersion; repository = 'jorraah/jorshell' } | ConvertTo-Json)
        Set-Content (Join-Path $running 'config' 'release-key.json') (@{ publicKey = $keys.PublicKey } | ConvertTo-Json)
        Set-Content (Join-Path $installHome 'app' 'current.txt') $runningVersion
        $null = New-Item -ItemType Directory -Path (Join-Path $installHome 'app' '0.1.0') -Force
        Switch-RunningRelease $running

        $source = Join-Path $TestDrive 'next'
        Add-SourceTree -Path $source -Version $nextVersion -PublicKey $keys.PublicKey
        $output = Join-Path $TestDrive 'next-out'
        $null = New-JorReleasePackage -Root $source -OutputPath $output -Repository 'jorraah/jorshell' -PrivateKey $keys.PrivateKey
    }

    AfterAll {
        Switch-RunningRelease $originalRoot
        Remove-Item Env:\JORSHELL_HOME -ErrorAction SilentlyContinue
    }

    BeforeEach {
        Publish-FakeRelease -OutputPath $output
        Mock Write-JorAudit -ModuleName JorShell.Core { }
        Mock Invoke-JorUpdateDownload -ModuleName JorShell.Core {
            if (-not $global:fakeGitHub.ContainsKey($Uri)) { throw "404 $Uri" }
            $item = $global:fakeGitHub[$Uri]
            if ($OutFile) { Copy-Item -LiteralPath $item -Destination $OutFile; return }
            if ($item -is [byte[]]) { return , $item }
            , [System.IO.File]::ReadAllBytes($item)
        }
        Remove-Item (Join-Path $installHome 'data' 'update-check.json') -ErrorAction SilentlyContinue
        Remove-Item (Join-Path $installHome 'data' 'runs-active') -Recurse -ErrorAction SilentlyContinue
    }

    It 'keeps configuration and data in the installation folder, outside the program' {
        $config = Get-JorConfig
        $config.Release.version | Should -Be $runningVersion
        $config.InstallHome | Should -Be $installHome
        $config.ConfigPath | Should -Be (Join-Path $installHome 'config')
        $config.DataPath | Should -Be (Join-Path $installHome 'data')
        $config.TenantsFile | Should -Be (Join-Path $installHome 'config' 'tenants.json')
        $config.ActionsPath | Should -Be (Join-Path $running 'actions')
    }

    It 'offers a newer signed release with its notes' {
        $status = Get-JorUpdateStatus -Force
        $status.installed | Should -BeTrue
        $status.available | Should -BeTrue
        $status.latestVersion | Should -Be $nextVersion
        $status.notes | Should -Be '- Nieuw scherm.'
        Test-Path (Join-Path $installHome 'data' 'update-check.json') | Should -BeTrue
        # The kept answer is used without asking GitHub again.
        $global:fakeGitHub = @{}
        (Get-JorUpdateStatus).available | Should -BeTrue
    }

    It 'asks GitHub again when the kept answer is from before JorShell started' {
        $cacheFile = Join-Path $installHome 'data' 'update-check.json'
        $null = New-Item -ItemType Directory -Path (Split-Path $cacheFile) -Force
        $before = [System.Diagnostics.Process]::GetCurrentProcess().StartTime.ToUniversalTime().AddMinutes(-1).ToString('o')
        @{ checkedAt = $before; repository = 'jorraah/jorshell'; version = '0.0.1' } | ConvertTo-Json | Set-Content $cacheFile
        (Get-JorUpdateStatus).latestVersion | Should -Be $nextVersion
    }

    It 'offers a prerelease only in the beta channel, never a draft, and keeps the channels apart' {
        # GitHub's list of releases: a newer draft, the prerelease, an older release.
        $latest = $global:fakeGitHub['https://api.github.com/repos/jorraah/jorshell/releases/latest']
        $prerelease = [System.Text.Encoding]::UTF8.GetString($latest) | ConvertFrom-Json
        $prerelease | Add-Member -NotePropertyName draft -NotePropertyValue $false
        $prerelease | Add-Member -NotePropertyName prerelease -NotePropertyValue $true
        $list = @(
            [pscustomobject]@{ tag_name = 'v99.0.0'; draft = $true; prerelease = $false; assets = @() }
            $prerelease
            [pscustomobject]@{ tag_name = 'v0.1.0'; draft = $false; prerelease = $false; assets = @() }
        )
        $global:fakeGitHub['https://api.github.com/repos/jorraah/jorshell/releases?per_page=30'] = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $list -Depth 5))
        $global:fakeGitHub.Remove('https://api.github.com/repos/jorraah/jorshell/releases/latest')
        $settingsFile = Join-Path $installHome 'config' 'jorshell.json'
        try {
            (Set-JorUpdateChannel -Channel beta -Confirm:$false).previousChannel | Should -Be 'stable'
            $status = Get-JorUpdateStatus -Force
            $status.channel | Should -Be 'beta'
            $status.message | Should -Not -BeLike '*mislukt*'
            $status.available | Should -BeTrue
            $status.latestVersion | Should -Be $nextVersion
            (Get-Content (Join-Path $installHome 'data' 'update-check.json') -Raw | ConvertFrom-Json).channel | Should -Be 'beta'

            # Back to stable: the kept beta answer does not count, GitHub is asked for the latest stable release.
            $null = Set-JorUpdateChannel -Channel stable -Confirm:$false
            $global:fakeGitHub['https://api.github.com/repos/jorraah/jorshell/releases/latest'] = $latest
            $status = Get-JorUpdateStatus
            $status.channel | Should -Be 'stable'
            Should -Invoke Invoke-JorUpdateDownload -ModuleName JorShell.Core -Times 1 -Exactly -ParameterFilter { $Uri -like '*/releases/latest' }
        }
        finally {
            Remove-Item "$settingsFile*" -ErrorAction SilentlyContinue
        }
    }

    It 'chooses the channel in jorshell.json, keeps the other settings and a backup, and audits it' {
        $settingsFile = Join-Path $installHome 'config' 'jorshell.json'
        $null = New-Item -ItemType Directory -Path (Split-Path $settingsFile) -Force
        Set-Content -LiteralPath $settingsFile -Value '{ "server": { "port": 9001 }, "retention": { "runDays": 30 } }'
        try {
            $result = Invoke-JorApiHandler -Name UpdateChannel -Body @{ channel = 'beta' }
            $result.StatusCode | Should -Be 200
            $result.Body.channel | Should -Be 'beta'
            $settings = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json
            $settings.server.port | Should -Be 9001
            $settings.retention.runDays | Should -Be 30
            $settings.updates.channel | Should -Be 'beta'
            (Get-Content -LiteralPath "$settingsFile.bak" -Raw | ConvertFrom-Json).PSObject.Properties.Name | Should -Not -Contain 'updates'
            (Get-JorConfig).Updates.Channel | Should -Be 'beta'
            Should -Invoke Write-JorAudit -ModuleName JorShell.Core -ParameterFilter { $Action -eq 'jorshell.update.channel' -and $Parameters.channel -eq 'beta' }
            (Invoke-JorApiHandler -Name UpdateChannel -Body @{ channel = 'Beta' }).StatusCode | Should -Be 400
        }
        finally {
            Remove-Item "$settingsFile*" -ErrorAction SilentlyContinue
        }
    }

    It 'ignores a release with a wrong signature' {
        $bad = Join-Path $TestDrive 'bad-out'
        Copy-Item $output $bad -Recurse
        $null = New-JorReleasePackage -Root (Join-Path $TestDrive 'next') -OutputPath $bad -Repository 'jorraah/jorshell' -PrivateKey $otherKeys.PrivateKey
        Publish-FakeRelease -OutputPath $bad
        $status = Get-JorUpdateStatus -Force
        $status.available | Should -BeFalse
        $status.message | Should -Match 'handtekening'
        { Install-JorUpdate -Confirm:$false } | Should -Throw '*handtekening*'
    }

    It 'refuses a package that does not match the manifest, and changes nothing' {
        $tampered = Join-Path $TestDrive 'tampered-out'
        Copy-Item $output $tampered -Recurse
        $zip = Get-ChildItem $tampered -Filter '*.zip'
        Compress-Archive -Path (Join-Path $TestDrive 'next' 'README.md') -DestinationPath $zip.FullName -Update
        Publish-FakeRelease -OutputPath $tampered
        { Install-JorUpdate -Confirm:$false } | Should -Throw
        (Get-Content (Join-Path $installHome 'app' 'current.txt') -Raw).Trim() | Should -Be $runningVersion
        Test-Path (Join-Path $installHome 'app' $nextVersion) | Should -BeFalse
        Should -Invoke Write-JorAudit -ModuleName JorShell.Core -ParameterFilter { $Result -eq 'Failed' }
    }

    It 'waits for busy runs' {
        $markers = New-Item -ItemType Directory -Path (Join-Path $installHome 'data' 'runs-active') -Force
        Set-Content (Join-Path $markers 'run.json') '{}'
        { Install-JorUpdate -Confirm:$false } | Should -Throw '*loopt nog*'
    }

    It 'installs the new version next to the current one and keeps the previous one' {
        $result = Install-JorUpdate -Confirm:$false
        $result.version | Should -Be $nextVersion
        $result.previousVersion | Should -Be $runningVersion
        (Get-Content (Join-Path $installHome 'app' 'current.txt') -Raw).Trim() | Should -Be $nextVersion
        (Get-Content (Join-Path $installHome 'app' 'previous.txt') -Raw).Trim() | Should -Be $runningVersion
        Test-Path (Join-Path $installHome 'app' $nextVersion 'Start-JorShell.ps1') | Should -BeTrue
        Test-Path (Join-Path $installHome 'JorShell.ps1') | Should -BeTrue
        Test-Path (Join-Path $installHome 'app' $runningVersion) | Should -BeTrue
        Test-Path (Join-Path $installHome 'app' '0.1.0') | Should -BeFalse
        Should -Invoke Write-JorAudit -ModuleName JorShell.Core -ParameterFilter { $Action -eq 'jorshell.update.install' -and $Result -eq 'Success' }
    }

    It 'marks a restart only when a new version is ready' {
        $restart = Invoke-JorApiHandler -Name Restart
        $restart.StatusCode | Should -Be 202
        (Get-Content (Join-Path $installHome 'restart.flag') -Raw).Trim() | Should -Be $nextVersion
        Remove-Item (Join-Path $installHome 'restart.flag')
        Set-Content (Join-Path $installHome 'app' 'current.txt') $runningVersion
        (Invoke-JorApiHandler -Name Restart).StatusCode | Should -Be 409
    }
}

Describe 'Repository checkout' {
    It 'does not look for updates and keeps its own folders' {
        $status = Get-JorUpdateStatus
        $status.installed | Should -BeFalse
        $status.message | Should -Match 'git pull'
        (Get-JorConfig).DataPath | Should -Be (Join-Path $originalRoot 'data')
        (Invoke-JorApiHandler -Name UpdateInstall).StatusCode | Should -Be 409
        (Invoke-JorApiHandler -Name Restart).StatusCode | Should -Be 409
    }

    It 'downloads only from GitHub over https' {
        InModuleScope JorShell.Core {
            Test-JorUpdateUri -Uri 'https://api.github.com/repos/a/b/releases/latest' | Should -BeTrue
            Test-JorUpdateUri -Uri 'https://objects.githubusercontent.com/x' | Should -BeTrue
            Test-JorUpdateUri -Uri 'http://api.github.com/repos/a/b' | Should -BeFalse
            Test-JorUpdateUri -Uri 'https://github.com.evil.example/x' | Should -BeFalse
            { Invoke-JorUpdateDownload -Uri 'https://example.com/x.zip' } | Should -Throw '*alleen van GitHub*'
        }
    }
}

Describe 'Launcher shortcuts' {
    BeforeAll {
        $launcherHome = Join-Path $TestDrive 'launcher'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $launcherHome 'app' '1.0.0' 'install'), (Join-Path $launcherHome 'pinned'), (Join-Path $launcherHome 'Desktop')
        Copy-Item -LiteralPath (Join-Path $repoRoot 'install' 'JorShell.ico') -Destination (Join-Path $launcherHome 'app' '1.0.0' 'install')
        Set-Content -LiteralPath (Join-Path $launcherHome 'app' '1.0.0' 'Start-JorShell.ps1') -Value 'exit 0'
        Set-Content -LiteralPath (Join-Path $launcherHome 'app' 'current.txt') -Value '1.0.0' -NoNewline
        # The launcher with its Start menu, taskbar and desktop folders inside the test drive.
        $source = Get-Content -LiteralPath (Join-Path $repoRoot 'install' 'JorShell.ps1') -Raw
        $redirected = $source -replace '(?m)^\$shortcutPath = .*$', '$shortcutPath = Join-Path $installHome ''JorShell.lnk''' `
            -replace '(?m)^\$desktopFolder = .*$', '$desktopFolder = Join-Path $installHome ''Desktop''' `
            -replace '(?m)^\$shortcutCopyFolders = .*$', '$shortcutCopyFolders = @((Join-Path $installHome ''pinned''), $desktopFolder)'
        ([regex]::Matches($redirected, '(?m)^\$(shortcutPath|desktopFolder|shortcutCopyFolders) = .*installHome')).Count | Should -Be 3
        $launcher = Join-Path $launcherHome 'JorShell.ps1'
        Set-Content -LiteralPath $launcher -Value $redirected -NoNewline
        $pwsh = (Get-Process -Id $PID).Path
        $wsh = New-Object -ComObject WScript.Shell
        $startMenu = Join-Path $launcherHome 'JorShell.lnk'
        $desktop = Join-Path $launcherHome 'Desktop' 'JorShell.lnk'
        $pinned = Join-Path $launcherHome 'pinned' 'JorShell.lnk'
    }

    It 'puts JorShell in the Start menu and on the desktop at install, started without a console' {
        & $pwsh -NoProfile -File $launcher -InstallShortcut
        $LASTEXITCODE | Should -Be 0
        foreach ($path in $startMenu, $desktop) {
            Test-Path -LiteralPath $path | Should -BeTrue
            $link = $wsh.CreateShortcut($path)
            $link.TargetPath | Should -BeLike '*\conhost.exe'
            $link.Arguments | Should -BeLike "*-WindowStyle Hidden -File `"$launcher`" -Hidden"
        }
    }

    It 'updates old shortcuts and pinned copies at a start, but brings no removed desktop shortcut back' {
        Remove-Item -LiteralPath $desktop
        foreach ($path in $startMenu, $pinned) {
            $old = $wsh.CreateShortcut($path)
            $old.TargetPath = $pwsh
            $old.Arguments = "-NoProfile -File `"$launcher`""
            $old.Save()
        }
        $other = $wsh.CreateShortcut((Join-Path $launcherHome 'pinned' 'Kladblok.lnk'))
        $other.TargetPath = Join-Path $env:SystemRoot 'notepad.exe'
        $other.Save()

        & $pwsh -NoProfile -File $launcher
        $LASTEXITCODE | Should -Be 0
        $wsh.CreateShortcut($startMenu).Arguments | Should -BeLike '*-Hidden'
        $wsh.CreateShortcut($pinned).Arguments | Should -BeLike '*-Hidden'
        $wsh.CreateShortcut((Join-Path $launcherHome 'pinned' 'Kladblok.lnk')).TargetPath | Should -BeLike '*\notepad.exe'
        Test-Path -LiteralPath $desktop | Should -BeFalse
    }
}

# Opens a real window for a moment; GitHub Actions (CI) has no desktop to show it on.
Describe 'Loading screen' -Skip:([bool]$env:CI) {
    It 'closes once JorShell is ready, and when the start stops' {
        $statusFile = Join-Path $TestDrive 'start-status.txt'
        $splashScript = Join-Path $repoRoot 'install' 'JorShellSplash.ps1'

        $splash = & $splashScript -StatusFile $statusFile -Version '1.0.0'
        $splash.Logo | Should -Exist
        Set-Content -LiteralPath $statusFile -Value 'Server starten...'
        $splash.Handle.AsyncWaitHandle.WaitOne(1500) | Should -BeFalse
        Set-Content -LiteralPath $statusFile -Value 'ready'
        $splash.Handle.AsyncWaitHandle.WaitOne(5000) | Should -BeTrue
        $splash.Shell.Streams.Error | Should -BeNullOrEmpty

        $stopped = & $splashScript -StatusFile (Join-Path $TestDrive 'none.txt')
        $stopped.Close = $true
        $stopped.Handle.AsyncWaitHandle.WaitOne(5000) | Should -BeTrue
    }

    It 'shows a failed start until a choice is made, past its time limit' {
        $statusFile = Join-Path $TestDrive 'start-status-error.txt'
        $splashScript = Join-Path $repoRoot 'install' 'JorShellSplash.ps1'

        # A time limit of 3 s: under load the error must still arrive before it (1 s was flaky).
        $splash = & $splashScript -StatusFile $statusFile -Version '1.0.0' -TimeoutSeconds 3
        Set-Content -LiteralPath $statusFile -Value '40 Acties laden...'
        $splash.LogFile = $statusFile
        $splash.Error = 'Vereiste module(s) ontbreken: Pode.'
        $splash.Handle.AsyncWaitHandle.WaitOne(4500) | Should -BeFalse
        $splash.Choice | Should -BeNullOrEmpty
        $splash.Close = $true
        $splash.Handle.AsyncWaitHandle.WaitOne(5000) | Should -BeTrue
        $splash.Shell.Streams.Error | Should -BeNullOrEmpty
    }
}
