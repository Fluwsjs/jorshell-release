function Test-JorTenantConnection {
    <#
    .SYNOPSIS
        Tests the connections of a tenant profile per service, and records the result.
    .DESCRIPTION
        Own account (authMode 'delegated', or -Interactive): signs in to Graph and reads the
        organization, your account, your active directory roles and the permissions granted to
        Microsoft Graph Command Line Tools; then probes Exchange Online. In the web app the
        tokens come from your JorShell sign-in session; in the console you sign in in the browser.

        App registrations (authMode 'app'): for every configured role (Reader, Operator) checks
        the certificate, signs in to Graph, compares the granted application permissions with
        config/app-permissions.json and flags write permissions on the Reader app. Exchange
        Online and Teams are probed when their module is installed.

        For hybrid tenants the AD server (ADWS port 9389), the ActiveDirectory module and the
        credential secret are checked. The result is saved in data/<tenant>/connection.json and
        audited. Read-only: nothing in the tenant is changed.
    .PARAMETER Tenant
        Tenant profile id.
    .PARAMETER Role
        App registrations only: Reader, Operator or Both (default: every configured role).
    .PARAMETER Interactive
        Test your own account (browser sign-in in this process), also for an app tenant.
    .PARAMETER SkipService
        Services to skip, for example Teams.
    .PARAMETER AccessToken
        Access tokens per service from the JorShell sign-in session (passed by the run engine).
    .PARAMETER Account
        The signed-in account that belongs to -AccessToken.
    .OUTPUTS
        PSCustomObject (JorShell.ConnectionTest)
    .EXAMPLE
        Test-JorTenantConnection -Tenant contoso-test
    #>
    [CmdletBinding()]
    [OutputType('JorShell.ConnectionTest')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Tenant,

        [ValidateSet('Reader', 'Operator', 'Both')]
        [string]
        $Role = 'Both',

        [switch]
        $Interactive,

        [ValidateSet('Graph', 'Exchange', 'Teams', 'AD')]
        [string[]]
        $SkipService = @(),

        [hashtable]
        $AccessToken,

        [string]
        $Account
    )

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $tenantProfile = Get-JorTenant -Id $Tenant
    $delegated = [bool]$AccessToken -or $Interactive -or $tenantProfile.authMode -eq 'delegated'

    if ($delegated) {
        $authMode = if ($AccessToken) { 'AccessToken' } else { 'Interactive' }
        if ($authMode -eq 'Interactive') {
            Assert-JorInteractiveSignInAllowed -TenantProfile $tenantProfile
        }
        Write-JorLog -Message "Verbindingstest $($tenantProfile.displayName): eigen account$(if ($Account) { " ($Account)" })."
        $roleResults = @(Test-JorDelegatedConnection -TenantProfile $tenantProfile -AuthMode $authMode -AccessToken $AccessToken -Account $Account -SkipService $SkipService)
    }
    else {
        $roles = switch ($Role) {
            'Both' { @('Reader', 'Operator') | Where-Object { $tenantProfile.apps.($_.ToLowerInvariant()) } }
            default { @($Role) }
        }
        if (-not $roles) {
            throw "Tenant '$($tenantProfile.displayName)' heeft nog geen app-registratie. Voer setup/New-JorShellTenantApp.ps1 uit of verbind met je eigen account."
        }
        $roleResults = @(foreach ($roleName in $roles) { Test-JorAppRoleConnection -TenantProfile $tenantProfile -Role $roleName -SkipService $SkipService })
    }

    # On-premises AD (independent of the role)
    $adCheck = $null
    if ($tenantProfile.isHybrid -and 'AD' -notin $SkipService) {
        $problems = [System.Collections.Generic.List[string]]::new()
        if (-not $tenantProfile.adServer) {
            $problems.Add('Geen AD-server ingesteld.')
        }
        elseif (-not (Test-JorTcpPort -HostName $tenantProfile.adServer -Port 9389)) {
            $problems.Add("$($tenantProfile.adServer) is niet bereikbaar op poort 9389 (ADWS).")
        }
        if (-not (Get-Module -ListAvailable -Name 'ActiveDirectory')) {
            $problems.Add('De ActiveDirectory-module (RSAT) is niet geïnstalleerd.')
        }
        if ($tenantProfile.adCredentialSecretName) {
            if (-not (Get-Module -ListAvailable -Name 'Microsoft.PowerShell.SecretManagement')) {
                $problems.Add('SecretManagement is niet geïnstalleerd; het AD-account kan niet worden opgehaald.')
            }
            else {
                Import-JorDependency -Name 'Microsoft.PowerShell.SecretManagement'
                if (-not (Get-SecretInfo -Name $tenantProfile.adCredentialSecretName -ErrorAction SilentlyContinue)) {
                    $problems.Add("Secret '$($tenantProfile.adCredentialSecretName)' bestaat niet in SecretManagement.")
                }
            }
        }
        $adCheck = if ($problems.Count -eq 0) {
            New-JorCheck -Status ok -Message "$($tenantProfile.adServer) is bereikbaar."
        }
        else {
            New-JorCheck -Status error -Message ($problems -join ' ')
        }
    }

    $statuses = @($roleResults | ForEach-Object { $_.certificate; $_.services.Values }) + @($adCheck) |
        Where-Object { $_ } | ForEach-Object { $_.status }
    $overall = if ($statuses -contains 'error') { 'error' } elseif ($statuses -contains 'warning') { 'warning' } else { 'ok' }

    $result = [pscustomobject]@{
        PSTypeName = 'JorShell.ConnectionTest'
        tenant     = $tenantProfile.id
        testedAt   = [datetime]::UtcNow.ToString('o')
        authMode   = if ($delegated) { 'delegated' } else { 'app' }
        account    = if ($delegated) { @($roleResults | ForEach-Object { $_.account } | Where-Object { $_ }) | Select-Object -First 1 } else { $null }
        overall    = $overall
        durationMs = [int]$stopwatch.ElapsedMilliseconds
        roles      = $roleResults
        ad         = $adCheck
    }

    $path = Join-Path (Get-JorTenantDataPath -Tenant $tenantProfile.id -Create) 'connection.json'
    [System.IO.File]::WriteAllText($path, ($result | ConvertTo-Json -Depth 10), [System.Text.UTF8Encoding]::new($false))
    Write-JorAudit -Tenant $tenantProfile.id -Action 'jorshell.tenant.test' -IsWhatIf $false -DurationMs $result.durationMs `
        -Parameters @{ role = $(if ($delegated) { 'Account' } else { $Role }); authMode = $result.authMode; account = $result.account; skipService = $SkipService } `
        -Result $(if ($overall -eq 'error') { 'Failed' } else { 'Success' }) -Detail "Verbindingstest: $overall"
    Write-JorLog -Level $(switch ($overall) { 'error' { 'Error' } 'warning' { 'Warn' } default { 'Info' } }) -Message "Verbindingstest $($tenantProfile.displayName) afgerond: $overall."
    $result
}
