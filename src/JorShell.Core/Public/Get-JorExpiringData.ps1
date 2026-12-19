function Get-JorExpiringData {
    <#
    .SYNOPSIS
        The rules of "runs out soon": secrets and certificates of app registrations, and licence
        subscriptions whose term ends within -Days days, soonest first.
    .DESCRIPTION
        -Reader reads Graph: it gets a relative path (such as applications?$select=...) and returns
        the response body, or throws. A part that fails goes to problems and the rest still shows;
        a refused sign-in (401) stops it all. When the error carries Data['JorStatus'] (and
        optionally Data['JorMessage']), the problem text names that Graph status. Items that
        already expired are not listed. Used by Get-JorExpiringItem and the morning check.
    .PARAMETER Reader
        Script block that reads one Graph path.
    .PARAMETER Days
        How far ahead to look: 1 to 365 days, default 30.
    .OUTPUTS
        Ordered dictionary with days, readAt, items (kind, name, detail, expiresAt, daysLeft) and
        problems.
    .EXAMPLE
        Get-JorExpiringData -Reader { param($Path) Invoke-JorGraph -JorContext $JorContext -Uri $Path } -Days 30
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Reader', Justification = 'Used inside the read script block.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [scriptblock]
        $Reader,

        [ValidateRange(1, 365)]
        [int]
        $Days = 30
    )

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
        try {
            & $Reader $Path
        }
        catch {
            $data = $_.Exception.Data
            if ((Get-JorCheckErrorKind -Message $_.Exception.Message) -eq 'SignIn') { throw }
            if ($data['JorStatus']) {
                $message = [string]$data['JorMessage']
                $problems.Add("$Part konden niet worden gelezen (Graph-fout $($data['JorStatus']))$(if ($message) { ": $message" } else { '.' })")
            }
            else {
                $problems.Add("$Part konden niet worden gelezen: $($_.Exception.Message)")
            }
            $null
        }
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
