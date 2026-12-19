function ConvertTo-JorTenantProfile {
    <#
    .SYNOPSIS
        Normalizes tenant profile input (hashtable or JSON object) into the canonical,
        ordered schema of config/tenants.json. Unknown keys are dropped.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        $InputObject
    )

    $source = $InputObject
    $value = { param($Name) Get-JorMemberValue -InputObject $source -Name $Name }
    $lower = { param($Text) if ($null -eq $Text) { $null } else { $Text.ToLowerInvariant() } }

    $appRef = {
        param($Raw)
        $appId = ConvertTo-JorTrimmedString (Get-JorMemberValue -InputObject $Raw -Name 'appId')
        $thumbprint = ConvertTo-JorTrimmedString (Get-JorMemberValue -InputObject $Raw -Name 'certThumbprint')
        if ($null -eq $appId -and $null -eq $thumbprint) {
            return $null
        }
        [ordered]@{
            appId          = & $lower $appId
            certThumbprint = if ($thumbprint) { ($thumbprint -replace '[\s:]', '').ToUpperInvariant() } else { $null }
        }
    }

    $apps = & $value 'apps'
    $accent = ConvertTo-JorTrimmedString (& $value 'accentColor')
    $reader = & $appRef (Get-JorMemberValue -InputObject $apps -Name 'reader')
    $operator = & $appRef (Get-JorMemberValue -InputObject $apps -Name 'operator')

    # Profiles from before authMode existed: with a Reader app they used app-only sign-in.
    $authMode = & $lower (ConvertTo-JorTrimmedString (& $value 'authMode'))
    if (-not $authMode) {
        $authMode = if ($reader) { 'app' } else { 'delegated' }
    }

    [ordered]@{
        id                     = & $lower (ConvertTo-JorTrimmedString (& $value 'id'))
        displayName            = ConvertTo-JorTrimmedString (& $value 'displayName')
        tenantId               = & $lower (ConvertTo-JorTrimmedString (& $value 'tenantId'))
        primaryDomain          = & $lower (ConvertTo-JorTrimmedString (& $value 'primaryDomain'))
        initialDomain          = & $lower (ConvertTo-JorTrimmedString (& $value 'initialDomain'))
        accentColor            = if ($accent) { $accent.ToUpperInvariant() } else { $null }
        authMode               = $authMode
        signInAccount          = & $lower (ConvertTo-JorTrimmedString (& $value 'signInAccount'))
        isHybrid               = ConvertTo-JorBool (& $value 'isHybrid')
        apps                   = [ordered]@{
            reader   = $reader
            operator = $operator
        }
        adServer               = & $lower (ConvertTo-JorTrimmedString (& $value 'adServer'))
        adCredentialSecretName = ConvertTo-JorTrimmedString (& $value 'adCredentialSecretName')
        exchangeHybrid         = ConvertTo-JorBool (& $value 'exchangeHybrid')
        exchangeServer         = & $lower (ConvertTo-JorTrimmedString (& $value 'exchangeServer'))
        notes                  = ConvertTo-JorTrimmedString (& $value 'notes')
        # Months to keep assessments; $null = retention.assessmentMonths of config/jorshell.json.
        retentionMonths        = $(
            $raw = & $value 'retentionMonths'
            $months = 0
            if ($null -eq $raw -or [string]$raw -eq '') { $null } elseif ([int]::TryParse([string]$raw, [ref]$months)) { $months } else { [string]$raw }
        )
    }
}
