[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The Graph mock of the upload test remembers the commit across calls.')]
param()

# Intune packages: the .intunewin format, the package library, publishing and the actions.
# Graph and Azure Storage are mocked: no test talks to a tenant.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $env:JORSHELL_CHILD = '1'
    $testRoot = Join-Path ([IO.Path]::GetTempPath()) ("jorshell-packages-" + [guid]::NewGuid().ToString('N'))
    $env:JORSHELL_DATA_PATH = Join-Path $testRoot 'data'
    $null = New-Item -ItemType Directory -Path $env:JORSHELL_DATA_PATH -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force

    function Add-SourceFolder([string]$Name) {
        $folder = Join-Path $testRoot $Name
        $null = New-Item -ItemType Directory -Path (Join-Path $folder 'files') -Force
        Set-Content -LiteralPath (Join-Path $folder 'install.cmd') -Value 'echo install'
        [IO.File]::WriteAllBytes((Join-Path $folder 'files' 'data.bin'), [byte[]](0..255 + 0..255))
        $folder
    }

    function Add-TestPackage([string]$Name = 'Test App', [string]$Version = '1.0', [switch]$Force) {
        $source = Add-SourceFolder ("src-" + [guid]::NewGuid().ToString('N').Substring(0, 6))
        New-JorIntunePackage -SourceFolder $source -SetupFile install.cmd -DisplayName $Name -Version $Version -Publisher Contoso `
            -InstallCommand 'install.cmd' -UninstallCommand 'uninstall.cmd' -DetectionType file -DetectionPath 'C:\Program Files\Test' -DetectionName test.exe `
            -Force:$Force -Confirm:$false 6>$null
    }

    function Get-ChangeContext([switch]$Preview) {
        [pscustomobject]@{
            PSTypeName = 'JorShell.Context'; Role = 'Operator'; Account = 'admin@contoso.example'
            WhatIf = [bool]$Preview; ChangeGuard = $false; ActiveChange = 0; ApprovedChanges = $null
            Changes = [ordered]@{ planned = 0; done = 0; skipped = 0; failed = 0; declined = 0 }
        }
    }
}

AfterAll {
    Remove-Item Env:\JORSHELL_CHILD, Env:\JORSHELL_DATA_PATH -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'New-JorIntunePackage' {
    It 'builds a .intunewin whose content decrypts to the zipped source folder' {
        $package = Add-TestPackage -Name 'Round Trip' -Version '2.1'
        $package.id | Should -Be 'round-trip-2.1'
        $package.detection.type | Should -Be 'file'
        Test-Path -LiteralPath $package.path | Should -BeTrue

        $encrypted = Join-Path $testRoot 'roundtrip.bin'
        $content = & (Get-Module JorShell.Core) { param($Path, $Out) Read-JorIntuneWinFile -Path $Path -EncryptedFile $Out } $package.path $encrypted
        $bytes = [IO.File]::ReadAllBytes($encrypted)
        $hmac = [Security.Cryptography.HMACSHA256]::new([Convert]::FromBase64String($content.EncryptionInfo.macKey))
        [Convert]::ToBase64String($hmac.ComputeHash($bytes, 32, $bytes.Length - 32)) | Should -Be $content.EncryptionInfo.mac

        $aes = [Security.Cryptography.Aes]::Create()
        $aes.Key = [Convert]::FromBase64String($content.EncryptionInfo.encryptionKey)
        $iv = [byte[]]$bytes[32..47]
        [Convert]::ToBase64String($iv) | Should -Be $content.EncryptionInfo.initializationVector
        $plain = $aes.DecryptCbc([byte[]]$bytes[48..($bytes.Length - 1)], $iv)
        $plain.Length | Should -Be $content.UnencryptedSize
        [Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData($plain)) | Should -Be $content.EncryptionInfo.fileDigest
        $content.EncryptionInfo.profileIdentifier | Should -Be 'ProfileVersion1'

        $zipFile = Join-Path $testRoot 'roundtrip.zip'
        [IO.File]::WriteAllBytes($zipFile, $plain)
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [IO.Compression.ZipFile]::OpenRead($zipFile)
        try { @($zip.Entries.FullName | Sort-Object) | Should -Be @('files/data.bin', 'install.cmd') } finally { $zip.Dispose() }
    }

    It 'writes the package description next to the file and lists it' {
        $null = Add-TestPackage -Name 'Listed' -Version '1.0'
        $listed = @(Get-JorIntunePackage | Where-Object id -EQ 'listed-1.0')
        $listed.Count | Should -Be 1
        $listed[0].installCommand | Should -Be 'install.cmd'
        $listed[0].publisher | Should -Be 'Contoso'
        $listed[0].fileName | Should -Be 'listed-1.0.intunewin'
    }

    It 'refuses to overwrite a package unless forced' {
        $null = Add-TestPackage -Name 'Twice' -Version '1.0'
        { Add-TestPackage -Name 'Twice' -Version '1.0' } | Should -Throw '*bestaat al*'
        (Add-TestPackage -Name 'Twice' -Version '1.0' -Force).id | Should -Be 'twice-1.0'
    }

    It 'asks for name, version, commands and detection when the installer is not an MSI' {
        $source = Add-SourceFolder 'src-missing'
        { New-JorIntunePackage -SourceFolder $source -SetupFile install.cmd -Confirm:$false } | Should -Throw '*naam, versie, uitgever, installatieopdracht, verwijderopdracht, detectie*'
    }

    It 'refuses a drive root, a missing setup file and a folder inside the data folder' {
        { New-JorIntunePackage -SourceFolder 'C:\' -SetupFile x.exe -Confirm:$false } | Should -Throw '*hoofdmap*'
        $source = Add-SourceFolder 'src-nosetup'
        { New-JorIntunePackage -SourceFolder $source -SetupFile setup.exe -DisplayName A -Version 1 -Publisher B -InstallCommand a -UninstallCommand b -DetectionType file -DetectionPath C:\A -DetectionName a -Confirm:$false } |
            Should -Throw '*staat niet in*'
        $inside = Join-Path $env:JORSHELL_DATA_PATH 'inside'
        $null = New-Item -ItemType Directory -Path $inside -Force
        Set-Content -LiteralPath (Join-Path $inside 'install.cmd') -Value 'x'
        { New-JorIntunePackage -SourceFolder $inside -SetupFile install.cmd -DisplayName A -Version 1 -Publisher B -InstallCommand a -UninstallCommand b -DetectionType file -DetectionPath C:\A -DetectionName a -Confirm:$false } |
            Should -Throw '*datamap*'
    }

    It 'normalizes a registry detection and refuses one outside HKLM or HKCU' {
        $source = Add-SourceFolder 'src-registry'
        $package = New-JorIntunePackage -SourceFolder $source -SetupFile install.cmd -DisplayName Reg -Version 1 -Publisher B -InstallCommand a -UninstallCommand b `
            -DetectionType registry -DetectionPath 'HKLM\SOFTWARE\Reg\' -DetectionName Version -Confirm:$false 6>$null
        $package.detection.path | Should -Be 'HKEY_LOCAL_MACHINE\SOFTWARE\Reg'
        $package.detection.name | Should -Be 'Version'
        { New-JorIntunePackage -SourceFolder $source -SetupFile install.cmd -DisplayName Reg2 -Version 1 -Publisher B -InstallCommand a -UninstallCommand b -DetectionType registry -DetectionPath 'SOFTWARE\Reg' -Confirm:$false } |
            Should -Throw '*HKEY_LOCAL_MACHINE*'
    }

    It 'uses the MSI properties as defaults' {
        Mock Get-JorMsiInformation -ModuleName JorShell.Core { [pscustomobject]@{ ProductCode = '{11111111-2222-3333-4444-555555555555}'; ProductVersion = '23.01'; ProductName = '7-Zip 23.01 (x64)'; Manufacturer = 'Igor Pavlov'; UpgradeCode = '{AAAAAAAA-2222-3333-4444-555555555555}' } }
        $source = Add-SourceFolder 'src-msi'
        Set-Content -LiteralPath (Join-Path $source 'app.msi') -Value 'not really an msi'
        $package = New-JorIntunePackage -SourceFolder $source -SetupFile app.msi -Confirm:$false 6>$null
        $package.id | Should -Be '7-zip-23-01-x64-23.01'
        $package.installCommand | Should -Be 'msiexec /i "app.msi" /qn /norestart'
        $package.uninstallCommand | Should -Be 'msiexec /x {11111111-2222-3333-4444-555555555555} /qn /norestart'
        $package.detection.type | Should -Be 'msi'
        $package.msi.upgradeCode | Should -Be '{AAAAAAAA-2222-3333-4444-555555555555}'
    }
}

Describe 'Get-JorIntunePackage and Remove-JorIntunePackage' {
    It 'skips a broken package folder with a warning' {
        $broken = Join-Path $env:JORSHELL_DATA_PATH 'packages' 'broken-1'
        $null = New-Item -ItemType Directory -Path $broken -Force
        Set-Content -LiteralPath (Join-Path $broken 'package.json') -Value '{"id":"broken-1","fileName":"missing.intunewin"}'
        $warnings = $null
        $all = @(Get-JorIntunePackage -WarningVariable warnings -WarningAction SilentlyContinue)
        $all.id | Should -Not -Contain 'broken-1'
        "$warnings" | Should -BeLike '*broken-1*'
        { Get-JorIntunePackage -Id 'nope' } | Should -Throw '*staat niet in de bibliotheek*'
        Remove-Item -LiteralPath $broken -Recurse -Force
    }

    It 'removes a package and audits it under the tenant' {
        Mock Write-JorAudit -ModuleName JorShell.Core { }
        $package = Add-TestPackage -Name 'Gone' -Version '1'
        Remove-JorIntunePackage -Id $package.id -Tenant contoso -Confirm:$false
        Test-Path -LiteralPath (Split-Path -Parent $package.path) | Should -BeFalse
        Should -Invoke Write-JorAudit -ModuleName JorShell.Core -Times 1 -ParameterFilter { $Tenant -eq 'contoso' -and $Action -eq 'jorshell.packages.remove' }
    }
}

Describe 'Win32 app body' {
    It 'turns every detection type into the matching Graph rule' {
        $base = @{ id = 'x'; displayName = 'X'; version = '1'; publisher = 'P'; fileName = 'x.intunewin'; setupFile = 's.exe'; installCommand = 'i'; uninstallCommand = 'u'; architecture = 'both'; runAs = 'user'; msi = $null; description = $null }
        $build = { param($Package) & (Get-Module JorShell.Core) { param($P) ConvertTo-JorWin32AppBody -Package $P } $Package }

        $msi = [pscustomobject]($base + @{ detection = [pscustomobject]@{ type = 'msi'; productCode = '{X}' } })
        $body = & $build $msi
        $body.detectionRules[0]['@odata.type'] | Should -Be '#microsoft.graph.win32LobAppProductCodeDetection'
        $body.applicableArchitectures | Should -Be 'x86,x64'
        $body.installExperience.runAsAccount | Should -Be 'user'
        $body.description | Should -Be 'X'

        $file = [pscustomobject]($base + @{ detection = [pscustomobject]@{ type = 'file'; path = 'C:\A'; name = 'a.exe' } })
        (& $build $file).detectionRules[0].fileOrFolderName | Should -Be 'a.exe'

        $registry = [pscustomobject]($base + @{ detection = [pscustomobject]@{ type = 'registry'; path = 'HKEY_LOCAL_MACHINE\SOFTWARE\A'; name = $null } })
        (& $build $registry).detectionRules[0].keyPath | Should -Be 'HKEY_LOCAL_MACHINE\SOFTWARE\A'
    }
}

Describe 'Publish-JorIntunePackage' {
    BeforeAll {
        $published = Add-TestPackage -Name 'Upload' -Version '3.0'
    }

    BeforeEach {
        Mock Write-JorLog -ModuleName JorShell.Core { }
        Mock Start-Sleep -ModuleName JorShell.Core { }
        Mock Send-JorAzureBlob -ModuleName JorShell.Core { }
        Mock Invoke-JorGraph -ModuleName JorShell.Core { throw "Onverwachte aanroep: $Method $Uri" }
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Method -eq 'POST' -and $Uri -eq 'deviceAppManagement/mobileApps' } { [pscustomobject]@{ id = 'app-1' } }
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Method -eq 'POST' -and $Uri -like '*/contentVersions' } { [pscustomobject]@{ id = '1' } }
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Method -eq 'POST' -and $Uri -like '*/files' } { [pscustomobject]@{ id = 'file-1'; uploadState = 'azureStorageUriRequestPending' } }
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Method -notin 'POST', 'PATCH', 'PUT', 'DELETE' -and $Uri -like '*/files/file-1' } {
            [pscustomobject]@{ id = 'file-1'; uploadState = $(if ((Get-Variable -Name committed -Scope Global -ValueOnly -ErrorAction SilentlyContinue)) { 'commitFileSuccess' } else { 'azureStorageUriRequestSuccess' }); azureStorageUri = 'https://example.blob.core.windows.net/c/x?sig=1' }
        }
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Method -eq 'POST' -and $Uri -like '*/commit' } { $global:committed = $true }
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Method -in 'PATCH', 'DELETE' } { }
        Remove-Variable -Name committed -Scope Global -ErrorAction SilentlyContinue
    }

    AfterAll {
        Remove-Variable -Name committed -Scope Global -ErrorAction SilentlyContinue
    }

    It 'creates the app, uploads, commits with the encryption info and sets the content version' {
        $app = Publish-JorIntunePackage -JorContext (Get-ChangeContext) -Id $published.id
        $app.id | Should -Be 'app-1'
        Should -Invoke Send-JorAzureBlob -ModuleName JorShell.Core -Times 1 -ParameterFilter { $Uri -like 'https://example.blob.core.windows.net/*' }
        Should -Invoke Invoke-JorGraph -ModuleName JorShell.Core -Times 1 -ParameterFilter {
            $Uri -like '*/commit' -and $Body.fileEncryptionInfo.profileIdentifier -eq 'ProfileVersion1' -and $Body.fileEncryptionInfo.fileDigestAlgorithm -eq 'SHA256' -and $Body.fileEncryptionInfo.encryptionKey
        }
        Should -Invoke Invoke-JorGraph -ModuleName JorShell.Core -Times 1 -ParameterFilter { $Method -eq 'PATCH' -and $Body.committedContentVersion -eq '1' }
        Should -Invoke Invoke-JorGraph -ModuleName JorShell.Core -Times 0 -ParameterFilter { $Method -eq 'DELETE' }
    }

    It 'deletes the half-made app when the upload fails' {
        Mock Send-JorAzureBlob -ModuleName JorShell.Core { throw 'netwerkfout' }
        { Publish-JorIntunePackage -JorContext (Get-ChangeContext) -Id $published.id } | Should -Throw '*netwerkfout*'
        Should -Invoke Invoke-JorGraph -ModuleName JorShell.Core -Times 1 -ParameterFilter { $Method -eq 'DELETE' -and $Uri -eq 'deviceAppManagement/mobileApps/app-1' }
    }
}

Describe 'Send-JorAzureBlob' {
    It 'only uploads to Azure Storage' {
        $file = Join-Path $testRoot 'blob.bin'
        [IO.File]::WriteAllBytes($file, [byte[]](1, 2, 3))
        { & (Get-Module JorShell.Core) { param($F) Send-JorAzureBlob -Uri 'https://evil.example.com/x?sig=1' -Path $F } $file } | Should -Throw '*Azure Storage*'
        { & (Get-Module JorShell.Core) { param($F) Send-JorAzureBlob -Uri 'http://a.blob.core.windows.net/x?sig=1' -Path $F } $file } | Should -Throw '*Azure Storage*'
    }
}

Describe 'Set-JorIntuneAppAssignment' {
    BeforeEach {
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Method -notin 'POST', 'PATCH', 'PUT', 'DELETE' } {
            [pscustomobject]@{ intent = 'available'; target = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = '11111111-1111-1111-1111-111111111111' }; settings = $null }
            [pscustomobject]@{ intent = 'required'; target = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = '22222222-2222-2222-2222-222222222222' }; settings = $null }
        }
        Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Method -eq 'POST' } { }
    }

    It 'keeps other assignments and replaces the one for the same group' {
        Set-JorIntuneAppAssignment -JorContext (Get-ChangeContext) -AppId '33333333-3333-3333-3333-333333333333' -Intent required -Target group -GroupId '11111111-1111-1111-1111-111111111111'
        Should -Invoke Invoke-JorGraph -ModuleName JorShell.Core -Times 1 -ParameterFilter {
            $list = @($Body.mobileAppAssignments)
            $Uri -like '*/assign' -and $list.Count -eq 2 -and
            @($list | Where-Object { $_.target.groupId -eq '11111111-1111-1111-1111-111111111111' }).Count -eq 1 -and
            @($list | Where-Object { $_.target.groupId -eq '11111111-1111-1111-1111-111111111111' })[0].intent -eq 'required'
        }
    }

    It "refuses 'available' for all devices" {
        { Set-JorIntuneAppAssignment -JorContext (Get-ChangeContext) -AppId '33333333-3333-3333-3333-333333333333' -Intent available -Target allDevices } | Should -Throw '*alle apparaten*'
    }
}

Describe 'Package actions' {
    BeforeAll {
        $actionPackage = Add-TestPackage -Name 'Action' -Version '1.5'
        $publishScript = Join-Path $repoRoot 'actions' 'intune.packages.publish' 'action.ps1'
    }

    BeforeEach {
        Mock Write-JorLog { }
        Mock Publish-JorIntunePackage { [pscustomobject]@{ id = '44444444-4444-4444-4444-444444444444'; displayName = 'Action'; version = '1.5' } }
        Mock Set-JorIntuneAppAssignment { }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'deviceAppManagement/mobileApps*' } { }
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'groups*' } { [pscustomobject]@{ id = '55555555-5555-5555-5555-555555555555'; displayName = 'Laptops'; groupTypes = @(); mailEnabled = $false; securityEnabled = $true } }
    }

    It 'plans creating and assigning in the preview without calling Intune' {
        $context = Get-ChangeContext -Preview
        $rows = @(& $publishScript -JorContext $context -Package $actionPackage.id -Intent required -Target group -Group Laptops -WhatIf -Confirm:$false 6>$null)
        $rows.Count | Should -Be 2
        $context.Changes.planned | Should -Be 2
        Should -Invoke Publish-JorIntunePackage -Times 0
        Should -Invoke Set-JorIntuneAppAssignment -Times 0
    }

    It 'publishes and assigns to the group with the new app id' {
        $rows = @(& $publishScript -JorContext (Get-ChangeContext) -Package $actionPackage.id -Intent required -Target group -Group Laptops -Confirm:$false 6>$null)
        $rows[1].AppId | Should -Be '44444444-4444-4444-4444-444444444444'
        Should -Invoke Set-JorIntuneAppAssignment -Times 1 -ParameterFilter { $AppId -eq '44444444-4444-4444-4444-444444444444' -and $GroupId -eq '55555555-5555-5555-5555-555555555555' -and $Intent -eq 'required' }
    }

    It 'does not create an app that already exists with this version, but still assigns it' {
        Mock Invoke-JorGraph -ParameterFilter { $Uri -like 'deviceAppManagement/mobileApps*' } { [pscustomobject]@{ id = '66666666-6666-6666-6666-666666666666'; displayName = 'Action'; displayVersion = '1.5' } }
        $rows = @(& $publishScript -JorContext (Get-ChangeContext) -Package $actionPackage.id -Intent available -Target allUsers -Confirm:$false 6>$null)
        $rows[0].Result | Should -Be 'Bestaat al'
        Should -Invoke Publish-JorIntunePackage -Times 0
        Should -Invoke Set-JorIntuneAppAssignment -Times 1 -ParameterFilter { $AppId -eq '66666666-6666-6666-6666-666666666666' -and $Target -eq 'allUsers' }
    }

    It 'builds a package through the build action' {
        $source = Add-SourceFolder 'src-action'
        $row = & (Join-Path $repoRoot 'actions' 'intune.packages.build' 'action.ps1') -JorContext (Get-ChangeContext) -SourceFolder "`"$source`"" -SetupFile install.cmd `
            -DisplayName 'Built' -Version '9' -Publisher P -InstallCommand install.cmd -UninstallCommand x -DetectionType file -DetectionPath 'C:\B' -DetectionName b.exe 6>$null
        $row.Package | Should -Be 'built-9'
        $row.Detection | Should -Be 'Bestand C:\B\b.exe'
    }

    It 'accepts only a library id for a package parameter' {
        $manifest = Get-JorAction -Id intune.packages.publish
        $checked = & (Get-Module JorShell.Core) { param($M) ConvertTo-JorActionParameterSet -Action $M -InputObject @{ Package = '../evil' } } $manifest
        @($checked.Problems).field | Should -Contain 'Package'
    }
}

Describe 'Reserved tenant ids' {
    It 'refuses a tenant id that is a folder of JorShell' {
        $problems = @(Test-JorTenantProfile -InputObject @{ id = 'packages'; displayName = 'X'; tenantId = '00000000-0000-0000-0000-000000000001'; primaryDomain = 'x.example.com'; authMode = 'delegated' })
        @($problems | Where-Object field -EQ 'id').message | Should -BeLike '*gereserveerd*'
    }
}
