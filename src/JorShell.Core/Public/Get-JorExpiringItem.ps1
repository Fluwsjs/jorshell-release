function Get-JorExpiringItem {
    <#
    .SYNOPSIS
        What runs out soon in a tenant: secrets and certificates of app registrations, and
        licence subscriptions whose term ends within -Days days, soonest first.
    .DESCRIPTION
        Reads only, with the read access of the tenant (your own account in memory, or the
        Reader app). A part that Graph refuses is reported in 'problems' and left out; the rest
        still shows. Items that already expired are not listed. Graph does not know when a
        domain registration or a website certificate expires, so those are not read.
    .PARAMETER Tenant
        Id of the tenant profile.
    .PARAMETER Days
        How far ahead to look: 1 to 365 days, default 30.
    .OUTPUTS
        Ordered dictionary with days, readAt, items (kind, name, detail, expiresAt, daysLeft) and
        problems. kind is secret, certificate or subscription.
    .EXAMPLE
        Connect-JorTenantSession -Tenant contoso-test
        (Get-JorExpiringItem -Tenant contoso-test).items | Format-Table kind, name, detail, expiresAt
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9-]{1,40}$')]
        [string]
        $Tenant,

        [ValidateRange(1, 365)]
        [int]
        $Days = 30
    )

    $tenantProfile = Get-JorTenant -Id $Tenant
    $token = Get-JorDirectoryToken -TenantProfile $tenantProfile
    $now = [datetime]::UtcNow
    $until = $now.AddDays($Days)
    $items = [System.Collections.Generic.List[object]]::new()
    $problems = [System.Collections.Generic.List[string]]::new()

    $add = {
        param([string]$Kind, [string]$Name, [string]$Detail, $End)
        if (-not $End) { return }
        # Graph sends UTC; ConvertFrom-Json may already have turned it into a DateTime.
        $end = if ($End -is [datetime]) {
            if ($End.Kind -eq 'Unspecified') { [datetime]::SpecifyKind($End, 'Utc') } else { $End.ToUniversalTime() }
        }
        else {
            [datetime]::Parse([string]$End, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]'AssumeUniversal, AdjustToUniversal')
        }
        if ($end -lt $now -or $end -gt $until) { return }
        $items.Add([ordered]@{
                kind      = $Kind
                name      = $Name
                detail    = $Detail
                expiresAt = $end.ToString('yyyy-MM-ddTHH:mm:ssZ')
                daysLeft  = [int][math]::Floor(($end - $now).TotalDays)
            })
    }
    # One part failing (no permission, no licence) leaves the other; an expired sign-in stops all.
    $read = {
        param([string]$Path, [string]$Part)
        $response = Invoke-JorDirectoryRequest -Token $token -Path $Path
        if ($response.Status -eq 401) {
            throw "Microsoft Graph weigerde de aanmelding voor $($tenantProfile.displayName) (401). Meld je opnieuw aan."
        }
        if ($response.Status -ne 200) {
            $message = [string](Get-JorMemberValue -InputObject (Get-JorMemberValue -InputObject $response.Body -Name 'error') -Name 'message')
            $problems.Add("$Part konden niet worden gelezen (Graph-fout $($response.Status))$(if ($message) { ": $message" } else { '.' })")
            return $null
        }
        $response.Body
    }

    $path = 'applications?$select=displayName,passwordCredentials,keyCredentials&$top=999'
    # shortcut: at most 20 pages of 999 apps, raise the limit when a tenant has more app registrations.
    for ($page = 0; $path -and $page -lt 20; $page++) {
        $body = & $read $path 'App-registraties'
        if ($null -eq $body) { break }
        foreach ($app in @(Get-JorMemberValue -InputObject $body -Name 'value' | Where-Object { $_ })) {
            $appName = [string]$app.displayName
            foreach ($secret in @(Get-JorMemberValue -InputObject $app -Name 'passwordCredentials' | Where-Object { $_ })) {
                $label = [string]$secret.displayName
                & $add 'secret' $appName $(if ($label) { "Clientgeheim '$label'" } else { 'Clientgeheim' }) $secret.endDateTime
            }
            foreach ($key in @(Get-JorMemberValue -InputObject $app -Name 'keyCredentials' | Where-Object { $_ })) {
                $label = [string]$key.displayName
                & $add 'certificate' $appName $(if ($label) { "Certificaat '$label'" } else { 'Certificaat' }) $key.endDateTime
            }
        }
        $next = [string](Get-JorMemberValue -InputObject $body -Name '@odata.nextLink')
        $path = $next -replace '^https://graph\.microsoft\.com/v1\.0/', ''
    }

    $body = & $read 'directory/subscriptions' 'Licentie-abonnementen'
    $subscriptions = if ($null -ne $body) { @(Get-JorMemberValue -InputObject $body -Name 'value' | Where-Object { $_ }) } else { @() }
    foreach ($subscription in $subscriptions) {
        $count = [int](Get-JorMemberValue -InputObject $subscription -Name 'totalLicenses')
        $status = [string]$subscription.status
        $what = if ($status -in 'Warning', 'Suspended', 'LockedOut') { 'Verlopen, nog in de respijtperiode' }
        elseif ($subscription.isTrial) { 'Proefabonnement loopt af' }
        else { 'Einde abonnementstermijn' }
        & $add 'subscription' (Get-JorSkuDisplayName -SkuPartNumber ([string]$subscription.skuPartNumber)) "$what · $count licenties" $subscription.nextLifecycleDateTime
    }

    [ordered]@{
        days     = $Days
        readAt   = $now.ToString('yyyy-MM-ddTHH:mm:ssZ')
        items    = @($items | Sort-Object -Property { $_.expiresAt })
        problems = @($problems)
    }
}
