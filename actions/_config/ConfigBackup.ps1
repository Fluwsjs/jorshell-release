<#
.SYNOPSIS
    The configuration types of the configuration backup, and the helpers to read, store and
    compare them. Dot-sourced by the config.backup.* actions, after _shared/ActionHelpers.ps1.
.DESCRIPTION
    A backup keeps every object as Graph returns it (without @odata annotations other than
    @odata.type), plus the names of the ids it refers to, so an import into another tenant can
    find groups, locations and filters by name. The order of $ConfigTypes is the order an
    import needs: what is referred to comes first.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'ConfigBackupSchema', Justification = 'Used by the actions that dot-source this file.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'ConfigTypes', Justification = 'Used by the actions that dot-source this file.')]
param()

$ConfigBackupSchema = 1
$ConfigGuidPattern = '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$'
# Graph changes these without a change in the configuration itself: left out of the hash.
$ConfigVolatileFields = @('id', 'createdDateTime', 'lastModifiedDateTime', 'modifiedDateTime', 'version')

$ConfigTypes = foreach ($type in @(
        @{ Key = 'ca-namedlocations'; Part = 'ca'; Label = 'Named location'; Uri = 'identity/conditionalAccess/namedLocations' }
        @{ Key = 'ca-authstrengths'; Part = 'ca'; Label = 'Authentication strength'; Uri = 'policies/authenticationStrengthPolicies'; Where = { $_['policyType'] -eq 'custom' } }
        @{ Key = 'ca-policies'; Part = 'ca'; Label = 'CA-policy'; Uri = 'identity/conditionalAccess/policies' }
        @{ Key = 'intune-filters'; Part = 'intune'; Label = 'Toewijzingsfilter'; Uri = 'deviceManagement/assignmentFilters'; ApiVersion = 'beta' }
        @{ Key = 'intune-settingscatalog'; Part = 'intune'; Label = 'Settings catalog'; Uri = 'deviceManagement/configurationPolicies'; ApiVersion = 'beta'; NameProperty = 'name'; Assignments = $true; Settings = $true }
        @{ Key = 'intune-deviceconfigurations'; Part = 'intune'; Label = 'Apparaatconfiguratie'; Uri = 'deviceManagement/deviceConfigurations'; ApiVersion = 'beta'; Assignments = $true }
        @{ Key = 'intune-compliance'; Part = 'intune'; Label = 'Compliancebeleid'; Uri = 'deviceManagement/deviceCompliancePolicies?$expand=scheduledActionsForRule($expand=scheduledActionConfigurations)'; ApiVersion = 'beta'; Assignments = $true }
        @{ Key = 'intune-appassignments'; Part = 'intune'; Label = 'App-toewijzing'; Uri = 'deviceAppManagement/mobileApps?$select=id,displayName,publisher,isAssigned'; ApiVersion = 'beta'; Assignments = $true; Where = { $_['isAssigned'] -ne $false } }
        @{ Key = 'entra-authmethods'; Part = 'entra'; Label = 'Authentication methods policy'; Uri = 'policies/authenticationMethodsPolicy'; Single = $true }
        @{ Key = 'entra-authorization'; Part = 'entra'; Label = 'Gebruikersinstellingen (authorization policy)'; Uri = 'policies/authorizationPolicy'; Single = $true }
        @{ Key = 'entra-securitydefaults'; Part = 'entra'; Label = 'Security defaults'; Uri = 'policies/identitySecurityDefaultsEnforcementPolicy'; Single = $true }
        @{ Key = 'entra-roles'; Part = 'entra'; Label = 'Roltoewijzingen'; Uri = 'roleManagement/directory/roleAssignments?$expand=principal' }
    )) {
    $full = [ordered]@{ ApiVersion = 'v1.0'; NameProperty = 'displayName'; Single = $false; Assignments = $false; Settings = $false; Where = $null }
    foreach ($key in $type.Keys) { $full[$key] = $type[$key] }
    [pscustomobject]$full
}

function ConvertTo-ConfigData {
    <#
    .SYNOPSIS
        A Graph object as plain ordered dictionaries and arrays, without @odata annotations
        other than @odata.type.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        $InputObject
    )

    if ($null -eq $InputObject -or $InputObject -is [string] -or $InputObject -is [ValueType]) {
        return $InputObject
    }
    $result = [ordered]@{}
    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($key in @($InputObject.Keys)) {
            if ($key -eq '@odata.type' -or $key -notlike '*@odata.*') { $result[[string]$key] = ConvertTo-ConfigData -InputObject $InputObject[$key] }
        }
        return $result
    }
    if ($InputObject -is [System.Collections.IEnumerable]) {
        return , @(foreach ($value in $InputObject) { ConvertTo-ConfigData -InputObject $value })
    }
    foreach ($property in $InputObject.PSObject.Properties) {
        if ($property.Name -eq '@odata.type' -or $property.Name -notlike '*@odata.*') { $result[$property.Name] = ConvertTo-ConfigData -InputObject $property.Value }
    }
    $result
}

function ConvertTo-ConfigStable {
    <#
    .SYNOPSIS
        A copy of converted data without the fields Graph changes by itself (ids, dates, version).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        $Data
    )

    if ($Data -is [System.Collections.IDictionary]) {
        $result = [ordered]@{}
        foreach ($key in $Data.Keys) {
            if ($key -notin $ConfigVolatileFields) { $result[$key] = ConvertTo-ConfigStable -Data $Data[$key] }
        }
        return $result
    }
    if ($Data -is [array]) {
        return , @(foreach ($value in $Data) { ConvertTo-ConfigStable -Data $value })
    }
    $Data
}

function Get-ConfigHash {
    <#
    .SYNOPSIS
        SHA-256 of the stable part of an object: equal hashes mean an unchanged configuration.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $Data
    )

    $json = ConvertTo-Json -InputObject (ConvertTo-ConfigStable -Data $Data) -Depth 64 -Compress
    [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($json)))
}

function Get-ConfigGuid {
    <#
    .SYNOPSIS
        Adds every GUID among the values of converted data to Set.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        $Data,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.HashSet[string]]
        $Set
    )

    if ($Data -is [string]) {
        if ($Data -match $ConfigGuidPattern) { $null = $Set.Add($Data) }
    }
    elseif ($Data -is [System.Collections.IDictionary]) {
        foreach ($value in $Data.Values) { Get-ConfigGuid -Data $value -Set $Set }
    }
    elseif ($Data -is [array]) {
        foreach ($value in $Data) { Get-ConfigGuid -Data $value -Set $Set }
    }
}

function Get-ConfigTypeItem {
    <#
    .SYNOPSIS
        All objects of one configuration type as converted data, with their settings and
        assignments. Role assignments become one object per role with its members.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        $Type,

        [Parameter(Mandatory)]
        [hashtable]
        $RoleNames
    )

    if ($Type.Single) {
        return ConvertTo-ConfigData -InputObject (Invoke-JorGraph -JorContext $JorContext -Uri $Type.Uri -ApiVersion $Type.ApiVersion)
    }
    $items = @(Invoke-JorGraph -JorContext $JorContext -Uri $Type.Uri -ApiVersion $Type.ApiVersion -All | ForEach-Object { ConvertTo-ConfigData -InputObject $_ })
    if ($Type.Where) {
        $items = @($items | Where-Object -FilterScript $Type.Where)
    }

    if ($Type.Key -eq 'entra-roles') {
        foreach ($role in @($items | Group-Object -Property { [string]$_['roleDefinitionId'] })) {
            $members = foreach ($assignment in $role.Group) {
                $principal = $assignment['principal']
                [ordered]@{
                    principalId = [string]$assignment['principalId']
                    type        = if ($principal) { [string]$principal['@odata.type'] -replace '^#microsoft\.graph\.', '' } else { 'unknown' }
                    name        = if ($principal) { [string]($principal['userPrincipalName'] ?? $principal['displayName']) } else { [string]$assignment['principalId'] }
                    scope       = [string]$assignment['directoryScopeId']
                }
            }
            [ordered]@{
                id          = $role.Name
                displayName = $RoleNames[$role.Name] ?? $role.Name
                members     = @($members | Sort-Object -Property { $_['name'] }, { $_['scope'] })
            }
        }
        return
    }

    $base = ($Type.Uri -split '\?')[0]
    if ($Type.Settings) {
        foreach ($item in $items) {
            $item['settings'] = @(Invoke-JorGraph -JorContext $JorContext -Uri "$base/$($item['id'])/settings" -ApiVersion $Type.ApiVersion -All | ForEach-Object { ConvertTo-ConfigData -InputObject $_ })
        }
    }
    if ($Type.Assignments -and $items.Count -gt 0) {
        $requests = @(for ($i = 0; $i -lt $items.Count; $i++) { @{ id = [string]$i; url = "$base/$($items[$i]['id'])/assignments" } })
        foreach ($answer in @(Invoke-JorGraphBatch -JorContext $JorContext -Request $requests -ApiVersion $Type.ApiVersion)) {
            $item = $items[[int]$answer.Id]
            if ($answer.Status -ne 200) {
                Write-JorLog -Level Warn -Message "Toewijzingen van '$($item[$Type.NameProperty])' niet gelezen (HTTP $($answer.Status)); het object staat zonder toewijzingen in de back-up."
                continue
            }
            # shortcut: only the first page of assignments per object; follow @odata.nextLink if an object ever has more than a page
            $item['assignments'] = @(Get-ActionProperty -InputObject $answer.Body -Name 'value' | Where-Object { $_ } | ForEach-Object { ConvertTo-ConfigData -InputObject $_ })
        }
    }
    $items
}

function Resolve-ConfigName {
    <#
    .SYNOPSIS
        Kind and name of every id the objects refer to: objects of the backup itself, roles,
        users and groups (directoryObjects/getByIds) and the apps of CA policies.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Items,

        [Parameter(Mandatory)]
        [hashtable]
        $RoleNames
    )

    $names = @{}
    foreach ($item in $Items) {
        if (-not $item.Type.Single) { $names[$item.Id] = [ordered]@{ kind = $item.Type.Key; name = $item.Name } }
    }
    foreach ($id in $RoleNames.Keys) {
        $names[$id] = [ordered]@{ kind = 'role'; name = $RoleNames[$id] }
    }

    $wanted = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($item in $Items) { Get-ConfigGuid -Data $item.Data -Set $wanted }
    $open = @($wanted | Where-Object { -not $names.ContainsKey($_) })
    for ($i = 0; $i -lt $open.Count; $i += 1000) {
        $last = [Math]::Min($i + 999, $open.Count - 1)
        $body = @{ ids = @($open[$i..$last]); types = @('user', 'group') }
        foreach ($object in @(Invoke-JorGraph -JorContext $JorContext -Uri 'directoryObjects/getByIds' -Method POST -Body $body -ReadOnlyPost)) {
            if ([string](Get-ActionProperty -InputObject $object -Name '@odata.type') -eq '#microsoft.graph.user') {
                $names[[string]$object.id] = [ordered]@{ kind = 'user'; name = [string](Get-ActionProperty -InputObject $object -Name 'userPrincipalName') }
            }
            else {
                $names[[string]$object.id] = [ordered]@{ kind = 'group'; name = [string](Get-ActionProperty -InputObject $object -Name 'displayName') }
            }
        }
    }

    $appIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($item in $Items) {
        $applications = if ($item.Type.Key -eq 'ca-policies' -and $item.Data['conditions']) { $item.Data['conditions']['applications'] }
        if (-not $applications) { continue }
        foreach ($id in @($applications['includeApplications']) + @($applications['excludeApplications'])) {
            if ([string]$id -match $ConfigGuidPattern -and -not $names.ContainsKey([string]$id)) { $null = $appIds.Add([string]$id) }
        }
    }
    # shortcut: names of at most 100 CA apps, one call each; use a batch if tenants ever have more
    foreach ($appId in @($appIds | Select-Object -First 100)) {
        try {
            $app = Invoke-JorGraph -JorContext $JorContext -Uri "servicePrincipals(appId='$appId')?`$select=displayName"
            $names[$appId] = [ordered]@{ kind = 'app'; name = [string]$app.displayName }
        }
        catch {
            Write-JorLog -Level Warn -Message "Naam van app $appId niet gevonden: $($_.Exception.Message)"
        }
    }
    $names
}

function Get-ConfigItemName {
    <#
    .SYNOPSIS
        The names of the ids one object refers to (not its own id), sorted by id.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        $Item,

        [Parameter(Mandatory)]
        [hashtable]
        $Names
    )

    $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    Get-ConfigGuid -Data $Item.Data -Set $set
    $result = [ordered]@{}
    foreach ($id in @($set | Sort-Object)) {
        if ($id -ne $Item.Id -and $Names.ContainsKey($id)) { $result[$id] = $Names[$id] }
    }
    $result
}

function Get-ConfigFileName {
    <#
    .SYNOPSIS
        The file of an object in a backup: <type>/<name>.json, safe on Windows. A second object
        with the same name gets its id behind the name.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Type,

        [AllowEmptyString()]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.HashSet[string]]
        $Used
    )

    $base = ($Name -replace '[^\w .()-]+', '-').Trim(' .-')
    if ($base.Length -gt 80) { $base = $base.Substring(0, 80).TrimEnd(' .-') }
    if (-not $base) { $base = 'object' }
    if ($base -match '^(con|prn|aux|nul|com\d|lpt\d)$') { $base += '-' }
    $file = "$Type/$base.json"
    if (-not $Used.Add($file)) {
        $file = "$Type/$base-$($Id -replace '[^\w-]+', '-').json"
        $null = $Used.Add($file)
    }
    $file
}
