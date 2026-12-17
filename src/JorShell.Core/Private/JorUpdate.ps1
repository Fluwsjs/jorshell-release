Set-StrictMode -Version 3.0

# Releases come from GitHub: the API, the release pages and the storage behind the downloads.
$script:JorUpdateHosts = @('api.github.com', 'github.com', 'objects.githubusercontent.com', 'release-assets.githubusercontent.com')
$script:JorReleaseInfoCache = @{}

function Get-JorReleaseInfo {
    <#
    .SYNOPSIS
        Returns release.json of an installed release, or $null for a repository checkout.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]
        $Root = $script:JorRepoRoot
    )

    if ($script:JorReleaseInfoCache.ContainsKey($Root)) {
        return $script:JorReleaseInfoCache[$Root]
    }
    $file = Join-Path $Root 'release.json'
    $info = $null
    if (Test-Path -LiteralPath $file) {
        try {
            $info = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
        }
        catch {
            throw "release.json in '$Root' bevat geen geldige JSON: $($_.Exception.Message)"
        }
    }
    $script:JorReleaseInfoCache[$Root] = $info
    $info
}

function Get-JorInstallHome {
    <#
    .SYNOPSIS
        The folder of an installation: JORSHELL_HOME, or else %LOCALAPPDATA%\JorShell.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if ($env:JORSHELL_HOME) {
        return [System.IO.Path]::GetFullPath($env:JORSHELL_HOME)
    }
    $local = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    Join-Path $local 'JorShell'
}

function Get-JorReleaseKey {
    <#
    .SYNOPSIS
        The public key that signs releases (config/release-key.json), or $null when it is not set up.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]
        $Root = $script:JorRepoRoot
    )

    $file = Join-Path $Root 'config' 'release-key.json'
    if (-not (Test-Path -LiteralPath $file)) {
        return $null
    }
    $key = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
    if (-not ($key.PSObject.Properties.Name -contains 'publicKey') -or [string]::IsNullOrWhiteSpace([string]$key.publicKey)) {
        throw "config/release-key.json bevat geen publicKey."
    }
    $key
}

function Test-JorReleaseSignature {
    <#
    .SYNOPSIS
        Checks an ECDSA P-256 / SHA-256 signature (IEEE P1363, base64) over the exact bytes.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [byte[]]
        $Data,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Signature,

        [Parameter(Mandatory)]
        [string]
        $PublicKey
    )

    try {
        $signatureBytes = [Convert]::FromBase64String($Signature.Trim())
        $ecdsa = [System.Security.Cryptography.ECDsa]::Create()
        try {
            $read = 0
            $ecdsa.ImportSubjectPublicKeyInfo([Convert]::FromBase64String($PublicKey.Trim()), [ref]$read)
            $ecdsa.VerifyData($Data, $signatureBytes, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
        }
        finally {
            $ecdsa.Dispose()
        }
    }
    catch {
        $false
    }
}

function Test-JorUpdateUri {
    <#
    .SYNOPSIS
        True for https addresses on GitHub, the only place updates come from.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Uri
    )

    $parsed = $null
    if (-not [uri]::TryCreate($Uri, [UriKind]::Absolute, [ref]$parsed)) {
        return $false
    }
    $parsed.Scheme -eq 'https' -and $parsed.Host.ToLowerInvariant() -in $script:JorUpdateHosts
}

function Invoke-JorUpdateDownload {
    <#
    .SYNOPSIS
        GETs a GitHub address: returns the bytes, or saves them to OutFile.
    #>
    [CmdletBinding()]
    [OutputType([byte[]])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Uri,

        [string]
        $OutFile
    )

    if (-not (Test-JorUpdateUri -Uri $Uri)) {
        throw "Updates komen alleen van GitHub via https; '$Uri' wordt niet gebruikt."
    }
    $request = @{
        Uri                = $Uri
        Method             = 'Get'
        Headers            = @{ 'User-Agent' = 'JorShell-Updater'; Accept = 'application/octet-stream, application/json' }
        MaximumRedirection = 5
        TimeoutSec         = 300
        ErrorAction        = 'Stop'
    }
    if ($OutFile) {
        Invoke-WebRequest @request -OutFile $OutFile | Out-Null
        return
    }
    $response = Invoke-WebRequest @request
    if ($response.Content -is [byte[]]) {
        return , $response.Content
    }
    , [System.Text.Encoding]::UTF8.GetBytes([string]$response.Content)
}

function Get-JorLatestRelease {
    <#
    .SYNOPSIS
        Reads the newest release of a repository and returns its manifest, only when the signature checks out.
    .DESCRIPTION
        Stable reads /releases/latest, which never returns a prerelease. Beta reads the last 30
        releases, skips drafts and takes the highest version, prereleases included
        (docs/adr/0001-releasekanalen.md). Both then check the manifest and its signature the same way.
    .OUTPUTS
        PSCustomObject with Manifest (version, package, sha256, size, repository, commit, notes, publishedAt) and PackageUrl.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$')]
        [string]
        $Repository,

        [Parameter(Mandatory)]
        [string]
        $PublicKey,

        [ValidateSet('stable', 'beta')]
        [string]
        $Channel = 'stable'
    )

    if ($Channel -eq 'beta') {
        $listBytes = Invoke-JorUpdateDownload -Uri "https://api.github.com/repos/$Repository/releases?per_page=30"
        $release = @([System.Text.Encoding]::UTF8.GetString($listBytes) | ConvertFrom-Json) |
            Where-Object { -not $_.draft -and [string]$_.tag_name -match '^v?\d+\.\d+\.\d+$' } |
            Sort-Object -Property { [version]([string]$_.tag_name -replace '^v') } -Descending |
            Select-Object -First 1
        if (-not $release) { throw "Geen release gevonden in $Repository." }
    }
    else {
        $apiBytes = Invoke-JorUpdateDownload -Uri "https://api.github.com/repos/$Repository/releases/latest"
        $release = [System.Text.Encoding]::UTF8.GetString($apiBytes) | ConvertFrom-Json
    }
    $assets = @($release.assets)
    $find = {
        param($Name)
        $asset = $assets | Where-Object { $_.name -eq $Name } | Select-Object -First 1
        if (-not $asset) { throw "De nieuwste release van $Repository mist '$Name'." }
        [string]$asset.browser_download_url
    }

    $manifestBytes = Invoke-JorUpdateDownload -Uri (& $find 'release-manifest.json')
    $signature = [System.Text.Encoding]::ASCII.GetString((Invoke-JorUpdateDownload -Uri (& $find 'release-manifest.json.sig')))
    if (-not (Test-JorReleaseSignature -Data $manifestBytes -Signature $signature -PublicKey $PublicKey)) {
        throw 'De handtekening van de nieuwste release klopt niet. JorShell installeert deze versie niet.'
    }

    $manifest = [System.Text.Encoding]::UTF8.GetString($manifestBytes) | ConvertFrom-Json
    foreach ($field in 'version', 'package', 'sha256', 'size', 'repository') {
        if (-not ($manifest.PSObject.Properties.Name -contains $field)) {
            throw "Het releasemanifest mist '$field'."
        }
    }
    if ([string]$manifest.repository -ne $Repository) {
        throw "Het releasemanifest hoort bij '$($manifest.repository)', niet bij '$Repository'."
    }
    $parsedVersion = $null
    if (-not [version]::TryParse([string]$manifest.version, [ref]$parsedVersion)) {
        throw "Ongeldige versie '$($manifest.version)' in het releasemanifest."
    }
    if ([string]$manifest.package -notmatch '^JorShell-[0-9.]+\.zip$' -or [string]$manifest.sha256 -notmatch '^[0-9a-f]{64}$') {
        throw 'Het releasemanifest noemt een ongeldig pakket of een ongeldige SHA-256.'
    }

    [pscustomobject]@{
        Manifest   = $manifest
        PackageUrl = & $find ([string]$manifest.package)
    }
}

function Get-JorActiveRunCount {
    <#
    .SYNOPSIS
        Number of runs that have not finished yet (markers in ActiveRunsPath).
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param()

    $path = (Get-JorConfig).ActiveRunsPath
    if (-not (Test-Path -LiteralPath $path)) {
        return 0
    }
    @(Get-ChildItem -LiteralPath $path -Filter '*.json' -File).Count
}
