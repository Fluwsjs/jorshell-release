function Get-JorPackageLibraryPath {
    <#
    .SYNOPSIS
        Folder of the package library (data/packages), shared by all tenants.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [switch]
        $Create
    )

    $path = Join-Path (Get-JorConfig).DataPath 'packages'
    if ($Create -and -not (Test-Path -LiteralPath $path)) {
        $null = New-Item -ItemType Directory -Path $path -Force
    }
    $path
}

function Get-JorMsiInformation {
    <#
    .SYNOPSIS
        Reads ProductCode, ProductVersion, ProductName, Manufacturer and UpgradeCode from an MSI file.
    .DESCRIPTION
        Uses the Windows Installer COM object, read-only. Returns $null when the file cannot be read.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path
    )

    $installer = $null
    $database = $null
    try {
        $installer = New-Object -ComObject WindowsInstaller.Installer
        $database = $installer.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $installer, @($Path, 0))
        $read = {
            param($Name)
            $view = $database.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $database, @("SELECT ``Value`` FROM ``Property`` WHERE ``Property`` = '$Name'"))
            try {
                $null = $view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null)
                $record = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)
                if ($null -eq $record) { return $null }
                [string]$record.GetType().InvokeMember('StringData', 'GetProperty', $null, $record, 1)
            }
            finally {
                $null = $view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, $null)
            }
        }
        [pscustomobject]@{
            ProductCode    = & $read 'ProductCode'
            ProductVersion = & $read 'ProductVersion'
            ProductName    = & $read 'ProductName'
            Manufacturer   = & $read 'Manufacturer'
            UpgradeCode    = & $read 'UpgradeCode'
        }
    }
    catch {
        Write-JorLog -Level Warn -Message "Kon de MSI-gegevens van '$Path' niet lezen: $($_.Exception.Message)"
        $null
    }
    finally {
        foreach ($com in $database, $installer) {
            if ($null -ne $com) { $null = [Runtime.InteropServices.Marshal]::ReleaseComObject($com) }
        }
    }
}

function Get-JorExeInformation {
    <#
    .SYNOPSIS
        Reads product name, version and company from the version information of an EXE.
    .DESCRIPTION
        Returns $null when the file has no version information worth using.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path
    )

    try {
        $info = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
    }
    catch {
        Write-JorLog -Level Warn -Message "Kon de versiegegevens van '$Path' niet lezen: $($_.Exception.Message)"
        return $null
    }
    $name = @($info.ProductName, $info.FileDescription) | Where-Object { "$_".Trim() } | Select-Object -First 1
    # Only the version number: some products add a build hash ('7.4.1 SHA: ...'), old ones write '1, 2, 3, 4'.
    $version = @($info.ProductVersion, $info.FileVersion) | ForEach-Object {
        if ("$_" -match '^\s*(\d+(?:\s*[.,]\s*\d+){0,3})') { $Matches[1] -replace '\s*[.,]\s*', '.' }
    } | Select-Object -First 1
    if (-not $name -and -not $version) { return $null }
    [pscustomobject]@{
        ProductName    = if ($name) { "$name".Trim() } else { $null }
        ProductVersion = $version
        Manufacturer   = if ("$($info.CompanyName)".Trim()) { "$($info.CompanyName)".Trim() } else { $null }
    }
}

# EXE installer kinds JorShell recognises, with the switches that make their setup and the
# uninstaller they leave behind run without questions.
$script:JorExeInstallerKinds = [ordered]@{
    inno              = @{ Label = 'Inno Setup'; Install = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-'; Uninstall = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' }
    nsis              = @{ Label = 'NSIS'; Install = '/S'; Uninstall = '/S' }
    burn              = @{ Label = 'WiX'; Install = '/quiet /norestart'; Uninstall = '/quiet /norestart' }
    advancedinstaller = @{ Label = 'Advanced Installer'; Install = '/exenoui /qn /norestart'; Uninstall = '' }
    installshield     = @{ Label = 'InstallShield'; Install = '/s /v"/qn /norestart"'; Uninstall = '' }
}

# The uninstall command of an EXE package: a script JorShell adds to the package (Get-JorAppUninstallScript).
$script:JorAppUninstallFile = 'jorshell-uninstall.ps1'
$script:JorAppUninstallCommand = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File jorshell-uninstall.ps1'

function Get-JorExeInstallerKind {
    <#
    .SYNOPSIS
        Which installer built an EXE: inno, nsis, burn, advancedinstaller, installshield or $null.
    .DESCRIPTION
        Looks for the marks each one leaves in the first 8 MB: Inno's version comment, the first
        header of NSIS, the section of a WiX Burn bundle, the names of the others.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path
    )

    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $buffer = [byte[]]::new([math]::Min($stream.Length, 8MB))
        $stream.ReadExactly($buffer, 0, $buffer.Length)
    }
    finally {
        $stream.Dispose()
    }
    $text = [System.Text.Encoding]::Latin1.GetString($buffer)
    if ($text.Contains('Inno Setup')) { return 'inno' }
    if ($text.Contains('NullsoftInst')) { return 'nsis' }
    if ($text.Contains('.wixburn')) { return 'burn' }
    if ($text.Contains('Advanced Installer')) { return 'advancedinstaller' }
    if ($text.Contains('InstallShield')) { return 'installshield' }
    $null
}

function Get-JorAppRegistryScript {
    <#
    .SYNOPSIS
        PowerShell 5.1 code, shared by the detection and uninstall scripts, that finds an app in the
        Windows apps list (the Uninstall keys, 64- and 32-bit, machine and user) by its name.
    .DESCRIPTION
        Words may come before the name, after it only a version, architecture or '(User)':
        'Visual Studio Code' finds 'Microsoft Visual Studio Code (User)', 'Git' finds 'Git 2.45 (x64)'
        but not 'GitHub' or 'Git LFS'. Leaves the matches in $found (Name, Version, Uninstall, Quiet).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Name
    )

    $quoted = "'" + $Name.Replace("'", "''") + "'"
    @"
`$name = $quoted
`$pattern = '^(.+ )?' + [regex]::Escape(`$name) + '( v?\d[\w.-]*| \(?(x64|x86|arm64|64-bit|32-bit|user|machine)\)?)*$'
`$found = foreach (`$place in @('LocalMachine', 'Registry64'), @('LocalMachine', 'Registry32'), @('CurrentUser', 'Registry64')) {
    `$list = [Microsoft.Win32.RegistryKey]::OpenBaseKey(`$place[0], `$place[1]).OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')
    if (-not `$list) { continue }
    foreach (`$id in `$list.GetSubKeyNames()) {
        `$entry = `$list.OpenSubKey(`$id)
        `$display = [string]`$entry.GetValue('DisplayName')
        if (`$display -match `$pattern) {
            New-Object PSObject -Property @{ Name = `$display; Version = [string]`$entry.GetValue('DisplayVersion'); Uninstall = [string]`$entry.GetValue('UninstallString'); Quiet = [string]`$entry.GetValue('QuietUninstallString') }
        }
    }
}
"@
}

function Get-JorAppDetectionScript {
    <#
    .SYNOPSIS
        The Intune detection script for an app without a product code: found when the Windows apps
        list has it by name, with this version or newer.
    .DESCRIPTION
        Versions compare number by number, missing parts count as 0 (2.1 = 2.1.0.0). An installed
        version without numbers, or a package without one, only needs the name.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Name,

        [string]
        $Version
    )

    $quotedVersion = "'" + "$Version".Replace("'", "''") + "'"
    @"
# Detection made with JorShell: $($Name -replace '[\r\n]', ' ') $($Version -replace '[\r\n]', ' ') or newer in the Windows apps list.
$(Get-JorAppRegistryScript -Name $Name)
`$wanted = @([regex]::Matches($quotedVersion, '\d+') | ForEach-Object { [long]`$_.Value })
foreach (`$app in @(`$found)) {
    `$have = @([regex]::Matches(`$app.Version, '\d+') | ForEach-Object { [long]`$_.Value })
    `$newEnough = `$true
    if (`$wanted.Count -and `$have.Count) {
        for (`$i = 0; `$i -lt [math]::Max(`$wanted.Count, `$have.Count); `$i++) {
            `$a = if (`$i -lt `$have.Count) { `$have[`$i] } else { 0 }
            `$b = if (`$i -lt `$wanted.Count) { `$wanted[`$i] } else { 0 }
            if (`$a -ne `$b) { `$newEnough = `$a -gt `$b; break }
        }
    }
    if (`$newEnough) { Write-Output "`$(`$app.Name) `$(`$app.Version)"; exit 0 }
}
exit 0
"@
}

function Get-JorAppUninstallScript {
    <#
    .SYNOPSIS
        The uninstall script of an EXE package: finds the app in the Windows apps list and runs its
        own uninstaller without questions.
    .DESCRIPTION
        An MSI underneath is removed with msiexec /x. Otherwise the uninstaller gets the switches of
        its installer kind, or its own quiet command. Several matches without one exact name: it
        removes nothing and fails (exit 1), rather than guess.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Name,

        [AllowEmptyString()]
        [string]
        $Switches = ''
    )

    $quotedSwitches = "'" + $Switches.Replace("'", "''") + "'"
    @"
# Uninstall made with JorShell: $($Name -replace '[\r\n]', ' ').
$(Get-JorAppRegistryScript -Name $Name)
`$switches = $quotedSwitches
`$found = @(`$found)
if (`$found.Count -eq 0) { Write-Output "`$name staat niet in de lijst met apps; niets te verwijderen."; exit 0 }
`$exact = @(`$found | Where-Object { `$_.Name -eq `$name })
`$app = if (`$exact.Count -eq 1) { `$exact[0] } elseif (`$found.Count -eq 1) { `$found[0] } else { `$null }
if (-not `$app) { Write-Output ("Meer dan een app past bij `$name, niets verwijderd: " + ((`$found | ForEach-Object { `$_.Name }) -join ', ')); exit 1 }
`$command = if (`$app.Uninstall -match 'msiexec' -and `$app.Uninstall -match '\{[0-9A-Fa-f-]{36}\}') { "msiexec.exe /x `$(`$Matches[0]) /qn /norestart" }
elseif (`$app.Quiet -and -not `$switches) { `$app.Quiet }
elseif (`$app.Uninstall) { ("`$(`$app.Uninstall) `$switches").Trim() }
else { `$app.Quiet }
if (-not `$command) { Write-Output "`$(`$app.Name) heeft geen verwijderopdracht in de lijst met apps."; exit 1 }
Write-Output "Verwijderen: `$command"
`$process = Start-Process -FilePath "`$env:SystemRoot\System32\cmd.exe" -ArgumentList "/s /c ``"`$command``"" -Wait -PassThru -WindowStyle Hidden
exit `$process.ExitCode
"@
}

function Get-JorInstallerDefault {
    <#
    .SYNOPSIS
        What JorShell fills in by itself for an installer.
    .DESCRIPTION
        From an MSI: name, version, publisher, commands and product code detection. From an EXE:
        name, version and publisher; when it knows the installer kind (Inno Setup, NSIS, WiX,
        Advanced Installer, InstallShield) also the silent install, the uninstall (a script in the
        package) and detection through the Windows apps list. Values are cut to the lengths a
        package allows. Missing lists, in Dutch, what still has to be filled in by hand.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $SetupPath,

        [Parameter(Mandatory)]
        [string]
        $SetupFile
    )

    $msi = $null
    $exe = $null
    $kind = $null
    if ($SetupFile -match '\.msi$') {
        $msi = Get-JorMsiInformation -Path $SetupPath
        if ($msi) {
            Write-JorLog -Message "MSI gelezen: $($msi.ProductName) $($msi.ProductVersion), productcode $($msi.ProductCode)."
        }
    }
    elseif ($SetupFile -match '\.exe$') {
        $exe = Get-JorExeInformation -Path $SetupPath
        $kind = Get-JorExeInstallerKind -Path $SetupPath
        if ($kind) {
            Write-JorLog -Message "Installer herkend: $($script:JorExeInstallerKinds[$kind].Label)."
        }
    }
    $known = if ($kind) { $script:JorExeInstallerKinds[$kind] } else { $null }
    $source = if ($msi) { $msi } else { $exe }
    $cut = {
        param($Text, [int]$Max)
        if ("$Text".Trim()) {
            $value = "$Text".Trim()
            if ($value.Length -gt $Max) { $value.Substring(0, $Max).Trim() } else { $value }
        }
    }
    $productCode = if ($msi -and $msi.ProductCode) { $msi.ProductCode } else { $null }
    $name = if ($source) { & $cut $source.ProductName 100 } else { $null }
    $install = if ($known) { "`"$SetupFile`" $($known.Install)" } else { $null }
    # VS Code opens itself after a silent setup, under Intune as SYSTEM; its documented switch prevents that.
    if ($kind -eq 'inno' -and "$name" -match 'Visual Studio Code') { $install += ' /MERGETASKS=!runcode' }
    $defaults = [pscustomobject]@{
        Msi              = $msi
        Installer        = if ($known) { $known.Label } else { $null }
        UninstallSwitch  = if ($known) { $known.Uninstall } else { $null }
        # A setup made for one user only (VS Code's UserSetup, '... (User)') belongs in the user's context.
        PerUser          = [bool]($kind -and ($SetupFile -match 'UserSetup' -or "$name" -match '\(User\)$'))
        DisplayName      = $name
        Version          = if ($source) { & $cut $source.ProductVersion 50 } else { $null }
        Publisher        = if ($source) { & $cut $source.Manufacturer 100 } else { $null }
        InstallCommand   = if ($msi) { "msiexec /i `"$SetupFile`" /qn /norestart" } else { $install }
        UninstallCommand = if ($productCode) { "msiexec /x $productCode /qn /norestart" } elseif ($known) { $script:JorAppUninstallCommand } else { $null }
        DetectionType    = if ($productCode) { 'msi' } elseif ($known) { 'app' } else { $null }
        Missing          = @()
    }
    $defaults.Missing = @(
        if (-not $defaults.DisplayName) { 'naam' }
        if (-not $defaults.Version) { 'versie' }
        if (-not $defaults.Publisher) { 'uitgever' }
        if (-not $defaults.InstallCommand) { 'installatieopdracht' }
        if (-not $defaults.UninstallCommand) { 'verwijderopdracht' }
        if (-not $defaults.DetectionType) { 'detectie' }
    )
    $defaults
}

function Protect-JorIntuneWinContent {
    <#
    .SYNOPSIS
        Encrypts a file the way Intune expects it: AES-256-CBC with an HMAC-SHA256 in front.
    .DESCRIPTION
        Layout of the result: HMAC (32 bytes) | IV (16 bytes) | ciphertext. The HMAC covers IV and
        ciphertext. Returns the encryption info that Intune needs to decrypt the content.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $SourceFile,

        [Parameter(Mandatory)]
        [string]
        $DestinationFile
    )

    $aes = [System.Security.Cryptography.Aes]::Create()
    $aes.KeySize = 256
    $aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
    $aes.Padding = [System.Security.Cryptography.PaddingMode]::PKCS7
    $aes.GenerateKey()
    $aes.GenerateIV()
    $macKey = [byte[]]::new(32)
    [System.Security.Cryptography.RandomNumberGenerator]::Fill($macKey)

    $output = [System.IO.File]::Create($DestinationFile)
    try {
        $output.Write([byte[]]::new(32), 0, 32)
        $output.Write($aes.IV, 0, $aes.IV.Length)
        $encryptor = $aes.CreateEncryptor()
        $crypto = [System.Security.Cryptography.CryptoStream]::new($output, $encryptor, [System.Security.Cryptography.CryptoStreamMode]::Write, $true)
        $plainInput = [System.IO.File]::OpenRead($SourceFile)
        try {
            $plainInput.CopyTo($crypto)
            $crypto.FlushFinalBlock()
        }
        finally {
            $plainInput.Dispose()
            $crypto.Dispose()
            $encryptor.Dispose()
        }

        $output.Position = 32
        $hmac = [System.Security.Cryptography.HMACSHA256]::new($macKey)
        try { $mac = $hmac.ComputeHash($output) } finally { $hmac.Dispose() }
        $output.Position = 0
        $output.Write($mac, 0, $mac.Length)
    }
    finally {
        $output.Dispose()
    }

    $sha = [System.Security.Cryptography.SHA256]::Create()
    $plain = [System.IO.File]::OpenRead($SourceFile)
    try { $digest = $sha.ComputeHash($plain) } finally { $plain.Dispose(); $sha.Dispose() }

    $info = [pscustomobject]@{
        EncryptionKey        = [Convert]::ToBase64String($aes.Key)
        MacKey               = [Convert]::ToBase64String($macKey)
        InitializationVector = [Convert]::ToBase64String($aes.IV)
        Mac                  = [Convert]::ToBase64String($mac)
        ProfileIdentifier    = 'ProfileVersion1'
        FileDigest           = [Convert]::ToBase64String($digest)
        FileDigestAlgorithm  = 'SHA256'
    }
    $aes.Dispose()
    $info
}

function Build-JorIntuneWinFile {
    <#
    .SYNOPSIS
        Builds a .intunewin file from a source folder, compatible with the Microsoft Win32 Content
        Prep Tool and the Intune portal.
    .DESCRIPTION
        Zips the source folder, encrypts the zip (Protect-JorIntuneWinContent) and wraps it with
        Metadata/Detection.xml in an outer zip:
          IntuneWinPackage/Contents/IntunePackage.intunewin
          IntuneWinPackage/Metadata/Detection.xml
        Returns sizes and the encryption info.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $SourceFolder,

        [Parameter(Mandatory)]
        [string]
        $SetupFile,

        [Parameter(Mandatory)]
        [string]
        $OutputFile,

        [Parameter(Mandatory)]
        [string]
        $WorkFolder,

        $Msi,

        # Files JorShell adds to the package: name => text, written as UTF-8 with BOM.
        [hashtable]
        $ExtraFile = @{}
    )

    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $contentZip = Join-Path $WorkFolder 'content.zip'
    $encrypted = Join-Path $WorkFolder 'IntunePackage.intunewin'

    Write-JorLog -Message "Bronmap inpakken: $SourceFolder"
    if ($ExtraFile.Count -eq 0) {
        [System.IO.Compression.ZipFile]::CreateFromDirectory($SourceFolder, $contentZip, [System.IO.Compression.CompressionLevel]::Optimal, $false)
    }
    else {
        # Entry by entry, so the added files go in without a copy of the source folder; they win over a file of the same name.
        $zip = [System.IO.Compression.ZipFile]::Open($contentZip, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($file in Get-ChildItem -LiteralPath $SourceFolder -Recurse -File -Force) {
                $entryName = [System.IO.Path]::GetRelativePath($SourceFolder, $file.FullName).Replace('\', '/')
                if (-not $ExtraFile.ContainsKey($entryName)) {
                    $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $entryName, [System.IO.Compression.CompressionLevel]::Optimal)
                }
            }
            foreach ($extra in $ExtraFile.GetEnumerator()) {
                $writer = [System.IO.StreamWriter]::new($zip.CreateEntry($extra.Key).Open(), [System.Text.UTF8Encoding]::new($true))
                try { $writer.Write([string]$extra.Value) } finally { $writer.Dispose() }
            }
        }
        finally {
            $zip.Dispose()
        }
    }
    $unencryptedSize = (Get-Item -LiteralPath $contentZip).Length

    Write-JorLog -Message 'Inhoud versleutelen (AES-256).'
    $info = Protect-JorIntuneWinContent -SourceFile $contentZip -DestinationFile $encrypted
    Remove-Item -LiteralPath $contentZip -Force

    $settings = [System.Xml.XmlWriterSettings]::new()
    $settings.Indent = $true
    $settings.Encoding = [System.Text.UTF8Encoding]::new($false)
    $xmlStream = [System.IO.MemoryStream]::new()
    $writer = [System.Xml.XmlWriter]::Create($xmlStream, $settings)
    $writer.WriteStartElement('ApplicationInfo')
    $writer.WriteAttributeString('xmlns', 'xsd', $null, 'http://www.w3.org/2001/XMLSchema')
    $writer.WriteAttributeString('xmlns', 'xsi', $null, 'http://www.w3.org/2001/XMLSchema-instance')
    $writer.WriteAttributeString('ToolVersion', '1.8.6.0')
    $writer.WriteElementString('Name', $(if ($Msi -and $Msi.ProductName) { $Msi.ProductName } else { $SetupFile }))
    $writer.WriteElementString('UnencryptedContentSize', [string]$unencryptedSize)
    $writer.WriteElementString('FileName', 'IntunePackage.intunewin')
    $writer.WriteElementString('SetupFile', $SetupFile)
    $writer.WriteStartElement('EncryptionInfo')
    foreach ($name in 'EncryptionKey', 'MacKey', 'InitializationVector', 'Mac', 'ProfileIdentifier', 'FileDigest', 'FileDigestAlgorithm') {
        $writer.WriteElementString($name, $info.$name)
    }
    $writer.WriteEndElement()
    if ($Msi -and $Msi.ProductCode) {
        $writer.WriteStartElement('MsiInfo')
        $writer.WriteElementString('MsiProductCode', $Msi.ProductCode)
        $writer.WriteElementString('MsiProductVersion', [string]$Msi.ProductVersion)
        $writer.WriteElementString('MsiUpgradeCode', [string]$Msi.UpgradeCode)
        $writer.WriteElementString('MsiExecutionContext', 'System')
        $writer.WriteElementString('MsiRequiresLogon', 'false')
        $writer.WriteElementString('MsiRequiresReboot', 'false')
        $writer.WriteElementString('MsiIsMachineInstall', 'true')
        $writer.WriteElementString('MsiIsUserInstall', 'false')
        $writer.WriteElementString('MsiIncludesServices', 'false')
        $writer.WriteElementString('MsiIncludesODBCDataSource', 'false')
        $writer.WriteElementString('MsiContainsSystemRegistryKeys', 'false')
        $writer.WriteElementString('MsiContainsSystemFolders', 'false')
        $writer.WriteElementString('MsiPublisher', [string]$Msi.Manufacturer)
        $writer.WriteEndElement()
    }
    $writer.WriteEndElement()
    $writer.Flush()
    $writer.Dispose()

    $outer = [System.IO.File]::Create($OutputFile)
    try {
        $zip = [System.IO.Compression.ZipArchive]::new($outer, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            # The content is already compressed and encrypted: store it as is.
            $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $encrypted, 'IntuneWinPackage/Contents/IntunePackage.intunewin', [System.IO.Compression.CompressionLevel]::NoCompression)
            $entry = $zip.CreateEntry('IntuneWinPackage/Metadata/Detection.xml', [System.IO.Compression.CompressionLevel]::Optimal)
            $entryStream = $entry.Open()
            try { $xmlStream.Position = 0; $xmlStream.CopyTo($entryStream) } finally { $entryStream.Dispose() }
        }
        finally {
            $zip.Dispose()
        }
    }
    finally {
        $outer.Dispose()
        $xmlStream.Dispose()
    }

    [pscustomobject]@{
        UnencryptedSize = $unencryptedSize
        EncryptedSize   = (Get-Item -LiteralPath $encrypted).Length
        EncryptionInfo  = $info
    }
    Remove-Item -LiteralPath $encrypted -Force
}

function Read-JorIntuneWinFile {
    <#
    .SYNOPSIS
        Reads Detection.xml from a .intunewin file and extracts the encrypted content to a file.
    .OUTPUTS
        UnencryptedSize, EncryptedSize, EncryptedFile and EncryptionInfo (as Intune's
        fileEncryptionInfo expects it).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path,

        [Parameter(Mandatory)]
        [string]
        $EncryptedFile
    )

    Add-Type -AssemblyName System.IO.Compression
    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $zip = [System.IO.Compression.ZipArchive]::new($stream, [System.IO.Compression.ZipArchiveMode]::Read)
        try {
            $metadata = $zip.GetEntry('IntuneWinPackage/Metadata/Detection.xml')
            $content = $zip.GetEntry('IntuneWinPackage/Contents/IntunePackage.intunewin')
            if ($null -eq $metadata -or $null -eq $content) {
                throw "'$Path' is geen geldig .intunewin-bestand: Detection.xml of de inhoud ontbreekt."
            }
            $reader = [System.IO.StreamReader]::new($metadata.Open())
            try { [xml]$xml = $reader.ReadToEnd() } finally { $reader.Dispose() }
            $source = $content.Open()
            $target = [System.IO.File]::Create($EncryptedFile)
            try { $source.CopyTo($target) } finally { $target.Dispose(); $source.Dispose() }
        }
        finally {
            $zip.Dispose()
        }
    }
    finally {
        $stream.Dispose()
    }

    $encryption = $xml.ApplicationInfo.EncryptionInfo
    [pscustomobject]@{
        UnencryptedSize = [long]$xml.ApplicationInfo.UnencryptedContentSize
        EncryptedSize   = (Get-Item -LiteralPath $EncryptedFile).Length
        EncryptedFile   = $EncryptedFile
        EncryptionInfo  = [ordered]@{
            encryptionKey        = $encryption.EncryptionKey
            macKey               = $encryption.MacKey
            initializationVector = $encryption.InitializationVector
            mac                  = $encryption.Mac
            profileIdentifier    = $encryption.ProfileIdentifier
            fileDigest           = $encryption.FileDigest
            fileDigestAlgorithm  = $encryption.FileDigestAlgorithm
        }
    }
}

function ConvertTo-JorWin32AppBody {
    <#
    .SYNOPSIS
        Builds the Graph body of a win32LobApp (beta) from a package of the library.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        $Package
    )

    $detection = $Package.detection
    $rule = switch ($detection.type) {
        'msi' {
            @{
                '@odata.type'          = '#microsoft.graph.win32LobAppProductCodeDetection'
                productCode            = $detection.productCode
                productVersionOperator = 'notConfigured'
                productVersion         = $null
            }
        }
        'file' {
            @{
                '@odata.type'         = '#microsoft.graph.win32LobAppFileSystemDetection'
                path                  = $detection.path
                fileOrFolderName      = $detection.name
                check32BitOn64System  = $false
                detectionType         = 'exists'
                operator              = 'notConfigured'
                detectionValue        = $null
            }
        }
        'app' {
            $detectionScript = Get-JorAppDetectionScript -Name $detection.name -Version $detection.version
            @{
                '@odata.type'         = '#microsoft.graph.win32LobAppPowerShellScriptDetection'
                scriptContent         = [Convert]::ToBase64String([byte[]]([System.Text.UTF8Encoding]::new($true).GetPreamble() + [System.Text.Encoding]::UTF8.GetBytes($detectionScript)))
                enforceSignatureCheck = $false
                runAs32Bit            = $false
            }
        }
        'registry' {
            @{
                '@odata.type'        = '#microsoft.graph.win32LobAppRegistryDetection'
                keyPath              = $detection.path
                valueName            = $(if ($detection.name) { $detection.name } else { $null })
                check32BitOn64System = $false
                detectionType        = 'exists'
                operator             = 'notConfigured'
                detectionValue       = $null
            }
        }
        default { throw "Onbekend detectietype '$($detection.type)' in pakket '$($Package.id)'." }
    }

    $body = [ordered]@{
        '@odata.type'                    = '#microsoft.graph.win32LobApp'
        displayName                      = $Package.displayName
        description                      = $(if ($Package.description) { $Package.description } else { $Package.displayName })
        publisher                        = $Package.publisher
        displayVersion                   = $Package.version
        notes                            = "Gemaakt met JorShell (pakket $($Package.id))."
        isFeatured                       = $false
        fileName                         = $Package.fileName
        setupFilePath                    = $Package.setupFile
        installCommandLine               = $Package.installCommand
        uninstallCommandLine             = $Package.uninstallCommand
        applicableArchitectures          = $(if ($Package.architecture -eq 'x64') { 'x64' } elseif ($Package.architecture -eq 'x86') { 'x86' } else { 'x86,x64' })
        minimumSupportedOperatingSystem  = @{ '@odata.type' = '#microsoft.graph.windowsMinimumOperatingSystem'; v10_1607 = $true }
        detectionRules                   = @($rule)
        installExperience                = @{
            '@odata.type'         = '#microsoft.graph.win32LobAppInstallExperience'
            runAsAccount          = $(if ($Package.runAs -eq 'user') { 'user' } else { 'system' })
            deviceRestartBehavior = 'suppress'
        }
        returnCodes                      = @(
            @{ returnCode = 0; type = 'success' }
            @{ returnCode = 1707; type = 'success' }
            @{ returnCode = 3010; type = 'softReboot' }
            @{ returnCode = 1641; type = 'hardReboot' }
            @{ returnCode = 1618; type = 'retry' }
        )
    }
    if ($Package.msi -and $Package.msi.productCode) {
        $body.msiInformation = @{
            productCode    = $Package.msi.productCode
            productVersion = $Package.msi.productVersion
            upgradeCode    = $Package.msi.upgradeCode
            requiresReboot = $false
            packageType    = 'perMachine'
            productName    = $Package.msi.productName
            publisher      = $Package.msi.manufacturer
        }
    }
    $body
}

function Invoke-JorBlobRequest {
    <#
    .SYNOPSIS
        One PUT to Azure Storage, tried up to three times.
    .DESCRIPTION
        A network error, a timeout, 408, 429 or a 5xx is worth another try; any other 4xx (an
        expired SAS URL, a refused block) is not. Self-contained: Send-JorBlobContent copies it into
        its parallel runspaces, where the module's other functions do not exist.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Uri,

        [Parameter(Mandatory)]
        $Body,

        [Parameter(Mandatory)]
        [string]
        $ContentType,

        [hashtable]
        $Headers = @{},

        [Parameter(Mandatory)]
        [string]
        $What
    )

    for ($attempt = 1; ; $attempt++) {
        try {
            $null = Invoke-WebRequest -Method Put -Uri $Uri -Body $Body -Headers $Headers -ContentType $ContentType -TimeoutSec 300 -ErrorAction Stop
            return
        }
        catch {
            $status = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
            if ($attempt -ge 3 -or ($status -ge 400 -and $status -lt 500 -and $status -notin 408, 429)) {
                throw "$What mislukt na $attempt poging(en): $($_.Exception.Message)"
            }
            Start-Sleep -Seconds (2 * $attempt)
        }
    }
}

function Send-JorBlobContent {
    <#
    .SYNOPSIS
        Uploads a file to a blob URL in blocks, several at a time, and commits the block list.
    .DESCRIPTION
        Blocks go up $Parallel at a time in rounds of $Parallel * 2; between rounds the SAS URL is
        renewed via -RenewScript once it is older than 5 minutes. Every block and the block list are
        tried up to three times (Invoke-JorBlobRequest). Does not check the host: Send-JorAzureBlob
        does, and is the only caller.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Uri,

        [Parameter(Mandatory)]
        [string]
        $Path,

        [scriptblock]
        $RenewScript,

        [ValidateRange(1, 100)]
        [int]
        $BlockSizeMB = 6,

        [ValidateRange(1, 16)]
        [int]
        $Parallel = 4
    )

    $blockSize = $BlockSizeMB * 1MB
    $total = (Get-Item -LiteralPath $Path).Length
    $blocks = [int][math]::Max(1, [math]::Ceiling($total / $blockSize))
    $ids = [string[]](0..($blocks - 1) | ForEach-Object { [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($_.ToString('0000'))) })
    $request = ${function:Invoke-JorBlobRequest}.ToString()
    $sas = [Diagnostics.Stopwatch]::StartNew()
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $nextLog = 10

    for ($first = 0; $first -lt $blocks; $first += $Parallel * 2) {
        if ($RenewScript -and $sas.Elapsed.TotalMinutes -gt 5) {
            $Uri = [string](& $RenewScript)
            $sas.Restart()
        }
        $last = [math]::Min($first + $Parallel * 2, $blocks) - 1
        $failed = $null
        $first..$last | ForEach-Object -ThrottleLimit $Parallel -ErrorVariable failed -Parallel {
            ${function:Invoke-JorBlobRequest} = $using:request
            $size = $using:blockSize
            $stream = [System.IO.File]::Open($using:Path, 'Open', 'Read', 'Read')
            try {
                $offset = [long]$_ * $size
                $chunk = [byte[]]::new([math]::Min($size, $stream.Length - $offset))
                $stream.Position = $offset
                $stream.ReadExactly($chunk, 0, $chunk.Length)
            }
            finally {
                $stream.Dispose()
            }
            $id = ($using:ids)[$_]
            Invoke-JorBlobRequest -Uri "$using:Uri&comp=block&blockid=$([uri]::EscapeDataString($id))" -Body $chunk -ContentType 'application/octet-stream' -Headers @{ 'x-ms-blob-type' = 'BlockBlob' } -What "Blok $($_ + 1) van $using:blocks uploaden"
        } 2>$null
        if ($failed) { throw $failed[0].Exception.Message }

        $percent = [math]::Floor(($last + 1) * 100 / $blocks)
        if ($percent -ge $nextLog) {
            Write-JorLog -Message "Upload: $percent% ($([math]::Round([math]::Min(($last + 1) * [long]$blockSize, $total) / 1MB)) van $([math]::Round($total / 1MB)) MB)."
            $nextLog = $percent - $percent % 10 + 10
        }
    }

    $list = '<?xml version="1.0" encoding="utf-8"?><BlockList>' + (($ids | ForEach-Object { "<Latest>$_</Latest>" }) -join '') + '</BlockList>'
    Invoke-JorBlobRequest -Uri "$Uri&comp=blocklist" -Body $list -ContentType 'application/xml' -What 'Upload afronden'
    $seconds = [math]::Max(0.1, $clock.Elapsed.TotalSeconds)
    Write-JorLog -Message "Upload klaar: $([math]::Round($total / 1MB, 1)) MB in $([math]::Round($seconds)) s ($([math]::Round($total / 1MB / $seconds, 1)) MB/s)."
}

function Send-JorAzureBlob {
    <#
    .SYNOPSIS
        Uploads a file to the Azure Storage SAS URL that Intune hands out, in blocks.
    .DESCRIPTION
        Only accepts https URLs on *.blob.core.windows.net (Microsoft's storage for Intune content),
        also after a renewal via -RenewScript. The upload itself: Send-JorBlobContent.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Uri,

        [Parameter(Mandatory)]
        [string]
        $Path,

        [scriptblock]
        $RenewScript,

        [ValidateRange(1, 100)]
        [int]
        $BlockSizeMB = 6
    )

    $assertUri = {
        param([string]$Value)
        $parsed = [uri]$Value
        if ($parsed.Scheme -ne 'https' -or $parsed.Host -notmatch '\.blob\.core\.windows\.net$') {
            throw "Geweigerd: de upload-URL van Intune wijst niet naar Azure Storage ($($parsed.Host))."
        }
    }
    & $assertUri $Uri
    $renew = $null
    if ($RenewScript) {
        # A closure: inside Send-JorBlobContent the name $RenewScript means this wrapper itself.
        $renew = {
            $renewed = [string](& $RenewScript)
            & $assertUri $renewed
            $renewed
        }.GetNewClosure()
    }
    Send-JorBlobContent -Uri $Uri -Path $Path -RenewScript $renew -BlockSizeMB $BlockSizeMB
}

function Wait-JorIntuneFileState {
    <#
    .SYNOPSIS
        Polls an Intune content file until its uploadState reaches the wanted state.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $FileUri,

        [Parameter(Mandatory)]
        [string]
        $State,

        [ValidateRange(10, 1800)]
        [int]
        $TimeoutSeconds = 600
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ($true) {
        $file = Invoke-JorGraph -JorContext $JorContext -Uri $FileUri -ApiVersion beta
        if ($file.uploadState -eq $State) {
            return $file
        }
        if ($file.uploadState -match 'Fail|TimedOut') {
            throw "Intune meldt '$($file.uploadState)' voor de inhoud van de app."
        }
        if ((Get-Date) -gt $deadline) {
            throw "Intune bereikte '$State' niet binnen $TimeoutSeconds seconden (nu: $($file.uploadState))."
        }
        Start-Sleep -Seconds 3
    }
}
