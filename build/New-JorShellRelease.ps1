#Requires -Version 7.4
<#
.SYNOPSIS
    Builds a signed JorShell release in a folder: zip, manifest, signature and installer.
.DESCRIPTION
    Used by the GitHub workflow (.github/workflows/release.yml); it also works locally to check
    what goes into a release. The private key comes from the JORSHELL_RELEASE_KEY environment
    variable (a GitHub secret) and is never written to disk. Build the frontend first.
.PARAMETER OutputPath
    Folder for the release files.
.PARAMETER Repository
    GitHub repository (owner/name) the release is published in; the app looks for updates there.
.PARAMETER Commit
    Commit the release is built from.
.PARAMETER Unsigned
    Build without a signature, to look at the contents locally. The app refuses such a release.
.EXAMPLE
    .\build\New-JorShellRelease.ps1 -OutputPath .\out -Repository jorraah/jorshell -Unsigned
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]
    $OutputPath,

    [Parameter(Mandatory)]
    [string]
    $Repository,

    [string]
    $Commit = '',

    [switch]
    $Unsigned
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'JorShell.Release.psm1') -Force

$key = $env:JORSHELL_RELEASE_KEY
if (-not $Unsigned -and [string]::IsNullOrWhiteSpace($key)) {
    throw 'JORSHELL_RELEASE_KEY ontbreekt. Zet de privésleutel als GitHub-secret (zie build/New-JorReleaseKey.ps1), of bouw met -Unsigned.'
}
$arguments = @{ Root = (Split-Path -Parent $PSScriptRoot); OutputPath = $OutputPath; Repository = $Repository; Commit = $Commit }
if (-not $Unsigned) { $arguments.PrivateKey = $key }
New-JorReleasePackage @arguments
