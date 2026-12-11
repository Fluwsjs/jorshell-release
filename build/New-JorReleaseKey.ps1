#Requires -Version 7.4
<#
.SYNOPSIS
    Creates the key pair that signs JorShell releases. Run it once, on your own computer.
.DESCRIPTION
    Writes the public key to config/release-key.json (commit that file: every version checks
    updates with it). The private key is never written to a file:
    - with the GitHub CLI (gh) and -Repository it is stored as the secret JORSHELL_RELEASE_KEY;
    - otherwise it goes to the clipboard, to paste as that secret under Settings > Secrets and
      variables > Actions of the repository.
    With SecretManagement and a registered vault, a backup is kept there as JorShellReleaseKey.
    A new key breaks updates for installed copies: they only trust the old key. Use -Force only
    when the old key is lost; colleagues then install again.
.PARAMETER Repository
    GitHub repository (owner/name) to store the secret in with gh.
.PARAMETER Force
    Replace an existing config/release-key.json.
.EXAMPLE
    .\build\New-JorReleaseKey.ps1 -Repository jorraah/jorshell
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive one-time setup; output is meant for the console.')]
[CmdletBinding()]
param(
    [ValidatePattern('^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$')]
    [string]
    $Repository,

    [switch]
    $Force
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'JorShell.Release.psm1') -Force

$keyFile = Join-Path (Split-Path -Parent $PSScriptRoot) 'config' 'release-key.json'
if ((Test-Path -LiteralPath $keyFile) -and -not $Force) {
    throw 'config/release-key.json bestaat al. Een nieuwe sleutel breekt updates voor bestaande installaties; gebruik -Force alleen als de oude sleutel kwijt is.'
}

$pair = New-JorReleaseKeyPair
$keyId = (Get-FileHash -InputStream ([IO.MemoryStream]::new([Convert]::FromBase64String($pair.PublicKey))) -Algorithm SHA256).Hash.Substring(0, 16).ToLowerInvariant()
[ordered]@{ keyId = $keyId; algorithm = 'ECDSA P-256 SHA-256'; publicKey = $pair.PublicKey; created = [datetime]::UtcNow.ToString('yyyy-MM-dd') } |
    ConvertTo-Json | Set-Content -LiteralPath $keyFile -Encoding utf8NoBOM
Write-Host "Publieke sleutel $keyId opgeslagen in config/release-key.json. Commit dit bestand." -ForegroundColor Green

if (Get-Command -Name Set-Secret -ErrorAction SilentlyContinue) {
    try {
        Set-Secret -Name 'JorShellReleaseKey' -Secret $pair.PrivateKey
        Write-Host 'Reservekopie van de privésleutel opgeslagen in SecretManagement als JorShellReleaseKey.' -ForegroundColor Green
    }
    catch {
        Write-Host "Geen reservekopie in SecretManagement: $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

$gh = Get-Command -Name gh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($gh -and $Repository) {
    $pair.PrivateKey | & $gh.Source secret set JORSHELL_RELEASE_KEY --repo $Repository
    if ($LASTEXITCODE -ne 0) { throw 'gh secret set is mislukt.' }
    Write-Host "Privésleutel opgeslagen als secret JORSHELL_RELEASE_KEY in $Repository." -ForegroundColor Green
}
else {
    Set-Clipboard -Value $pair.PrivateKey
    Write-Host 'De privésleutel staat op het klembord. Plak hem in GitHub:' -ForegroundColor Cyan
    Write-Host '  repository > Settings > Secrets and variables > Actions > New repository secret'
    Write-Host '  Naam: JORSHELL_RELEASE_KEY'
    Write-Host 'Wis daarna het klembord (bijvoorbeeld door iets anders te kopiëren).'
}
