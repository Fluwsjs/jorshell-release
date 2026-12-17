function Test-JorFeature {
    <#
    .SYNOPSIS
        Tells whether a feature flag is on.
    .DESCRIPTION
        A flag follows the update channel (stable or beta; a repository checkout counts as beta)
        unless config/jorshell.json sets it under features. See docs/adr/0003-feature-flags.md.
    .PARAMETER Name
        Name of a registered flag.
    .OUTPUTS
        Boolean.
    .EXAMPLE
        if (Test-JorFeature -Name toolbox) { ... }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Name
    )

    $features = (Get-JorConfig).Features
    if (-not $features.Contains($Name)) {
        throw "Onbekende feature flag '$Name'. Bekend: $(if ($features.Count) { $features.Keys -join ', ' } else { 'geen' })."
    }
    $features[$Name]
}
