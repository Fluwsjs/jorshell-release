# REST handlers of the tenant assessment. An assessment is started as the action
# assessment.tenant.run (POST /api/tenants/:id/runs); these handlers read what it stored.

$script:JorAssessmentReportFormats = [ordered]@{
    html = @{ File = 'rapport.html'; ContentType = 'text/html; charset=utf-8'; Extension = 'html' }
    xlsx = @{ File = 'rapport.xlsx'; ContentType = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'; Extension = 'xlsx' }
    json = @{ File = 'assessment.json'; ContentType = 'application/json; charset=utf-8'; Extension = 'json' }
}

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
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Kies html, xlsx of json.' }
    }
    $folder = Get-JorAssessmentApiFolder -Id $Id -AssessmentId $AssessmentId
    if (-not $folder) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = 'Dit assessment bestaat niet.' }
    }
    $definition = $script:JorAssessmentReportFormats[$key]
    $path = Join-Path $folder $definition.File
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
