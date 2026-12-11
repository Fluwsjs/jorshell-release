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

        $Msi
    )

    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $contentZip = Join-Path $WorkFolder 'content.zip'
    $encrypted = Join-Path $WorkFolder 'IntunePackage.intunewin'

    Write-JorLog -Message "Bronmap inpakken: $SourceFolder"
    [System.IO.Compression.ZipFile]::CreateFromDirectory($SourceFolder, $contentZip, [System.IO.Compression.CompressionLevel]::Optimal, $false)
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

function Send-JorAzureBlob {
    <#
    .SYNOPSIS
        Uploads a file to the Azure Storage SAS URL that Intune hands out, in blocks.
    .DESCRIPTION
        Only accepts https URLs on *.blob.core.windows.net (Microsoft's storage for Intune content).
        The SAS URL is renewed via -RenewScript when the upload takes longer than 7 minutes.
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

    $blockSize = $BlockSizeMB * 1MB
    $buffer = [byte[]]::new($blockSize)
    $ids = [System.Collections.Generic.List[string]]::new()
    $started = [Diagnostics.Stopwatch]::StartNew()
    $total = (Get-Item -LiteralPath $Path).Length
    $blocks = [math]::Max(1, [math]::Ceiling($total / $blockSize))
    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $index = 0
        while (($read = $stream.Read($buffer, 0, $blockSize)) -gt 0) {
            if ($RenewScript -and $started.Elapsed.TotalMinutes -gt 7) {
                $Uri = [string](& $RenewScript)
                & $assertUri $Uri
                $started.Restart()
            }
            $id = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($index.ToString('0000')))
            $chunk = $buffer
            if ($read -lt $blockSize) {
                $chunk = [byte[]]::new($read)
                [Array]::Copy($buffer, $chunk, $read)
            }
            $null = Invoke-WebRequest -Method Put -Uri "$Uri&comp=block&blockid=$([uri]::EscapeDataString($id))" -Body $chunk -Headers @{ 'x-ms-blob-type' = 'BlockBlob' } -ContentType 'application/octet-stream' -ErrorAction Stop
            $ids.Add($id)
            $index++
            if ($index % 10 -eq 0 -or $index -eq $blocks) {
                Write-JorLog -Message "Upload: blok $index van $blocks."
            }
        }
    }
    finally {
        $stream.Dispose()
    }

    $list = '<?xml version="1.0" encoding="utf-8"?><BlockList>' + (($ids | ForEach-Object { "<Latest>$_</Latest>" }) -join '') + '</BlockList>'
    $null = Invoke-WebRequest -Method Put -Uri "$Uri&comp=blocklist" -Body $list -ContentType 'application/xml' -ErrorAction Stop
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
