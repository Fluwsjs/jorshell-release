function New-JorAction {
    <#
    .SYNOPSIS
        Creates a new action folder (action.json and action.ps1) from the template in actions/_template.
    .DESCRIPTION
        Copies the template, fills in id, name, description, product, category, risk and services,
        and checks the result with the same loader the web app uses. A read action gets the read
        example (list users), an action that changes gets the change example (set the department
        of users with Invoke-JorChange and a WhatIf preview). Adjust the parameters, the Graph
        permissions and the script, then reload the actions in JorShell (or restart it).
    .PARAMETER Id
        Action id and folder name, such as 'entra.users.stale': lowercase letters, digits and
        dashes, in two to five parts separated by dots.
    .PARAMETER Name
        Name in the action list.
    .PARAMETER Description
        One sentence: what the action does.
    .PARAMETER Product
        Product in the navigation, such as 'Entra ID', 'Exchange' or 'Intune'.
    .PARAMETER Category
        Group within the product, such as 'Inventarisatie' or 'Gebruikers'.
    .PARAMETER Risk
        read (default), change or destructive.
    .PARAMETER Services
        Services the action connects to. Default: Graph.
    .PARAMETER Path
        Folder that holds the actions. Default: the actions folder of JorShell.
    .OUTPUTS
        PSCustomObject with Id, Path, Valid, Problems and Warnings.
    .EXAMPLE
        New-JorAction -Id entra.users.stale -Name 'Inactieve gebruikers' -Description 'Gebruikers zonder aanmelding in de afgelopen X dagen.' -Product 'Entra ID' -Category Inventarisatie
    .EXAMPLE
        New-JorAction -Id exo.mailboxes.language -Name 'Taal instellen' -Description 'Zet de taal van mailboxen.' -Product Exchange -Category Mailboxen -Risk change -Services Exchange -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9]+(\.[a-z0-9-]+){1,4}$')]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [ValidateLength(1, 300)]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [ValidateLength(1, 300)]
        [string]
        $Description,

        [Parameter(Mandatory)]
        [string]
        $Product,

        [Parameter(Mandatory)]
        [ValidateLength(1, 300)]
        [string]
        $Category,

        [ValidateSet('read', 'change', 'destructive')]
        [string]
        $Risk = 'read',

        [string[]]
        $Services = @('Graph'),

        [string]
        $Path
    )

    if ($Product -cnotin $script:JorActionProducts) {
        throw "Product '$Product' bestaat niet. Kies uit: $($script:JorActionProducts -join ', ')."
    }
    foreach ($service in $Services) {
        if ($service -cnotin $script:JorActionServices) {
            throw "Service '$service' bestaat niet. Kies uit: $($script:JorActionServices -join ', ')."
        }
    }
    $root = if ($Path) { $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path) } else { (Get-JorConfig).ActionsPath }
    $folder = Join-Path $root $Id
    if (Test-Path -LiteralPath $folder) {
        throw "Actie '$Id' bestaat al ($folder)."
    }
    $template = Join-Path $script:JorRepoRoot 'actions' '_template'
    $manifest = Get-Content -LiteralPath (Join-Path $template 'action.json') -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
    $manifest.Remove('_note')
    $manifest['id'] = $Id
    $manifest['name'] = $Name.Trim()
    $manifest['description'] = $Description.Trim()
    $manifest['product'] = $Product
    $manifest['category'] = $Category.Trim()
    $manifest['risk'] = $Risk
    $manifest['services'] = @($Services | Select-Object -Unique)
    if ($Risk -ne 'read') {
        $manifest['supportsWhatIf'] = $true
        $manifest['graphScopes'] = @('User.ReadWrite.All')
        $manifest['parameters'] = @(
            [ordered]@{ name = 'Users'; type = 'user-list'; label = 'Gebruikers'; required = $true; help = 'Eén UPN per regel.' }
            [ordered]@{ name = 'Department'; type = 'string'; label = 'Afdeling'; required = $true }
        )
        $manifest['output'] = [ordered]@{ type = 'table'; defaultColumns = @('UserPrincipalName', 'Department', 'Result') }
    }
    if ($manifest['services'] -notcontains 'Graph') {
        $manifest.Remove('graphScopes')
    }
    # Field order as in the template, for a readable file.
    $ordered = [ordered]@{}
    foreach ($key in 'id', 'name', 'description', 'product', 'category', 'risk', 'supportsWhatIf', 'services', 'graphScopes', 'timeoutMinutes', 'parameters', 'output', 'assessment') {
        if ($manifest.Contains($key)) { $ordered[$key] = $manifest[$key] }
    }

    $scriptTemplate = if ($Risk -eq 'read') { 'read.ps1' } else { 'change.ps1' }
    $synopsis = ($Description.Trim() -replace '\s+', ' ').Replace('#>', '#')
    $script = (Get-Content -LiteralPath (Join-Path $template $scriptTemplate) -Raw -Encoding utf8).Replace('__DESCRIPTION__', $synopsis)

    if (-not $PSCmdlet.ShouldProcess($folder, 'Nieuwe actie aanmaken')) {
        return
    }
    $null = New-Item -ItemType Directory -Path $folder -Force
    $utf8Bom = [System.Text.UTF8Encoding]::new($true)
    [System.IO.File]::WriteAllText((Join-Path $folder 'action.json'), (($ordered | ConvertTo-Json -Depth 10) + "`n"), [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::WriteAllText((Join-Path $folder 'action.ps1'), $script, $utf8Bom)

    $load = Read-JorActionManifest -Path $folder
    if (-not $load.Valid) {
        Remove-Item -LiteralPath $folder -Recurse -Force
        throw "De nieuwe actie is niet geldig en is weer verwijderd: $($load.Problems -join ' ')"
    }
    Write-JorLog -Message "Actie '$Id' aangemaakt in $folder."
    [pscustomobject]@{
        Id       = $Id
        Path     = $folder
        Valid    = $load.Valid
        Problems = $load.Problems
        Warnings = $load.Warnings
    }
}
