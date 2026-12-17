function Get-JorAction {
    <#
    .SYNOPSIS
        Returns the JorShell actions: one folder per action in actions/, with action.json and action.ps1.
    .DESCRIPTION
        Every manifest is validated on load: required fields, product, risk, parameter types,
        choices and defaults, and the parameter block of action.ps1 (without running it).
        An invalid action is skipped with a warning that names its problems, so one broken
        action never takes the others down. With -IncludeInvalid the invalid actions are
        returned too (Valid = $false, with Problems), which is what the web app shows.
    .PARAMETER Id
        Action id, for example 'entra.users.list'. When given, returns that action or throws
        when it does not exist or is invalid.
    .PARAMETER IncludeInvalid
        Also return invalid actions, with their problems.
    .PARAMETER Kind
        action (default): the actions of the M365 workspace, as before manifest v2. tool or
        check: tools and checks (docs/adr/0004-manifest-v2.md). all: everything.
    .OUTPUTS
        JorShell.Action
    .EXAMPLE
        Get-JorAction | Format-Table id, name, risk
    .EXAMPLE
        Get-JorAction -IncludeInvalid | Where-Object { -not $_.Valid } | Select-Object id, Problems
    #>
    [CmdletBinding()]
    [OutputType('JorShell.Action')]
    param(
        [Parameter(Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id,

        [switch]
        $IncludeInvalid,

        [ValidateSet('action', 'tool', 'check', 'all')]
        [string]
        $Kind = 'action'
    )

    $root = (Get-JorConfig).ActionsPath
    $folders = @(if (Test-Path -LiteralPath $root -PathType Container) {
            Get-ChildItem -LiteralPath $root -Directory | Where-Object { -not $_.Name.StartsWith('_') -and -not $_.Name.StartsWith('.') } | Sort-Object Name
        })
    if ($Id) {
        $folders = @($folders | Where-Object { $_.Name -eq $Id })
    }

    $found = $false
    foreach ($folder in $folders) {
        $load = Read-JorActionManifest -Path $folder.FullName
        if (-not $load.Valid) {
            if ($IncludeInvalid) {
                [pscustomobject]@{
                    PSTypeName = 'JorShell.Action'
                    id         = $load.Id
                    Valid      = $false
                    Problems   = $load.Problems
                    Warnings   = $load.Warnings
                    Path       = $load.Folder
                }
            }
            else {
                Write-Warning ("Actie '{0}' overgeslagen: {1}" -f $load.Id, ($load.Problems -join ' '))
            }
            continue
        }
        if ($Kind -ne 'all' -and $load.Manifest.kind -ne $Kind) {
            continue
        }
        $found = $true
        $action = [ordered]@{ PSTypeName = 'JorShell.Action' }
        foreach ($key in $load.Manifest.Keys) {
            $action[$key] = $load.Manifest[$key]
        }
        $action['Valid'] = $true
        $action['Problems'] = @()
        $action['Warnings'] = $load.Warnings
        $action['Path'] = $load.Folder
        $action['ScriptPath'] = Join-Path $load.Folder 'action.ps1'
        [pscustomobject]$action
    }
    if ($Id -and -not $found -and -not $IncludeInvalid) {
        throw "Actie '$Id' bestaat niet of is ongeldig. Controleer de map actions/$Id."
    }
}
