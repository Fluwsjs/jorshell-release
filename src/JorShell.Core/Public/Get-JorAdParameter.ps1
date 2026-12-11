function Get-JorAdParameter {
    <#
    .SYNOPSIS
        The -Server (and -Credential) to splat on ActiveDirectory cmdlets for the run's tenant.
    .DESCRIPTION
        Needs a context with the AD service: an action with "services": ["AD"], or with
        "hybrid": true on a tenant with isHybrid. The credential comes from SecretManagement
        (adCredentialSecretName in the tenant profile); without one, AD uses your own Windows
        account.
    .PARAMETER JorContext
        The context of the run.
    .OUTPUTS
        Hashtable with Server and, when set, Credential.
    .EXAMPLE
        $ad = Get-JorAdParameter -JorContext $JorContext
        Get-ADUser -Filter "userPrincipalName -eq '$upn'" @ad
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext
    )

    $service = $null
    if ($JorContext.Services.Contains('AD')) {
        $service = $JorContext.Services['AD']
    }
    if (-not $service -or -not $service.Connected) {
        throw "On-premises AD is niet verbonden voor $($JorContext.Tenant.displayName)."
    }
    $splat = @{ Server = $service.Server }
    if ($service.Credential) {
        $splat['Credential'] = $service.Credential
    }
    $splat
}
