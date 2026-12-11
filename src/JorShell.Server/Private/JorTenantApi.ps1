function New-JorApiResult {
    <#
    .SYNOPSIS
        Creates the result object of an API handler: HTTP status code plus JSON body.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory object only.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [int]
        $StatusCode = 200,

        $Body
    )

    [pscustomobject]@{ StatusCode = $StatusCode; Body = $Body }
}

function Get-JorApiBodyValue {
    <#
    .SYNOPSIS
        Reads a key from a parsed request body (hashtable or object), case-insensitively.
    #>
    [CmdletBinding()]
    param(
        $Body,

        [Parameter(Mandatory)]
        [string]
        $Name
    )

    if ($null -eq $Body) { return $null }
    if ($Body -is [System.Collections.IDictionary]) {
        foreach ($key in $Body.Keys) {
            if ([string]::Equals([string]$key, $Name, [System.StringComparison]::OrdinalIgnoreCase)) { return $Body[$key] }
        }
        return $null
    }
    $property = $Body.PSObject.Properties[$Name]
    if ($property) { return $property.Value }
    $null
}

function ConvertTo-JorTenantApiModel {
    <#
    .SYNOPSIS
        Tenant profile plus a summary of its last connection test and its sign-in session
        (never tokens), as sent to the web UI.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        $TenantProfile
    )

    $model = [ordered]@{}
    foreach ($property in $TenantProfile.PSObject.Properties) {
        $model[$property.Name] = $property.Value
    }
    $model['connection'] = Get-JorTenantConnectionStatus -Tenant $TenantProfile.id
    $model['session'] = Get-JorTenantSession -Tenant $TenantProfile.id
    $model
}

function Find-JorTenantProfile {
    <#
    .SYNOPSIS
        Returns the (valid) profile with this id, or $null.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id
    )

    $Id = $Id.ToLowerInvariant()
    @(Get-JorTenant -WarningAction SilentlyContinue) | Where-Object { $_.id -eq $Id } | Select-Object -First 1
}

function Invoke-JorTenantListHandler {
    [CmdletBinding()]
    param()

    $warnings = $null
    $tenants = @(Get-JorTenant -WarningVariable warnings -WarningAction SilentlyContinue)
    New-JorApiResult -Body ([ordered]@{
            tenants  = @($tenants | ForEach-Object { ConvertTo-JorTenantApiModel -TenantProfile $_ })
            warnings = @($warnings | ForEach-Object { [string]$_ })
        })
}

function Invoke-JorTenantSaveHandler {
    <#
    .SYNOPSIS
        Creates (no Id) or updates (Id) a tenant profile from the request body.
    #>
    [CmdletBinding()]
    param(
        [string]
        $Id,

        $Body
    )

    if ($null -eq $Body) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Lege aanvraag: stuur het tenantprofiel als JSON.' }
    }
    $problems = @(Test-JorTenantProfile -InputObject $Body)
    if ($problems.Count -gt 0) {
        return New-JorApiResult -StatusCode 400 -Body @{
            error    = 'Het tenantprofiel bevat fouten.'
            problems = @($problems | ForEach-Object { [ordered]@{ field = $_.Field; message = $_.Message } })
        }
    }

    $newId = ([string](Get-JorApiBodyValue -Body $Body -Name 'id')).Trim().ToLowerInvariant()
    $newTenantId = ([string](Get-JorApiBodyValue -Body $Body -Name 'tenantId')).Trim().ToLowerInvariant()
    $existing = @(Get-JorTenant -WarningAction SilentlyContinue)

    if ($Id) {
        if (-not ($existing | Where-Object { $_.id -eq $Id.ToLowerInvariant() })) {
            return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
        }
        if ($newId -ne $Id.ToLowerInvariant()) {
            return New-JorApiResult -StatusCode 400 -Body @{ error = 'Het id van een tenant kan niet worden gewijzigd.'; problems = @(@{ field = 'id'; message = 'Het id kan niet worden gewijzigd.' }) }
        }
    }
    elseif ($existing | Where-Object { $_.id -eq $newId }) {
        return New-JorApiResult -StatusCode 409 -Body @{ error = "Er bestaat al een tenant met id '$newId'."; problems = @(@{ field = 'id'; message = 'Dit id is al in gebruik.' }) }
    }
    $sameTenant = $existing | Where-Object { $_.tenantId -eq $newTenantId -and $_.id -ne $newId } | Select-Object -First 1
    if ($sameTenant) {
        return New-JorApiResult -StatusCode 409 -Body @{ error = "Tenant-ID $newTenantId is al in gebruik door '$($sameTenant.displayName)'."; problems = @(@{ field = 'tenantId'; message = "Al in gebruik door '$($sameTenant.displayName)'." }) }
    }

    $saved = if ($Id) {
        Set-JorTenant -Id $Id -InputObject $Body -Confirm:$false
    }
    else {
        Add-JorTenant -InputObject $Body -Confirm:$false
    }
    New-JorApiResult -StatusCode $(if ($Id) { 200 } else { 201 }) -Body @{ tenant = ConvertTo-JorTenantApiModel -TenantProfile $saved }
}

function Invoke-JorTenantRemoveHandler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        $Body
    )

    $tenantProfile = Find-JorTenantProfile -Id $Id
    if (-not $tenantProfile) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    $confirmation = [string](Get-JorApiBodyValue -Body $Body -Name 'confirm')
    if ($confirmation.Trim() -cne $tenantProfile.displayName) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = "Typ de naam van de tenant ('$($tenantProfile.displayName)') om het verwijderen te bevestigen." }
    }
    Remove-JorTenant -Id $tenantProfile.id -Confirm:$false
    New-JorApiResult -Body @{ removed = $tenantProfile.id }
}

function Invoke-JorTenantTestHandler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        $Body
    )

    $tenantProfile = Find-JorTenantProfile -Id $Id
    if (-not $tenantProfile) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    $parameters = @{ Tenant = $tenantProfile.id }
    $useSession = $tenantProfile.authMode -eq 'delegated'
    if ($useSession) {
        $session = Get-JorTenantSession -Tenant $tenantProfile.id
        if (-not $session -or $session.state -ne 'signed-in') {
            return New-JorApiResult -StatusCode 409 -Body @{ error = "Meld je eerst aan bij $($tenantProfile.displayName) om de verbinding te testen." }
        }
        $label = "eigen account $($session.account)"
    }
    else {
        $role = [string](Get-JorApiBodyValue -Body $Body -Name 'role')
        $parameters['Role'] = switch ($role.ToLowerInvariant()) {
            'reader' { 'Reader' }
            'operator' { 'Operator' }
            default { 'Both' }
        }
        $label = "app-registratie, $($parameters['Role'])"
    }

    Write-JorLog -Message ("Verbindingstest gestart voor {0} ({1})." -f $tenantProfile.displayName, $label)
    try {
        $run = Invoke-JorChildProcess -Operation 'Test-JorTenantConnection' -Parameters $parameters -UseSession:$useSession -TimeoutSeconds 180 `
            -OnLog { param($Entry) Write-JorLog -Level ([string]$Entry.level) -Message ([string]$Entry.message) }
    }
    catch {
        # Typically an expired sign-in: the session has been removed, the user signs in again.
        return New-JorApiResult -StatusCode 409 -Body @{ error = $_.Exception.Message; tenant = ConvertTo-JorTenantApiModel -TenantProfile $tenantProfile }
    }

    New-JorApiResult -Body ([ordered]@{
            ok         = $run.Success
            error      = $run.Error
            durationMs = $run.DurationMs
            result     = $run.Result
            logs       = @($run.Logs | ForEach-Object { [ordered]@{ timestamp = $_.timestamp; level = $_.level; message = $_.message } })
            connection = Get-JorTenantConnectionStatus -Tenant $tenantProfile.id
        })
}

function Invoke-JorTenantSignInHandler {
    <#
    .SYNOPSIS
        Signs in with the user's own account for a tenant. Waits until the browser sign-in is
        completed, cancelled or timed out (up to 300 seconds).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        $Body
    )

    $tenantProfile = Find-JorTenantProfile -Id $Id
    if (-not $tenantProfile) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    if ($tenantProfile.authMode -ne 'delegated') {
        return New-JorApiResult -StatusCode 400 -Body @{ error = "$($tenantProfile.displayName) verbindt via app-registraties. Kies 'Eigen account' in het profiel om met je eigen account te werken." }
    }

    $services = Get-JorApiServiceList -Body $Body
    if (-not $services) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Onbekende dienst: kies graph en eventueel exchange.' }
    }
    $requestedAccess = [string](Get-JorApiBodyValue -Body $Body -Name 'access')
    if ($requestedAccess -notin '', 'read', 'change') {
        return New-JorApiResult -StatusCode 400 -Body @{ error = "Onbekend toegangsniveau '$requestedAccess'." }
    }
    $access = if ($requestedAccess -eq 'change') { 'Change' } else { 'Read' }
    # Change access is requested for one action: only its Graph permissions are added.
    $scopes = @()
    if ($access -eq 'Change') {
        $actionId = [string](Get-JorApiBodyValue -Body $Body -Name 'action')
        if ($actionId -notmatch '^[a-z0-9]+(\.[a-z0-9-]+){1,4}$') {
            return New-JorApiResult -StatusCode 400 -Body @{ error = 'Geef de actie op waarvoor je wijzigrechten nodig hebt.' }
        }
        $manifest = Get-JorAction -Id $actionId -IncludeInvalid -WarningAction SilentlyContinue | Select-Object -First 1
        if (-not $manifest -or -not $manifest.Valid) {
            return New-JorApiResult -StatusCode 404 -Body @{ error = "Actie '$actionId' bestaat niet." }
        }
        if ($manifest.risk -eq 'read') {
            return New-JorApiResult -StatusCode 400 -Body @{ error = "'$($manifest.name)' leest alleen en heeft geen wijzigrechten nodig." }
        }
        $scopes = @($manifest.graphScopes)
    }
    $existing = Get-JorTenantSession -Tenant $tenantProfile.id
    if ($existing -and $existing.state -eq 'signing-in') {
        return New-JorApiResult -StatusCode 409 -Body @{ error = "Er loopt al een aanmelding voor $($tenantProfile.displayName). Rond die af in je browser of annuleer hem." }
    }

    try {
        $null = Connect-JorTenantSession -Tenant $tenantProfile.id -Service $services -Access $access -Scope $scopes -TimeoutSeconds 300
    }
    catch {
        return New-JorApiResult -StatusCode 400 -Body @{ error = $_.Exception.Message; tenant = ConvertTo-JorTenantApiModel -TenantProfile $tenantProfile }
    }
    New-JorApiResult -Body @{ tenant = ConvertTo-JorTenantApiModel -TenantProfile $tenantProfile }
}

function Invoke-JorTenantSignOutHandler {
    <#
    .SYNOPSIS
        Signs out of a tenant, or cancels a sign-in that is still waiting in the browser.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id
    )

    $tenantProfile = Find-JorTenantProfile -Id $Id
    if (-not $tenantProfile) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    Disconnect-JorTenantSession -Tenant $tenantProfile.id
    New-JorApiResult -Body @{ tenant = ConvertTo-JorTenantApiModel -TenantProfile $tenantProfile }
}

function Get-JorApiServiceList {
    <#
    .SYNOPSIS
        Services requested for a sign-in: Graph always, Exchange when asked; $null for an unknown service.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        $Body
    )

    $services = @('Graph')
    foreach ($name in @(Get-JorApiBodyValue -Body $Body -Name 'services')) {
        if ([string]$name -eq 'exchange') {
            $services += 'Exchange'
        }
        elseif ([string]$name -notin 'graph', '') {
            return $null
        }
    }
    , @($services | Select-Object -Unique)
}

function Invoke-JorTenantDiscoverHandler {
    <#
    .SYNOPSIS
        Signs in for a tenant that is not in JorShell yet and returns its details (Find-JorTenant).
        Waits until the browser sign-in is completed, cancelled or timed out (up to 300 seconds).
    #>
    [CmdletBinding()]
    param(
        $Body
    )

    $domain = ([string](Get-JorApiBodyValue -Body $Body -Name 'domain')).Trim()
    if ($domain -and $domain -notmatch '^(?=.{4,253}$)([a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,63}$') {
        return New-JorApiResult -StatusCode 400 -Body @{
            error    = 'Vul een geldige domeinnaam in, zoals klant.nl, of laat het veld leeg.'
            problems = @(@{ field = 'domain'; message = 'Geen geldige domeinnaam.' })
        }
    }
    $services = Get-JorApiServiceList -Body $Body
    if (-not $services) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Onbekende dienst: kies graph en eventueel exchange.' }
    }

    $parameters = @{ Service = $services; TimeoutSeconds = 300 }
    if ($domain) {
        $parameters['Domain'] = $domain
    }
    try {
        $found = Find-JorTenant @parameters
    }
    catch {
        return New-JorApiResult -StatusCode 400 -Body @{ error = $_.Exception.Message }
    }
    $body = [ordered]@{ found = $found; tenant = $null }
    if ($found.existingTenant) {
        $existing = Find-JorTenantProfile -Id $found.existingTenant
        if ($existing) {
            $body['tenant'] = ConvertTo-JorTenantApiModel -TenantProfile $existing
        }
    }
    New-JorApiResult -Body $body
}

function Invoke-JorTenantDiscoverCancelHandler {
    <#
    .SYNOPSIS
        Cancels a sign-in for a new tenant that is still waiting, and forgets a found tenant that was not added.
    #>
    [CmdletBinding()]
    param()

    Disconnect-JorTenantSession -NewTenant
    New-JorApiResult -Body @{ cancelled = $true }
}

function Invoke-JorTenantConnectionHandler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id
    )

    $tenantProfile = Find-JorTenantProfile -Id $Id
    if (-not $tenantProfile) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    New-JorApiResult -Body @{ result = Get-JorTenantConnectionStatus -Tenant $tenantProfile.id -Full }
}

function Invoke-JorCertificateListHandler {
    [CmdletBinding()]
    param()

    $certificates = @(Get-JorCertificate | Where-Object { $_.hasPrivateKey } | Sort-Object -Property @{ Expression = 'isJorShell'; Descending = $true }, @{ Expression = 'notAfter'; Descending = $true })
    New-JorApiResult -Body @{ certificates = $certificates }
}

function Invoke-JorDirectorySearchHandler {
    <#
    .SYNOPSIS
        GET /api/tenants/:id/directory?kind=user|group&q=...: users or groups for the pickers.
    .DESCRIPTION
        Reads with the tenant's read access (own account in memory, or the Reader app) and is not
        audited: it changes nothing. code 'sign-in' tells the web app that a sign-in is missing.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [System.Collections.IDictionary]
        $Query = @{}
    )

    $source = $Query
    $tenantProfile = Find-JorTenantProfile -Id $Id
    if (-not $tenantProfile) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    $kind = ([string]$source['kind']).Trim().ToLowerInvariant()
    if ($kind -notin 'user', 'group') {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Kies wat je zoekt: kind=user of kind=group.' }
    }
    $text = ([string]$source['q']).Trim()
    if ($text.Length -lt 2 -or $text.Length -gt 100) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Zoek op 2 tot 100 tekens.' }
    }
    $delegated = $tenantProfile.authMode -eq 'delegated'
    $signInMissing = {
        $session = Get-JorTenantSession -Tenant $tenantProfile.id
        -not $session -or $session.state -ne 'signed-in'
    }
    if ($delegated -and (& $signInMissing)) {
        return New-JorApiResult -StatusCode 409 -Body @{ code = 'sign-in'; error = "Meld je aan bij $($tenantProfile.displayName) om te zoeken. Je kunt het veld ook zelf invullen." }
    }
    if (-not $delegated -and -not $tenantProfile.apps.reader) {
        return New-JorApiResult -StatusCode 409 -Body @{ code = 'reader-missing'; error = "Voor $($tenantProfile.displayName) is geen JorShell-Reader-app ingesteld; zoeken kan niet. Vul het veld zelf in." }
    }

    $kindName = if ($kind -eq 'user') { 'User' } else { 'Group' }
    try {
        $items = @(Find-JorDirectoryObject -Tenant $tenantProfile.id -Kind $kindName -Query $text)
    }
    catch {
        # An expired sign-in removes the session: the web app offers to sign in again.
        if ($delegated -and (& $signInMissing)) {
            return New-JorApiResult -StatusCode 409 -Body @{ code = 'sign-in'; error = $_.Exception.Message }
        }
        Write-JorLog -Level Warn -Message "Zoeken in $($tenantProfile.displayName) mislukte: $($_.Exception.Message)"
        return New-JorApiResult -StatusCode 502 -Body @{ error = $_.Exception.Message }
    }
    New-JorApiResult -Body ([ordered]@{ items = $items })
}
function Invoke-JorUserOverviewHandler {
    <#
    .SYNOPSIS
        GET /api/tenants/:id/users/:user/overview?days=14: the 360 view of one user (Get-JorUserOverview).
    .DESCRIPTION
        Reads with the tenant's read access, like the directory search. code 'sign-in' tells
        the web app that a sign-in is missing.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $UserId,

        [System.Collections.IDictionary]
        $Query = @{}
    )

    $tenantProfile = Find-JorTenantProfile -Id $Id
    if (-not $tenantProfile) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    $user = $UserId.Trim()
    if ($user -notmatch '^([^\s@''"/\\?#%]+@[^\s@''"/\\?#%]+|[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12})$') {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Geef een UPN of object-ID van een gebruiker.' }
    }
    $days = 14
    if ($Query['days'] -and -not ([int]::TryParse([string]$Query['days'], [ref]$days) -and $days -ge 1 -and $days -le 30)) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'days moet 1 tot en met 30 zijn.' }
    }

    $delegated = $tenantProfile.authMode -eq 'delegated'
    $signInMissing = {
        $session = Get-JorTenantSession -Tenant $tenantProfile.id
        -not $session -or $session.state -ne 'signed-in'
    }
    if ($delegated -and (& $signInMissing)) {
        return New-JorApiResult -StatusCode 409 -Body @{ code = 'sign-in'; error = "Meld je aan bij $($tenantProfile.displayName) om gebruikers te bekijken." }
    }
    if (-not $delegated -and -not $tenantProfile.apps.reader) {
        return New-JorApiResult -StatusCode 409 -Body @{ code = 'reader-missing'; error = "Voor $($tenantProfile.displayName) is geen JorShell-Reader-app ingesteld." }
    }
    try {
        $overview = Get-JorUserOverview -Tenant $tenantProfile.id -User $user -Days $days
    }
    catch {
        if ($delegated -and (& $signInMissing)) {
            return New-JorApiResult -StatusCode 409 -Body @{ code = 'sign-in'; error = $_.Exception.Message }
        }
        $status = if ($_.Exception.Message -match 'bestaat niet') { 404 } else { 502 }
        return New-JorApiResult -StatusCode $status -Body @{ error = $_.Exception.Message }
    }
    New-JorApiResult -Body $overview
}

function Invoke-JorExpiringListHandler {
    <#
    .SYNOPSIS
        GET /api/tenants/:id/expiring: secrets, certificates and subscriptions that run out within
        30 days (Get-JorExpiringItem), kept for an hour per tenant.
    .DESCRIPTION
        Reads with the tenant's read access, like the user overview; code 'sign-in' tells the web
        app that a sign-in is missing. The cache lives in the AppDomain, shared by all Pode runspaces.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id
    )

    $tenantProfile = Find-JorTenantProfile -Id $Id
    if (-not $tenantProfile) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    $delegated = $tenantProfile.authMode -eq 'delegated'
    $signInMissing = {
        $session = Get-JorTenantSession -Tenant $tenantProfile.id
        -not $session -or $session.state -ne 'signed-in'
    }
    if ($delegated -and (& $signInMissing)) {
        return New-JorApiResult -StatusCode 409 -Body @{ code = 'sign-in'; error = "Meld je aan bij $($tenantProfile.displayName) om dit te zien." }
    }
    if (-not $delegated -and -not $tenantProfile.apps.reader) {
        return New-JorApiResult -StatusCode 409 -Body @{ code = 'reader-missing'; error = "Voor $($tenantProfile.displayName) is geen JorShell-Reader-app ingesteld." }
    }

    $domain = [System.AppDomain]::CurrentDomain
    [System.Threading.Monitor]::Enter($domain)
    try {
        $cache = $domain.GetData('JorShell.ExpiringCache')
        if ($null -eq $cache) {
            $cache = [System.Collections.Concurrent.ConcurrentDictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
            $domain.SetData('JorShell.ExpiringCache', $cache)
        }
    }
    finally {
        [System.Threading.Monitor]::Exit($domain)
    }
    $cached = $null
    if ($cache.TryGetValue($tenantProfile.id, [ref]$cached) -and $cached.At -gt [datetime]::UtcNow.AddHours(-1)) {
        return New-JorApiResult -Body $cached.Body
    }
    try {
        $body = Get-JorExpiringItem -Tenant $tenantProfile.id
    }
    catch {
        if ($delegated -and (& $signInMissing)) {
            return New-JorApiResult -StatusCode 409 -Body @{ code = 'sign-in'; error = $_.Exception.Message }
        }
        return New-JorApiResult -StatusCode 502 -Body @{ error = $_.Exception.Message }
    }
    # A partly failed read is not kept: the next visit tries again.
    if ($body.problems.Count -eq 0) {
        $cache[$tenantProfile.id] = [pscustomobject]@{ At = [datetime]::UtcNow; Body = $body }
    }
    New-JorApiResult -Body $body
}
