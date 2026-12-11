# REST handlers of the workflows: job profiles (config/roletemplates.json), the values a run shows
# once (Write-JorSecret, such as a temporary password) and the files a run publishes
# (Publish-JorRunFile, such as the offboarding report).

# How long a value a run shows once stays available when nobody fetches it.
$script:JorSecretLifetimeMinutes = 60

# Pode adds the charset of text types itself.
$script:JorRunFileTypes = @{
    '.html' = 'text/html'
    '.json' = 'application/json'
    '.csv'  = 'text/csv'
    '.txt'  = 'text/plain'
    '.xlsx' = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
}

function Add-JorRunSecret {
    <#
    .SYNOPSIS
        Keeps a value a run shows once in server memory, until it is fetched or expires.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $RunId,

        [Parameter(Mandatory)]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        $Item
    )

    $store = Get-JorRunStore
    # Pass a value, not a script block: PowerShell would pick GetOrAdd(key, value) and store the block itself.
    $list = $store.Secrets.GetOrAdd($RunId, [System.Collections.Concurrent.ConcurrentQueue[object]]::new())
    $list.Enqueue([pscustomobject]@{
            Tenant    = $Tenant.ToLowerInvariant()
            Target    = [string](Get-JorApiBodyValue -Body $Item -Name 'target')
            Name      = [string](Get-JorApiBodyValue -Body $Item -Name 'name')
            Value     = [string](Get-JorApiBodyValue -Body $Item -Name 'value')
            CreatedAt = [datetime]::UtcNow
        })
}

function Get-JorRunSecretCount {
    <#
    .SYNOPSIS
        The number of values of a run that can still be fetched once (expired ones are removed).
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        [string]
        $RunId
    )

    $store = Get-JorRunStore
    $limit = [datetime]::UtcNow.AddMinutes(-$script:JorSecretLifetimeMinutes)
    foreach ($key in @($store.Secrets.Keys)) {
        $queue = $null
        if ($store.Secrets.TryGetValue($key, [ref]$queue) -and @($queue.ToArray() | Where-Object { $_.CreatedAt -gt $limit }).Count -eq 0) {
            $removed = $null
            $null = $store.Secrets.TryRemove($key, [ref]$removed)
        }
    }
    $list = $null
    if (-not $store.Secrets.TryGetValue($RunId, [ref]$list)) {
        return 0
    }
    @($list.ToArray() | Where-Object { $_.CreatedAt -gt $limit }).Count
}

function Invoke-JorRunSecretHandler {
    <#
    .SYNOPSIS
        POST /api/tenants/:id/runs/:runId/secrets: hands out the values of a run once, then forgets them.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $RunId
    )

    $store = Get-JorRunStore
    $list = $null
    $limit = [datetime]::UtcNow.AddMinutes(-$script:JorSecretLifetimeMinutes)
    if (-not $store.Secrets.TryGetValue($RunId, [ref]$list) -or @($list.ToArray() | Where-Object { $_.Tenant -eq $Id.ToLowerInvariant() }).Count -eq 0) {
        return New-JorApiResult -StatusCode 410 -Body @{ error = 'Deze gegevens zijn al getoond of verlopen. JorShell bewaart ze niet.' }
    }
    $removed = $null
    $null = $store.Secrets.TryRemove($RunId, [ref]$removed)
    $items = @($removed.ToArray() | Where-Object { $_.Tenant -eq $Id.ToLowerInvariant() -and $_.CreatedAt -gt $limit })
    if ($items.Count -eq 0) {
        return New-JorApiResult -StatusCode 410 -Body @{ error = 'Deze gegevens zijn verlopen. JorShell bewaart ze niet.' }
    }
    Write-JorAudit -Tenant $Id.ToLowerInvariant() -Action 'jorshell.run.secret' -Parameters @{ runId = $RunId } -Result Success `
        -Detail ('Eenmalig getoond: {0}' -f (($items | ForEach-Object { "$($_.Name) voor $($_.Target)" }) -join ', '))
    New-JorApiResult -Body ([ordered]@{ secrets = @($items | ForEach-Object { [ordered]@{ target = $_.Target; name = $_.Name; value = $_.Value } }) })
}

function Invoke-JorRunFileHandler {
    <#
    .SYNOPSIS
        GET /api/tenants/:id/runs/:runId/files/:name: a file the run published, as a download.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $RunId,

        [string]
        $FileName
    )

    if ($FileName -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,150}$' -or $FileName.Contains('..')) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Ongeldige bestandsnaam.' }
    }
    $record = Get-JorRun -Tenant $Id.ToLowerInvariant() -RunId $RunId
    if (-not $record) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = 'Deze run bestaat niet (meer).' }
    }
    $files = @(Get-JorApiBodyValue -Body $record -Name 'files')
    if (-not ($files | Where-Object { [string](Get-JorApiBodyValue -Body $_ -Name 'name') -ceq $FileName })) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = 'Dit bestand hoort niet bij de run.' }
    }
    $path = Join-Path (Get-JorTenantDataPath -Tenant $Id.ToLowerInvariant() -ChildPath "runs/$RunId/files") $FileName
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = 'Het bestand bestaat niet meer.' }
    }
    $extension = [System.IO.Path]::GetExtension($FileName).ToLowerInvariant()
    $contentType = if ($script:JorRunFileTypes.ContainsKey($extension)) { $script:JorRunFileTypes[$extension] } else { 'application/octet-stream' }
    Write-JorAudit -Tenant $Id.ToLowerInvariant() -Action 'jorshell.run.file' -Parameters @{ runId = $RunId; file = $FileName } -Result Success -Detail $FileName
    $result = New-JorApiResult
    $result | Add-Member -NotePropertyName 'File' -NotePropertyValue ([pscustomobject]@{
            FileName    = $FileName
            ContentType = $contentType
            Bytes       = [System.IO.File]::ReadAllBytes($path)
        })
    $result
}

function Invoke-JorRoleTemplateListHandler {
    <#
    .SYNOPSIS
        GET /api/tenants/:id/roletemplates: the job profiles of a tenant, for the onboarding form.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id
    )

    if (-not (Find-JorTenantProfile -Id $Id)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    try {
        $templates = Get-JorRoleTemplate -Tenant $Id.ToLowerInvariant()
    }
    catch {
        return New-JorApiResult -Body ([ordered]@{ profiles = @(); problems = @($_.Exception.Message) })
    }
    $profiles = @($templates.Profiles | ForEach-Object {
            [ordered]@{
                id                = $_.id
                name              = $_.name
                description       = $_.description
                department        = $_.department
                jobTitle          = $_.jobTitle
                groups            = @($_.groups)
                licenses          = @($_.licenses)
                adGroups          = @($_.adGroups)
                distributionLists = @($_.distributionLists)
                sharedMailboxes   = @($_.sharedMailboxes | ForEach-Object { [ordered]@{ mailbox = $_.mailbox; sendAs = [bool]$_.sendAs } })
                teams             = @($_.teams)
                checklist         = @($_.checklist)
            }
        })
    New-JorApiResult -Body ([ordered]@{ defaults = $templates.Defaults; profiles = $profiles; problems = @($templates.Problems) })
}

function Invoke-JorRoleTemplateSaveHandler {
    <#
    .SYNOPSIS
        PUT /api/tenants/:id/roletemplates: saves the defaults and job profiles of a tenant (Set-JorRoleTemplate).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        $Body
    )

    if (-not (Find-JorTenantProfile -Id $Id)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    if ($null -eq $Body) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Lege aanvraag: stuur defaults en profiles als JSON.' }
    }
    # Read the field itself: a function call would unroll a list of one profile.
    $profiles = $null
    if ($Body -is [System.Collections.IDictionary]) { $profiles = $Body['profiles'] }
    elseif ($Body.PSObject.Properties['profiles']) { $profiles = $Body.PSObject.Properties['profiles'].Value }
    if ($null -ne $profiles -and ($profiles -is [string] -or $profiles -isnot [System.Collections.IEnumerable])) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = "'profiles' moet een lijst zijn." }
    }
    try {
        $saved = Set-JorRoleTemplate -Tenant $Id.ToLowerInvariant() -Defaults (Get-JorApiBodyValue -Body $Body -Name 'defaults') -Profiles @($profiles) -Confirm:$false
    }
    catch {
        $problems = $_.Exception.Data['JorProblems']
        if ($problems) {
            return New-JorApiResult -StatusCode 400 -Body @{
                error    = 'De functieprofielen zijn niet opgeslagen. Los de problemen op en probeer het opnieuw.'
                problems = @($problems | ForEach-Object { [ordered]@{ field = ''; message = $_ } })
            }
        }
        return New-JorApiResult -StatusCode 409 -Body @{ error = $_.Exception.Message }
    }
    $list = Invoke-JorRoleTemplateListHandler -Id $Id
    $list.Body['saved'] = @($saved.Profiles).Count
    $list
}
