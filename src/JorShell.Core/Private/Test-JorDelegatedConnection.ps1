function New-JorCheck {
    <#
    .SYNOPSIS
        One check result of a connection test: status, Dutch message and optional detail.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory object only.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('ok', 'warning', 'error', 'skipped')]
        [string]
        $Status,

        [Parameter(Mandatory)]
        [string]
        $Message,

        $Detail
    )

    [pscustomobject]@{ status = $Status; message = $Message; detail = $Detail }
}

function Get-JorOrganizationCheck {
    <#
    .SYNOPSIS
        Graph probe shared by both connection modes: reads the organization and compares it
        with the profile. Returns Detail, Messages and whether something deserves a warning.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext
    )

    $tenantProfile = $JorContext.Tenant
    $organization = Invoke-JorGraph -JorContext $JorContext -Uri 'organization?$select=id,displayName,verifiedDomains,onPremisesSyncEnabled' | Select-Object -First 1
    if (-not $organization) {
        throw 'Graph gaf geen organisatiegegevens terug.'
    }
    $detail = [ordered]@{
        organization          = [string]$organization.displayName
        onPremisesSyncEnabled = [bool](Get-JorMemberValue -InputObject $organization -Name 'onPremisesSyncEnabled')
        initialDomain         = [string](@($organization.verifiedDomains | Where-Object { $_.isInitial }) | Select-Object -First 1 -ExpandProperty name)
    }
    $messages = [System.Collections.Generic.List[string]]::new()
    $warning = $false
    if ($tenantProfile.initialDomain -and $detail.initialDomain -and $detail.initialDomain -ne $tenantProfile.initialDomain) {
        $warning = $true
        $messages.Add("Initieel domein in het profiel ($($tenantProfile.initialDomain)) wijkt af van de tenant ($($detail.initialDomain)).")
    }
    if ($detail.onPremisesSyncEnabled -and -not $tenantProfile.isHybrid) {
        $warning = $true
        $messages.Add('Let op: deze tenant synchroniseert met on-premises AD, maar het profiel staat niet op hybride.')
    }
    [pscustomobject]@{ Detail = $detail; Messages = $messages; Warning = $warning }
}

function Test-JorDelegatedConnection {
    <#
    .SYNOPSIS
        Connection test with the administrator's own account: Graph (organization, account,
        active directory roles, granted permissions), Exchange Online and Teams.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $TenantProfile,

        [Parameter(Mandatory)]
        [ValidateSet('Interactive', 'AccessToken')]
        [string]
        $AuthMode,

        [hashtable]
        $AccessToken,

        [string]
        $Account,

        [string[]]
        $SkipService = @()
    )

    $services = [ordered]@{}
    $graphToken = if ($AccessToken) { Get-JorMemberValue -InputObject $AccessToken -Name 'Graph' } else { $null }
    $exchangeToken = if ($AccessToken) { Get-JorMemberValue -InputObject $AccessToken -Name 'Exchange' } else { $null }
    $context = New-JorContextObject -TenantProfile $TenantProfile -Role Reader -AuthMode $AuthMode -Account $Account
    try {
        if ('Graph' -notin $SkipService) {
            try {
                $scopes = if ($AuthMode -eq 'Interactive') { (Get-JorAppPermission -Role Reader).Graph } else { $null }
                Connect-JorGraphService -JorContext $context -AccessToken $graphToken -Scopes $scopes
                $organizationCheck = Get-JorOrganizationCheck -JorContext $context
                $detail = $organizationCheck.Detail

                $me = Invoke-JorGraph -JorContext $context -Uri 'me?$select=userPrincipalName,displayName'
                $detail['account'] = [string]$me.userPrincipalName
                $context.Account = $detail['account']

                # Active roles only: with PIM an eligible role shows up after activation.
                $roles = $null
                foreach ($uri in 'me/transitiveMemberOf/microsoft.graph.directoryRole?$select=displayName', 'me/memberOf/microsoft.graph.directoryRole?$select=displayName') {
                    try {
                        $roles = @(Invoke-JorGraph -JorContext $context -Uri $uri -All | ForEach-Object { [string]$_.displayName } | Sort-Object -Unique)
                        break
                    }
                    catch {
                        Write-Verbose "Rollen lezen via $uri mislukt: $($_.Exception.Message)"
                    }
                }
                $detail['activeRoles'] = $roles

                $granted = @($context.Services['Graph'].Scopes)
                $detail['missingPermissions'] = @((Get-JorAppPermission -Role Reader).Graph | Where-Object { $_ -notin $granted })
                $detail['unexpectedPermissions'] = @()

                $status = if ($organizationCheck.Warning) { 'warning' } else { 'ok' }
                $messages = [System.Collections.Generic.List[string]]::new()
                $messages.Add("Verbonden met $($detail.organization) als $($detail.account).")
                if ($null -eq $roles) {
                    $messages.Add('Je actieve rollen konden niet worden gelezen.')
                }
                elseif ($roles.Count -eq 0) {
                    $status = 'warning'
                    $messages.Add('Je account heeft geen actieve beheerdersrol in deze tenant. Activeer je rol (bijvoorbeeld via PIM) en test opnieuw.')
                }
                else {
                    $messages.Add("Actieve rollen: $($roles -join ', ').")
                }
                if ($detail.missingPermissions.Count -gt 0) {
                    $status = 'warning'
                    $messages.Add("$($detail.missingPermissions.Count) leesrecht(en) zijn nog niet toegestaan voor Microsoft Graph Command Line Tools: $($detail.missingPermissions -join ', '). Meld je opnieuw aan en geef toestemming, of vraag een beheerder dat te doen.")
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
            elseif ($AuthMode -eq 'AccessToken' -and -not $exchangeToken) {
                $services['exchange'] = New-JorCheck -Status skipped -Message 'Niet aangemeld bij Exchange Online. Meld je opnieuw aan met Exchange erbij om dit te testen.'
            }
            else {
                try {
                    Connect-JorExchangeService -JorContext $context -AccessToken $exchangeToken
                    $organizationConfig = Get-OrganizationConfig -ErrorAction Stop
                    $services['exchange'] = New-JorCheck -Status ok -Message "Verbonden met Exchange Online ($($organizationConfig.Name))." -Detail ([ordered]@{ organization = [string]$organizationConfig.Name })
                }
                catch {
                    $message = $_.Exception.Message
                    if ($message -match '(?i)unauthorized|401|403|role|permission') {
                        $message += ' Controleer of je account een Exchange-rol heeft, bijvoorbeeld View-Only Organization Management of Exchange Administrator.'
                    }
                    $services['exchange'] = New-JorCheck -Status error -Message $message
                }
            }
        }

        if ('Teams' -notin $SkipService) {
            if ($AuthMode -eq 'AccessToken') {
                $services['teams'] = New-JorCheck -Status skipped -Message 'Teams-PowerShell met je eigen account volgt later; teams en leden lopen via Graph.'
            }
            elseif (-not (Get-Module -ListAvailable -Name 'MicrosoftTeams')) {
                $services['teams'] = New-JorCheck -Status skipped -Message 'Module MicrosoftTeams is niet geïnstalleerd (alleen nodig voor Teams-beleid).'
            }
            else {
                try {
                    Connect-JorTeamsService -JorContext $context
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

    [pscustomobject]@{
        role        = 'Account'
        appId       = $null
        account     = $context.Account
        certificate = $null
        services    = $services
    }
}
