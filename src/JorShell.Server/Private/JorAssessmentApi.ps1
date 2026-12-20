# REST handlers of the tenant assessment. An assessment is started as the action
# assessment.tenant.run (POST /api/tenants/:id/runs); these handlers read what it stored.

$script:JorAssessmentReportFormats = [ordered]@{
    pdf  = @{ File = 'rapport.pdf'; ContentType = 'application/pdf'; Extension = 'pdf' }
    html = @{ File = 'rapport.html'; ContentType = 'text/html; charset=utf-8'; Extension = 'html' }
    xlsx = @{ File = 'rapport.xlsx'; ContentType = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'; Extension = 'xlsx' }
    json = @{ File = 'assessment.json'; ContentType = 'application/json; charset=utf-8'; Extension = 'json' }
}
# The fields of PUT /api/tenants/:id/assessment-exceptions/:checkId.
$script:JorExceptionApiFields = @('severity', 'accepted', 'until', 'reason')

function Invoke-JorAssessmentListHandler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id
    )

    if (-not (Find-JorTenantProfile -Id $Id)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    $items = @(Get-JorAssessment -Tenant $Id.ToLowerInvariant() -First 100)
    New-JorApiResult -Body ([ordered]@{ assessments = $items })
}

function Get-JorAssessmentApiFolder {
    <#
    .SYNOPSIS
        The folder of a stored assessment, or $null when the tenant or the assessment does not exist.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $AssessmentId
    )

    if (-not (Find-JorTenantProfile -Id $Id)) {
        return $null
    }
    $folder = Join-Path (Get-JorTenantDataPath -Tenant $Id.ToLowerInvariant() -ChildPath 'assessments') $AssessmentId
    if (-not (Test-Path -LiteralPath (Join-Path $folder 'assessment.json'))) {
        return $null
    }
    $folder
}

function Invoke-JorAssessmentGetHandler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $AssessmentId
    )

    $folder = Get-JorAssessmentApiFolder -Id $Id -AssessmentId $AssessmentId
    if (-not $folder) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = 'Dit assessment bestaat niet.' }
    }
    # The stored JSON as is: findings can be large and are already in the API shape.
    $result = New-JorApiResult
    $result | Add-Member -NotePropertyName 'RawJson' -NotePropertyValue ([System.IO.File]::ReadAllText((Join-Path $folder 'assessment.json'), [System.Text.Encoding]::UTF8))
    $result
}

function Invoke-JorAssessmentRemoveHandler {
    <#
    .SYNOPSIS
        DELETE of a stored assessment: 204, 404 when it does not exist, 409 for the newest complete one.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $AssessmentId
    )

    if (-not (Find-JorTenantProfile -Id $Id)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    try {
        Remove-JorAssessment -Tenant $Id -Id $AssessmentId -Confirm:$false
        New-JorApiResult -StatusCode 204
    }
    catch {
        $data = $_.Exception.Data
        if ($data['JorNotFound']) { return New-JorApiResult -StatusCode 404 -Body @{ error = $_.Exception.Message } }
        if ($data['JorConflict']) { return New-JorApiResult -StatusCode 409 -Body @{ error = $_.Exception.Message } }
        throw
    }
}

function Invoke-JorAssessmentReportHandler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $AssessmentId,

        [string]
        $Format
    )

    $key = ([string]$Format).ToLowerInvariant()
    if (-not $script:JorAssessmentReportFormats.Contains($key)) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Kies pdf, html, xlsx of json.' }
    }
    $folder = Get-JorAssessmentApiFolder -Id $Id -AssessmentId $AssessmentId
    if (-not $folder) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = 'Dit assessment bestaat niet.' }
    }
    $definition = $script:JorAssessmentReportFormats[$key]
    # Remakes an older report in the current style first (and the PDF when it is missing).
    try {
        $path = Initialize-JorAssessmentReport -Tenant $Id -Id $AssessmentId -Format $key
    }
    catch {
        Write-JorLog -Level Warn -Message $_.Exception.Message
        return New-JorApiResult -StatusCode 500 -Body @{ error = $_.Exception.Message }
    }
    if (-not (Test-Path -LiteralPath $path)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Dit assessment heeft geen $($definition.File)." }
    }
    $fileName = '{0}-assessment-{1}.{2}' -f $Id.ToLowerInvariant(), $AssessmentId, $definition.Extension
    Write-JorAudit -Tenant $Id.ToLowerInvariant() -Action 'jorshell.assessment.export' -Parameters @{ assessmentId = $AssessmentId; format = $key } -Result Success -Detail $fileName
    $result = New-JorApiResult
    $result | Add-Member -NotePropertyName 'File' -NotePropertyValue ([pscustomobject]@{
            FileName    = $fileName
            Bytes       = [System.IO.File]::ReadAllBytes($path)
            ContentType = $definition.ContentType
        })
    $result
}

function Invoke-JorAssessmentExceptionHandler {
    <#
    .SYNOPSIS
        GET, PUT and DELETE of the assessment exceptions of a tenant. Validation and audit are in
        Get/Set/Remove-JorAssessmentException; this handler checks the shape of the body.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('List', 'Save', 'Remove')]
        [string]
        $Operation,

        [Parameter(Mandatory)]
        [string]
        $Id,

        [string]
        $CheckId,

        $Body
    )

    if (-not (Find-JorTenantProfile -Id $Id)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    $tenant = $Id.ToLowerInvariant()
    try {
        switch ($Operation) {
            'List' {
                return New-JorApiResult -Body ([ordered]@{ exceptions = @(Get-JorAssessmentException -Tenant $tenant) })
            }
            'Remove' {
                Remove-JorAssessmentException -Tenant $tenant -CheckId $CheckId -Confirm:$false
                return New-JorApiResult -StatusCode 204
            }
        }
        # Save: the body is { severity?, accepted?, until?, reason }; anything else is refused.
        $problems = [System.Collections.Generic.List[object]]::new()
        $keys = @(if ($Body -is [System.Collections.IDictionary]) { $Body.Keys } elseif ($null -ne $Body) { $Body.PSObject.Properties.Name })
        foreach ($key in $keys) {
            if ([string]$key -cnotin $script:JorExceptionApiFields) { $problems.Add([ordered]@{ field = [string]$key; message = "Onbekend veld '$key'." }) }
        }
        $values = @{}
        foreach ($field in 'severity', 'until', 'reason') {
            $value = Get-JorApiBodyValue -Body $Body -Name $field
            if ($null -ne $value -and $value -isnot [string]) { $problems.Add([ordered]@{ field = $field; message = 'Moet tekst zijn.' }) }
            $values[$field] = [string]$value
        }
        $accepted = Get-JorApiBodyValue -Body $Body -Name 'accepted'
        if ($null -ne $accepted -and $accepted -isnot [bool]) { $problems.Add([ordered]@{ field = 'accepted'; message = 'Moet true of false zijn.' }) }
        if ($problems.Count -gt 0) {
            return New-JorApiResult -StatusCode 400 -Body ([ordered]@{ error = 'De uitzondering is niet opgeslagen.'; problems = $problems.ToArray() })
        }
        $item = Set-JorAssessmentException -Tenant $tenant -CheckId $CheckId -Severity $values['severity'] -Accepted:($accepted -eq $true) `
            -Until $values['until'] -Reason $values['reason'] -Confirm:$false
        New-JorApiResult -Body $item
    }
    catch {
        $data = $_.Exception.Data
        if ($data['JorProblems']) {
            return New-JorApiResult -StatusCode 400 -Body ([ordered]@{ error = 'De uitzondering is niet opgeslagen.'; problems = @($data['JorProblems']) })
        }
        if ($data['JorNotFound']) {
            return New-JorApiResult -StatusCode 404 -Body @{ error = $_.Exception.Message }
        }
        if ($data['JorCorrupt']) {
            return New-JorApiResult -StatusCode 500 -Body @{ error = $_.Exception.Message }
        }
        throw
    }
}
