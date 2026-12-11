#Requires -Version 7.4
<#
.SYNOPSIS
    Installs JorShell for the current user from its GitHub releases.
.DESCRIPTION
    Download this script from the release page (Install-JorShell.ps1 there has the repository
    and the signing key filled in) and run it in PowerShell 7:

        pwsh -NoProfile -File .\Install-JorShell.ps1

    It does the following, for the current user only (no administrator rights):
    1. Reads the newest release and checks the signature of its manifest, and the size and
       SHA-256 of the package.
    2. Unpacks it in %LOCALAPPDATA%\JorShell\app\<version>. Configuration and data go to
       %LOCALAPPDATA%\JorShell\config and \data; updates never touch them.
    3. Installs the PowerShell modules of config/modules.json (CurrentUser) in the tested version.
    4. Adds JorShell to the Start menu.
    Node.js is not needed. Running it again installs the newest version next to the current one.
.PARAMETER Repository
    GitHub repository (owner/name) with the releases. Filled in by the release.
.PARAMETER PublicKey
    Public key that signs the releases. Filled in by the release.
.PARAMETER InstallPath
    Installation folder. Default: %LOCALAPPDATA%\JorShell.
.PARAMETER NoShortcut
    Do not add JorShell to the Start menu and the desktop.
.PARAMETER SkipModules
    Do not install PowerShell modules.
.PARAMETER Start
    Start JorShell after installing.
.EXAMPLE
    pwsh -NoProfile -File .\Install-JorShell.ps1 -Start
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive installer; output is meant for the console.')]
[CmdletBinding()]
param(
    [string]
    $Repository = '__JORSHELL_REPOSITORY__',

    [string]
    $PublicKey = '__JORSHELL_PUBLIC_KEY__',

    [string]
    $InstallPath,

    [switch]
    $NoShortcut,

    [switch]
    $SkipModules,

    [switch]
    $Start
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if ($Repository -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' -or $PublicKey.StartsWith('__')) {
    throw 'Dit installatiescript komt niet van een release. Download Install-JorShell.ps1 van de releasepagina op GitHub.'
}
if (-not $InstallPath) {
    $InstallPath = Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'JorShell'
}
$InstallPath = [System.IO.Path]::GetFullPath($InstallPath)

function Get-GitHubFile {
    param([string]$Uri, [string]$OutFile)
    $parsed = [uri]$Uri
    if ($parsed.Scheme -ne 'https' -or $parsed.Host -notin 'api.github.com', 'github.com', 'objects.githubusercontent.com', 'release-assets.githubusercontent.com') {
        throw "Onverwacht downloadadres: $Uri"
    }
    $request = @{ Uri = $Uri; Headers = @{ 'User-Agent' = 'JorShell-Installer' }; MaximumRedirection = 5; TimeoutSec = 300 }
    if ($OutFile) { Invoke-WebRequest @request -OutFile $OutFile | Out-Null; return }
    $content = (Invoke-WebRequest @request).Content
    if ($content -is [byte[]]) { return , $content }
    , [System.Text.Encoding]::UTF8.GetBytes([string]$content)
}

Write-Host ''
Write-Host '  JorShell installeren' -ForegroundColor Yellow
Write-Host "  Bron : https://github.com/$Repository"
Write-Host "  Map  : $InstallPath"
Write-Host ''

# 1. Release lezen en controleren ------------------------------------------------------------
$release = [System.Text.Encoding]::UTF8.GetString((Get-GitHubFile "https://api.github.com/repos/$Repository/releases/latest")) | ConvertFrom-Json
$assetUrl = {
    param($Name)
    $asset = @($release.assets) | Where-Object { $_.name -eq $Name } | Select-Object -First 1
    if (-not $asset) { throw "De release mist '$Name'." }
    [string]$asset.browser_download_url
}
$manifestBytes = Get-GitHubFile (& $assetUrl 'release-manifest.json')
$signature = [System.Text.Encoding]::ASCII.GetString((Get-GitHubFile (& $assetUrl 'release-manifest.json.sig'))).Trim()
$ecdsa = [System.Security.Cryptography.ECDsa]::Create()
try {
    $read = 0
    $ecdsa.ImportSubjectPublicKeyInfo([Convert]::FromBase64String($PublicKey), [ref]$read)
    $valid = $ecdsa.VerifyData($manifestBytes, [Convert]::FromBase64String($signature), [System.Security.Cryptography.HashAlgorithmName]::SHA256)
}
finally {
    $ecdsa.Dispose()
}
if (-not $valid) {
    throw 'De handtekening van de release klopt niet. Er is niets geïnstalleerd.'
}
$manifest = [System.Text.Encoding]::UTF8.GetString($manifestBytes) | ConvertFrom-Json
$version = [string]$manifest.version
if ($version -notmatch '^[0-9]+(\.[0-9]+){1,3}$' -or [string]$manifest.repository -ne $Repository -or [string]$manifest.package -notmatch '^JorShell-[0-9.]+\.zip$') {
    throw 'Het releasemanifest is ongeldig. Er is niets geïnstalleerd.'
}
Write-Host "  Versie $version, handtekening klopt." -ForegroundColor Green

# 2. Pakket downloaden en uitpakken ------------------------------------------------------------
$appPath = Join-Path $InstallPath 'app'
$target = Join-Path $appPath $version
$download = Join-Path ([System.IO.Path]::GetTempPath()) "JorShell-$version-$([guid]::NewGuid().ToString('n')).zip"
try {
    Get-GitHubFile (& $assetUrl ([string]$manifest.package)) $download
    if ((Get-Item -LiteralPath $download).Length -ne [long]$manifest.size -or
        (Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash.ToLowerInvariant() -ne [string]$manifest.sha256) {
        throw 'Het gedownloade pakket klopt niet met het ondertekende manifest. Er is niets geïnstalleerd.'
    }
    foreach ($folder in $appPath, (Join-Path $InstallPath 'config'), (Join-Path $InstallPath 'data')) {
        $null = New-Item -ItemType Directory -Path $folder -Force
    }
    $staging = Join-Path $appPath ".staging-$version"
    if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
    Expand-Archive -LiteralPath $download -DestinationPath $staging
    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
    Move-Item -LiteralPath $staging -Destination $target
}
finally {
    Remove-Item -LiteralPath $download -Force -ErrorAction SilentlyContinue
}
$currentFile = Join-Path $appPath 'current.txt'
if (Test-Path -LiteralPath $currentFile) {
    $old = (Get-Content -LiteralPath $currentFile -Raw).Trim()
    if ($old -and $old -ne $version) { Set-Content -LiteralPath (Join-Path $appPath 'previous.txt') -Value $old -Encoding ascii }
}
Set-Content -LiteralPath $currentFile -Value $version -Encoding ascii
Copy-Item -LiteralPath (Join-Path $target 'install' 'JorShell.ps1') -Destination (Join-Path $InstallPath 'JorShell.ps1') -Force
Write-Host "  Uitgepakt in $target" -ForegroundColor Green

# 3. Modules -----------------------------------------------------------------------------------
if (-not $SkipModules) {
    $modules = (Get-Content -LiteralPath (Join-Path $target 'config' 'modules.json') -Raw | ConvertFrom-Json).modules
    foreach ($module in $modules) {
        $present = Get-Module -ListAvailable -Name $module.name | Where-Object { $_.Version -ge [version]$module.version } | Select-Object -First 1
        if ($present) {
            Write-Host "  Module $($module.name) $($present.Version) is aanwezig."
            continue
        }
        Write-Host "  Module $($module.name) $($module.version) installeren ($($module.purpose))..." -ForegroundColor Cyan
        Install-PSResource -Name $module.name -Version $module.version -Scope CurrentUser -Repository PSGallery -TrustRepository -Quiet
    }
}

# 4. Startmenu --------------------------------------------------------------------------------
$launcher = Join-Path $InstallPath 'JorShell.ps1'
if (-not $NoShortcut) {
    # The launcher makes the shortcut: it opens JorShell in its own window, without a console.
    & (Get-Process -Id $PID).Path -NoProfile -File $launcher -InstallShortcut
    if ($LASTEXITCODE -ne 0) { throw 'De snelkoppelingen in het Startmenu en op het bureaublad zijn niet gemaakt.' }
    Write-Host '  JorShell staat in het Startmenu en op het bureaublad.' -ForegroundColor Green
}

Write-Host ''
if ($NoShortcut) {
    Write-Host "  JorShell $version is geïnstalleerd. Starten met" -ForegroundColor Green
    Write-Host "    pwsh -NoProfile -File `"$launcher`""
}
else {
    Write-Host "  JorShell $version is geïnstalleerd. Starten: Startmenu of bureaublad > JorShell." -ForegroundColor Green
}
Write-Host ''
if ($Start) {
    # Through the shortcut when there is one: the JorShell window without a console.
    $shortcut = Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Programs)) 'JorShell.lnk'
    if (-not $NoShortcut -and (Test-Path -LiteralPath $shortcut)) { Start-Process -FilePath $shortcut }
    else { & (Get-Process -Id $PID).Path -NoProfile -File $launcher }
}
