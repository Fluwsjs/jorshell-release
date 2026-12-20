#Requires -Version 7.4
<#
.SYNOPSIS
    Starts the installed JorShell, and starts it again after an update from the app.
.DESCRIPTION
    Lives in the installation folder (%LOCALAPPDATA%\JorShell) and is placed there by
    Install-JorShell.ps1; every update replaces it. It starts the version named in
    app\current.txt. When that version stops to restart after an update (exit code 75), the new
    version starts with the same session, so the open browser tab carries on.
    Opened from an older shortcut (one with a console), it rewrites that shortcut and its copies
    on the taskbar and desktop, and starts itself again without the console. Opened from the
    windowless shortcut, it gives those shortcuts the icon of the current version when that changed.
.PARAMETER Rollback
    Go back to the previous version (app\previous.txt) and start it.
.PARAMETER NoBrowser
    Do not open the JorShell window; the sign-in link is printed in the console.
.PARAMETER Hidden
    Started from the Start menu without a console window: a loading screen shows the start, a
    problem at the start is shown in a message box. JorShell stops when its window is closed.
.PARAMETER InstallShortcut
    Only create or update the shortcuts in the Start menu and on the desktop (Install-JorShell.ps1 uses this).
.EXAMPLE
    & "$env:LOCALAPPDATA\JorShell\JorShell.ps1"
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive launcher; output is meant for the console.')]
[CmdletBinding()]
param(
    [switch]
    $Rollback,

    [switch]
    $NoBrowser,

    [switch]
    $Hidden,

    [switch]
    $InstallShortcut
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$installHome = $PSScriptRoot
$appPath = Join-Path $installHome 'app'
$currentFile = Join-Path $appPath 'current.txt'
$previousFile = Join-Path $appPath 'previous.txt'

function Get-VersionFromFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $value = (Get-Content -LiteralPath $Path -Raw).Trim()
    if ($value -notmatch '^[0-9]+(\.[0-9]+){1,3}$' -or -not (Test-Path -LiteralPath (Join-Path $appPath $value 'Start-JorShell.ps1'))) {
        return $null
    }
    $value
}

function Get-HiddenStart {
    # PowerShell from the Store lives in a folder per version; its alias keeps working after updates.
    $alias = Join-Path $env:LOCALAPPDATA 'Microsoft' 'WindowsApps' 'pwsh.exe'
    $shell = if ($pwsh -like '*\WindowsApps\*' -and (Test-Path -LiteralPath $alias)) { $alias } else { $pwsh }
    # conhost: a classic console that -WindowStyle Hidden can hide, also when Windows Terminal is the default terminal.
    @{
        FilePath     = Join-Path $env:SystemRoot 'System32' 'conhost.exe'
        ArgumentList = "`"$shell`" -NoProfile -NonInteractive -WindowStyle Hidden -File `"$PSCommandPath`" -Hidden"
    }
}

function Sync-LauncherIcon {
    # The icon of the current version, next to this launcher (app\<version> is removed after later
    # updates), under a name with its hash: Windows caches an icon per file path, so a new logo
    # in the same file would keep showing the old one. Older icon files are removed. Returns the path.
    param([string]$InstallHome, [string]$Source)
    if (-not $Source -or -not (Test-Path -LiteralPath $Source)) { return $null }
    $hash = (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash.Substring(0, 8).ToLowerInvariant()
    $icon = Join-Path $InstallHome "JorShell-$hash.ico"
    if (-not (Test-Path -LiteralPath $icon)) {
        Copy-Item -LiteralPath $Source -Destination $icon -Force
    }
    Get-ChildItem -LiteralPath $InstallHome -Filter 'JorShell*.ico' -File |
        Where-Object FullName -NE $icon |
        Remove-Item -Force -ErrorAction SilentlyContinue
    $icon
}

function Get-LauncherShortcut {
    # The shortcuts that start this launcher: the one in the Start menu, and copies pinned to the
    # taskbar or put on the desktop (they keep their own icon and start unless rewritten too).
    param($Shell, [string]$StartMenuShortcut, [string[]]$CopyFolders, [string]$Launcher)
    $copies = @(Get-ChildItem -LiteralPath $CopyFolders -Filter '*.lnk' -File -ErrorAction SilentlyContinue |
            Where-Object { $Shell.CreateShortcut($_.FullName).Arguments.Contains($Launcher, [StringComparison]::OrdinalIgnoreCase) } |
            ForEach-Object FullName)
    @(@(if (Test-Path -LiteralPath $StartMenuShortcut) { $StartMenuShortcut }) + $copies | Select-Object -Unique)
}

function Sync-ShortcutIcon {
    # Gives every JorShell shortcut the icon of the current version; true when one changed.
    param($Shell, [string[]]$Path, [string]$Icon)
    $changed = $false
    foreach ($item in $Path) {
        $shortcut = $Shell.CreateShortcut($item)
        if ($shortcut.IconLocation -ne "$Icon,0") {
            $shortcut.IconLocation = "$Icon,0"
            $shortcut.Save()
            $changed = $true
        }
    }
    $changed
}

function Send-IconRefresh {
    # Asks Explorer to read the icons again (SHCNE_ASSOCCHANGED), so a new logo shows without signing out.
    if (-not ('JorShell.ShellNotify' -as [type])) {
        Add-Type -Namespace JorShell -Name ShellNotify -MemberDefinition '[DllImport("shell32.dll")] public static extern void SHChangeNotify(int eventId, uint flags, IntPtr item1, IntPtr item2);'
    }
    [JorShell.ShellNotify]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
}

function Get-CurrentIconSource {
    $version = Get-VersionFromFile $currentFile
    if ($version) { Join-Path $appPath $version 'install' 'JorShell.ico' } else { $null }
}

function Install-StartMenuShortcut {
    param(
        # Also put one on the desktop: only when installing, so a removed one does not come back.
        [switch]$Desktop
    )
    $icon = Sync-LauncherIcon -InstallHome $installHome -Source (Get-CurrentIconSource)
    $start = Get-HiddenStart
    $wsh = New-Object -ComObject WScript.Shell
    $copies = Get-LauncherShortcut -Shell $wsh -StartMenuShortcut $shortcutPath -CopyFolders $shortcutCopyFolders -Launcher $PSCommandPath
    $paths = @($shortcutPath) + $copies + @(if ($Desktop) { Join-Path $desktopFolder 'JorShell.lnk' }) | Select-Object -Unique
    foreach ($path in $paths) {
        $shortcut = $wsh.CreateShortcut($path)
        $shortcut.TargetPath = $start.FilePath
        $shortcut.Arguments = $start.ArgumentList
        $shortcut.WindowStyle = 7
        $shortcut.WorkingDirectory = $installHome
        $shortcut.Description = 'JorShell: beheer van Microsoft 365-tenants'
        if ($icon) {
            $shortcut.IconLocation = "$icon,0"
        }
        $shortcut.Save()
    }
    if ($icon) { Send-IconRefresh }
}

# The message of a failed start, from the error output of Start-JorShell.ps1.
function Get-StartErrorReason {
    param([int]$ExitCode)
    $detail = if (Test-Path -LiteralPath $errorFile) { "$(Get-Content -LiteralPath $errorFile -Raw)".Trim() } else { '' }
    # PowerShell frames the error with "Line |": show only the message itself.
    $reason = @($detail -split '\r?\n' | Where-Object { $_ -match '^\s+\|\s+[^~\s]' }) | Select-Object -Last 1
    if ($reason) { $reason -replace '^\s+\|\s+' } elseif ($detail) { $detail } else { "Afgesloten met code $ExitCode." }
}

function Show-StartError {
    param([string]$Message)
    Add-Type -AssemblyName System.Windows.Forms
    $null = [System.Windows.Forms.MessageBox]::Show($Message, 'JorShell', 'OK', 'Error')
}

$pwsh = (Get-Process -Id $PID).Path
$shortcutPath = Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Programs)) 'JorShell.lnk'
$desktopFolder = [Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
$shortcutCopyFolders = @((Join-Path $env:APPDATA 'Microsoft' 'Internet Explorer' 'Quick Launch' 'User Pinned' 'TaskBar'), $desktopFolder)
if ($InstallShortcut) {
    Install-StartMenuShortcut -Desktop
    return
}
# A shortcut of an older version opens a console: give it the windowless start.
if (-not $Hidden -and (Test-Path -LiteralPath $shortcutPath)) {
    try { Install-StartMenuShortcut } catch { Write-Warning "Snelkoppeling niet bijgewerkt: $($_.Exception.Message)" }
}

if ($Rollback) {
    $current = Get-VersionFromFile $currentFile
    $previous = Get-VersionFromFile $previousFile
    if (-not $previous) {
        throw 'Er is geen vorige versie om naar terug te gaan.'
    }
    Set-Content -LiteralPath $currentFile -Value $previous -Encoding ascii
    if ($current) { Set-Content -LiteralPath $previousFile -Value $current -Encoding ascii }
    Write-Host "Teruggezet naar JorShell $previous." -ForegroundColor Yellow
}

# Opened from an older shortcut (Windows started this console, not a terminal of yours):
# carry on without the console window.
$parent = (Get-Process -Id $PID).Parent
if (-not $Hidden -and -not $NoBrowser -and $parent -and $parent.ProcessName -eq 'explorer') {
    $start = Get-HiddenStart
    Start-Process @start -WindowStyle Minimized
    exit
}

# One session for every restart, so the browser tab stays signed in after an update.
$env:JORSHELL_HOME = $installHome
$env:JORSHELL_SESSION_TOKEN = [Convert]::ToBase64String([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
$restarted = $false
# Without a console the error of a failed start goes to a file and then to a message box.
$errorFile = Join-Path $installHome 'data' 'logs' 'start-error.txt'
$splash = $null
if ($Hidden) {
    # A loading screen until the JorShell window shows; Start-JorShell.ps1 and the server write
    # their steps to the status file.
    $statusFile = Join-Path $installHome 'data' 'logs' 'start-status.txt'
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $statusFile) -Force
    Remove-Item -LiteralPath $statusFile -ErrorAction SilentlyContinue
    $env:JORSHELL_STARTUP_STATUS = $statusFile
    $version = Get-VersionFromFile $currentFile
    $splashScript = if ($version) { Join-Path $appPath $version 'install' 'JorShellSplash.ps1' }
    if ($splashScript -and (Test-Path -LiteralPath $splashScript)) {
        try {
            $splash = & $splashScript -StatusFile $statusFile -Version $version -Icon (Join-Path $appPath $version 'install' 'JorShell.ico')
        }
        catch {
            Write-Verbose "Geen laadscherm: $($_.Exception.Message)" # JorShell starts without it
        }
    }
    # Started from the windowless shortcut: after an update with a new logo, give the shortcuts that
    # logo. After the loading screen shows, so this check (about 0.2 s) never keeps the screen empty.
    try {
        $icon = Sync-LauncherIcon -InstallHome $installHome -Source (Get-CurrentIconSource)
        if ($icon) {
            $wsh = New-Object -ComObject WScript.Shell
            $shortcuts = Get-LauncherShortcut -Shell $wsh -StartMenuShortcut $shortcutPath -CopyFolders $shortcutCopyFolders -Launcher $PSCommandPath
            if (Sync-ShortcutIcon -Shell $wsh -Path $shortcuts -Icon $icon) { Send-IconRefresh }
        }
    }
    catch {
        Write-Verbose "Icoon van de snelkoppeling niet bijgewerkt: $($_.Exception.Message)" # JorShell starts anyway
    }
}
try {
    while ($true) {
        $version = Get-VersionFromFile $currentFile
        if (-not $version) {
            throw "Geen geldige JorShell-versie in $currentFile. Installeer opnieuw met Install-JorShell.ps1."
        }
        $arguments = @('-NoProfile', '-File', (Join-Path $appPath $version 'Start-JorShell.ps1'))
        if ($NoBrowser -or $restarted) { $arguments += '-NoBrowser' }
        if ($Hidden) {
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $errorFile) -Force
            & $pwsh -NonInteractive @arguments 2> $errorFile
            $exitCode = $LASTEXITCODE
            if ($exitCode -notin 0, 75 -and $splash -and -not $splash.Handle.IsCompleted) {
                # The loading screen shows why, and lets you try again, open the log or close.
                $splash.LogFile = $errorFile
                $splash.Error = Get-StartErrorReason $exitCode
                while (-not $splash.Choice -and -not $splash.Handle.IsCompleted) { Start-Sleep -Milliseconds 200 }
                if ($splash.Choice -eq 'retry') {
                    $splash.Choice = $null
                    Remove-Item -LiteralPath $statusFile -ErrorAction SilentlyContinue
                    continue
                }
                exit 1
            }
            if ($splash) { $splash.Close = $true }
        }
        else {
            & $pwsh @arguments
            $exitCode = $LASTEXITCODE
        }
        if ($exitCode -ne 75) {
            if ($Hidden -and $exitCode -ne 0) {
                throw (Get-StartErrorReason $exitCode)
            }
            exit $exitCode
        }
        $restarted = $true
        Write-Host ''
        Write-Host '  JorShell herstart met de nieuwe versie...' -ForegroundColor Cyan
    }
}
catch {
    if (-not $Hidden) {
        throw
    }
    if ($splash) { $splash.Close = $true }
    $message = $_.Exception.Message
    if ($message.Length -gt 1500) { $message = $message.Substring(0, 1500) + '...' }
    Show-StartError "JorShell kon niet starten.`n`n$message`n`nDetails: $errorFile"
    exit 1
}
finally {
    Remove-Item -Path Env:JORSHELL_SESSION_TOKEN, Env:JORSHELL_STARTUP_STATUS -ErrorAction SilentlyContinue
}
