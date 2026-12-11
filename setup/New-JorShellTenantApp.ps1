#Requires -Version 7.4
<#
.SYNOPSIS
    Creates or updates the JorShell app registrations of one tenant and stores its profile.
.DESCRIPTION
    Run once per tenant, signed in as an administrator who may create app registrations and
    grant admin consent (Global Administrator or Privileged Role Administrator plus Cloud
    Application Administrator). The script:

      1. signs in interactively to Microsoft Graph (token only in this process);
      2. creates a self-signed certificate per app in Cert:\CurrentUser\My
         (12 months, private key NOT exportable);
      3. creates or updates the single-tenant app registrations
         JorShell-Reader (read only) and JorShell-Operator (changes);
      4. grants admin consent for the application permissions in config/app-permissions.json
         and Exchange.ManageAsApp;
      5. assigns the directory roles (Reader: Global Reader,
         Operator: Exchange Recipient Administrator);
      6. stores the tenant profile (ids and thumbprints only) in config/tenants.json.

    Idempotent: run it again to repair permissions or with -RenewCertificate to renew the
    certificates. Use -WhatIf first to see the plan. Always start with a TEST tenant.
.PARAMETER TenantId
    Tenant GUID or a domain of the tenant (for example contoso.onmicrosoft.com).
.PARAMETER Id
    Profile id in JorShell: 2-40 lowercase letters, digits or hyphens (for example contoso-test).
.PARAMETER DisplayName
    Name in JorShell. Default: the organization name.
.PARAMETER AccentColor
    Accent color #RRGGBB for a new profile. Default #3B82F6.
.PARAMETER ReaderOnly
    Only create JorShell-Reader (no write access at all).
.PARAMETER RenewCertificate
    Create new certificates. The old keys stay on the app until they expire.
.PARAMETER RemoveExtra
    Revoke permissions and directory roles that are not in config/app-permissions.json.
.PARAMETER CertificateValidityMonths
    Certificate lifetime in months (1-24). Default 12.
.PARAMETER Force
    Skip the "is this the right tenant?" question.
.EXAMPLE
    .\setup\New-JorShellTenantApp.ps1 -TenantId contosotest.onmicrosoft.com -Id contoso-test -WhatIf

    Shows what would be created, without changing anything.
.EXAMPLE
    .\setup\New-JorShellTenantApp.ps1 -TenantId contosotest.onmicrosoft.com -Id contoso-test -AccentColor '#14B8A6'
.EXAMPLE
    .\setup\New-JorShellTenantApp.ps1 -TenantId contosotest.onmicrosoft.com -Id contoso-test -RenewCertificate
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]
    $TenantId,

    [Parameter(Mandatory)]
    [ValidatePattern('^[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])$')]
    [string]
    $Id,

    [string]
    $DisplayName,

    [ValidatePattern('^#[0-9A-Fa-f]{6}$')]
    [string]
    $AccentColor = '#3B82F6',

    [switch]
    $ReaderOnly,

    [switch]
    $RenewCertificate,

    [switch]
    $RemoveExtra,

    [ValidateRange(1, 24)]
    [int]
    $CertificateValidityMonths = 12,

    [switch]
    $Force
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Global
Import-Module (Join-Path $PSScriptRoot 'JorShell.Setup.psm1') -Force

# Module functions do not see this script's -WhatIf/-Confirm: pass them on explicitly.
# The "is this the right tenant?" question is always asked (unless -Force), -Confirm adds a
# question per step.
$parameters = @{} + $PSBoundParameters
$parameters['WhatIf'] = [bool]$WhatIfPreference
if (-not $PSBoundParameters.ContainsKey('Confirm')) {
    $parameters['Confirm'] = $false
}
Invoke-JorTenantAppSetup @parameters
