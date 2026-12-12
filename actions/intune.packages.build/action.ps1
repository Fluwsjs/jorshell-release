<#
.SYNOPSIS
    Builds a Win32 package (.intunewin) from a local folder and stores it in the package library.
.DESCRIPTION
    Local only: reads the source folder on this computer and writes data/packages/<id>. Publishing
    to a tenant is the action intune.packages.publish.
    The form gives SetupFile as the full path of the installer (Bladeren); its folder is the source
    folder. SourceFolder with a bare file name still works for scripts and older runs.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'Every action receives the context; building a package is local.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [string]
    $SourceFolder,

    [Parameter(Mandatory)]
    [string]
    $SetupFile,

    [bool]
    $SetupFileOnly = $false,

    [string]
    $DisplayName,

    [string]
    $Version,

    [string]
    $Publisher,

    [string]
    $Description,

    [string]
    $InstallCommand,

    [string]
    $UninstallCommand,

    [ValidateSet('auto', 'app', 'file', 'registry')]
    [string]
    $DetectionType = 'auto',

    [string]
    $DetectionPath,

    [string]
    $DetectionName,

    [ValidateSet('x64', 'x86', 'both')]
    [string]
    $Architecture = 'x64',

    [ValidateSet('system', 'user')]
    [string]
    $RunAs = 'system',

    [bool]
    $Replace = $false
)

$setup = $SetupFile.Trim().Trim('"')
$folder = $SourceFolder.Trim().Trim('"')
if (-not $folder) {
    if (-not [IO.Path]::IsPathFullyQualified($setup)) {
        throw 'Kies het installatiebestand met Bladeren, of geef het volledige pad, zoals D:\Installers\app.msi.'
    }
    $folder = Split-Path -Parent $setup
    $setup = Split-Path -Leaf $setup
}
$arguments = @{
    SourceFolder     = $folder
    SetupFile        = $setup
    SetupFileOnly    = $SetupFileOnly
    DisplayName      = $DisplayName
    Version          = $Version
    Publisher        = $Publisher
    Description      = $Description
    InstallCommand   = $InstallCommand
    UninstallCommand = $UninstallCommand
    DetectionType    = $(if ($DetectionType -eq 'auto') { '' } else { $DetectionType })
    DetectionPath    = $DetectionPath
    DetectionName    = $DetectionName
    Architecture     = $Architecture
    RunAs            = $RunAs
    Force            = $Replace
    Confirm          = $false
}
$package = New-JorIntunePackage @arguments

$detection = switch ($package.detection.type) {
    'msi' { "Productcode $($package.detection.productCode)" }
    'app' { "App '$($package.detection.name)' $($package.detection.version) of nieuwer" }
    'file' { "Bestand $($package.detection.path)\$($package.detection.name)" }
    'registry' { "Register $($package.detection.path)$(if ($package.detection.name) { " ($($package.detection.name))" })" }
}
[pscustomobject]@{
    Package   = $package.id
    Name      = $package.displayName
    Version   = $package.version
    Publisher = $package.publisher
    Install   = $package.installCommand
    Uninstall = $package.uninstallCommand
    Detection = $detection
    SizeMB    = [math]::Round($package.fileSize / 1MB, 2)
    Result    = 'In de bibliotheek'
}
