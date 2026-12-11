<#
.SYNOPSIS
    Runs the tenant assessment and lists its findings. The report (HTML, Excel, JSON) is stored
    in data/<tenant>/assessments/<date_time>/.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [ValidateSet('all', 'identity', 'conditional-access', 'apps', 'licenses', 'exchange', 'intune', 'sharepoint', 'other')]
    [string]
    $Category = 'all'
)

$request = @{ JorContext = $JorContext }
if ($Category -ne 'all') {
    $request.Category = $Category
}
$assessment = Invoke-JorAssessment @request

$severityLabels = @{ Critical = 'Kritiek'; High = 'Hoog'; Medium = 'Gemiddeld'; Low = 'Laag'; Info = 'Info' }
$statusLabels = @{ Fail = 'Niet in orde'; Warning = 'Aandachtspunt'; Pass = 'In orde'; NotApplicable = 'Niet van toepassing'; Error = 'Fout' }
foreach ($finding in @($assessment.findings)) {
    [pscustomobject]@{
        Id             = $finding.id
        Category       = $finding.category
        Severity       = $severityLabels[[string]$finding.severity]
        Status         = $statusLabels[[string]$finding.status]
        Title          = $finding.title
        Detail         = $finding.detail
        Affected       = [int]$finding.affectedCount
        Recommendation = if ($finding.status -in 'Fail', 'Warning') { $finding.recommendation } else { $null }
        Assessment     = $assessment.id
    }
}
