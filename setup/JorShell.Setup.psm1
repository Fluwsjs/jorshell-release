Set-StrictMode -Version 3.0

# Logic of setup/New-JorShellTenantApp.ps1, in a module so it can be tested with mocked Graph.

$script:GraphAppId = '00000003-0000-0000-c000-000000000000'
$script:ExchangeAppId = '00000002-0000-0ff1-ce00-000000000000'
$script:AdminScopes = @(
    'Application.ReadWrite.All'
    'AppRoleAssignment.ReadWrite.All'
    'RoleManagement.ReadWrite.Directory'
    'Organization.Read.All'
)

function Write-JorSetupStep {
    <#
    .SYNOPSIS
        Console output of the setup script (interactive tool, so Write-Host is intended).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive setup script: output is meant for the console.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [AllowEmptyString()]
        [string]
        $Message,

        [ValidateSet('Info', 'Ok', 'Warn', 'Error', 'Plan', 'Title')]
        [string]
        $Kind = 'Info'
    )

    $prefix, $color = switch ($Kind) {
        'Ok' { '  [ok]  ', 'Green' }
        'Warn' { '  [!]   ', 'Yellow' }
        'Error' { '  [x]   ', 'Red' }
        'Plan' { '  [+]   ', 'Cyan' }
        'Title' { '', 'White' }
        default { '        ', 'Gray' }
    }
    Write-Host ($prefix + $Message) -ForegroundColor $color
}

function Invoke-JorSetupGraph {
    <#
    .SYNOPSIS
        Graph request for the setup (admin session). Unwraps collections and follows paging.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]
        $Uri,

        [ValidateSet('GET', 'POST', 'PATCH', 'DELETE')]
        [string]
        $Method = 'GET',

        $Body,

        [switch]
        $AllowNotFound
    )

    $next = if ($Uri -match '^https://') { $Uri } else { 'https://graph.microsoft.com/v1.0/' + $Uri.TrimStart('/') }
    while ($next) {
        $request = @{ Method = $Method; Uri = $next; OutputType = 'PSObject'; ErrorAction = 'Stop' }
        if ($null -ne $Body) {
            $request.Body = $Body | ConvertTo-Json -Depth 20 -Compress
            $request.ContentType = 'application/json'
        }
        try {
            $response = Invoke-MgGraphRequest @request
        }
        catch {
            if ($AllowNotFound -and $_.Exception.Message -match '(?i)NotFound|404|does not exist') {
                return
            }
            throw
        }
        $next = $null
        if ($null -eq $response) {
            return
        }
        if ($response.PSObject.Properties['value'] -and $response.value -is [System.Collections.IEnumerable] -and $response.value -isnot [string]) {
            foreach ($item in $response.value) { $item }
            if ($response.PSObject.Properties['@odata.nextLink']) {
                $next = [string]$response.'@odata.nextLink'
            }
        }
        else {
            $response
        }
    }
}

function Invoke-JorSetupRetry {
    <#
    .SYNOPSIS
        Retries a step while a just-created object is not yet replicated in Entra ID.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [scriptblock]
        $ScriptBlock,

        [int]
        $Attempts = 8,

        [int]
        $DelaySeconds = 5
    )

    for ($attempt = 1; ; $attempt++) {
        try {
            return & $ScriptBlock
        }
        catch {
            $replication = $_.Exception.Message -match '(?i)does not exist|not found|NotFound|Request_ResourceNotFound|principal.*invalid'
            if (-not $replication -or $attempt -ge $Attempts) {
                throw
            }
            Write-JorSetupStep "Wachten op replicatie in Entra ID (poging $attempt van $Attempts)..."
            Start-Sleep -Seconds $DelaySeconds
        }
    }
}

function Resolve-JorAppRole {
    <#
    .SYNOPSIS
        Maps permission names to application app role ids of a resource service principal.
    .OUTPUTS
        PSCustomObject with Resolved (name, id) and Unknown (names).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $ServicePrincipal,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]
        $Name
    )

    $roles = @{}
    foreach ($role in @($ServicePrincipal.appRoles)) {
        if (@($role.allowedMemberTypes) -contains 'Application' -and $role.value) {
            $roles[[string]$role.value] = [string]$role.id
        }
    }
    $resolved = [System.Collections.Generic.List[object]]::new()
    $unknown = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $Name) {
        if ($roles.ContainsKey($item)) {
            $resolved.Add([pscustomobject]@{ name = $item; id = $roles[$item] })
        }
        else {
            $unknown.Add($item)
        }
    }
    [pscustomobject]@{ Resolved = $resolved.ToArray(); Unknown = $unknown.ToArray() }
}

function Get-JorDesiredKeyCredential {
    <#
    .SYNOPSIS
        Key credentials the app should have: unexpired existing keys plus the certificate.
    .DESCRIPTION
        Existing keys are passed back by keyId (Graph keeps their key material). Expired keys
        are dropped. The certificate is added unless a key with its thumbprint already exists.
    .OUTPUTS
        PSCustomObject with KeyCredentials (array), Added (bool) and Removed (count).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyCollection()]
        [object[]]
        $Existing = @(),

        [Parameter(Mandatory)]
        [System.Security.Cryptography.X509Certificates.X509Certificate2]
        $Certificate,

        [datetime]
        $Now = [datetime]::UtcNow
    )

    $thumbprintId = [Convert]::ToBase64String([Convert]::FromHexString($Certificate.Thumbprint))
    $keep = [System.Collections.Generic.List[object]]::new()
    $removed = 0
    $present = $false
    foreach ($key in @($Existing | Where-Object { $_ })) {
        $end = [datetime]::Parse([string]$key.endDateTime, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal')
        if ($end -le $Now) {
            $removed++
            continue
        }
        if ([string]$key.customKeyIdentifier -eq $thumbprintId) {
            $present = $true
        }
        $keep.Add([ordered]@{
                keyId               = [string]$key.keyId
                type                = [string]$key.type
                usage               = [string]$key.usage
                displayName         = [string]$key.displayName
                customKeyIdentifier = [string]$key.customKeyIdentifier
                startDateTime       = [string]$key.startDateTime
                endDateTime         = [string]$key.endDateTime
                key                 = $null
            })
    }
    if (-not $present) {
        $keep.Add([ordered]@{
                type          = 'AsymmetricX509Cert'
                usage         = 'Verify'
                displayName   = $Certificate.Subject
                key           = [Convert]::ToBase64String($Certificate.RawData)
                startDateTime = $Certificate.NotBefore.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
                endDateTime   = $Certificate.NotAfter.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
            })
    }
    [pscustomobject]@{ KeyCredentials = $keep.ToArray(); Added = -not $present; Removed = $removed }
}

function Compare-JorAppRoleAssignment {
    <#
    .SYNOPSIS
        Compares current and desired app role assignments of a service principal.
    .PARAMETER Existing
        Current assignments (appRoleId, resourceId, id).
    .PARAMETER Desired
        Desired assignments (appRoleId, resourceId, name).
    .PARAMETER ManagedResourceId
        Resources JorShell manages (Graph, Exchange). Assignments on other resources are ignored.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyCollection()]
        [object[]]
        $Existing = @(),

        [AllowEmptyCollection()]
        [object[]]
        $Desired = @(),

        [string[]]
        $ManagedResourceId = @()
    )

    $existingKeys = @{}
    foreach ($assignment in @($Existing | Where-Object { $_ })) {
        $existingKeys["$($assignment.resourceId)|$($assignment.appRoleId)".ToLowerInvariant()] = $assignment
    }
    $desiredKeys = @{}
    foreach ($assignment in @($Desired | Where-Object { $_ })) {
        $desiredKeys["$($assignment.resourceId)|$($assignment.appRoleId)".ToLowerInvariant()] = $assignment
    }
    [pscustomobject]@{
        ToAdd    = @($desiredKeys.Keys | Where-Object { -not $existingKeys.ContainsKey($_) } | ForEach-Object { $desiredKeys[$_] })
        ToRemove = @($existingKeys.Keys | Where-Object { -not $desiredKeys.ContainsKey($_) } | ForEach-Object { $existingKeys[$_] } |
                Where-Object { [string]$_.resourceId -in $ManagedResourceId })
    }
}

function New-JorSetupCertificate {
    <#
    .SYNOPSIS
        Creates a self-signed certificate with a non-exportable key in Cert:\CurrentUser\My.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Security.Cryptography.X509Certificates.X509Certificate2])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Reader', 'Operator')]
        [string]
        $Role,

        [Parameter(Mandatory)]
        [string]
        $ProfileId,

        [Parameter(Mandatory)]
        [string]
        $TenantName,

        [ValidateRange(1, 24)]
        [int]
        $ValidityMonths = 12
    )

    $subject = "CN=JorShell-$Role-$ProfileId"
    if (-not $PSCmdlet.ShouldProcess("Cert:\CurrentUser\My ($subject)", "Certificaat aanmaken, $ValidityMonths maanden geldig, private key niet exporteerbaar")) {
        return
    }
    New-SelfSignedCertificate -Subject $subject -FriendlyName "JorShell $Role ($TenantName)" `
        -CertStoreLocation 'Cert:\CurrentUser\My' -KeyExportPolicy NonExportable -KeySpec Signature `
        -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256 -NotAfter (Get-Date).AddMonths($ValidityMonths)
}

function Get-JorUsableCertificate {
    <#
    .SYNOPSIS
        Returns the certificate with this thumbprint when it can still be used (private key,
        more than 30 days valid), otherwise $null.
    #>
    [CmdletBinding()]
    [OutputType([System.Security.Cryptography.X509Certificates.X509Certificate2])]
    param(
        [string]
        $Thumbprint
    )

    if (-not $Thumbprint) {
        return $null
    }
    $path = "Cert:\CurrentUser\My\$Thumbprint"
    if (-not (Test-Path -LiteralPath $path)) {
        return $null
    }
    $certificate = Get-Item -LiteralPath $path
    if (-not $certificate.HasPrivateKey -or $certificate.NotAfter -le (Get-Date).AddDays(30)) {
        return $null
    }
    $certificate
}

function Set-JorTenantApp {
    <#
    .SYNOPSIS
        Creates or updates one JorShell app registration (Reader or Operator) to the desired state.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Reader', 'Operator')]
        [string]
        $Role,

        [Parameter(Mandatory)]
        $Organization,

        [Parameter(Mandatory)]
        [string]
        $ProfileId,

        $ExistingApp,

        [Parameter(Mandatory)]
        $GraphServicePrincipal,

        $ExchangeServicePrincipal,

        [switch]
        $RenewCertificate,

        [switch]
        $RemoveExtra,

        [int]
        $ValidityMonths = 12
    )

    $appName = "JorShell-$Role"
    $tenantId = [string]$Organization.id
    Write-JorSetupStep "$appName" -Kind Title
    $summary = [ordered]@{
        role           = $Role
        appName        = $appName
        appId          = $null
        certThumbprint = $null
        certExpires    = $null
        unknown        = @()
        consentNeeded  = $false
        warnings       = [System.Collections.Generic.List[string]]::new()
    }

    # 1. Permissions wanted for this role.
    $permissions = Get-JorAppPermission -Role $Role
    $graphRoles = Resolve-JorAppRole -ServicePrincipal $GraphServicePrincipal -Name $permissions.Graph
    $summary.unknown = @($graphRoles.Unknown)
    foreach ($name in $graphRoles.Unknown) {
        Write-JorSetupStep "Onbekend Graph-recht '$name' in config/app-permissions.json: overgeslagen." -Kind Warn
        $summary.warnings.Add("Onbekend Graph-recht: $name")
    }
    $desired = [System.Collections.Generic.List[object]]::new()
    foreach ($item in $graphRoles.Resolved) {
        $desired.Add([pscustomobject]@{ resourceId = [string]$GraphServicePrincipal.id; appRoleId = $item.id; name = $item.name })
    }
    $resourceAccess = @([ordered]@{
            resourceAppId  = $script:GraphAppId
            resourceAccess = @($graphRoles.Resolved | ForEach-Object { [ordered]@{ id = $_.id; type = 'Role' } })
        })
    if ($permissions.Exchange.Count -gt 0) {
        if ($ExchangeServicePrincipal) {
            $exchangeRoles = Resolve-JorAppRole -ServicePrincipal $ExchangeServicePrincipal -Name $permissions.Exchange
            foreach ($item in $exchangeRoles.Resolved) {
                $desired.Add([pscustomobject]@{ resourceId = [string]$ExchangeServicePrincipal.id; appRoleId = $item.id; name = $item.name })
            }
            foreach ($name in $exchangeRoles.Unknown) {
                Write-JorSetupStep "Onbekend Exchange-recht '$name': overgeslagen." -Kind Warn
            }
            if ($exchangeRoles.Resolved.Count -gt 0) {
                $resourceAccess += [ordered]@{
                    resourceAppId  = $script:ExchangeAppId
                    resourceAccess = @($exchangeRoles.Resolved | ForEach-Object { [ordered]@{ id = $_.id; type = 'Role' } })
                }
            }
        }
        else {
            Write-JorSetupStep 'Exchange Online is niet actief in deze tenant: Exchange-rechten overgeslagen.' -Kind Warn
            $summary.warnings.Add('Exchange Online niet gevonden; Exchange-rechten overgeslagen.')
        }
    }

    # 2. Certificate: reuse a usable one unless renewal is asked.
    $currentThumbprint = $null
    $existingProfile = Get-JorTenant -WarningAction SilentlyContinue | Where-Object { $_.tenantId -eq $tenantId } | Select-Object -First 1
    if ($existingProfile -and $existingProfile.apps.($Role.ToLowerInvariant())) {
        $currentThumbprint = $existingProfile.apps.($Role.ToLowerInvariant()).certThumbprint
    }
    $certificate = if ($RenewCertificate) { $null } else { Get-JorUsableCertificate -Thumbprint $currentThumbprint }
    if ($certificate) {
        Write-JorSetupStep "Bestaand certificaat $($certificate.Thumbprint) blijft in gebruik (geldig tot $($certificate.NotAfter.ToString('d-M-yyyy')))." -Kind Ok
    }
    else {
        $certificate = New-JorSetupCertificate -Role $Role -ProfileId $ProfileId -TenantName ([string]$Organization.displayName) -ValidityMonths $ValidityMonths
        if ($certificate) {
            Write-JorSetupStep "Certificaat aangemaakt: $($certificate.Thumbprint) (geldig tot $($certificate.NotAfter.ToString('d-M-yyyy')), niet exporteerbaar)." -Kind Ok
        }
        else {
            Write-JorSetupStep "Nieuw certificaat CN=JorShell-$Role-$ProfileId in Cert:\CurrentUser\My." -Kind Plan
        }
    }
    if ($certificate) {
        $summary.certThumbprint = $certificate.Thumbprint
        $summary.certExpires = $certificate.NotAfter.ToUniversalTime().ToString('o')
    }

    # 3. App registration.
    $app = $ExistingApp
    if (-not $app) {
        if ($PSCmdlet.ShouldProcess($appName, 'App-registratie aanmaken (single tenant)')) {
            $body = [ordered]@{
                displayName            = $appName
                signInAudience         = 'AzureADMyOrg'
                notes                  = "JorShell $Role. Beheerd door setup/New-JorShellTenantApp.ps1. Rechten: config/app-permissions.json."
                requiredResourceAccess = $resourceAccess
                keyCredentials         = @((Get-JorDesiredKeyCredential -Certificate $certificate).KeyCredentials)
            }
            $app = Invoke-JorSetupGraph 'applications' -Method POST -Body $body
            Write-JorSetupStep "App-registratie aangemaakt: $($app.appId)." -Kind Ok
        }
        else {
            Write-JorSetupStep "App-registratie $appName aanmaken met $($desired.Count) rechten." -Kind Plan
        }
    }
    else {
        Write-JorSetupStep "App-registratie bestaat al: $($app.appId)." -Kind Ok
        $patch = [ordered]@{ requiredResourceAccess = $resourceAccess }
        $keyPlan = $null
        if ($certificate) {
            $keyPlan = Get-JorDesiredKeyCredential -Existing @($app.keyCredentials) -Certificate $certificate
            if ($keyPlan.Added -or $keyPlan.Removed -gt 0) {
                $patch.keyCredentials = @($keyPlan.KeyCredentials)
            }
        }
        $what = 'Gewenste rechten instellen' + $(if ($patch.Contains('keyCredentials')) { " en certificaten bijwerken (+$([int]$keyPlan.Added) nieuw, -$($keyPlan.Removed) verlopen)" } else { '' })
        if ($PSCmdlet.ShouldProcess($appName, $what)) {
            $null = Invoke-JorSetupGraph "applications/$($app.id)" -Method PATCH -Body $patch
            Write-JorSetupStep "$what." -Kind Ok
        }
        else {
            Write-JorSetupStep "$what." -Kind Plan
        }
    }
    if ($app) {
        $summary.appId = [string]$app.appId
    }

    # 4. Service principal.
    $servicePrincipal = $null
    if ($app) {
        $servicePrincipal = @(Invoke-JorSetupGraph ("servicePrincipals?`$filter=" + [uri]::EscapeDataString("appId eq '$($app.appId)'") + '&$select=id,appId')) | Select-Object -First 1
        if (-not $servicePrincipal) {
            if ($PSCmdlet.ShouldProcess($appName, 'Service principal (enterprise app) aanmaken')) {
                $servicePrincipal = Invoke-JorSetupRetry { Invoke-JorSetupGraph 'servicePrincipals' -Method POST -Body @{ appId = [string]$app.appId } }
                Write-JorSetupStep 'Service principal aangemaakt.' -Kind Ok
            }
        }
    }
    if (-not $servicePrincipal) {
        Write-JorSetupStep "Admin consent voor $($desired.Count) rechten en directoryrol(len) $($permissions.DirectoryRoles -join ', ')." -Kind Plan
        return [pscustomobject]$summary
    }

    # 5. Admin consent: application permissions as app role assignments.
    $existingAssignments = @(Invoke-JorSetupGraph "servicePrincipals/$($servicePrincipal.id)/appRoleAssignments")
    $managed = @([string]$GraphServicePrincipal.id) + @(if ($ExchangeServicePrincipal) { [string]$ExchangeServicePrincipal.id })
    $comparison = Compare-JorAppRoleAssignment -Existing $existingAssignments -Desired $desired.ToArray() -ManagedResourceId $managed
    foreach ($assignment in $comparison.ToAdd) {
        if ($PSCmdlet.ShouldProcess("$appName", "Admin consent: $($assignment.name)")) {
            try {
                $null = Invoke-JorSetupRetry {
                    Invoke-JorSetupGraph "servicePrincipals/$($assignment.resourceId)/appRoleAssignedTo" -Method POST -Body @{
                        principalId = [string]$servicePrincipal.id
                        resourceId  = [string]$assignment.resourceId
                        appRoleId   = [string]$assignment.appRoleId
                    }
                }
            }
            catch {
                $summary.consentNeeded = $true
                Write-JorSetupStep "Consent voor $($assignment.name) mislukt: $($_.Exception.Message)" -Kind Warn
            }
        }
    }
    if ($comparison.ToAdd.Count -gt 0 -and -not $WhatIfPreference -and -not $summary.consentNeeded) {
        Write-JorSetupStep "Admin consent gegeven voor $($comparison.ToAdd.Count) recht(en)." -Kind Ok
    }
    elseif ($comparison.ToAdd.Count -eq 0) {
        Write-JorSetupStep "Alle $($desired.Count) rechten hebben al admin consent." -Kind Ok
    }
    foreach ($assignment in $comparison.ToRemove) {
        $roleName = @($GraphServicePrincipal.appRoles) + @(if ($ExchangeServicePrincipal) { $ExchangeServicePrincipal.appRoles }) |
            Where-Object { [string]$_.id -eq [string]$assignment.appRoleId } | Select-Object -First 1 -ExpandProperty value
        if (-not $roleName) { $roleName = [string]$assignment.appRoleId }
        if ($RemoveExtra) {
            if ($PSCmdlet.ShouldProcess($appName, "Overbodig recht intrekken: $roleName")) {
                $null = Invoke-JorSetupGraph "servicePrincipals/$($servicePrincipal.id)/appRoleAssignments/$($assignment.id)" -Method DELETE
                Write-JorSetupStep "Overbodig recht ingetrokken: $roleName." -Kind Ok
            }
        }
        else {
            Write-JorSetupStep "Recht $roleName staat niet in config/app-permissions.json. Intrekken met -RemoveExtra." -Kind Warn
            $summary.warnings.Add("Extra recht: $roleName")
        }
    }

    # 6. Directory roles (Global Reader for Reader, Exchange Recipient Administrator for Operator).
    $existingRoles = @(Invoke-JorSetupGraph ("roleManagement/directory/roleAssignments?`$filter=" + [uri]::EscapeDataString("principalId eq '$($servicePrincipal.id)'")))
    $desiredRoleIds = [System.Collections.Generic.List[string]]::new()
    foreach ($roleName in $permissions.DirectoryRoles) {
        $definition = @(Invoke-JorSetupGraph ("roleManagement/directory/roleDefinitions?`$filter=" + [uri]::EscapeDataString("displayName eq '$roleName'") + '&$select=id,displayName')) | Select-Object -First 1
        if (-not $definition) {
            Write-JorSetupStep "Directoryrol '$roleName' niet gevonden: overgeslagen." -Kind Warn
            $summary.warnings.Add("Directoryrol niet gevonden: $roleName")
            continue
        }
        $desiredRoleIds.Add([string]$definition.id)
        if ($existingRoles | Where-Object { [string]$_.roleDefinitionId -eq [string]$definition.id -and [string]$_.directoryScopeId -eq '/' }) {
            Write-JorSetupStep "Directoryrol $roleName is al toegewezen." -Kind Ok
            continue
        }
        if ($PSCmdlet.ShouldProcess($appName, "Directoryrol toewijzen: $roleName")) {
            try {
                $null = Invoke-JorSetupRetry {
                    Invoke-JorSetupGraph 'roleManagement/directory/roleAssignments' -Method POST -Body @{
                        '@odata.type'    = '#microsoft.graph.unifiedRoleAssignment'
                        principalId      = [string]$servicePrincipal.id
                        roleDefinitionId = [string]$definition.id
                        directoryScopeId = '/'
                    }
                }
                Write-JorSetupStep "Directoryrol $roleName toegewezen." -Kind Ok
            }
            catch {
                Write-JorSetupStep "Directoryrol $roleName toewijzen mislukt: $($_.Exception.Message)" -Kind Warn
                $summary.warnings.Add("Directoryrol $roleName niet toegewezen")
            }
        }
    }
    foreach ($assignment in $existingRoles | Where-Object { [string]$_.roleDefinitionId -notin $desiredRoleIds }) {
        $label = "directoryrol $($assignment.roleDefinitionId) (scope $($assignment.directoryScopeId))"
        if ($RemoveExtra) {
            if ($PSCmdlet.ShouldProcess($appName, "Overbodige $label intrekken")) {
                $null = Invoke-JorSetupGraph "roleManagement/directory/roleAssignments/$($assignment.id)" -Method DELETE
                Write-JorSetupStep "Overbodige $label ingetrokken." -Kind Ok
            }
        }
        else {
            Write-JorSetupStep "De app heeft ook $label. Intrekken met -RemoveExtra." -Kind Warn
            $summary.warnings.Add("Extra $label")
        }
    }

    [pscustomobject]$summary
}

function Invoke-JorTenantAppSetup {
    <#
    .SYNOPSIS
        Creates or updates the JorShell-Reader and JorShell-Operator app registrations of a tenant
        and stores the tenant profile. See setup/New-JorShellTenantApp.ps1 for the parameters.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive setup script: output is meant for the console.')]
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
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

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    if (-not (Get-Module -ListAvailable -Name 'Microsoft.Graph.Authentication')) {
        throw 'Module Microsoft.Graph.Authentication ontbreekt. Installeer met: Install-PSResource Microsoft.Graph.Authentication -Scope CurrentUser'
    }
    Import-Module Microsoft.Graph.Authentication -Global -ErrorAction Stop -Verbose:$false

    Write-JorSetupStep "Aanmelden bij tenant $TenantId als beheerder (Graph, alleen dit proces)..."
    $null = Connect-MgGraph -TenantId $TenantId -Scopes $script:AdminScopes -ContextScope Process -NoWelcome -ErrorAction Stop
    $result = $null
    try {
        $organization = @(Invoke-JorSetupGraph 'organization?$select=id,displayName,verifiedDomains') | Select-Object -First 1
        if (-not $organization) {
            throw 'Organisatiegegevens konden niet worden gelezen.'
        }
        $mgContext = Get-MgContext
        if ([string]$mgContext.TenantId -ne [string]$organization.id -or
            ($TenantId -match '^[0-9a-fA-F-]{36}$' -and $TenantId.ToLowerInvariant() -ne [string]$organization.id)) {
            throw "Aangemeld bij tenant $($mgContext.TenantId), maar $TenantId gevraagd. Gestopt."
        }
        $initialDomain = @($organization.verifiedDomains | Where-Object { $_.isInitial }) | Select-Object -First 1 -ExpandProperty name
        $defaultDomain = @($organization.verifiedDomains | Where-Object { $_.isDefault }) | Select-Object -First 1 -ExpandProperty name
        if (-not $DisplayName) { $DisplayName = [string]$organization.displayName }

        Write-Host ''
        Write-Host '  Tenant       ' -NoNewline -ForegroundColor Gray; Write-Host "$($organization.displayName)" -ForegroundColor Yellow
        Write-Host '  Tenant-ID    ' -NoNewline -ForegroundColor Gray; Write-Host "$($organization.id)"
        Write-Host '  Domein       ' -NoNewline -ForegroundColor Gray; Write-Host "$defaultDomain ($initialDomain)"
        Write-Host '  Account      ' -NoNewline -ForegroundColor Gray; Write-Host "$($mgContext.Account)"
        Write-Host '  Apps         ' -NoNewline -ForegroundColor Gray; Write-Host $(if ($ReaderOnly) { 'JorShell-Reader' } else { 'JorShell-Reader, JorShell-Operator' })
        Write-Host ''
        if (-not $WhatIfPreference -and -not $Force -and
            -not $PSCmdlet.ShouldContinue("App-registraties, rechten en directoryrollen aanmaken of bijwerken in '$($organization.displayName)'. Is dit de juiste tenant?", 'JorShell-setup')) {
            Write-JorSetupStep 'Afgebroken; er is niets gewijzigd.' -Kind Warn
            return
        }

        $graphServicePrincipal = @(Invoke-JorSetupGraph "servicePrincipals(appId='$($script:GraphAppId)')?`$select=id,appId,appRoles") | Select-Object -First 1
        if (-not $graphServicePrincipal) {
            throw 'De Microsoft Graph service principal is niet gevonden in deze tenant.'
        }
        $exchangeServicePrincipal = @(Invoke-JorSetupGraph "servicePrincipals(appId='$($script:ExchangeAppId)')?`$select=id,appId,appRoles" -AllowNotFound) | Select-Object -First 1

        $roles = if ($ReaderOnly) { @('Reader') } else { @('Reader', 'Operator') }
        $summaries = foreach ($role in $roles) {
            $name = "JorShell-$role"
            $apps = @(Invoke-JorSetupGraph ("applications?`$filter=" + [uri]::EscapeDataString("displayName eq '$name'") + '&$select=id,appId,displayName,keyCredentials'))
            if ($apps.Count -gt 1) {
                throw "Er zijn $($apps.Count) app-registraties met de naam $name. Ruim de dubbele op in Entra ID en probeer opnieuw."
            }
            Set-JorTenantApp -Role $role -Organization $organization -ProfileId $Id -ExistingApp ($apps | Select-Object -First 1) `
                -GraphServicePrincipal $graphServicePrincipal -ExchangeServicePrincipal $exchangeServicePrincipal `
                -RenewCertificate:$RenewCertificate -RemoveExtra:$RemoveExtra -ValidityMonths $CertificateValidityMonths
        }

        # Tenant profile (config/tenants.json): only ids and thumbprints, never secrets.
        Write-JorSetupStep 'Tenantprofiel' -Kind Title
        $existing = Get-JorTenant -WarningAction SilentlyContinue | Where-Object { $_.tenantId -eq [string]$organization.id -or $_.id -eq $Id } | Select-Object -First 1
        $tenantProfile = if ($existing) {
            $existing | ConvertTo-Json -Depth 10 | ConvertFrom-Json -AsHashtable
        }
        else {
            @{
                id            = $Id
                displayName   = $DisplayName
                tenantId      = [string]$organization.id
                primaryDomain = $defaultDomain
                accentColor   = $AccentColor.ToUpperInvariant()
                isHybrid      = $false
                apps          = @{}
            }
        }
        if ($existing -and $existing.tenantId -ne [string]$organization.id) {
            throw "Profiel '$($existing.id)' hoort bij een andere tenant ($($existing.tenantId)). Kies een ander -Id."
        }
        if (-not $tenantProfile['initialDomain']) { $tenantProfile['initialDomain'] = $initialDomain }
        if (-not $tenantProfile['apps']) { $tenantProfile['apps'] = @{} }
        foreach ($summary in @($summaries | Where-Object { $_.appId -and $_.certThumbprint })) {
            $tenantProfile['apps'][$summary.role.ToLowerInvariant()] = @{ appId = $summary.appId; certThumbprint = $summary.certThumbprint }
        }
        # Running this script means the customer agreed to app registrations: connect through them.
        if ($tenantProfile['apps']['reader']) {
            $tenantProfile['authMode'] = 'app'
        }

        if ($existing) {
            $null = Set-JorTenant -Id $existing.id -InputObject $tenantProfile -WhatIf:$WhatIfPreference -Confirm:$false
        }
        else {
            $null = Add-JorTenant -InputObject $tenantProfile -WhatIf:$WhatIfPreference -Confirm:$false
        }
        $profileId = if ($existing) { $existing.id } else { $Id }
        if (-not $WhatIfPreference) {
            Write-JorSetupStep "Profiel '$profileId' opgeslagen in config/tenants.json." -Kind Ok
        }

        $consentNeeded = @($summaries | Where-Object { $_.consentNeeded })
        foreach ($summary in $consentNeeded) {
            Write-JorSetupStep "Admin consent voor $($summary.appName) moet nog worden gegeven: https://login.microsoftonline.com/$($organization.id)/adminconsent?client_id=$($summary.appId)" -Kind Warn
        }

        $result = [pscustomobject]@{
            Tenant        = [string]$organization.displayName
            TenantId      = [string]$organization.id
            ProfileId     = $profileId
            WhatIf        = [bool]$WhatIfPreference
            Apps          = @($summaries)
            ConsentNeeded = $consentNeeded.Count -gt 0
        }
        Write-JorAudit -Tenant $profileId -Action 'jorshell.setup.tenantapp' -IsWhatIf ([bool]$WhatIfPreference) -Result Success `
            -DurationMs ([int]$stopwatch.ElapsedMilliseconds) `
            -Parameters @{ tenantId = [string]$organization.id; readerOnly = $ReaderOnly.IsPresent; renewCertificate = $RenewCertificate.IsPresent; removeExtra = $RemoveExtra.IsPresent } `
            -Detail (($summaries | ForEach-Object { "$($_.appName)=$($_.appId)" }) -join ', ')
        Write-Host ''
        if ($WhatIfPreference) {
            Write-JorSetupStep 'WhatIf: er is niets gewijzigd. Voer het script zonder -WhatIf uit om dit plan uit te voeren.' -Kind Title
        }
        else {
            Write-JorSetupStep "Klaar. Test de verbinding: Test-JorTenantConnection -Tenant $profileId (of 'Test verbinding' in JorShell)." -Kind Title
        }
        $result
    }
    catch {
        Write-JorAudit -Tenant $Id -Action 'jorshell.setup.tenantapp' -IsWhatIf ([bool]$WhatIfPreference) -Result Failed `
            -DurationMs ([int]$stopwatch.ElapsedMilliseconds) -Parameters @{ tenantId = $TenantId } -Detail $_.Exception.Message
        throw
    }
    finally {
        $null = Disconnect-MgGraph -ErrorAction SilentlyContinue
    }
}

Export-ModuleMember -Function @(
    'Invoke-JorTenantAppSetup'
    'Resolve-JorAppRole'
    'Get-JorDesiredKeyCredential'
    'Compare-JorAppRoleAssignment'
)
