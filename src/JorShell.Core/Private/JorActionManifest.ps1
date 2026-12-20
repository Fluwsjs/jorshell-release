# Action manifests: actions/<id>/action.json + action.ps1 (see README, "Een actie toevoegen").
# The loader validates every manifest and the script's parameter block, so a broken action
# is reported clearly instead of failing halfway through a run.

$script:JorActionProducts = @('Entra ID', 'Exchange', 'Teams', 'SharePoint', 'Intune', 'AD', 'Assessment', 'Workflows', 'Toolbox')
$script:JorActionParameterTypes = @('string', 'int', 'bool', 'choice', 'user-picker', 'group-picker', 'multiline', 'user-list', 'date', 'role-template', 'package', 'installer',
    # Targets of tools, checked by ConvertTo-JorTargetValue.
    'host', 'ip', 'cidr', 'url', 'port')
$script:JorActionServices = @('Graph', 'Exchange', 'Teams', 'AD')
$script:JorActionKeys = @('id', 'name', 'description', 'product', 'category', 'risk', 'supportsWhatIf', 'services', 'optionalServices', 'graphScopes', 'parameters', 'output', 'assessment', 'hybrid', 'timeoutMinutes', 'icon',
    # Manifest v2 (docs/adr/0004-manifest-v2.md): where a run works, what it is, where it may connect, admin rights.
    'target', 'kind', 'network', 'elevation',
    # Official sources behind the explanation of a tool or check: [{ title, url }].
    'references')
$script:JorActionTargets = @('tenant', 'local', 'network', 'device')
$script:JorActionKinds = @('action', 'tool', 'check')
# Categories of the Toolbox workspace (product Toolbox).
$script:JorToolCategories = @('Netwerk', 'DNS & domein', 'Mail', 'Certificaten', 'VoIP', 'Hulpmiddelen')
$script:JorHostNamePattern = '^(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,61}[a-z0-9]$'
$script:JorActionParameterKeys = @('name', 'type', 'label', 'required', 'default', 'choices', 'help', 'placeholder', 'min', 'max', 'filter', 'advanced')
# 'advanced': the form folds the parameter under 'Meer opties'. 'installer' is the full path of a local installer, chosen with Bladeren.
# 'filter' of a group-picker: members-editable greys out groups whose members JorShell cannot change.
$script:JorGroupPickerFilters = @('members-editable')
# Names PowerShell or JorShell itself passes to every action script.
$script:JorReservedParameterNames = @(
    'JorContext', 'WhatIf', 'Confirm', 'Verbose', 'Debug', 'ErrorAction', 'WarningAction', 'InformationAction',
    'ProgressAction', 'ErrorVariable', 'WarningVariable', 'InformationVariable', 'OutVariable', 'OutBuffer', 'PipelineVariable'
)

function Test-JorIntegerValue {
    <#
    .SYNOPSIS
        True when the value is a whole number (JSON number or PowerShell integer type).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        $Value
    )

    if ($Value -is [int] -or $Value -is [long] -or $Value -is [short] -or $Value -is [byte]) {
        return $true
    }
    if ($Value -is [double] -or $Value -is [decimal] -or $Value -is [single]) {
        return [Math]::Floor([double]$Value) -eq [double]$Value -and [Math]::Abs([double]$Value) -le [int]::MaxValue
    }
    $false
}

function Test-JorDateValue {
    <#
    .SYNOPSIS
        True when the value is a date as yyyy-MM-dd (the value of a 'date' parameter).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        $Value
    )

    $parsed = [datetime]::MinValue
    $Value -is [string] -and $Value -match '^\d{4}-\d{2}-\d{2}$' -and
    [datetime]::TryParseExact($Value, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsed)
}

function ConvertTo-JorActionChoice {
    <#
    .SYNOPSIS
        Normalizes manifest choices ("Alle" or { "value": "...", "label": "..." }) to value/label pairs.
        Returns the pairs and the problems found.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowNull()]
        $Choices,

        [Parameter(Mandatory)]
        [string]
        $Field
    )

    $problems = [System.Collections.Generic.List[string]]::new()
    $pairs = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $Choices -or $Choices -is [string] -or $Choices -isnot [System.Collections.IEnumerable] -or @($Choices).Count -eq 0) {
        $problems.Add("${Field}: 'choices' moet een niet-lege lijst zijn.")
        return [pscustomobject]@{ Choices = @(); Problems = $problems.ToArray() }
    }
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($choice in $Choices) {
        $value = $null
        $label = $null
        if ($choice -is [string]) {
            $value = $choice
            $label = $choice
        }
        elseif ($choice -is [System.Collections.IDictionary]) {
            $value = $choice['value']
            $label = if ($choice.Contains('label')) { $choice['label'] } else { $choice['value'] }
        }
        if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value) -or $label -isnot [string] -or [string]::IsNullOrWhiteSpace($label)) {
            $problems.Add("${Field}: elke keuze is een tekst of { `"value`": `"...`", `"label`": `"...`" }.")
            continue
        }
        if (-not $seen.Add($value)) {
            $problems.Add("${Field}: keuze '$value' staat er dubbel in.")
            continue
        }
        $pairs.Add([ordered]@{ value = $value; label = $label })
    }
    [pscustomobject]@{ Choices = $pairs.ToArray(); Problems = $problems.ToArray() }
}

function ConvertTo-JorActionParameterDefinition {
    <#
    .SYNOPSIS
        Validates one entry of 'parameters' and returns it normalized, plus the problems found.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowNull()]
        $InputObject,

        [Parameter(Mandatory)]
        [int]
        $Index
    )

    $problems = [System.Collections.Generic.List[string]]::new()
    $field = "parameters[$Index]"
    if ($InputObject -isnot [System.Collections.IDictionary]) {
        $problems.Add("${field}: moet een object zijn.")
        return [pscustomobject]@{ Definition = $null; Problems = $problems.ToArray() }
    }
    foreach ($key in $InputObject.Keys) {
        if ($key -notin $script:JorActionParameterKeys -and -not ([string]$key).StartsWith('_')) {
            $problems.Add("${field}: onbekend veld '$key'.")
        }
    }

    $name = $InputObject['name']
    if ($name -isnot [string] -or $name -notmatch '^[A-Za-z][A-Za-z0-9]{0,39}$') {
        $problems.Add("${field}: 'name' moet beginnen met een letter en mag alleen letters en cijfers bevatten (max. 40).")
        $name = $null
    }
    elseif ($script:JorReservedParameterNames -contains $name) {
        $problems.Add("${field}: de naam '$name' is gereserveerd.")
    }
    if ($name) {
        $field = "parameter '$name'"
    }

    $type = $InputObject['type']
    if ($type -isnot [string] -or $type -notin $script:JorActionParameterTypes) {
        $problems.Add("${field}: 'type' moet een van deze zijn: $($script:JorActionParameterTypes -join ', ').")
        $type = $null
    }

    $definition = [ordered]@{
        name     = $name
        type     = $type
        label    = $name
        required = $false
    }
    foreach ($text in 'label', 'help', 'placeholder') {
        if ($InputObject.Contains($text)) {
            $value = $InputObject[$text]
            if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value) -or $value.Length -gt 300) {
                $problems.Add("${field}: '$text' moet tekst zijn (max. 300 tekens).")
            }
            else {
                $definition[$text] = $value
            }
        }
    }
    if ($InputObject.Contains('required')) {
        if ($InputObject['required'] -isnot [bool]) {
            $problems.Add("${field}: 'required' moet true of false zijn.")
        }
        else {
            $definition.required = $InputObject['required']
        }
    }
    if ($InputObject.Contains('advanced')) {
        if ($InputObject['advanced'] -isnot [bool]) {
            $problems.Add("${field}: 'advanced' moet true of false zijn.")
        }
        elseif ($InputObject['advanced']) {
            $definition['advanced'] = $true
        }
    }

    if ($type -eq 'choice') {
        $choiceResult = ConvertTo-JorActionChoice -Choices $InputObject['choices'] -Field $field
        foreach ($problem in $choiceResult.Problems) { $problems.Add($problem) }
        $definition['choices'] = $choiceResult.Choices
    }
    elseif ($InputObject.Contains('choices')) {
        $problems.Add("${field}: 'choices' hoort alleen bij type 'choice'.")
    }

    foreach ($bound in 'min', 'max') {
        if (-not $InputObject.Contains($bound)) { continue }
        if ($type -ne 'int') {
            $problems.Add("${field}: '$bound' hoort alleen bij type 'int'.")
        }
        elseif (-not (Test-JorIntegerValue -Value $InputObject[$bound])) {
            $problems.Add("${field}: '$bound' moet een geheel getal zijn.")
        }
        else {
            $definition[$bound] = [int]$InputObject[$bound]
        }
    }
    if ($definition.Contains('min') -and $definition.Contains('max') -and $definition['min'] -gt $definition['max']) {
        $problems.Add("${field}: 'min' is groter dan 'max'.")
    }
    if ($InputObject.Contains('filter')) {
        $filter = $InputObject['filter']
        if ($type -ne 'group-picker') {
            $problems.Add("${field}: 'filter' hoort alleen bij type 'group-picker'.")
        }
        elseif ($filter -isnot [string] -or $filter -notin $script:JorGroupPickerFilters) {
            $problems.Add("${field}: 'filter' moet een van deze zijn: $($script:JorGroupPickerFilters -join ', ').")
        }
        else {
            $definition['filter'] = $filter
        }
    }

    if ($InputObject.Contains('default') -and $type) {
        $default = $InputObject['default']
        $valid = switch ($type) {
            'int' {
                (Test-JorIntegerValue -Value $default) -and
                (-not $definition.Contains('min') -or [int]$default -ge $definition['min']) -and
                (-not $definition.Contains('max') -or [int]$default -le $definition['max'])
            }
            'bool' { $default -is [bool] }
            'choice' { $default -is [string] -and @($definition['choices'] | Where-Object { $_.value -eq $default }).Count -eq 1 }
            'date' { $default -is [string] -and (Test-JorDateValue -Value $default) }
            { $_ -in 'host', 'ip', 'cidr', 'url', 'port' } { -not (ConvertTo-JorTargetValue -Type $type -Value ([string]$default)).Problem }
            default { $default -is [string] }
        }
        if (-not $valid) {
            $problems.Add("${field}: 'default' past niet bij het type '$type'$(if ($type -eq 'choice') { ' of staat niet in choices' })$(if ($type -eq 'int') { ' of valt buiten min/max' }).")
        }
        else {
            $definition['default'] = if ($type -eq 'int') { [int]$default } else { $default }
        }
    }

    [pscustomobject]@{ Definition = $definition; Problems = $problems.ToArray() }
}

function Test-JorActionScriptContract {
    <#
    .SYNOPSIS
        Checks action.ps1 without running it: syntax, the -JorContext parameter, one script
        parameter per manifest parameter, and SupportsShouldProcess for actions that change.
        Returns problems and warnings.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path,

        [AllowEmptyCollection()]
        [string[]]
        $ParameterNames = @(),

        [Parameter(Mandatory)]
        [string]
        $Risk
    )

    $problems = [System.Collections.Generic.List[string]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) {
        $first = $parseErrors[0]
        $problems.Add("action.ps1 bevat een syntaxfout op regel $($first.Extent.StartLineNumber): $($first.Message)")
        return [pscustomobject]@{ Problems = $problems.ToArray(); Warnings = $warnings.ToArray() }
    }

    $paramBlock = $ast.ParamBlock
    $declared = @(if ($paramBlock) { $paramBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath } })
    if ($declared -notcontains 'JorContext') {
        $problems.Add('action.ps1 mist de parameter -JorContext (de tenantcontext die JorShell meegeeft).')
    }
    foreach ($name in $ParameterNames) {
        if ($declared -notcontains $name) {
            $problems.Add("action.ps1 mist de parameter -$name uit action.json.")
        }
    }
    foreach ($parameter in @(if ($paramBlock) { $paramBlock.Parameters })) {
        $name = $parameter.Name.VariablePath.UserPath
        if ($name -eq 'JorContext' -or $ParameterNames -contains $name) { continue }
        $mandatory = @($parameter.Attributes | Where-Object {
                $_ -is [System.Management.Automation.Language.AttributeAst] -and $_.TypeName.Name -eq 'Parameter' -and
                @($_.NamedArguments | Where-Object { $_.ArgumentName -eq 'Mandatory' -and $_.Argument.Extent.Text -notmatch '^\$false$' }).Count -gt 0
            }).Count -gt 0
        if ($mandatory) {
            $problems.Add("action.ps1 heeft de verplichte parameter -$name, maar die staat niet in action.json.")
        }
    }

    if ($Risk -ne 'read') {
        $binding = @(if ($paramBlock) { $paramBlock.Attributes | Where-Object { $_.TypeName.Name -eq 'CmdletBinding' } }) | Select-Object -First 1
        $supports = $binding -and @($binding.NamedArguments | Where-Object {
                $_.ArgumentName -eq 'SupportsShouldProcess' -and $_.Argument.Extent.Text -notmatch '^\$false$'
            }).Count -gt 0
        if (-not $supports) {
            $problems.Add('Een wijzigende actie moet [CmdletBinding(SupportsShouldProcess)] gebruiken, zodat -WhatIf werkt.')
        }
    }

    $writeHost = $ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Write-Host'
        }, $true)
    if (@($writeHost).Count -gt 0) {
        $warnings.Add('action.ps1 gebruikt Write-Host: log met Write-JorLog, zodat de tekst in de live log komt.')
    }
    [pscustomobject]@{ Problems = $problems.ToArray(); Warnings = $warnings.ToArray() }
}

function ConvertTo-JorManifestV2 {
    <#
    .SYNOPSIS
        Reads the manifest v2 fields (target, kind, network, elevation) with their defaults and rules.
    .DESCRIPTION
        Without any of them a manifest is v1 and gets the behaviour of before: target tenant, kind
        action, no own network destinations, no elevation (docs/adr/0004-manifest-v2.md).
    .OUTPUTS
        Ordered dictionary with manifestVersion, target, kind, network and elevation.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Raw,

        [AllowEmptyCollection()]
        [object[]]
        $Services = @(),

        [AllowEmptyCollection()]
        [object[]]
        $GraphScopes = @(),

        [AllowNull()]
        $Risk,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]
        $Problems
    )

    $isV2 = @('target', 'kind', 'network', 'elevation' | Where-Object { $Raw.Contains($_) }).Count -gt 0
    $target = @('tenant')
    if ($Raw.Contains('target')) {
        $target = @($Raw['target'])
        if ($target.Count -eq 0 -or @($target | Where-Object { $_ -isnot [string] -or $_ -cnotin $script:JorActionTargets }).Count -gt 0) {
            $Problems.Add("'target' moet een lijst zijn met: $($script:JorActionTargets -join ', ').")
            $target = @('tenant')
        }
        $target = @($target | Select-Object -Unique)
    }
    $kind = 'action'
    if ($Raw.Contains('kind')) {
        if ($Raw['kind'] -isnot [string] -or $Raw['kind'] -cnotin $script:JorActionKinds) {
            $Problems.Add("'kind' moet een van deze zijn: $($script:JorActionKinds -join ', ').")
        }
        else {
            $kind = $Raw['kind']
        }
    }
    $elevation = 'none'
    if ($Raw.Contains('elevation')) {
        if ($Raw['elevation'] -isnot [string] -or $Raw['elevation'] -cnotin 'none', 'required') {
            $Problems.Add("'elevation' moet 'none' of 'required' zijn.")
        }
        else {
            $elevation = $Raw['elevation']
        }
    }
    $network = $null
    if ($Raw.Contains('network')) {
        # Assigned inside the branch: an if-expression would turn a list of one host into a string.
        $destinations = $null
        if ($Raw['network'] -is [System.Collections.IDictionary]) { $destinations = $Raw['network']['destinations'] }
        if ($destinations -is [string] -and $destinations -ceq 'target') {
            $network = [ordered]@{ destinations = 'target' }
        }
        elseif ($null -ne $destinations -and $destinations -isnot [string] -and @($destinations).Count -gt 0 -and
            @($destinations | Where-Object { $_ -isnot [string] -or ($_ -cne 'target' -and $_ -cnotmatch $script:JorHostNamePattern) }).Count -eq 0) {
            $network = [ordered]@{ destinations = @($destinations | Select-Object -Unique) }
        }
        else {
            $Problems.Add("'network.destinations' moet ""target"" zijn of een lijst hostnamen in kleine letters (eventueel met ""target""), bijvoorbeeld [""outlook.office365.com""].")
        }
    }

    # Rules between the fields.
    $withTenant = $target -contains 'tenant'
    if ($kind -eq 'tool' -and $withTenant) {
        $Problems.Add("Een tool werkt zonder tenant: 'target' mag geen 'tenant' bevatten.")
    }
    if (-not $withTenant) {
        if (@($Services).Count -gt 0 -or @($GraphScopes).Count -gt 0) {
            $Problems.Add("Zonder 'tenant' in 'target' horen 'services' en 'graphScopes' leeg te zijn.")
        }
        if ($Raw['product'] -cne 'Toolbox') {
            $Problems.Add("Zonder 'tenant' in 'target' is 'product' Toolbox.")
        }
        elseif ($Raw['category'] -cnotin $script:JorToolCategories) {
            $Problems.Add("'category' van een tool moet een van deze zijn: $($script:JorToolCategories -join ', ').")
        }
    }
    elseif ($Raw['product'] -ceq 'Toolbox') {
        $Problems.Add("Product Toolbox is voor tools zonder tenant: haal 'tenant' uit 'target'.")
    }
    if ($target -contains 'network' -and -not $network) {
        $Problems.Add("Met 'network' in 'target' is 'network.destinations' verplicht.")
    }
    if ($elevation -eq 'required') {
        if ($kind -ne 'tool' -or ($target.Count -ne 1 -or $target[0] -ne 'local')) {
            $Problems.Add("'elevation': 'required' kan alleen bij een tool met als enige target 'local'.")
        }
        if ($Risk -ne 'change') {
            $Problems.Add("Een tool met adminrechten wijzigt de computer: 'risk' is dan 'change'.")
        }
    }

    [ordered]@{
        manifestVersion = if ($isV2) { 2 } else { 1 }
        target          = $target
        kind            = $kind
        network         = $network
        elevation       = $elevation
    }
}

# Commands and types a tool script may not use: tools connect through the Toolbox helpers, which
# check the destination (Assert-JorToolDestination), and never start a process or run text as code.
$script:JorToolDeniedCommands = @('Invoke-WebRequest', 'iwr', 'wget', 'curl', 'Invoke-RestMethod', 'irm', 'Start-Process', 'saps', 'start',
    'Invoke-Expression', 'iex', 'Invoke-Command', 'icm', 'Start-Job', 'cmd', 'cmd.exe', 'powershell', 'powershell.exe', 'pwsh', 'pwsh.exe',
    'Start-BitsTransfer', 'Send-MailMessage', 'New-PSSession', 'Enter-PSSession')
$script:JorToolDeniedTypes = @('System.Net.WebClient', 'Net.WebClient', 'System.Diagnostics.Process', 'Diagnostics.Process', 'System.Net.Http.HttpClient', 'Net.Http.HttpClient')

function Test-JorToolScriptSafety {
    <#
    .SYNOPSIS
        Problems of a tool script that calls a network, process or code command directly.
    .OUTPUTS
        String[] with one problem per command or type found.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path
    )

    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    $found = [System.Collections.Generic.SortedSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($command in $ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.CommandAst] }, $true)) {
        $name = $command.GetCommandName()
        if ($name -and $name -in $script:JorToolDeniedCommands) { $null = $found.Add($name) }
    }
    foreach ($type in $ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.TypeExpressionAst] -or $Node -is [System.Management.Automation.Language.TypeConstraintAst] }, $true)) {
        $typeName = $type.TypeName.FullName
        if ($typeName -in $script:JorToolDeniedTypes) { $null = $found.Add("[$typeName]") }
    }
    foreach ($literal in $ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true)) {
        if ($literal.Value -in $script:JorToolDeniedTypes) { $null = $found.Add($literal.Value) }
    }
    @($found | ForEach-Object { "action.ps1 van een tool mag '$_' niet gebruiken; gebruik de Toolbox-hulpfuncties." })
}

function Read-JorActionManifest {
    <#
    .SYNOPSIS
        Reads and validates one action folder. Never throws: problems are returned.
    .OUTPUTS
        PSCustomObject with Id, Folder, Valid, Problems, Warnings and Manifest (normalized).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path
    )

    $folderName = Split-Path -Leaf $Path
    # The kind as written, also for an invalid manifest: Get-JorAction lists its problems with its own kind.
    $rawKind = 'action'
    $problems = [System.Collections.Generic.List[string]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()
    $result = {
        param($Manifest)
        [pscustomobject]@{
            PSTypeName = 'JorShell.ActionLoad'
            Id         = $folderName
            Kind       = $rawKind
            Folder     = $Path
            Valid      = $problems.Count -eq 0
            Problems   = $problems.ToArray()
            Warnings   = $warnings.ToArray()
            Manifest   = if ($problems.Count -eq 0) { $Manifest } else { $null }
        }
    }

    $manifestFile = Join-Path $Path 'action.json'
    $scriptFile = Join-Path $Path 'action.ps1'
    if (-not (Test-Path -LiteralPath $manifestFile -PathType Leaf)) {
        $problems.Add('action.json ontbreekt.')
        return & $result $null
    }
    try {
        $raw = Get-Content -LiteralPath $manifestFile -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -Depth 20
    }
    catch {
        $problems.Add("action.json bevat geen geldige JSON: $($_.Exception.Message)")
        return & $result $null
    }
    if ($raw -isnot [System.Collections.IDictionary]) {
        $problems.Add('action.json moet een JSON-object zijn.')
        return & $result $null
    }

    if ($raw['kind'] -is [string] -and $raw['kind'] -cin $script:JorActionKinds) { $rawKind = $raw['kind'] }
    foreach ($key in $raw.Keys) {
        if ($key -notin $script:JorActionKeys -and -not ([string]$key).StartsWith('_') -and $key -ne '$schema') {
            $problems.Add("Onbekend veld '$key'. Toegestaan: $($script:JorActionKeys -join ', ').")
        }
    }

    $id = $raw['id']
    if ($id -isnot [string] -or $id -notmatch '^[a-z0-9]+(\.[a-z0-9-]+){1,4}$') {
        $problems.Add("'id' moet zoiets zijn als 'entra.users.list': kleine letters, cijfers en punten.")
    }
    elseif ($id -cne $folderName) {
        $problems.Add("'id' ($id) moet gelijk zijn aan de mapnaam ($folderName).")
    }
    foreach ($text in 'name', 'description', 'category') {
        $value = $raw[$text]
        if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) {
            $problems.Add("'$text' is verplicht.")
        }
        elseif ($value.Length -gt 300) {
            $problems.Add("'$text' is te lang (max. 300 tekens).")
        }
    }
    if ($raw['product'] -isnot [string] -or $raw['product'] -cnotin $script:JorActionProducts) {
        $problems.Add("'product' moet een van deze zijn: $($script:JorActionProducts -join ', ').")
    }
    $risk = $raw['risk']
    if ($risk -isnot [string] -or $risk -cnotin 'read', 'change', 'destructive') {
        $problems.Add("'risk' moet read, change of destructive zijn.")
        $risk = 'read'
    }
    $supportsWhatIf = $false
    if ($raw.Contains('supportsWhatIf')) {
        if ($raw['supportsWhatIf'] -isnot [bool]) {
            $problems.Add("'supportsWhatIf' moet true of false zijn.")
        }
        else {
            $supportsWhatIf = $raw['supportsWhatIf']
        }
    }
    if ($risk -ne 'read' -and -not $supportsWhatIf) {
        $problems.Add("Een wijzigende actie ($risk) moet 'supportsWhatIf': true hebben.")
    }

    $services = @()
    if ($raw.Contains('services')) {
        $services = @($raw['services'])
        foreach ($service in $services) {
            if ($service -isnot [string] -or $service -cnotin $script:JorActionServices) {
                $problems.Add("'services' mag alleen bevatten: $($script:JorActionServices -join ', ').")
                break
            }
        }
        $services = @($services | Select-Object -Unique)
    }

    # Services a read action uses when they are available: a failing connection is a warning,
    # not an error (for example Exchange Online in the assessment).
    $optionalServices = @()
    if ($raw.Contains('optionalServices')) {
        $optionalServices = @($raw['optionalServices'])
        foreach ($service in $optionalServices) {
            if ($service -isnot [string] -or $service -cnotin 'Exchange') {
                $problems.Add("'optionalServices' mag alleen bevatten: Exchange.")
                break
            }
            if ($service -in $services) {
                $problems.Add("'$service' staat al in 'services'; zet het in 'services' of in 'optionalServices'.")
                break
            }
        }
        if ($risk -ne 'read' -and $optionalServices.Count -gt 0) {
            $problems.Add("'optionalServices' kan alleen bij een leesactie (risk read).")
        }
        if ($optionalServices.Count -gt 0 -and $services.Count -eq 0) {
            $problems.Add("'optionalServices' vraagt ook een verplichte service in 'services'.")
        }
        $optionalServices = @($optionalServices | Select-Object -Unique)
    }

    $graphScopes = @()
    if ($raw.Contains('graphScopes')) {
        $graphScopes = @($raw['graphScopes'])
        if (@($graphScopes | Where-Object { $_ -isnot [string] -or $_ -notmatch '^[A-Za-z][\w.-]{2,99}$' }).Count -gt 0) {
            $problems.Add("'graphScopes' moet een lijst met namen van Graph-rechten zijn.")
        }
        else {
            # Read actions run as Reader, executions of actions that change as Operator.
            $role = if ($risk -eq 'read') { 'Reader' } else { 'Operator' }
            $allowed = @((Get-JorAppPermission -Role $role).Graph)
            foreach ($scope in $graphScopes) {
                if ($allowed -notcontains $scope) {
                    $warnings.Add("Graph-recht '$scope' staat niet in de $role-lijst van config/app-permissions.json.")
                }
            }
        }
    }

    $parameters = [System.Collections.Generic.List[object]]::new()
    if ($raw.Contains('parameters')) {
        $list = $raw['parameters']
        if ($list -is [string] -or ($null -ne $list -and $list -isnot [System.Collections.IEnumerable])) {
            $problems.Add("'parameters' moet een lijst zijn.")
        }
        else {
            $index = 0
            $names = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($item in @($list)) {
                $converted = ConvertTo-JorActionParameterDefinition -InputObject $item -Index $index
                foreach ($problem in $converted.Problems) { $problems.Add($problem) }
                if ($converted.Definition -and $converted.Definition.name) {
                    if (-not $names.Add($converted.Definition.name)) {
                        $problems.Add("Parameter '$($converted.Definition.name)' staat er dubbel in.")
                    }
                    $parameters.Add($converted.Definition)
                }
                $index++
            }
        }
    }

    $output = [ordered]@{ type = 'table'; defaultColumns = @() }
    if ($raw.Contains('output')) {
        $rawOutput = $raw['output']
        if ($rawOutput -isnot [System.Collections.IDictionary]) {
            $problems.Add("'output' moet een object zijn.")
        }
        else {
            if ($rawOutput.Contains('type')) {
                if ($rawOutput['type'] -cnotin 'table', 'checks') {
                    $problems.Add("'output.type' moet 'table' of 'checks' zijn.")
                }
                else {
                    $output.type = $rawOutput['type']
                }
            }
            if ($rawOutput.Contains('defaultColumns')) {
                $columns = @($rawOutput['defaultColumns'])
                if (@($columns | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
                    $problems.Add("'output.defaultColumns' moet een lijst met kolomnamen zijn.")
                }
                else {
                    $output.defaultColumns = $columns
                }
            }
        }
    }

    $assessment = $false
    if ($raw.Contains('assessment')) {
        if ($raw['assessment'] -isnot [bool]) {
            $problems.Add("'assessment' moet true of false zijn.")
        }
        else {
            $assessment = $raw['assessment']
        }
    }
    # hybrid: on a tenant with isHybrid the action also connects on-premises AD (required).
    $hybrid = $false
    if ($raw.Contains('hybrid')) {
        if ($raw['hybrid'] -isnot [bool]) {
            $problems.Add("'hybrid' moet true of false zijn.")
        }
        elseif ($raw['hybrid'] -and $services -notcontains 'Graph') {
            $problems.Add("'hybrid' vraagt Graph in 'services'.")
        }
        else {
            $hybrid = $raw['hybrid']
        }
    }
    $timeoutMinutes = 30
    if ($raw.Contains('timeoutMinutes')) {
        if (-not (Test-JorIntegerValue -Value $raw['timeoutMinutes']) -or [int]$raw['timeoutMinutes'] -lt 1 -or [int]$raw['timeoutMinutes'] -gt 60) {
            $problems.Add("'timeoutMinutes' moet een geheel getal van 1 tot en met 60 zijn.")
        }
        else {
            $timeoutMinutes = [int]$raw['timeoutMinutes']
        }
    }

    # Icon on the start screen: a lucide name such as "key"; the web app falls back to the product icon.
    $icon = $null
    if ($raw.Contains('icon')) {
        if ($raw['icon'] -isnot [string] -or $raw['icon'] -notmatch '^[a-z0-9-]{1,40}$') {
            $problems.Add("'icon' moet een icoonnaam zijn, bijvoorbeeld ""key"".")
        }
        else {
            $icon = $raw['icon']
        }
    }

    $references = $null
    if ($raw.Contains('references')) {
        $items = @($raw['references'])
        $valid = $raw['references'] -isnot [string] -and $items.Count -ge 1 -and $items.Count -le 20 -and @($items | Where-Object {
                -not ($_ -is [System.Collections.IDictionary] -and $_['title'] -is [string] -and $_['title'].Trim().Length -in 1..200 -and
                    $_['url'] -is [string] -and $_['url'] -cmatch '^https://[^\s]{4,500}$')
            }).Count -eq 0
        if (-not $valid) {
            $problems.Add("'references' moet een lijst van 1 tot 20 bronnen zijn met 'title' en een 'url' die begint met https://.")
        }
        else {
            $references = @($items | ForEach-Object { [ordered]@{ title = $_['title'].Trim(); url = $_['url'] } })
        }
    }

    $v2 = ConvertTo-JorManifestV2 -Raw $raw -Services $services -GraphScopes $graphScopes -Risk $risk -Problems $problems

    if (-not (Test-Path -LiteralPath $scriptFile -PathType Leaf)) {
        $problems.Add('action.ps1 ontbreekt.')
    }
    else {
        $contract = Test-JorActionScriptContract -Path $scriptFile -ParameterNames @($parameters | ForEach-Object { $_.name }) -Risk $risk
        foreach ($problem in $contract.Problems) { $problems.Add($problem) }
        if ($v2.kind -ne 'action') {
            foreach ($problem in @(Test-JorToolScriptSafety -Path $scriptFile)) { $problems.Add($problem) }
        }
        foreach ($warning in $contract.Warnings) { $warnings.Add($warning) }
    }

    $manifest = [ordered]@{
        id             = $id
        name           = $raw['name']
        description    = $raw['description']
        product        = $raw['product']
        category       = $raw['category']
        risk           = $risk
        supportsWhatIf = $supportsWhatIf
        services       = $services
        optionalServices = $optionalServices
        graphScopes    = $graphScopes
        parameters     = $parameters.ToArray()
        output         = $output
        assessment     = $assessment
        hybrid         = $hybrid
        timeoutMinutes = $timeoutMinutes
        icon           = $icon
        manifestVersion = $v2.manifestVersion
        target         = $v2.target
        kind           = $v2.kind
        network        = $v2.network
        elevation      = $v2.elevation
    }
    # Only when given: the manifests of 0.26 (and their golden files) stay as they were.
    if ($references) { $manifest['references'] = $references }
    & $result $manifest
}
