Set-StrictMode -Version 3.0

# Builds and signs a JorShell release (see build/New-JorShellRelease.ps1 and the GitHub workflow).
# Only what is listed here goes into a release: never configuration, tenants, data or tests.
$script:ReleaseIncludes = @(
    'Start-JorShell.ps1'
    'README.md'
    'CHANGELOG.md'
    'src'
    'actions'
    'assessment'
    'setup'
    'install/JorShell.ps1'
    'install/JorShell.ico'
    'install/JorShellSplash.ps1'
    'config/app-permissions.json'
    'config/modules.json'
    'config/release-key.json'
    'config/tenants.example.json'
    'config/roletemplates.example.json'
    'frontend/dist'
)

function Get-JorReleaseVersion {
    <#
    .SYNOPSIS
        The version of the release: ModuleVersion of JorShell.Core.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Root
    )

    (Import-PowerShellDataFile -LiteralPath (Join-Path $Root 'src' 'JorShell.Core' 'JorShell.Core.psd1')).ModuleVersion
}

function Get-JorChangelogNote {
    <#
    .SYNOPSIS
        The text under '## <version>' in CHANGELOG.md, or an empty string.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path,

        [Parameter(Mandatory)]
        [string]
        $Version
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return ''
    }
    $lines = Get-Content -LiteralPath $Path
    $notes = [System.Collections.Generic.List[string]]::new()
    $inside = $false
    foreach ($line in $lines) {
        if ($line -match '^##\s+(\S+)') {
            if ($inside) { break }
            $inside = $Matches[1] -eq $Version
            continue
        }
        if ($inside) { $notes.Add($line) }
    }
    ($notes -join "`n").Trim()
}

function New-JorReleaseKeyPair {
    <#
    .SYNOPSIS
        A new ECDSA P-256 key pair: PublicKey (SubjectPublicKeyInfo) and PrivateKey (PKCS#8), both base64.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Only creates a key in memory.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $ecdsa = [System.Security.Cryptography.ECDsa]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
    try {
        [pscustomobject]@{
            PublicKey  = [Convert]::ToBase64String($ecdsa.ExportSubjectPublicKeyInfo())
            PrivateKey = [Convert]::ToBase64String($ecdsa.ExportPkcs8PrivateKey())
        }
    }
    finally {
        $ecdsa.Dispose()
    }
}

function Get-JorReleaseSignature {
    <#
    .SYNOPSIS
        Signs bytes with a PKCS#8 private key (base64): ECDSA P-256, SHA-256, IEEE P1363, base64.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [byte[]]
        $Data,

        [Parameter(Mandatory)]
        [string]
        $PrivateKey
    )

    $ecdsa = [System.Security.Cryptography.ECDsa]::Create()
    try {
        $read = 0
        $ecdsa.ImportPkcs8PrivateKey([Convert]::FromBase64String($PrivateKey.Trim()), [ref]$read)
        [Convert]::ToBase64String($ecdsa.SignData($Data, [System.Security.Cryptography.HashAlgorithmName]::SHA256))
    }
    finally {
        $ecdsa.Dispose()
    }
}

function New-JorReleasePackage {
    <#
    .SYNOPSIS
        Builds JorShell-<version>.zip, release-manifest.json(.sig), Install-JorShell.ps1 and JorShell-Setup.cmd in OutputPath.
    .DESCRIPTION
        Copies only the files of $ReleaseIncludes, adds release.json (version, repository,
        commit), zips them and writes the manifest with size and SHA-256. With PrivateKey the
        manifest is signed; the installer gets the repository and public key filled in.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Root,

        [Parameter(Mandatory)]
        [string]
        $OutputPath,

        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$')]
        [string]
        $Repository,

        [string]
        $Commit = '',

        [string]
        $PrivateKey
    )

    $Root = [System.IO.Path]::GetFullPath($Root)
    $version = Get-JorReleaseVersion -Root $Root
    if (-not (Test-Path -LiteralPath (Join-Path $Root 'frontend' 'dist' 'index.html'))) {
        throw 'frontend/dist ontbreekt: bouw eerst de frontend (npm run build).'
    }
    $keyFile = Join-Path $Root 'config' 'release-key.json'
    if (-not (Test-Path -LiteralPath $keyFile)) {
        throw 'config/release-key.json ontbreekt: maak eerst een sleutel met build/New-JorReleaseKey.ps1.'
    }
    $publicKey = [string](Get-Content -LiteralPath $keyFile -Raw | ConvertFrom-Json).publicKey
    if (-not $PSCmdlet.ShouldProcess($OutputPath, "JorShell $version bouwen")) {
        return
    }

    $null = New-Item -ItemType Directory -Path $OutputPath -Force
    $OutputPath = (Resolve-Path -LiteralPath $OutputPath).Path
    $staging = Join-Path ([System.IO.Path]::GetTempPath()) "jorshell-release-$([guid]::NewGuid().ToString('n'))"
    try {
        foreach ($item in $script:ReleaseIncludes) {
            $source = Join-Path $Root $item
            if (-not (Test-Path -LiteralPath $source)) {
                throw "Onderdeel '$item' van de release ontbreekt."
            }
            $destination = Join-Path $staging $item
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force
            Copy-Item -LiteralPath $source -Destination $destination -Recurse -Force
        }
        $release = [ordered]@{
            name       = 'JorShell'
            version    = $version
            repository = $Repository
            commit     = $Commit
            builtAt    = [datetime]::UtcNow.ToString('o')
        }
        $release | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $staging 'release.json') -Encoding utf8NoBOM

        $package = "JorShell-$version.zip"
        $zip = Join-Path $OutputPath $package
        if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
        Compress-Archive -Path (Join-Path $staging '*') -DestinationPath $zip -CompressionLevel Optimal

        $manifest = [ordered]@{
            name        = 'JorShell'
            version     = $version
            package     = $package
            size        = (Get-Item -LiteralPath $zip).Length
            sha256      = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
            repository  = $Repository
            commit      = $Commit
            publishedAt = $release.builtAt
            notes       = Get-JorChangelogNote -Path (Join-Path $Root 'CHANGELOG.md') -Version $version
        }
        $manifestBytes = [System.Text.UTF8Encoding]::new($false).GetBytes(($manifest | ConvertTo-Json))
        $manifestFile = Join-Path $OutputPath 'release-manifest.json'
        [System.IO.File]::WriteAllBytes($manifestFile, $manifestBytes)

        $signatureFile = $null
        if ($PrivateKey) {
            $signature = Get-JorReleaseSignature -Data $manifestBytes -PrivateKey $PrivateKey
            $signatureFile = "$manifestFile.sig"
            Set-Content -LiteralPath $signatureFile -Value $signature -Encoding ascii -NoNewline
        }

        $installer = Get-Content -LiteralPath (Join-Path $Root 'install' 'Install-JorShell.ps1') -Raw
        $installer = $installer.Replace('__JORSHELL_REPOSITORY__', $Repository).Replace('__JORSHELL_PUBLIC_KEY__', $publicKey)
        $installerFile = Join-Path $OutputPath 'Install-JorShell.ps1'
        Set-Content -LiteralPath $installerFile -Value $installer -Encoding utf8BOM -NoNewline

        # Double-click installer for colleagues: finds PowerShell 7 and runs Install-JorShell.ps1.
        $setup = (Get-Content -LiteralPath (Join-Path $Root 'install' 'JorShell-Setup.cmd') -Raw).Replace('__JORSHELL_REPOSITORY__', $Repository)
        $setupFile = Join-Path $OutputPath 'JorShell-Setup.cmd'
        Set-Content -LiteralPath $setupFile -Value ($setup -replace '\r?\n', "`r`n") -Encoding ascii -NoNewline

        [pscustomobject]@{
            Version   = $version
            Package   = $zip
            Manifest  = $manifestFile
            Signature = $signatureFile
            Installer = $installerFile
            Setup     = $setupFile
        }
    }
    finally {
        if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
    }
}

Export-ModuleMember -Function Get-JorReleaseVersion, Get-JorChangelogNote, New-JorReleaseKeyPair, Get-JorReleaseSignature, New-JorReleasePackage
