function Get-JorInstallerInfo {
    <#
    .SYNOPSIS
        Reads an installer before it becomes a package: what JorShell fills in by itself, what is
        still missing and how much of its folder would go along.
    .DESCRIPTION
        Read-only. The folder count stops at 10,000 files. Broad is true for a folder that is not
        made for one installer (Downloads, Desktop, Documents, the profile or a drive root): then
        packing only the installer is the sensible choice.
    .PARAMETER Path
        Full path of the installer, for example D:\Installers\7-Zip\7z2301-x64.msi. Quotes around it
        (Copy as path in Explorer) are allowed.
    .EXAMPLE
        Get-JorInstallerInfo -Path 'D:\Installers\7-Zip\7z2301-x64.msi'
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path
    )

    $Path = $Path.Trim().Trim('"')
    if (-not [IO.Path]::IsPathFullyQualified($Path)) {
        throw 'Geef het volledige pad van het installatiebestand, zoals D:\Installers\app.msi.'
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Bestand '$Path' bestaat niet."
    }
    $file = Get-Item -LiteralPath $Path -Force
    $defaults = Get-JorInstallerDefault -SetupPath $file.FullName -SetupFile $file.Name

    $files = 0
    $bytes = [long]0
    $capped = $false
    $options = [IO.EnumerationOptions]@{ RecurseSubdirectories = $true; IgnoreInaccessible = $true; AttributesToSkip = [IO.FileAttributes]0 }
    foreach ($item in $file.Directory.EnumerateFiles('*', $options)) {
        $files++
        $bytes += $item.Length
        if ($files -ge 10000) {
            $capped = $true
            break
        }
    }

    $folder = $file.DirectoryName.TrimEnd('\')
    $shellFolders = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders' -ErrorAction SilentlyContinue
    $broadFolders = @(
        [Environment]::GetFolderPath('Desktop')
        [Environment]::GetFolderPath('MyDocuments')
        [Environment]::GetFolderPath('UserProfile')
        Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads'
        if ($shellFolders -and $shellFolders.PSObject.Properties['{374DE290-123F-4565-9164-39C4925E467B}']) { $shellFolders.'{374DE290-123F-4565-9164-39C4925E467B}' }
    ) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
    $broad = $folder -match '^[A-Za-z]:$' -or $folder -match '^\\\\[^\\]+\\[^\\]+$' -or @($broadFolders | Where-Object { $_ -ieq $folder }).Count -gt 0

    $kind = switch -Regex ($file.Extension) {
        '^\.msi$' { 'msi' }
        '^\.exe$' { 'exe' }
        '^\.(cmd|bat|ps1)$' { 'script' }
        default { 'other' }
    }
    [ordered]@{
        path             = $file.FullName
        sourceFolder     = $file.DirectoryName
        setupFile        = $file.Name
        kind             = $kind
        size             = $file.Length
        installer        = $defaults.Installer
        perUser          = $defaults.PerUser
        folder           = [ordered]@{ files = $files; bytes = $bytes; capped = $capped; broad = [bool]$broad }
        displayName      = $defaults.DisplayName
        version          = $defaults.Version
        publisher        = $defaults.Publisher
        installCommand   = $defaults.InstallCommand
        uninstallCommand = $defaults.UninstallCommand
        detection        = $defaults.DetectionType
        missing          = @($defaults.Missing)
    }
}
