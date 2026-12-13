<#
.SYNOPSIS
    Backs up the configuration of the tenant (Conditional Access, Intune, Entra ID) into
    data/<tenant>/backups/<yyyyMMdd-HHmmss>/, one JSON file per object, and compares it with
    the previous backup. Reads only.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [ValidateSet('all', 'ca', 'intune', 'entra')]
    [string]
    $Parts = 'all'
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')
. (Join-Path $PSScriptRoot '..' '_config' 'ConfigBackup.ps1')

$tenantId = [string]$JorContext.Tenant.id
$types = @($ConfigTypes | Where-Object { $Parts -eq 'all' -or $_.Part -eq $Parts })

# Role names for the role assignments and for the roles CA policies refer to.
$roleNames = @{}
try {
    foreach ($role in @(Invoke-JorGraph -JorContext $JorContext -Uri 'roleManagement/directory/roleDefinitions?$select=id,templateId,displayName' -All)) {
        $roleNames[[string]$role.id] = [string]$role.displayName
        $roleNames[[string]$role.templateId] = [string]$role.displayName
    }
}
catch {
    Write-JorLog -Level Warn -Message "Rollen niet gelezen, de back-up bevat geen rolnamen: $($_.Exception.Message)"
}

$items = [System.Collections.Generic.List[object]]::new()
$typeResults = [System.Collections.Generic.List[object]]::new()
foreach ($type in $types) {
    try {
        $data = @(Get-ConfigTypeItem -JorContext $JorContext -Type $type -RoleNames $roleNames)
    }
    catch {
        Write-JorLog -Level Warn -Message "$($type.Label) overgeslagen: $($_.Exception.Message)"
        $typeResults.Add([ordered]@{ type = $type.Key; label = $type.Label; count = 0; error = $_.Exception.Message })
        continue
    }
    $found = @(foreach ($entry in $data) {
            $id = [string]$entry['id']
            $name = if ($type.Single) { $type.Label } else { [string]$entry[$type.NameProperty] }
            [pscustomobject]@{ Type = $type; Id = $(if ($id) { $id } else { $type.Key }); Name = $(if ($name) { $name } else { $id }); Data = $entry }
        })
    # Sorted by id too, so objects with the same name keep their file names from backup to backup.
    foreach ($item in @($found | Sort-Object -Property Name, Id)) { $items.Add($item) }
    $typeResults.Add([ordered]@{ type = $type.Key; label = $type.Label; count = $data.Count; error = $null })
    Write-JorLog -Message "$($type.Label): $($data.Count) gelezen."
}

$names = @{}
try {
    $names = Resolve-ConfigName -JorContext $JorContext -Items $items.ToArray() -RoleNames $roleNames
}
catch {
    Write-JorLog -Level Warn -Message "Namen van groepen en gebruikers niet gelezen; de back-up bevat alleen hun id's: $($_.Exception.Message)"
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$root = Get-JorTenantDataPath -Tenant $tenantId -ChildPath 'backups' -Create
$folder = Join-Path $root $stamp
$null = New-Item -ItemType Directory -Path $folder -ErrorAction Stop
$utf8 = [System.Text.UTF8Encoding]::new($false)
$used = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$entries = @(foreach ($item in $items) {
        $file = Get-ConfigFileName -Type $item.Type.Key -Name $item.Name -Id $item.Id -Used $used
        $typeFolder = Join-Path $folder $item.Type.Key
        if (-not (Test-Path -LiteralPath $typeFolder)) { $null = New-Item -ItemType Directory -Path $typeFolder }
        $document = [ordered]@{
            schema = $ConfigBackupSchema
            type   = $item.Type.Key
            id     = $item.Id
            name   = $item.Name
            names  = Get-ConfigItemName -Item $item -Names $names
            object = $item.Data
        }
        [System.IO.File]::WriteAllText((Join-Path $folder $file), (ConvertTo-Json -InputObject $document -Depth 64), $utf8)
        [ordered]@{ type = $item.Type.Key; id = $item.Id; name = $item.Name; file = $file; hash = Get-ConfigHash -Data $item.Data }
    })

$backup = [ordered]@{
    schema     = $ConfigBackupSchema
    id         = $stamp
    tenant     = $tenantId
    tenantName = [string](Get-ActionProperty -InputObject $JorContext.Tenant -Name 'displayName')
    createdAt  = [datetime]::UtcNow.ToString('o')
    createdBy  = [string](Get-ActionProperty -InputObject $JorContext -Name 'Account')
    version    = [string](Get-JorConfig).Version
    parts      = $Parts
    types      = $typeResults.ToArray()
    items      = $entries
}
[System.IO.File]::WriteAllText((Join-Path $folder 'backup.json'), (ConvertTo-Json -InputObject $backup -Depth 8), $utf8)

# The previous backup of this tenant; only types that both backups read are compared.
$before = $null
$previous = Get-ChildItem -LiteralPath $root -Directory | Where-Object { $_.Name -match '^\d{8}-\d{6}$' -and $_.Name -lt $stamp } | Sort-Object -Property Name | Select-Object -Last 1
if ($previous) {
    try {
        $before = Get-Content -LiteralPath (Join-Path $previous.FullName 'backup.json') -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($before.schema -ne $ConfigBackupSchema) { $before = $null }
    }
    catch {
        Write-JorLog -Level Warn -Message "Vorige back-up $($previous.Name) niet gelezen: $($_.Exception.Message)"
    }
}
$compared = @()
$old = @{}
if ($before) {
    $readBefore = @($before.types | Where-Object { -not $_.error } | ForEach-Object { [string]$_.type })
    $compared = @($typeResults | Where-Object { -not $_['error'] -and $_['type'] -in $readBefore } | ForEach-Object { $_['type'] })
    foreach ($entry in @($before.items)) {
        if ($entry.type -in $compared) { $old["$($entry.type)|$($entry.id)"] = $entry }
    }
}

$labels = @{}
foreach ($type in $ConfigTypes) { $labels[$type.Key] = $type.Label }
$counts = @{ Nieuw = 0; Gewijzigd = 0; Verwijderd = 0 }
foreach ($entry in $entries) {
    $key = "$($entry['type'])|$($entry['id'])"
    $change = $null
    if ($entry['type'] -in $compared) {
        $change = if (-not $old.ContainsKey($key)) { 'Nieuw' } elseif ($old[$key].hash -ne $entry['hash']) { 'Gewijzigd' } else { 'Gelijk' }
        $old.Remove($key)
    }
    if ($change -and $counts.ContainsKey($change)) { $counts[$change]++ }
    [pscustomobject]@{ Type = $labels[$entry['type']]; Name = $entry['name']; Change = $change; File = $entry['file']; Backup = $stamp }
}
foreach ($entry in @($old.Values | Sort-Object -Property type, name)) {
    $counts.Verwijderd++
    [pscustomobject]@{ Type = $labels[[string]$entry.type]; Name = $entry.name; Change = 'Verwijderd'; File = $null; Backup = $stamp }
}
foreach ($result in @($typeResults | Where-Object { $_['error'] })) {
    [pscustomobject]@{ Type = $result['label']; Name = $null; Change = "Overgeslagen: $($result['error'])"; File = $null; Backup = $stamp }
}

$zip = "$folder.zip"
Compress-Archive -Path (Join-Path $folder '*') -DestinationPath $zip -CompressionLevel Optimal
Publish-JorRunFile -Path $zip -Name "backup-$tenantId-$stamp.zip"

Write-JorLog -Message "Back-up $stamp gemaakt: $($entries.Count) objecten in $folder."
if ($before) {
    Write-JorLog -Message ("Sinds de back-up van {0}: {1} nieuw, {2} gewijzigd, {3} verwijderd." -f $previous.Name, $counts.Nieuw, $counts.Gewijzigd, $counts.Verwijderd)
}
else {
    Write-JorLog -Message 'Geen eerdere back-up om mee te vergelijken.'
}
