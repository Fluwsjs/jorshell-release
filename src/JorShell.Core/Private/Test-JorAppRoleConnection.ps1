function Test-JorAppRoleConnection {
    <#
    .SYNOPSIS
        Connection test for one app registration (Reader or Operator): certificate, Graph with
        granted application permissions, Exchange Online and Teams.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $TenantProfile,

        [Parameter(Mandatory)]
        [ValidateSet('Reader', 'Operator')]
        [string]
        $Role,

        [string[]]
        $SkipService = @()
    )

    Write-JorLog -Message "Verbindingstest $($TenantProfile.displayName): $Role-app."
    $services = [ordered]@{}
    $app = $TenantProfile.apps.($Role.ToLowerInvariant())
    $result = { param($CertificateCheck) [pscustomobject]@{ role = $Role; appId = if ($app) { $app.appId } else { $null }; account = $null; certificate = $CertificateCheck; services = $services } }

    if (-not $app) {
        $services['graph'] = New-JorCheck -Status error -Message "Geen $Role-app ingesteld in het profiel."
        return & $result $null
    }

    $info = Get-JorCertificate -Thumbprint $app.certThumbprint
    $certificateCheck = if (-not $info) {
        New-JorCheck -Status error -Message "Certificaat $($app.certThumbprint) staat niet in Cert:\CurrentUser\My."
    }
    elseif (-not $info.hasPrivateKey) {
        New-JorCheck -Status error -Message 'Het certificaat heeft geen private key op deze computer.' -Detail $info
    }
    elseif (-not $info.isValid) {
        New-JorCheck -Status error -Message "Het certificaat is niet geldig (geldig tot $(([datetime]$info.notAfter).ToLocalTime().ToString('d-M-yyyy')))." -Detail $info
    }
    elseif ($info.daysRemaining -lt 30) {
        New-JorCheck -Status warning -Message "Het certificaat verloopt over $($info.daysRemaining) dagen." -Detail $info
    }
    else {
        New-JorCheck -Status ok -Message "Geldig tot $(([datetime]$info.notAfter).ToLocalTime().ToString('d-M-yyyy'))." -Detail $info
    }
    if ($certificateCheck.status -eq 'error') {
        foreach ($name in 'graph', 'exchange', 'teams') {
            $services[$name] = New-JorCheck -Status error -Message 'Niet getest: het certificaat is niet bruikbaar.'
        }
        return & $result $certificateCheck
    }
    $certificate = Resolve-JorCertificate -Thumbprint $app.certThumbprint

    $context = New-JorContextObject -TenantProfile $TenantProfile -Role $Role -AuthMode AppOnly
    try {
        if ('Graph' -notin $SkipService) {
            try {
                Connect-JorGraphService -JorContext $context -Certificate $certificate
                $organizationCheck = Get-JorOrganizationCheck -JorContext $context
                $detail = $organizationCheck.Detail
                $granted = @($context.Services['Graph'].Scopes)
                $detail['account'] = $null
                $detail['missingPermissions'] = @((Get-JorAppPermission -Role $Role).Graph | Where-Object { $_ -notin $granted })
                $detail['unexpectedPermissions'] = if ($Role -eq 'Reader') {
                    @($granted | Where-Object { $_ -match '(?i)ReadWrite|\.Write|PrivilegedOperations|EnableDisable|RevokeSessions|PasswordProfile' })
                }
                else {
                    @()
                }

                $status = if ($organizationCheck.Warning) { 'warning' } else { 'ok' }
                $messages = [System.Collections.Generic.List[string]]::new()
                $messages.Add("Verbonden met $($detail.organization).")
                if ($detail.missingPermissions.Count -gt 0) {
                    $status = 'warning'
                    $messages.Add("$($detail.missingPermissions.Count) recht(en) ontbreken: $($detail.missingPermissions -join ', ').")
                }
                if ($detail.unexpectedPermissions.Count -gt 0) {
                    $status = 'error'
                    $messages.Add("De Reader-app heeft schrijfrechten: $($detail.unexpectedPermissions -join ', '). Verwijder die: leesacties moeten technisch niets kunnen wijzigen.")
                }
                foreach ($message in $organizationCheck.Messages) { $messages.Add($message) }
                $services['graph'] = New-JorCheck -Status $status -Message ($messages -join ' ') -Detail $detail
            }
            catch {
                $services['graph'] = New-JorCheck -Status error -Message $_.Exception.Message
            }
        }

        if ('Exchange' -notin $SkipService) {
            if (-not (Get-Module -ListAvailable -Name 'ExchangeOnlineManagement')) {
                $services['exchange'] = New-JorCheck -Status skipped -Message 'Module ExchangeOnlineManagement is niet geïnstalleerd.'
            }
            elseif (-not $TenantProfile.initialDomain) {
                $services['exchange'] = New-JorCheck -Status skipped -Message 'Vul het initiële domein (.onmicrosoft.com) in om Exchange Online te testen.'
            }
            else {
                try {
                    Connect-JorExchangeService -JorContext $context -Certificate $certificate
                    $organizationConfig = Get-OrganizationConfig -ErrorAction Stop
                    $services['exchange'] = New-JorCheck -Status ok -Message "Verbonden met Exchange Online ($($organizationConfig.Name))." -Detail ([ordered]@{ organization = [string]$organizationConfig.Name })
                }
                catch {
                    $message = $_.Exception.Message
                    if ($message -match '(?i)unauthorized|401|403|role') {
                        $message += ' Controleer het recht Exchange.ManageAsApp en de Exchange-rol van de app.'
                    }
                    $services['exchange'] = New-JorCheck -Status error -Message $message
                }
            }
        }

        if ('Teams' -notin $SkipService) {
            if (-not (Get-Module -ListAvailable -Name 'MicrosoftTeams')) {
                $services['teams'] = New-JorCheck -Status skipped -Message 'Module MicrosoftTeams is niet geïnstalleerd (alleen nodig voor Teams-beleid).'
            }
            else {
                try {
                    Connect-JorTeamsService -JorContext $context -Certificate $certificate
                    $services['teams'] = New-JorCheck -Status ok -Message 'Verbonden met Microsoft Teams.'
                }
                catch {
                    $services['teams'] = New-JorCheck -Status error -Message $_.Exception.Message
                }
            }
        }
    }
    finally {
        Disconnect-JorTenant -JorContext $context
    }
    & $result $certificateCheck
}
