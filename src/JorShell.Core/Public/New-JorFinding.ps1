function New-JorFinding {
    <#
    .SYNOPSIS
        Creates one finding of the tenant assessment.
    .DESCRIPTION
        The findings model of JorShell: Id, Category, Title, Severity, Status, Detail,
        Recommendation, AffectedObjects, Reference, Tags, Effort, Impact and Evidence. Collectors normally use Invoke-JorCheck,
        which calls this. AffectedObjects become text; only the first maxAffectedObjects
        (config/assessment.json, default 500) are kept, affectedCount is always complete.
    .PARAMETER Id
        Unique id, for example ID-03: the category prefix and a number.
    .PARAMETER Severity
        Critical, High, Medium, Low or Info.
    .PARAMETER Status
        Pass, Fail, Warning, Partial, NotApplicable, NotLicensed, PermissionDenied, Skipped, Unsupported
        or Error (docs/adr/0009-statusmodel.md).
    .PARAMETER AffectedObjects
        The users, groups, apps, devices or domains the finding is about.
    .PARAMETER Reference
        Link to Microsoft documentation.
    .PARAMETER Evidence
        What was measured and what was expected: a hashtable with observed and expected (text).
    .EXAMPLE
        New-JorFinding -Id 'ID-03' -Category 'Identiteit' -Title 'Aantal Global Administrators' -Severity High -Status Fail -Detail '7 Global Administrators.'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory object only.')]
    [CmdletBinding()]
    [OutputType('JorShell.Finding')]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Z]{2,4}-\d{2,3}$')]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Category,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Title,

        [Parameter(Mandatory)]
        [ValidateSet('Critical', 'High', 'Medium', 'Low', 'Info')]
        [string]
        $Severity,

        [Parameter(Mandatory)]
        [ValidateSet('Pass', 'Fail', 'Warning', 'Partial', 'NotApplicable', 'NotLicensed', 'PermissionDenied', 'Skipped', 'Unsupported', 'Error')]
        [string]
        $Status,

        [string]
        $Detail,

        [string]
        $Recommendation,

        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]
        $AffectedObjects = @(),

        [string]
        $Reference,

        [ValidatePattern('^(CIS|SCuBA):[A-Za-z0-9.]+$')]
        [string[]]
        $Tags = @(),

        [AllowEmptyString()]
        [ValidateSet('', 'QuickWin', 'ShortTerm', 'Project')]
        [string]
        $Effort,

        [string]
        $Impact,

        [System.Collections.IDictionary]
        $Evidence
    )

    $limit = [int](Get-JorAssessmentSetting).maxAffectedObjects
    $objects = @($AffectedObjects | Where-Object { $null -ne $_ -and [string]$_ -ne '' } | ForEach-Object { [string]$_ })
    if ($Reference -and $Reference -notmatch '^https://') {
        throw "Reference moet een https-link zijn: '$Reference'."
    }
    [pscustomobject][ordered]@{
        PSTypeName      = 'JorShell.Finding'
        id              = $Id
        category        = $Category
        title           = $Title
        severity        = $Severity
        status          = $Status
        detail          = $Detail
        recommendation  = $Recommendation
        affectedObjects = [string[]]@($objects | Select-Object -First $limit)
        affectedCount   = $objects.Count
        reference       = if ($Reference) { $Reference } else { $null }
        tags            = [string[]]@($Tags)
        effort          = if ($Effort) { $Effort } else { $null }
        impact          = if ($Impact) { $Impact } else { $null }
        evidence        = if ($Evidence) { [ordered]@{ observed = [string]$Evidence['observed']; expected = [string]$Evidence['expected'] } } else { $null }
    }
}
