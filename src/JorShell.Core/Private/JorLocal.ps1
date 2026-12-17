# Runs of tools without a tenant (target local or network) use the pseudo tenant '_local': its runs
# live in data/_local/runs, through the same run engine, records, audit and preview flow as
# actions. A tenant id never starts with '_', so it cannot collide (docs/adr/0004-manifest-v2.md).
$script:JorLocalTenantId = '_local'

function Get-JorLocalProfile {
    <#
    .SYNOPSIS
        The pseudo tenant profile of this computer, for runs of tools.
    .OUTPUTS
        PSCustomObject shaped like a tenant profile, without any tenant or app.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    [pscustomobject]@{
        id                     = $script:JorLocalTenantId
        displayName            = 'Deze computer'
        tenantId               = ''
        primaryDomain          = ([System.Environment]::MachineName).ToLowerInvariant()
        initialDomain          = $null
        accentColor            = '#8DA1BF'
        authMode               = 'none'
        signInAccount          = $null
        isHybrid               = $false
        apps                   = [pscustomobject]@{ reader = $null; operator = $null }
        adServer               = $null
        adCredentialSecretName = $null
        exchangeHybrid         = $false
        exchangeServer         = $null
        notes                  = $null
    }
}
