function Test-JorTenantProfile {
    <#
    .SYNOPSIS
        Validates a tenant profile and returns the problems found (nothing when valid).
    .DESCRIPTION
        Checks the format of every field, the connection mode (own account or app registration),
        the separation between the Reader and Operator app registrations, the hybrid settings,
        and refuses anything that looks like a secret: secrets never belong in tenants.json.
    .PARAMETER InputObject
        Profile as hashtable or object (for example parsed JSON from the web UI).
    .OUTPUTS
        PSCustomObject per problem with Field and Message.
    .EXAMPLE
        Test-JorTenantProfile -InputObject @{ id = 'contoso'; displayName = 'Contoso' }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        $InputObject
    )

    process {
        $problem = { param($Field, $Message) [pscustomobject]@{ Field = $Field; Message = $Message } }

        # 1. Secrets anywhere in the raw input (including unknown keys) are refused.
        # 'adCredentialSecretName' only names a secret, so the *SecretName suffix is allowed.
        $secretKey = '(?i)(passw|pwd|secret(?!name)|credential(?!secretname)|token|apikey|api_key|privatekey|private_key|connectionstring)'
        $scan = {
            param($Node, $Path)
            if ($Node -is [System.Collections.IDictionary]) {
                foreach ($key in $Node.Keys) {
                    $childPath = if ($Path) { "$Path.$key" } else { [string]$key }
                    if ([string]$key -match $secretKey) {
                        & $problem $childPath "Veld '$childPath' lijkt een secret. Secrets horen niet in tenants.json maar in SecretManagement of de certificaatopslag."
                    }
                    & $scan $Node[$key] $childPath
                }
            }
            elseif ($Node -is [System.Management.Automation.PSCustomObject]) {
                foreach ($property in $Node.PSObject.Properties) {
                    $childPath = if ($Path) { "$Path.$($property.Name)" } else { $property.Name }
                    if ($property.Name -match $secretKey) {
                        & $problem $childPath "Veld '$childPath' lijkt een secret. Secrets horen niet in tenants.json maar in SecretManagement of de certificaatopslag."
                    }
                    & $scan $property.Value $childPath
                }
            }
        }
        & $scan $InputObject ''

        # 2. Field formats on the normalized profile.
        $tenantProfile = ConvertTo-JorTenantProfile -InputObject $InputObject
        $guid = '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        $domain = '^(?=.{4,253}$)([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$'
        $hostName = '^(?=.{1,253}$)([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)(\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*$'

        if (-not $tenantProfile.id -or $tenantProfile.id -notmatch '^[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])$') {
            & $problem 'id' 'Id is verplicht: 2 tot 40 kleine letters, cijfers of koppeltekens, niet beginnend of eindigend met een koppelteken.'
        }
        elseif ($tenantProfile.id -in 'audit', 'logs', 'tmp', 'runs-active', 'packages') {
            & $problem 'id' "Id '$($tenantProfile.id)' is gereserveerd voor een map van JorShell; kies een andere."
        }
        if (-not $tenantProfile.displayName -or $tenantProfile.displayName.Length -gt 60) {
            & $problem 'displayName' 'Weergavenaam is verplicht (maximaal 60 tekens).'
        }
        if (-not $tenantProfile.tenantId -or $tenantProfile.tenantId -notmatch $guid) {
            & $problem 'tenantId' 'Tenant-ID moet een GUID zijn, bijvoorbeeld 00000000-0000-0000-0000-000000000000.'
        }
        if (-not $tenantProfile.primaryDomain -or $tenantProfile.primaryDomain -notmatch $domain) {
            & $problem 'primaryDomain' 'Primair domein is verplicht en moet een geldige domeinnaam zijn.'
        }
        if ($tenantProfile.initialDomain -and ($tenantProfile.initialDomain -notmatch $domain -or -not $tenantProfile.initialDomain.EndsWith('.onmicrosoft.com'))) {
            & $problem 'initialDomain' 'Initieel domein moet eindigen op .onmicrosoft.com.'
        }
        if (-not $tenantProfile.accentColor -or $tenantProfile.accentColor -notmatch '^#[0-9A-F]{6}$') {
            & $problem 'accentColor' 'Accentkleur moet de vorm #RRGGBB hebben.'
        }
        if ($tenantProfile.authMode -notin 'delegated', 'app') {
            & $problem 'authMode' "Verbindingswijze moet 'delegated' (eigen account) of 'app' (app-registratie) zijn."
        }
        elseif ($tenantProfile.authMode -eq 'app' -and -not $tenantProfile.apps.reader) {
            & $problem 'apps.reader.appId' "Voor verbinden via app-registratie is minimaal de Reader-app nodig. Voer setup/New-JorShellTenantApp.ps1 uit, of kies 'Eigen account'."
        }
        if ($tenantProfile.signInAccount -and ($tenantProfile.signInAccount.Length -gt 113 -or $tenantProfile.signInAccount -notmatch '^[^@\s]+@([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$')) {
            & $problem 'signInAccount' 'Aanmeldaccount moet een UPN zijn, bijvoorbeeld jordy.admin@klant.nl.'
        }

        foreach ($role in 'reader', 'operator') {
            $app = $tenantProfile.apps[$role]
            if ($null -eq $app) {
                continue
            }
            if (-not $app.appId -or $app.appId -notmatch $guid) {
                & $problem "apps.$role.appId" 'App-ID (client-ID) moet een GUID zijn.'
            }
            if (-not $app.certThumbprint -or $app.certThumbprint -notmatch '^[0-9A-F]{40}$') {
                & $problem "apps.$role.certThumbprint" 'Certificaat-thumbprint moet 40 hexadecimale tekens zijn.'
            }
        }
        $reader = $tenantProfile.apps.reader
        $operator = $tenantProfile.apps.operator
        if ($reader -and $operator) {
            if ($reader.appId -and $reader.appId -eq $operator.appId) {
                & $problem 'apps.operator.appId' 'Reader en Operator moeten verschillende app-registraties zijn: zo kunnen leesacties technisch niets wijzigen.'
            }
            if ($reader.certThumbprint -and $reader.certThumbprint -eq $operator.certThumbprint) {
                & $problem 'apps.operator.certThumbprint' 'Reader en Operator moeten elk een eigen certificaat hebben.'
            }
        }

        if ($tenantProfile.adServer -and $tenantProfile.adServer -notmatch $hostName) {
            & $problem 'adServer' 'AD-server moet een geldige hostnaam of FQDN zijn.'
        }
        if ($tenantProfile.adCredentialSecretName -and $tenantProfile.adCredentialSecretName -notmatch '^[\w.-]{1,128}$') {
            & $problem 'adCredentialSecretName' 'De naam van het secret mag alleen letters, cijfers, punt, koppel- en onderstreepteken bevatten.'
        }
        if (($tenantProfile.adServer -or $tenantProfile.adCredentialSecretName -or $tenantProfile.exchangeHybrid) -and -not $tenantProfile.isHybrid) {
            & $problem 'isHybrid' 'AD- en Exchange-hybride instellingen gelden alleen voor een hybride tenant. Zet "Hybride" aan of maak die velden leeg.'
        }
        if ($tenantProfile.exchangeHybrid) {
            if (-not $tenantProfile.exchangeServer) {
                & $problem 'exchangeServer' 'Exchange-server is verplicht als Exchange hybrid aan staat.'
            }
            elseif ($tenantProfile.exchangeServer -notmatch $hostName) {
                & $problem 'exchangeServer' 'Exchange-server moet een geldige hostnaam of FQDN zijn.'
            }
        }
        elseif ($tenantProfile.exchangeServer) {
            & $problem 'exchangeServer' 'Vul alleen een Exchange-server in als Exchange hybrid aan staat.'
        }
        if ($tenantProfile.notes -and $tenantProfile.notes.Length -gt 500) {
            & $problem 'notes' 'Notities mogen maximaal 500 tekens zijn.'
        }
        if ($null -ne $tenantProfile.retentionMonths -and ($tenantProfile.retentionMonths -isnot [int] -or $tenantProfile.retentionMonths -lt 0 -or $tenantProfile.retentionMonths -gt 120)) {
            & $problem 'retentionMonths' 'Bewaartermijn van assessments: 0 (nooit opruimen) tot en met 120 maanden, of leeg voor de standaard.'
        }
    }
}
