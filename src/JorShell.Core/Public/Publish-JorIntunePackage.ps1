function Publish-JorIntunePackage {
    <#
    .SYNOPSIS
        Creates a Win32 app in Intune from a package of the library and uploads its content.
    .DESCRIPTION
        Steps (Graph beta, the same flow as the Intune portal):
        1. create the win32LobApp with detection rule, commands and return codes;
        2. create a content version and a content file, wait for the Azure Storage upload URL;
        3. upload the encrypted content in blocks to Azure Storage;
        4. commit the file with its encryption info and wait until Intune has processed it;
        5. set the committed content version on the app.
        When a step fails the half-made app is deleted again. Must run inside Invoke-JorChange
        (Invoke-JorGraph refuses writes elsewhere). Returns the app (id, displayName, version).
    .PARAMETER JorContext
        Context of an action that changes (Operator role).
    .PARAMETER Id
        Id of the package in the library.
    .EXAMPLE
        Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target '7-Zip 23.01' -Operation 'Win32-app publiceren' -ScriptBlock {
            Publish-JorIntunePackage -JorContext $JorContext -Id 7-zip-23.01
        }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9][a-z0-9.-]{0,63}$')]
        [string]
        $Id
    )

    $package = Get-JorIntunePackage -Id $Id
    $work = Join-Path (Get-JorConfig).TempPath ("upload-" + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $work -Force
    $app = $null
    try {
        $content = Read-JorIntuneWinFile -Path $package.path -EncryptedFile (Join-Path $work 'IntunePackage.intunewin')

        Write-JorLog -Message "Win32-app '$($package.displayName) $($package.version)' aanmaken."
        $app = Invoke-JorGraph -JorContext $JorContext -Method POST -ApiVersion beta -Uri 'deviceAppManagement/mobileApps' -Body (ConvertTo-JorWin32AppBody -Package $package)
        $appUri = "deviceAppManagement/mobileApps/$($app.id)/microsoft.graph.win32LobApp"

        $version = Invoke-JorGraph -JorContext $JorContext -Method POST -ApiVersion beta -Uri "$appUri/contentVersions" -Body @{}
        $filesUri = "$appUri/contentVersions/$($version.id)/files"
        $file = Invoke-JorGraph -JorContext $JorContext -Method POST -ApiVersion beta -Uri $filesUri -Body @{
            '@odata.type' = '#microsoft.graph.mobileAppContentFile'
            name          = $package.fileName
            size          = $content.UnencryptedSize
            sizeEncrypted = $content.EncryptedSize
            manifest      = $null
            isDependency  = $false
        }
        $fileUri = "$filesUri/$($file.id)"
        $file = Wait-JorIntuneFileState -JorContext $JorContext -FileUri $fileUri -State 'azureStorageUriRequestSuccess'

        Write-JorLog -Message "Inhoud uploaden ($([math]::Round($content.EncryptedSize / 1MB, 1)) MB)."
        $renew = {
            $null = Invoke-JorGraph -JorContext $JorContext -Method POST -ApiVersion beta -Uri "$fileUri/renewUpload"
            (Wait-JorIntuneFileState -JorContext $JorContext -FileUri $fileUri -State 'azureStorageUriRenewalSuccess').azureStorageUri
        }
        Send-JorAzureBlob -Uri $file.azureStorageUri -Path $content.EncryptedFile -RenewScript $renew

        Write-JorLog -Message 'Upload vastleggen; Intune verwerkt de inhoud.'
        $null = Invoke-JorGraph -JorContext $JorContext -Method POST -ApiVersion beta -Uri "$fileUri/commit" -Body @{ fileEncryptionInfo = $content.EncryptionInfo }
        $null = Wait-JorIntuneFileState -JorContext $JorContext -FileUri $fileUri -State 'commitFileSuccess' -TimeoutSeconds 1200

        $null = Invoke-JorGraph -JorContext $JorContext -Method PATCH -ApiVersion beta -Uri "deviceAppManagement/mobileApps/$($app.id)" -Body @{
            '@odata.type'           = '#microsoft.graph.win32LobApp'
            committedContentVersion = [string]$version.id
        }
        Write-JorLog -Message "Win32-app gepubliceerd (id $($app.id))."
        [pscustomobject]@{ id = $app.id; displayName = $package.displayName; version = $package.version }
    }
    catch {
        $failure = $_
        if ($app -and $app.id) {
            Write-JorLog -Level Warn -Message "Publiceren mislukt; de half aangemaakte app ($($app.id)) wordt weer verwijderd."
            try {
                $null = Invoke-JorGraph -JorContext $JorContext -Method DELETE -ApiVersion beta -Uri "deviceAppManagement/mobileApps/$($app.id)"
            }
            catch {
                Write-JorLog -Level Warn -Message "Opruimen mislukt; verwijder app $($app.id) zelf in Intune: $($_.Exception.Message)"
            }
        }
        throw $failure
    }
    finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}
