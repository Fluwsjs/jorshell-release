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

$steps = 4
$script:lineOpen = $false

function Write-InstallStep {
    param([int]$Number, [string]$Text)
    Write-Host ('  {0}/{1}  ' -f $Number, $steps) -ForegroundColor DarkGray -NoNewline
    Write-Host $Text.PadRight(34) -NoNewline
    $script:lineOpen = $true
}

function Write-InstallResult {
    param([string]$Text = 'klaar', [string]$Detail, [ConsoleColor]$Color = 'Green')
    Write-Host $Text -ForegroundColor $Color -NoNewline
    Write-Host $(if ($Detail) { "   $Detail" } else { '' }) -ForegroundColor DarkGray
    $script:lineOpen = $false
}

Write-Host ''
Write-Host '  JorShell' -ForegroundColor Yellow -NoNewline
Write-Host '  installeren'
Write-Host ('  ' + ('─' * 56)) -ForegroundColor DarkGray
Write-Host "  Bron   github.com/$Repository" -ForegroundColor DarkGray
Write-Host "  Map    $InstallPath" -ForegroundColor DarkGray
Write-Host ''

$logFile = $null
$failed = $false
try {
    # A log of the installation, to help a colleague afterwards; installing works without one.
    try {
        $logFolder = Join-Path $InstallPath 'data' 'logs'
        $null = New-Item -ItemType Directory -Path $logFolder -Force
        $logFile = Join-Path $logFolder ('install-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
        $null = Start-Transcript -LiteralPath $logFile -UseMinimalHeader
    }
    catch {
        $logFile = $null
    }

    # 1. Release lezen en controleren --------------------------------------------------------
    Write-InstallStep 1 'Release controleren'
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
    Write-InstallResult -Detail "versie $version, handtekening klopt"

    # 2. Pakket downloaden en uitpakken --------------------------------------------------------
    Write-InstallStep 2 'JorShell downloaden en uitpakken'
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
    Write-InstallResult -Detail ('{0} MB' -f ([math]::Round([long]$manifest.size / 1MB, 1)).ToString([cultureinfo]'nl-NL'))

    # 3. Modules -------------------------------------------------------------------------------
    Write-InstallStep 3 'PowerShell-modules'
    if ($SkipModules) {
        Write-InstallResult -Text 'overgeslagen' -Color DarkGray
    }
    else {
        $modules = @((Get-Content -LiteralPath (Join-Path $target 'config' 'modules.json') -Raw | ConvertFrom-Json).modules)
        $missing = @($modules | Where-Object {
                $module = $_
                -not (Get-Module -ListAvailable -Name $module.name | Where-Object { $_.Version -ge [version]$module.version })
            })
        if ($missing.Count -eq 0) {
            Write-InstallResult -Detail "alle $($modules.Count) aanwezig"
        }
        else {
            Write-InstallResult -Text "$($missing.Count) van $($modules.Count) installeren" -Color Cyan
            foreach ($module in $missing) {
                Write-Host (' ' * 7) -NoNewline
                Write-Host ('{0} {1}' -f $module.name, $module.version).PadRight(34) -NoNewline
                $script:lineOpen = $true
                Install-PSResource -Name $module.name -Version $module.version -Scope CurrentUser -Repository PSGallery -TrustRepository -Quiet
                Write-InstallResult -Detail $module.purpose
            }
        }
    }

    # 4. Startmenu -----------------------------------------------------------------------------
    Write-InstallStep 4 'Startmenu en bureaublad'
    $launcher = Join-Path $InstallPath 'JorShell.ps1'
    if ($NoShortcut) {
        Write-InstallResult -Text 'overgeslagen' -Color DarkGray
    }
    else {
        # The launcher makes the shortcut: it opens JorShell in its own window, without a console.
        & (Get-Process -Id $PID).Path -NoProfile -File $launcher -InstallShortcut
        if ($LASTEXITCODE -ne 0) { throw 'De snelkoppelingen in het Startmenu en op het bureaublad zijn niet gemaakt.' }
        Write-InstallResult
    }

    Write-Host ''
    Write-Host "  JorShell $version is geïnstalleerd." -ForegroundColor Green
    if ($NoShortcut) {
        Write-Host "  Starten met: pwsh -NoProfile -File `"$launcher`""
    }
    else {
        Write-Host '  Je vindt JorShell in het Startmenu en op het bureaublad.'
    }
    if ($logFile) { Write-Host "  Logboek: $logFile" -ForegroundColor DarkGray }
    Write-Host ''
}
catch {
    if ($script:lineOpen) { Write-InstallResult -Text 'mislukt' -Color Red }
    Write-Host ''
    Write-Host '  De installatie is niet gelukt.' -ForegroundColor Red
    Write-Host "  $($_.Exception.Message)"
    Write-Host '  Opnieuw starten is veilig. Blijft het misgaan, stuur dan het logboek naar de beheerder van JorShell.' -ForegroundColor DarkGray
    if ($logFile) { Write-Host "  Logboek: $logFile" -ForegroundColor DarkGray }
    Write-Host ''
    $failed = $true
}
finally {
    if ($logFile) { $null = Stop-Transcript -ErrorAction SilentlyContinue }
}
if ($failed) { exit 1 }
if ($Start) {
    # Through the shortcut when there is one: the JorShell window without a console.
    $shortcut = Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Programs)) 'JorShell.lnk'
    if (-not $NoShortcut -and (Test-Path -LiteralPath $shortcut)) { Start-Process -FilePath $shortcut }
    else { & (Get-Process -Id $PID).Path -NoProfile -File $launcher }
}
