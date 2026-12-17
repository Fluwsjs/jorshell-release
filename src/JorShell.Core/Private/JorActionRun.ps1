# Running an action: parameter checks, the execution itself and turning its output into a table.

$script:JorMaxRows = 100000
$script:JorMaxCellLength = 32000
$script:JorIsoDatePattern = '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$'

function ConvertTo-JorActionParameterSet {
    <#
    .SYNOPSIS
        Checks the parameters of a run against the manifest and returns them typed, with defaults.
    .OUTPUTS
        PSCustomObject with Values (ordered dictionary) and Problems ({ field, message } list).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $Action,

        [AllowNull()]
        $InputObject
    )

    $given = [ordered]@{}
    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($key in $InputObject.Keys) { $given[[string]$key] = $InputObject[$key] }
    }
    elseif ($null -ne $InputObject) {
        foreach ($property in $InputObject.PSObject.Properties) { $given[$property.Name] = $property.Value }
    }

    $problems = [System.Collections.Generic.List[object]]::new()
    $values = [ordered]@{}
    $known = @($Action.parameters | ForEach-Object { $_.name })
    foreach ($key in $given.Keys) {
        if (-not ($known | Where-Object { $_ -eq $key })) {
            $problems.Add([ordered]@{ field = $key; message = 'Onbekende parameter.' })
        }
    }

    foreach ($parameter in @($Action.parameters)) {
        $name = $parameter.name
        $label = $parameter.label
        $present = $false
        $value = $null
        foreach ($key in $given.Keys) {
            if ($key -eq $name) {
                $present = $true
                $value = $given[$key]
            }
        }
        if (-not $present -or $null -eq $value -or ($value -is [string] -and $value -eq '' -and $parameter.type -ne 'bool')) {
            if ($parameter.Contains('default')) {
                $values[$name] = $parameter['default']
            }
            elseif ($parameter.required) {
                $problems.Add([ordered]@{ field = $name; message = "$label is verplicht." })
            }
            continue
        }

        switch ($parameter.type) {
            'int' {
                $number = 0
                if (Test-JorIntegerValue -Value $value) {
                    $number = [int]$value
                }
                elseif ($value -isnot [string] -or -not [int]::TryParse($value.Trim(), [System.Globalization.NumberStyles]::AllowLeadingSign, [cultureinfo]::InvariantCulture, [ref]$number)) {
                    $problems.Add([ordered]@{ field = $name; message = "$label moet een geheel getal zijn." })
                    continue
                }
                if ($parameter.Contains('min') -and $number -lt $parameter['min']) {
                    $problems.Add([ordered]@{ field = $name; message = "$label moet minimaal $($parameter['min']) zijn." })
                    continue
                }
                if ($parameter.Contains('max') -and $number -gt $parameter['max']) {
                    $problems.Add([ordered]@{ field = $name; message = "$label mag maximaal $($parameter['max']) zijn." })
                    continue
                }
                $values[$name] = $number
            }
            'bool' {
                if ($value -is [bool]) {
                    $values[$name] = $value
                }
                elseif ($value -is [string] -and $value.Trim() -in 'true', 'false') {
                    $values[$name] = $value.Trim() -eq 'true'
                }
                else {
                    $problems.Add([ordered]@{ field = $name; message = "$label moet waar of onwaar zijn." })
                }
            }
            'choice' {
                $match = @($parameter['choices'] | Where-Object { $_.value -eq [string]$value }) | Select-Object -First 1
                if (-not $match) {
                    $problems.Add([ordered]@{ field = $name; message = "Kies een geldige waarde voor $label." })
                }
                else {
                    $values[$name] = $match.value
                }
            }
            default {
                if ($value -isnot [string] -and -not ($value -is [int] -or $value -is [long] -or $value -is [double])) {
                    $problems.Add([ordered]@{ field = $name; message = "$label moet tekst zijn." })
                    continue
                }
                $text = [string]$value
                if ($parameter.type -notin 'multiline', 'user-list') {
                    $text = $text.Trim()
                }
                $limit = if ($parameter.type -in 'multiline', 'user-list') { 20000 } else { 512 }
                if ($text.Length -gt $limit) {
                    $problems.Add([ordered]@{ field = $name; message = "$label is te lang (max. $limit tekens)." })
                }
                elseif ($text.Contains([char]0)) {
                    $problems.Add([ordered]@{ field = $name; message = "$label bevat ongeldige tekens." })
                }
                elseif ($text -eq '' -and $parameter.required) {
                    $problems.Add([ordered]@{ field = $name; message = "$label is verplicht." })
                }
                elseif ($text -ne '' -and $parameter.type -eq 'date' -and -not (Test-JorDateValue -Value $text)) {
                    $problems.Add([ordered]@{ field = $name; message = "$label moet een datum zijn (jjjj-mm-dd)." })
                }
                elseif ($text -ne '' -and $parameter.type -eq 'role-template' -and $text -cnotmatch '^[a-z0-9][a-z0-9-]{0,49}$') {
                    $problems.Add([ordered]@{ field = $name; message = "Kies een geldig functieprofiel voor $label." })
                }
                elseif ($text -ne '' -and $parameter.type -eq 'package' -and $text -cnotmatch '^[a-z0-9][a-z0-9.-]{0,63}$') {
                    $problems.Add([ordered]@{ field = $name; message = "Kies een pakket uit de bibliotheek voor $label." })
                }
                elseif ($text -ne '' -and $parameter.type -eq 'installer' -and -not [IO.Path]::IsPathFullyQualified($text.Trim('"'))) {
                    $problems.Add([ordered]@{ field = $name; message = "Kies het bestand met Bladeren, of geef het volledige pad voor $label." })
                }
                elseif ($text -ne '' -and $parameter.type -in $script:JorTargetTypes) {
                    $target = ConvertTo-JorTargetValue -Type $parameter.type -Value $text
                    if ($target.Problem) {
                        $problems.Add([ordered]@{ field = $name; message = "$label $($target.Problem)" })
                    }
                    else {
                        $values[$name] = $target.Value
                    }
                }
                elseif ($text -ne '') {
                    $values[$name] = $text
                }
            }
        }
    }
    [pscustomobject]@{ Values = $values; Problems = $problems.ToArray() }
}

function ConvertTo-JorRunValue {
    <#
    .SYNOPSIS
        Turns one property value of an action's output into a JSON-safe table cell.
    .DESCRIPTION
        Dates become ISO 8601 (UTC), lists of simple values become 'a, b', objects become
        compact JSON. Long text is cut off.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        $Value
    )

    if ($null -eq $Value) {
        return $null
    }
    # Unwrap PSObject wrappers (pipeline output, Add-Member), but keep PSCustomObjects as they are.
    $unwrapped = $Value.psobject.BaseObject
    if ($unwrapped -isnot [System.Management.Automation.PSCustomObject]) {
        $Value = $unwrapped
    }
    if ($Value -is [string]) {
        if ($Value.Length -gt $script:JorMaxCellLength) {
            return $Value.Substring(0, $script:JorMaxCellLength) + '...'
        }
        return $Value
    }
    if ($Value -is [bool]) {
        return $Value
    }
    if ($Value -is [datetime]) {
        $date = if ($Value.Kind -eq [System.DateTimeKind]::Unspecified) { [datetime]::SpecifyKind($Value, [System.DateTimeKind]::Utc) } else { $Value.ToUniversalTime() }
        return $date.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
    }
    if ($Value -is [datetimeoffset]) {
        return $Value.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
    }
    if ($Value -is [double] -or $Value -is [single]) {
        if ([double]::IsNaN($Value) -or [double]::IsInfinity($Value)) {
            return [string]$Value
        }
        return [double]$Value
    }
    if ($Value -is [enum] -or $Value -is [guid] -or $Value -is [timespan] -or $Value -is [char]) {
        return $Value.ToString()
    }
    if ($Value.GetType().IsPrimitive -or $Value -is [decimal]) {
        return $Value
    }
    if ($Value -is [System.Collections.IDictionary] -or $Value -is [System.Management.Automation.PSCustomObject]) {
        $json = ConvertTo-Json -InputObject $Value -Depth 4 -Compress -WarningAction SilentlyContinue
        return ConvertTo-JorRunValue -Value $json
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $items = @($Value)
        $simple = @($items | Where-Object {
                $null -ne $_ -and ($_ -is [string] -or $_ -is [bool] -or $_ -is [datetime] -or $_ -is [guid] -or $_ -is [enum] -or $_.GetType().IsPrimitive -or $_ -is [decimal])
            }).Count -eq $items.Count
        if ($simple) {
            return ConvertTo-JorRunValue -Value ((@($items | ForEach-Object { [string](ConvertTo-JorRunValue -Value $_) })) -join ', ')
        }
        $json = ConvertTo-Json -InputObject $items -Depth 4 -Compress -WarningAction SilentlyContinue
        return ConvertTo-JorRunValue -Value $json
    }
    ConvertTo-JorRunValue -Value ([string]$Value)
}

function ConvertTo-JorRunTable {
    <#
    .SYNOPSIS
        Turns the objects an action returned into columns and rows of JSON-safe values.
    .DESCRIPTION
        Columns: the manifest's default columns first, then every other property in the order
        it first appears. Each row has a value (or null) for every column. Output beyond
        100,000 rows is cut off (truncated = true).
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]
        $InputObject = @(),

        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]
        $DefaultColumns = @()
    )

    $columns = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($column in @($DefaultColumns)) {
        if ($column -and $seen.Add($column)) { $columns.Add($column) }
    }

    $truncated = $false
    $cells = [System.Collections.Generic.List[object]]::new()
    foreach ($item in @($InputObject)) {
        if ($null -eq $item) { continue }
        if ($cells.Count -ge $script:JorMaxRows) {
            $truncated = $true
            break
        }
        $row = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase)
        $base = $item.psobject.BaseObject
        if ($base -is [System.Collections.IDictionary]) {
            foreach ($key in $base.Keys) { $row[[string]$key] = $base[$key] }
        }
        elseif ($base -is [string] -or $base -is [bool] -or $base -is [datetime] -or $base.GetType().IsPrimitive -or $base -is [decimal]) {
            $row['Value'] = $base
        }
        else {
            foreach ($property in $item.PSObject.Properties) {
                if (-not $property.IsGettable -or $property.MemberType -notin 'NoteProperty', 'Property', 'AliasProperty', 'ScriptProperty', 'CodeProperty') {
                    continue
                }
                try { $row[$property.Name] = $property.Value } catch { $row[$property.Name] = $null }
            }
        }
        foreach ($key in $row.Keys) {
            if ($seen.Add($key)) { $columns.Add($key) }
        }
        $cells.Add($row)
    }

    $rows = [System.Collections.Generic.List[object]]::new($cells.Count)
    foreach ($row in $cells) {
        $out = [ordered]@{}
        foreach ($column in $columns) {
            $value = $row[$column]
            # Common simple values inline: converting every cell through a function is slow for big tenants.
            $out[$column] = if ($null -eq $value -or $value -is [bool] -or $value -is [int] -or $value -is [long] -or
                ($value -is [string] -and $value.Length -le $script:JorMaxCellLength)) { $value } else { ConvertTo-JorRunValue -Value $value }
        }
        $rows.Add($out)
    }
    [ordered]@{ columns = $columns.ToArray(); rows = $rows.ToArray(); rowCount = $rows.Count; truncated = $truncated }
}

function ConvertTo-JorCheckTable {
    <#
    .SYNOPSIS
        The result of a tool or check with output.type 'checks': the check results, and the same
        as rows so the result table, exports and run history work unchanged.
    .DESCRIPTION
        Only JorShell.CheckResult objects (New-JorCheckResult) count; other output is skipped
        with a warning in the log.
    .OUTPUTS
        Ordered dictionary with columns, rows, rowCount, truncated and checks.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]
        $InputObject = @()
    )

    $checks = [System.Collections.Generic.List[object]]::new()
    $other = 0
    foreach ($item in @($InputObject)) {
        if ($null -eq $item) { continue }
        if ($item.PSObject.TypeNames -contains 'JorShell.CheckResult') {
            $checks.Add([ordered]@{
                    check = $item.check; target = $item.target; status = $item.status; summary = $item.summary
                    evidence = $item.evidence; durationMs = $item.durationMs
                })
        }
        else {
            $other++
        }
    }
    if ($other -gt 0) {
        Write-JorLog -Level Warn -Message "$other uitvoerregel(s) zijn geen diagnoseresultaat en zijn overgeslagen."
    }
    $rows = @($checks | ForEach-Object { [ordered]@{ Status = $_.status; Check = $_.check; Samenvatting = $_.summary; Doel = $_.target } })
    $table = ConvertTo-JorRunTable -InputObject $rows -DefaultColumns @('Status', 'Check', 'Samenvatting', 'Doel')
    $table['checks'] = $checks.ToArray()
    $table
}

function New-JorRunError {
    <#
    .SYNOPSIS
        Exception for a run that cannot start: Kind decides the HTTP status in the web app
        (Invalid 400, NotFound 404, Conflict 409). Problems are field-level messages.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an exception object only.')]
    [CmdletBinding()]
    [OutputType([System.Exception])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Invalid', 'NotFound', 'Conflict')]
        [string]
        $Kind,

        [Parameter(Mandatory)]
        [string]
        $Message,

        [object[]]
        $Problems = @(),

        # Machine-readable reason for the web app, for example 'change-access' or 'preview-required'.
        [string]
        $Code,

        # Graph permissions that are missing (code 'change-access').
        [string[]]
        $Scopes = @()
    )

    $exception = switch ($Kind) {
        'Invalid' { [System.ArgumentException]::new($Message) }
        'NotFound' { [System.Management.Automation.ItemNotFoundException]::new($Message) }
        'Conflict' { [System.InvalidOperationException]::new($Message) }
    }
    $exception.Data['jorKind'] = $Kind
    $exception.Data['problems'] = $Problems
    $exception.Data['code'] = if ($Code) { $Code } else { $null }
    $exception.Data['scopes'] = $Scopes
    $exception
}

function Resolve-JorActionRequest {
    <#
    .SYNOPSIS
        Looks up the tenant and the action, checks whether the action may run for this tenant and
        checks the parameters. Throws a New-JorRunError exception when the run cannot start.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [string]
        $Action,

        [AllowNull()]
        $Parameters
    )

    $local = $Tenant -ceq $script:JorLocalTenantId
    if ($local) {
        # Tools run on this computer, without a tenant; only with the Toolbox workspace switched on.
        if (-not (Test-JorFeature -Name toolbox)) {
            throw (New-JorRunError -Kind NotFound -Message 'De Toolbox staat uit (feature flag toolbox).')
        }
        $tenantProfile = Get-JorLocalProfile
    }
    else {
        try {
            $tenantProfile = Get-JorTenant -Id $Tenant -WarningAction SilentlyContinue
        }
        catch {
            throw (New-JorRunError -Kind NotFound -Message $_.Exception.Message)
        }
    }
    if ($Action -notmatch '^[a-z0-9]+(\.[a-z0-9-]+){1,4}$') {
        throw (New-JorRunError -Kind Invalid -Message "Ongeldig actie-id '$Action'.")
    }
    # A tenant runs actions, this computer runs tools: Get-JorAction finds only the right kind.
    $manifest = Get-JorAction -Id $Action -IncludeInvalid -Kind $(if ($local) { 'tool' } else { 'action' }) -WarningAction SilentlyContinue | Select-Object -First 1
    if (-not $manifest) {
        throw (New-JorRunError -Kind NotFound -Message "Actie '$Action' bestaat niet.")
    }
    if (-not $manifest.Valid) {
        throw (New-JorRunError -Kind Conflict -Message "Actie '$Action' is ongeldig: $($manifest.Problems -join ' ')")
    }
    if ($local -and @($manifest.target | Where-Object { $_ -in 'local', 'network' }).Count -eq 0) {
        throw (New-JorRunError -Kind Conflict -Message "'$($manifest.name)' werkt op een ander apparaat; dat komt in een latere versie.")
    }
    if ($manifest.product -eq 'AD' -and -not $tenantProfile.isHybrid) {
        throw (New-JorRunError -Kind Conflict -Message "$($tenantProfile.displayName) is geen hybride tenant: on-premises AD-acties zijn hier niet beschikbaar.")
    }
    $converted = ConvertTo-JorActionParameterSet -Action $manifest -InputObject $Parameters
    if ($converted.Problems.Count -gt 0) {
        throw (New-JorRunError -Kind Invalid -Message ('Controleer de parameters: {0}' -f (($converted.Problems | ForEach-Object { $_.message }) -join ' ')) -Problems $converted.Problems)
    }
    [pscustomobject]@{ TenantProfile = $tenantProfile; Action = $manifest; Values = $converted.Values }
}

function Invoke-JorActionCore {
    <#
    .SYNOPSIS
        Runs one action in the current process: connect, run action.ps1 with -JorContext, disconnect.
    .DESCRIPTION
        Used by Invoke-JorAction (console) and by the run process of the web app. Records and
        audit are written by the caller.

        Read actions and previews connect with the Reader role, so Invoke-JorGraph refuses every
        write. Only the execution of an action with risk change or destructive connects with
        the Operator role; its Graph writes must then go through Invoke-JorChange.
    .PARAMETER Preview
        Run an action that changes as a WhatIf preview: it plans its changes, changes nothing.
    .PARAMETER ApprovedChange
        The changes of the approved preview ({ target, operation }). The execution skips any
        other change. Without it (console without a preview) every change may run.
    .OUTPUTS
        Ordered dictionary with columns, rows, rowCount and truncated.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [string]
        $Action,

        [AllowNull()]
        $Parameters,

        [hashtable]
        $AccessToken,

        [string]
        $Account,

        [switch]
        $Preview,

        [AllowEmptyCollection()]
        [object[]]
        $ApprovedChange
    )

    $request = Resolve-JorActionRequest -Tenant $Tenant -Action $Action -Parameters $Parameters
    $tenantProfile = $request.TenantProfile
    $manifest = $request.Action
    $values = $request.Values
    $services = @($manifest.services)
    if ($manifest.PSObject.Properties['hybrid'] -and $manifest.hybrid -and $tenantProfile.isHybrid -and $services -notcontains 'AD') {
        # A hybrid tenant: the workflow works in on-premises AD too, so AD must be reachable.
        $services += 'AD'
    }
    $changes = $manifest.risk -ne 'read'
    $isPreview = $changes -and $Preview
    $role = if ($changes -and -not $isPreview) { 'Operator' } else { 'Reader' }
    # Manifest v2 fields read safely: a missing field means the behaviour of before (v1).
    $isTool = [string](Get-JorMemberValue -InputObject $manifest -Name 'kind') -eq 'tool'
    $checksOutput = [string](Get-JorMemberValue -InputObject $manifest.output -Name 'type') -eq 'checks'
    if ([string](Get-JorMemberValue -InputObject $manifest -Name 'elevation') -eq 'required' -and -not $isPreview -and -not (Test-JorElevated)) {
        throw "'$($manifest.name)' heeft adminrechten nodig. Voer het uit vanuit JorShell (Windows vraagt dan toestemming) of vanuit PowerShell als administrator."
    }

    Write-JorLog -Message ('{0} voor {1} ({2}).' -f $manifest.name, $tenantProfile.displayName, $tenantProfile.primaryDomain)
    if ($values.Count -gt 0) {
        $shown = ConvertTo-JorRedactedValue -InputObject $values
        Write-JorLog -Message ('Parameters: {0}' -f (($shown.Keys | ForEach-Object { "$_ = $($shown[$_])" }) -join ', '))
    }
    if ($isPreview) {
        Write-JorLog -Message 'WhatIf-preview: de actie leest alleen en plant haar wijzigingen. Er wordt niets gewijzigd.'
    }
    elseif ($changes) {
        Write-JorLog -Level Warn -Message ('Uitvoeren in {0}: deze actie wijzigt de tenant ({1}).' -f $tenantProfile.displayName, $(if ($manifest.risk -eq 'destructive') { 'destructief' } else { 'wijzigen' }))
    }

    $context = if ($services.Count -eq 0) {
        New-JorContextObject -TenantProfile $tenantProfile -Role $role -AuthMode None
    }
    else {
        # Optional services: always with the app, with an own account only when that sign-in includes them.
        $optional = @($manifest.optionalServices | Where-Object { $tenantProfile.authMode -ne 'delegated' -or -not $AccessToken -or $AccessToken.ContainsKey($_) })
        foreach ($skipped in @($manifest.optionalServices | Where-Object { $_ -notin $optional })) {
            Write-JorLog -Level Warn -Message "$skipped wordt overgeslagen: je aanmelding bij $($tenantProfile.displayName) omvat $skipped niet. Meld je opnieuw aan met 'Ook Exchange Online' om het mee te nemen."
        }
        Connect-JorTenant -Tenant $tenantProfile.id -Role $role -Service $services -OptionalService $optional -AccessToken $AccessToken -Account $Account
    }
    if ($isTool) {
        # The Toolbox helpers only in the process of a tool run (runner or console), never in the server threads.
        if (-not (Get-Module -Name JorShell.Toolbox)) {
            Import-Module (Join-Path $script:JorModuleRoot '..' 'JorShell.Toolbox' 'JorShell.Toolbox.psd1') -Global -Verbose:$false
        }
        # Where the tool may connect: its own destinations, or only the targets the user filled in.
        $targets = @($manifest.parameters | Where-Object { $_.type -in $script:JorTargetTypes -and $values.Contains($_.name) } | ForEach-Object { [string]$values[$_.name] })
        $context | Add-Member -NotePropertyName Kind -NotePropertyValue 'tool'
        $context | Add-Member -NotePropertyName Destinations -NotePropertyValue $(if ($manifest.network) { $manifest.network.destinations } else { @() })
        $context | Add-Member -NotePropertyName Targets -NotePropertyValue $targets
    }
    if ($changes) {
        $context.WhatIf = [bool]$isPreview
        $context.ChangeGuard = $true
        if (-not $isPreview -and $PSBoundParameters.ContainsKey('ApprovedChange')) {
            $approved = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($item in @($ApprovedChange)) {
                $null = $approved.Add((ConvertTo-JorChangeKey -Target ([string](Get-JorMemberValue -InputObject $item -Name 'target')) -Operation ([string](Get-JorMemberValue -InputObject $item -Name 'operation'))))
            }
            $context.ApprovedChanges = $approved
            Write-JorLog -Message "Alleen de $($approved.Count) wijziging(en) uit de goedgekeurde preview worden uitgevoerd."
        }
    }

    $output = [System.Collections.Generic.List[object]]::new()
    try {
        # Run the action outside this module's session state: a script file started from module
        # code would become the $script: scope of every module function it calls. Actions only
        # see the public JorShell commands, like any other script.
        $sandbox = [psmoduleinfo]::new($true)
        if ($changes) {
            # The confirmation happened before the run (preview + confirm), so no prompts here.
            & $sandbox { param($Path, $Context, $Splat, $WhatIfMode) & $Path -JorContext $Context @Splat -WhatIf:$WhatIfMode -Confirm:$false -ErrorAction Stop } `
                $manifest.ScriptPath $context $values ([bool]$isPreview) | ForEach-Object { $output.Add($_) }
        }
        else {
            & $sandbox { param($Path, $Context, $Splat) & $Path -JorContext $Context @Splat -ErrorAction Stop } $manifest.ScriptPath $context $values |
                ForEach-Object { $output.Add($_) }
        }
    }
    catch {
        # Keep what the action already returned (the steps of a workflow up to the failing one).
        if ($output.Count -gt 0) {
            $_.Exception.Data['JorPartialResult'] = if ($checksOutput) { ConvertTo-JorCheckTable -InputObject $output.ToArray() } else {
                ConvertTo-JorRunTable -InputObject $output.ToArray() -DefaultColumns @($manifest.output.defaultColumns)
            }
        }
        throw
    }
    finally {
        if ($services.Count -gt 0) {
            Disconnect-JorTenant -JorContext $context
        }
    }

    if ($isPreview) {
        Write-JorLog -Message ('Preview: {0} wijziging(en) gepland. Er is niets gewijzigd.' -f $context.Changes.planned)
    }
    elseif ($changes) {
        Write-JorLog -Message ('{0} wijziging(en) uitgevoerd.' -f $context.Changes.done)
        if ($context.Changes.skipped -gt 0) {
            Write-JorLog -Level Warn -Message ('{0} wijziging(en) overgeslagen omdat ze niet in de preview stonden. Maak een nieuwe preview als je die ook wilt uitvoeren.' -f $context.Changes.skipped)
        }
    }

    $table = if ($checksOutput) { ConvertTo-JorCheckTable -InputObject $output.ToArray() } else {
        ConvertTo-JorRunTable -InputObject $output.ToArray() -DefaultColumns @($manifest.output.defaultColumns)
    }
    if ($table.truncated) {
        Write-JorLog -Level Warn -Message "Het resultaat is ingekort tot $($script:JorMaxRows) rijen."
    }
    $table
}
