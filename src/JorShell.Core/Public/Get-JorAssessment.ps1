function Get-JorAssessment {
    <#
    .SYNOPSIS
        Lists the stored assessments of a tenant, or returns one in full.
    .DESCRIPTION
        Without -Id: a summary per assessment (score, counts, comparison), newest first.
        With -Id: the whole assessment (findings and comparison) plus the paths of its reports.
        Returns nothing when the assessment does not exist.
    .PARAMETER Tenant
        Id of the tenant profile.
    .PARAMETER Id
        Id of the assessment, for example 2026-12-10_143005.
    .PARAMETER First
        Only the newest assessments.
    .EXAMPLE
        Get-JorAssessment -Tenant contoso-test -First 5 | Format-Table id, @{ n = 'Score'; e = { $_.summary.score } }
    #>
    [CmdletBinding(DefaultParameterSetName = 'List')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9-]{1,40}$')]
        [string]
        $Tenant,

        [Parameter(Mandatory, ParameterSetName = 'One')]
        [ValidatePattern('^\d{4}-\d{2}-\d{2}_\d{6}(-\d{1,2})?$')]
        [string]
        $Id,

        [Parameter(ParameterSetName = 'List')]
        [ValidateRange(1, 10000)]
        [int]
        $First = 10000
    )

    $root = Get-JorAssessmentFolder -Tenant $Tenant
    if (-not (Test-Path -LiteralPath $root)) {
        return
    }

    if ($PSCmdlet.ParameterSetName -eq 'One') {
        $folder = Join-Path $root $Id
        $record = Read-JorAssessmentFile -Path (Join-Path $folder 'assessment.json')
        if (-not $record) {
            return
        }
        $files = [ordered]@{}
        foreach ($name in 'assessment.json', 'rapport.html', 'rapport.xlsx', 'rapport.pdf') {
            $path = Join-Path $folder $name
            if (Test-Path -LiteralPath $path) { $files[$name] = $path }
        }
        $record | Add-Member -NotePropertyName 'path' -NotePropertyValue $folder -Force
        $record | Add-Member -NotePropertyName 'files' -NotePropertyValue ([pscustomobject]$files) -Force
        return $record
    }

    $folders = @(Get-ChildItem -LiteralPath $root -Directory | Where-Object { $_.Name -match $script:JorAssessmentIdPattern } | Sort-Object -Property Name -Descending)
    $count = 0
    foreach ($folder in $folders) {
        if ($count -ge $First) { break }
        $summary = Read-JorAssessmentFile -Path (Join-Path $folder.FullName 'summary.json')
        if (-not $summary) { continue }
        $count++
        $summary
    }
}

function Copy-JorAssessmentReport {
    <#
    .SYNOPSIS
        Copies rapport.html, rapport.xlsx, rapport.pdf (when there is one) and assessment.json of an assessment to a folder,
        prefixed with the tenant and the assessment id.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Assessment,

        [Parameter(Mandatory)]
        [string]
        $Destination
    )

    $target = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Destination)
    $null = New-Item -ItemType Directory -Path $target -Force
    $prefix = '{0}-assessment-{1}' -f $Assessment.tenant.id, $Assessment.id
    foreach ($property in $Assessment.files.PSObject.Properties) {
        $extension = [System.IO.Path]::GetExtension($property.Name)
        Copy-Item -LiteralPath $property.Value -Destination (Join-Path $target "$prefix$extension") -Force
    }
    Write-JorLog -Message "Rapport gekopieerd naar $target."
}
