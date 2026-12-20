[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper that writes a shortcut in TestDrive.')]
param()

# The icon of the shortcuts (install/JorShell.ps1): a new logo reaches shortcuts made by an older
# version. Only the functions of the launcher are loaded (from its syntax tree), so nothing starts;
# the shortcuts are real .lnk files in TestDrive, never the Start menu or desktop of this computer.
BeforeAll {
    $launcher = Join-Path (Split-Path -Parent $PSScriptRoot) 'install' 'JorShell.ps1'
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($launcher, [ref]$null, [ref]$null)
    foreach ($definition in $ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
        . ([scriptblock]::Create($definition.Extent.Text))
    }
    $wsh = New-Object -ComObject WScript.Shell

    function New-TestShortcut([string]$Path, [string]$Arguments, [string]$Icon) {
        $shortcut = $wsh.CreateShortcut($Path)
        $shortcut.TargetPath = Join-Path $env:SystemRoot 'System32' 'conhost.exe'
        $shortcut.Arguments = $Arguments
        if ($Icon) { $shortcut.IconLocation = "$Icon,0" }
        $shortcut.Save()
    }
}

Describe 'The icon of the JorShell shortcuts' {
    BeforeEach {
        $folder = New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid())) -Force
        $source = Join-Path $folder 'source.ico'
        Set-Content -LiteralPath $source -Value 'nieuw logo' -NoNewline
        Set-Content -LiteralPath (Join-Path $folder 'JorShell.ico') -Value 'oud logo' -NoNewline
        Set-Content -LiteralPath (Join-Path $folder 'JorShell-00000000.ico') -Value 'ouder logo' -NoNewline
    }

    It 'keeps the icon under a name with its hash and removes older icons' {
        $icon = Sync-LauncherIcon -InstallHome $folder -Source $source
        $hash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.Substring(0, 8).ToLowerInvariant()
        $icon | Should -Be (Join-Path $folder "JorShell-$hash.ico")
        Get-Content -LiteralPath $icon -Raw | Should -Be 'nieuw logo'
        @(Get-ChildItem -LiteralPath $folder -Filter 'JorShell*.ico').Name | Should -Be @("JorShell-$hash.ico")
        Sync-LauncherIcon -InstallHome $folder -Source $source | Should -Be $icon
    }

    It 'does nothing without the icon of the current version' {
        Sync-LauncherIcon -InstallHome $folder -Source (Join-Path $folder 'ontbreekt.ico') | Should -BeNullOrEmpty
        Test-Path -LiteralPath (Join-Path $folder 'JorShell.ico') | Should -BeTrue
    }

    It 'gives the JorShell shortcuts the new icon, and leaves other shortcuts alone' {
        $launcherPath = Join-Path $folder 'JorShell.ps1'
        $startMenu = Join-Path $folder 'JorShell.lnk'
        $desktop = New-Item -ItemType Directory -Path (Join-Path $folder 'Bureaublad') -Force
        $taskbar = New-Item -ItemType Directory -Path (Join-Path $folder 'Taakbalk') -Force
        $old = Join-Path $folder 'JorShell.ico'
        New-TestShortcut $startMenu "-File `"$launcherPath`" -Hidden" $old
        New-TestShortcut (Join-Path $taskbar 'JorShell.lnk') "-File `"$launcherPath`" -Hidden" $old
        New-TestShortcut (Join-Path $desktop 'Iets anders.lnk') '-File "C:\iets\anders.ps1"' $old

        $icon = Sync-LauncherIcon -InstallHome $folder -Source $source
        $shortcuts = Get-LauncherShortcut -Shell $wsh -StartMenuShortcut $startMenu -CopyFolders @($desktop, $taskbar, (Join-Path $folder 'bestaat-niet')) -Launcher $launcherPath
        $shortcuts | Should -Be @($startMenu, (Join-Path $taskbar 'JorShell.lnk'))
        Sync-ShortcutIcon -Shell $wsh -Path $shortcuts -Icon $icon | Should -BeTrue
        $wsh.CreateShortcut($startMenu).IconLocation | Should -Be "$icon,0"
        $wsh.CreateShortcut((Join-Path $taskbar 'JorShell.lnk')).IconLocation | Should -Be "$icon,0"
        $wsh.CreateShortcut((Join-Path $desktop 'Iets anders.lnk')).IconLocation | Should -Be "$old,0"

        # The next start finds nothing to change: no refresh of Explorer.
        Sync-ShortcutIcon -Shell $wsh -Path $shortcuts -Icon $icon | Should -BeFalse
    }
}
