function Initialize-JorAssessmentReport {
    <#
    .SYNOPSIS
        Makes sure a report of a stored assessment exists in the current style and returns its path.
    .DESCRIPTION
        An assessment from before report version 2 gets a new rapport.html and rapport.xlsx (made
        from assessment.json) the first time a report is asked for. For pdf, rapport.pdf is made
        when it is missing; when that fails (no Edge), it throws a Dutch message, and HTML and
        Excel stay available.
    .PARAMETER Tenant
        Tenant id.
    .PARAMETER Id
        Assessment id.
    .PARAMETER Format
        html, xlsx, pdf or json.
    .EXAMPLE
        Initialize-JorAssessmentReport -Tenant contoso -Id 2026-12-19_101500 -Format pdf
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-zA-Z0-9-]{1,40}$')]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [ValidatePattern('^\d{4}-\d{2}-\d{2}_\d{6}(-\d{1,2})?$')]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [ValidateSet('html', 'xlsx', 'pdf', 'json')]
        [string]
        $Format
    )

    $folder = Join-Path (Get-JorAssessmentFolder -Tenant $Tenant.ToLowerInvariant()) $Id
    if (-not (Test-Path -LiteralPath (Join-Path $folder 'assessment.json'))) {
        throw "Assessment $Id bestaat niet."
    }
    if ($Format -eq 'json') { return (Join-Path $folder 'assessment.json') }
    $record = Update-JorAssessmentReport -Folder $folder
    $path = Join-Path $folder "rapport.$Format"
    if ($Format -eq 'pdf' -and -not (Test-Path -LiteralPath $path)) {
        ConvertTo-JorAssessmentPdf -Record $record -Path $path
    }
    $path
}
