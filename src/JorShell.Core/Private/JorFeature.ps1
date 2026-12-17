# Feature flags (docs/adr/0003-feature-flags.md): new workspaces are off in the stable channel
# until they are ready. Per flag a description and a default for the stable and the beta channel,
# for example:
#   toolbox = @{ Description = 'Werkruimte Toolbox'; Stable = $false; Beta = $true }
$script:JorFeatureRegistry = [ordered]@{
    # On for everyone since 0.28.0 (levering 2.1); cases stays off until its screens exist (fase 5).
    toolbox = @{ Description = 'Werkruimte Toolbox: tools zonder tenant (/api/tools)'; Stable = $true; Beta = $true }
    cases   = @{ Description = 'Werkruimte Dossiers: een dossier per ticket (/api/cases)'; Stable = $false; Beta = $false }
}

# Unknown flags in jorshell.json already warned about in this process (Get-JorConfig runs often).
$script:JorFeatureWarned = @{}

function Resolve-JorFeature {
    <#
    .SYNOPSIS
        The state of every registered flag: its default for the channel, or the override from jorshell.json.
    .DESCRIPTION
        An override must be true or false. A name that is not registered is skipped with one warning
        in the log, so a configuration of a newer version does not break an older one.
    .OUTPUTS
        Ordered dictionary of flag name -> bool.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('stable', 'beta')]
        [string]
        $Channel,

        [System.Collections.IDictionary]
        $Override,

        [string]
        $SettingsFile
    )

    $features = [ordered]@{}
    foreach ($name in $script:JorFeatureRegistry.Keys) {
        $features[$name] = [bool]$(if ($Channel -eq 'beta') { $script:JorFeatureRegistry[$name].Beta } else { $script:JorFeatureRegistry[$name].Stable })
    }
    if (-not $Override) { return $features }
    foreach ($name in $Override.Keys) {
        $value = $Override[$name]
        if ($value -isnot [bool]) {
            throw "Ongeldige waarde features.$name '$value' in '$SettingsFile'. Gebruik true of false."
        }
        $known = @($features.Keys | Where-Object { $_ -eq $name })
        if ($known.Count -eq 0) {
            if (-not $script:JorFeatureWarned.ContainsKey($name)) {
                $script:JorFeatureWarned[$name] = $true
                Write-JorLog -Level Warn -Message "Onbekende feature flag '$name' in '$SettingsFile' wordt genegeerd."
            }
            continue
        }
        $features[$known[0]] = $value
    }
    $features
}
