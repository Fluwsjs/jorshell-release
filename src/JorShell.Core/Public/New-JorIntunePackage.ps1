function New-JorIntunePackage {
    <#
    .SYNOPSIS
        Builds an Intune Win32 package (.intunewin) from a folder with an installer and stores it in
        the package library (data/packages).
    .DESCRIPTION
        Builds the .intunewin natively (no Microsoft Win32 Content Prep Tool needed) and writes a
        package.json next to it with everything needed to publish the app: name, version, publisher,
        install and uninstall command, detection rule, architecture and install context.
        For an MSI the product code, version, name and publisher are read from the MSI and used as
        defaults: install with msiexec /i, uninstall and detect with the product code.
        Nothing is sent to a tenant; publishing is Publish-JorIntunePackage.
    .PARAMETER SourceFolder
        Folder with the installer and everything it needs. Not a drive root; at most 30 GB.
    .PARAMETER SetupFile
        The installer inside SourceFolder, for example setup.exe or app.msi.
    .PARAMETER DisplayName
        Name of the app in Intune and the Company Portal. Default for an MSI: the product name.
    .PARAMETER Version
        Version shown in Intune. Default for an MSI: the product version.
    .PARAMETER Publisher
        Publisher. Default for an MSI: the manufacturer.
    .PARAMETER Description
        Description in the Company Portal.
    .PARAMETER InstallCommand
        Install command. Default for an MSI: msiexec /i "<setup>" /qn /norestart.
    .PARAMETER UninstallCommand
        Uninstall command. Default for an MSI: msiexec /x {ProductCode} /qn /norestart.
    .PARAMETER DetectionType
        msi (product code, MSI only), file (file or folder exists) or registry (key or value exists).
        Default: msi for an MSI, otherwise required.
    .PARAMETER DetectionPath
        For file: the folder, for example C:\Program Files\7-Zip. For registry: the key, for example
        HKEY_LOCAL_MACHINE\SOFTWARE\7-Zip.
    .PARAMETER DetectionName
        For file: the file or folder name, for example 7z.exe. For registry: the value name (empty:
        the key itself).
    .PARAMETER Architecture
        x64, x86 or both. Default x64.
    .PARAMETER RunAs
        system (default) or user.
    .PARAMETER Id
        Id in the library. Default: name and version, for example 7-zip-23.01.
    .PARAMETER Force
        Replace a package with the same id.
    .EXAMPLE
        New-JorIntunePackage -SourceFolder D:\Installers\7zip -SetupFile 7z2301-x64.msi
    .EXAMPLE
        New-JorIntunePackage -SourceFolder D:\Installers\Notepad++ -SetupFile npp.exe -DisplayName 'Notepad++' -Version 8.6 -Publisher 'Don Ho' `
            -InstallCommand 'npp.exe /S' -UninstallCommand '"C:\Program Files\Notepad++\uninstall.exe" /S' `
            -DetectionType file -DetectionPath 'C:\Program Files\Notepad++' -DetectionName notepad++.exe
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $SourceFolder,

        [Parameter(Mandatory)]
        [ValidatePattern('^[^\\/:*?"<>|]+(\\[^\\/:*?"<>|]+)*$')]
        [string]
        $SetupFile,

        [ValidateLength(0, 100)]
        [string]
        $DisplayName,

        [ValidateLength(0, 50)]
        [string]
        $Version,

        [ValidateLength(0, 100)]
        [string]
        $Publisher,

        [ValidateLength(0, 2000)]
        [string]
        $Description,

        [ValidateLength(0, 1024)]
        [string]
        $InstallCommand,

        [ValidateLength(0, 1024)]
        [string]
        $UninstallCommand,

        [ValidateSet('', 'msi', 'file', 'registry')]
        [string]
        $DetectionType = '',

        [ValidateLength(0, 500)]
        [string]
        $DetectionPath,

        [ValidateLength(0, 260)]
        [string]
        $DetectionName,

        [ValidateSet('x64', 'x86', 'both')]
        [string]
        $Architecture = 'x64',

        [ValidateSet('system', 'user')]
        [string]
        $RunAs = 'system',

        [ValidatePattern('^$|^[a-z0-9][a-z0-9.-]{0,63}$')]
        [string]
        $Id,

        [switch]
        $Force
    )

    if (-not (Test-Path -LiteralPath $SourceFolder -PathType Container)) {
        throw "Bronmap '$SourceFolder' bestaat niet."
    }
    $source = (Resolve-Path -LiteralPath $SourceFolder).ProviderPath.TrimEnd('\')
    if ($source -match '^[A-Za-z]:$' -or $source -match '^\\\\[^\\]+\\[^\\]+$') {
        throw 'Kies een map met alleen de installer en wat die nodig heeft, niet de hoofdmap van een schijf of share.'
    }
    $dataPath = (Get-JorConfig).DataPath
    if (Test-Path -LiteralPath $dataPath) {
        $data = (Resolve-Path -LiteralPath $dataPath).ProviderPath.TrimEnd('\')
        if ($source.StartsWith($data, [StringComparison]::OrdinalIgnoreCase) -or $data.StartsWith($source + '\', [StringComparison]::OrdinalIgnoreCase)) {
            throw 'De bronmap mag niet in de datamap van JorShell liggen, en de datamap niet in de bronmap.'
        }
    }
    $setupPath = Join-Path $source $SetupFile
    if (-not (Test-Path -LiteralPath $setupPath -PathType Leaf)) {
        throw "Installatiebestand '$SetupFile' staat niet in '$source'."
    }
    $size = (Get-ChildItem -LiteralPath $source -Recurse -File -Force | Measure-Object -Property Length -Sum).Sum
    if ($size -gt 30GB) {
        throw "De bronmap is $([math]::Round($size / 1GB, 1)) GB; Intune accepteert maximaal 30 GB."
    }

    $msi = $null
    if ($SetupFile -match '\.msi$') {
        $msi = Get-JorMsiInformation -Path $setupPath
        if ($msi) {
            Write-JorLog -Message "MSI gelezen: $($msi.ProductName) $($msi.ProductVersion), productcode $($msi.ProductCode)."
        }
    }

    if (-not $DisplayName) { $DisplayName = if ($msi) { $msi.ProductName } else { $null } }
    if (-not $Version) { $Version = if ($msi) { $msi.ProductVersion } else { $null } }
    if (-not $Publisher) { $Publisher = if ($msi) { $msi.Manufacturer } else { $null } }
    if (-not $InstallCommand -and $msi) { $InstallCommand = "msiexec /i `"$SetupFile`" /qn /norestart" }
    if (-not $UninstallCommand -and $msi -and $msi.ProductCode) { $UninstallCommand = "msiexec /x $($msi.ProductCode) /qn /norestart" }
    if (-not $DetectionType) { $DetectionType = if ($msi -and $msi.ProductCode) { 'msi' } else { '' } }

    $missing = [System.Collections.Generic.List[string]]::new()
    if (-not $DisplayName) { $missing.Add('naam') }
    if (-not $Version) { $missing.Add('versie') }
    if (-not $Publisher) { $missing.Add('uitgever') }
    if (-not $InstallCommand) { $missing.Add('installatieopdracht') }
    if (-not $UninstallCommand) { $missing.Add('verwijderopdracht') }
    if (-not $DetectionType) { $missing.Add('detectie') }
    if ($missing.Count -gt 0) {
        throw "Vul in: $($missing -join ', '). Die zijn alleen bij een MSI automatisch bekend."
    }

    $detection = switch ($DetectionType) {
        'msi' {
            if (-not ($msi -and $msi.ProductCode)) { throw 'Detectie op productcode kan alleen bij een MSI.' }
            [ordered]@{ type = 'msi'; productCode = $msi.ProductCode }
        }
        'file' {
            if (-not $DetectionPath -or -not $DetectionName) { throw 'Detectie op bestand vraagt een map en een bestands- of mapnaam.' }
            if ($DetectionPath -notmatch '^([A-Za-z]:\\|%[A-Za-z]+%)') { throw "Detectiemap '$DetectionPath' moet een volledig pad zijn, zoals C:\Program Files\App." }
            [ordered]@{ type = 'file'; path = $DetectionPath.TrimEnd('\'); name = $DetectionName }
        }
        'registry' {
            if ($DetectionPath -notmatch '^(HKEY_LOCAL_MACHINE|HKEY_CURRENT_USER|HKLM|HKCU)\\.+') { throw "Registersleutel '$DetectionPath' moet beginnen met HKEY_LOCAL_MACHINE\ of HKEY_CURRENT_USER\." }
            $keyPath = $DetectionPath -replace '^HKLM\\', 'HKEY_LOCAL_MACHINE\' -replace '^HKCU\\', 'HKEY_CURRENT_USER\'
            [ordered]@{ type = 'registry'; path = $keyPath.TrimEnd('\'); name = $(if ($DetectionName) { $DetectionName } else { $null }) }
        }
    }

    if (-not $Id) {
        $slug = ($DisplayName.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
        $versionSlug = ($Version.ToLowerInvariant() -replace '[^a-z0-9.]+', '-').Trim('-')
        $Id = (("$slug-$versionSlug").Trim('-'))
        if ($Id.Length -gt 64) { $Id = $Id.Substring(0, 64).Trim('-', '.') }
        if ($Id -notmatch '^[a-z0-9][a-z0-9.-]{0,63}$') { $Id = 'pakket-' + [guid]::NewGuid().ToString('N').Substring(0, 8) }
    }

    $library = Get-JorPackageLibraryPath
    $folder = Join-Path $library $Id
    if ((Test-Path -LiteralPath $folder) -and -not $Force) {
        throw "Pakket '$Id' bestaat al in de bibliotheek. Kies een andere versie of id, of gebruik -Force om het te vervangen."
    }
    if (-not $PSCmdlet.ShouldProcess("data/packages/$Id", "Pakket bouwen uit $source")) {
        return
    }

    $work = Join-Path (Get-JorConfig).TempPath ("package-" + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $work -Force
    try {
        $fileName = "$Id.intunewin"
        $output = Join-Path $work $fileName
        $built = Build-JorIntuneWinFile -SourceFolder $source -SetupFile $SetupFile -OutputFile $output -WorkFolder $work -Msi $msi

        $package = [ordered]@{
            id               = $Id
            displayName      = $DisplayName
            version          = $Version
            publisher        = $Publisher
            description      = $(if ($Description) { $Description } else { $null })
            setupFile        = $SetupFile
            installCommand   = $InstallCommand
            uninstallCommand = $UninstallCommand
            detection        = $detection
            architecture     = $Architecture
            runAs            = $RunAs
            msi              = $(if ($msi -and $msi.ProductCode) {
                    [ordered]@{
                        productCode    = $msi.ProductCode
                        productVersion = $msi.ProductVersion
                        productName    = $msi.ProductName
                        manufacturer   = $msi.Manufacturer
                        upgradeCode    = $msi.UpgradeCode
                    }
                } else { $null })
            fileName         = $fileName
            sourceFolder     = $source
            sourceSize       = [long]$size
            contentSize      = $built.UnencryptedSize
            encryptedSize    = $built.EncryptedSize
            fileSize         = (Get-Item -LiteralPath $output).Length
            createdAt        = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
            createdBy        = (Get-JorIdentity).User
        }
        Write-JorJsonFile -Path (Join-Path $work 'package.json') -Value $package -Depth 10

        $null = Get-JorPackageLibraryPath -Create
        if (Test-Path -LiteralPath $folder) {
            Remove-Item -LiteralPath $folder -Recurse -Force
        }
        $null = New-Item -ItemType Directory -Path $folder -Force
        Move-Item -LiteralPath $output -Destination (Join-Path $folder $fileName)
        Move-Item -LiteralPath (Join-Path $work 'package.json') -Destination (Join-Path $folder 'package.json')
        Write-JorLog -Message "Pakket '$Id' staat in de bibliotheek ($([math]::Round($package.fileSize / 1MB, 1)) MB)."
        Get-JorIntunePackage -Id $Id
    }
    finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}
