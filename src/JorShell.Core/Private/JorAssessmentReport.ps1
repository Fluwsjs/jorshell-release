# Reports of the tenant assessment (spec 003, phase 3): one self-contained HTML report (light,
# interactive), a print version for the PDF, and an Excel workbook with seven sheets. Both start from
# Get-JorReportModel, so they always tell the same story.

$script:JorSeverityLabels = [ordered]@{ Critical = 'Kritiek'; High = 'Hoog'; Medium = 'Gemiddeld'; Low = 'Laag'; Info = 'Info' }
$script:JorStatusLabels = [ordered]@{
    Fail = 'Niet in orde'; Warning = 'Aandachtspunt'; Partial = 'Gedeeltelijk'; Pass = 'In orde'; NotApplicable = 'Niet van toepassing'
    NotLicensed = 'Geen licentie'; PermissionDenied = 'Geen recht'; Skipped = 'Overgeslagen'; Unsupported = 'Niet ondersteund'; Error = 'Fout'
}
# Fixed colours per severity and status (always with their label, never colour alone).
$script:JorSeverityColors = @{ Critical = '#B42318'; High = '#C2410C'; Medium = '#8A5A00'; Low = '#2563EB'; Info = '#64748B' }
$script:JorStatusColors = @{
    Fail = '#B42318'; Warning = '#8A5A00'; Partial = '#8A5A00'; Pass = '#15803D'; NotApplicable = '#64748B'
    NotLicensed = '#64748B'; PermissionDenied = '#64748B'; Skipped = '#64748B'; Unsupported = '#64748B'; Error = '#B42318'
}
$script:JorReportDefaultAccent = '#2563EB'
# Objects per check in the appendix of the report; the Excel has them all.
$script:JorReportObjectLimit = 25
$script:JorReportVersion = 2

function ConvertTo-JorHtmlText {
    <#
    .SYNOPSIS
        HTML-encodes text from the tenant (names, descriptions): nothing in a report is markup.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        $Value
    )

    [System.Net.WebUtility]::HtmlEncode([string]$Value)
}

function ConvertTo-JorCssString {
    <#
    .SYNOPSIS
        Text as a CSS string literal: only plain characters stay, the rest becomes a CSS escape, so
        a name can never close the string or the style element.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        $Value
    )

    $builder = [System.Text.StringBuilder]::new('"')
    foreach ($char in ([string]$Value).ToCharArray()) {
        if ($char -match "[A-Za-z0-9 .,:_()\-]") { $null = $builder.Append($char) }
        else { $null = $builder.Append(('\{0:X} ' -f [int]$char)) }
    }
    $null = $builder.Append('"')
    $builder.ToString()
}

function Get-JorScoreColor {
    <#
    .SYNOPSIS
        Colour of a score: green from 80, amber from 50, red below.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        $Score
    )

    if ($null -eq $Score) { '#64748B' }
    elseif ($Score -ge 80) { '#15803D' }
    elseif ($Score -ge 50) { '#8A5A00' }
    else { '#B42318' }
}

function Get-JorReportStyle {
    <#
    .SYNOPSIS
        Company name and accent colour of the report from config/jorshell.json (report), checked
        once per report: an invalid value gives a warning in the log and the default.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $report = (Get-JorConfig).Report
    $company = [string](Get-JorMemberValue -InputObject $report -Name 'companyName')
    $accent = [string](Get-JorMemberValue -InputObject $report -Name 'accentColor')
    if ($company.Length -gt 80) {
        Write-JorLog -Level Warn -Message 'report.companyName in jorshell.json is langer dan 80 tekens en wordt niet gebruikt.'
        $company = ''
    }
    if ($accent -and $accent -notmatch '^#[0-9A-Fa-f]{6}$') {
        Write-JorLog -Level Warn -Message "report.accentColor '$accent' in jorshell.json is geen kleur als #2563EB; de standaardkleur wordt gebruikt."
        $accent = ''
    }
    [pscustomobject]@{
        CompanyName = $company.Trim()
        Accent      = if ($accent) { $accent } else { $script:JorReportDefaultAccent }
    }
}

function Get-JorReportContext {
    <#
    .SYNOPSIS
        What a report needs besides the assessment itself: the trend (from the record, or from the
        summary.json of earlier complete assessments for an older record) and whether the previous
        assessment ran with an older JorShell (then it contains new checks).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $Record
    )

    $tenant = [string](Get-JorMemberValue -InputObject (Get-JorMemberValue -InputObject $Record -Name 'tenant') -Name 'id')
    $id = [string](Get-JorMemberValue -InputObject $Record -Name 'id')
    $started = [string](Get-JorMemberValue -InputObject $Record -Name 'startedAt')
    $earlier = @()
    if ($tenant) {
        try {
            $earlier = @(Get-JorAssessment -Tenant $tenant | Where-Object { $_.id -ne $id -and [string]$_.startedAt -lt $started })
        }
        catch {
            Write-JorLog -Level Warn -Message "Eerdere assessments niet leesbaar voor het rapport: $($_.Exception.Message)"
        }
    }
    $trend = @(Get-JorMemberValue -InputObject $Record -Name 'trend' | Where-Object { $null -ne $_ })
    if ($trend.Count -eq 0 -and -not (Get-JorMemberValue -InputObject $Record -Name 'partial')) {
        $score = Get-JorMemberValue -InputObject (Get-JorMemberValue -InputObject $Record -Name 'summary') -Name 'score'
        $trend = @(Get-JorAssessmentTrend -History $earlier -Id $id -StartedAt $started -Score $score -Partial $false)
    }
    $comparison = Get-JorMemberValue -InputObject $Record -Name 'comparison'
    $newChecks = $false
    if ($comparison) {
        $previous = $earlier | Where-Object { $_.id -eq (Get-JorMemberValue -InputObject $comparison -Name 'previousId') } | Select-Object -First 1
        $previousVersion = [version]'0.0'
        $currentVersion = [version]'0.0'
        $null = [version]::TryParse([string](Get-JorMemberValue -InputObject $previous -Name 'version'), [ref]$previousVersion)
        $null = [version]::TryParse([string](Get-JorMemberValue -InputObject $Record -Name 'version'), [ref]$currentVersion)
        $newChecks = $previousVersion -lt $currentVersion
    }
    [pscustomobject]@{ Trend = $trend; NewChecks = $newChecks }
}

function Get-JorReportModel {
    <#
    .SYNOPSIS
        The contents of the reports: open findings, the top 5, the action plan, accepted risks,
        checks that did not run, and the labels, with the same choices for HTML and Excel.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $Record,

        $Context
    )

    $m = { param($Object, $Name) Get-JorMemberValue -InputObject $Object -Name $Name }
    if (-not $Context) { $Context = Get-JorReportContext -Record $Record }
    $findings = @(& $m $Record 'findings' | Where-Object { $null -ne $_ })
    $accepted = { param($Finding) $exception = & $m $Finding 'exception'; [bool]($exception -and -not (& $m $exception 'expired')) }
    $rank = { param($Finding) [array]::IndexOf(@('Critical', 'High', 'Medium', 'Low', 'Info'), [string]$Finding.severity) * 2 + $(if ($Finding.status -eq 'Fail') { 0 } else { 1 }) }
    $open = @($findings | Where-Object { $_.status -in 'Fail', 'Warning', 'Partial' -and -not (& $accepted $_) } | Sort-Object -Property @{ Expression = { & $rank $_ } }, id)
    $groups = [ordered]@{ QuickWin = 'Snelle winst'; ShortTerm = 'Korte termijn'; Project = 'Project'; Other = 'Overig' }
    $plan = [ordered]@{}
    foreach ($key in $groups.Keys) {
        $items = @($open | Where-Object { $effort = [string](& $m $_ 'effort'); if ($key -eq 'Other') { -not $effort } else { $effort -eq $key } })
        if ($items.Count -gt 0) { $plan[$groups[$key]] = $items }
    }
    $summary = & $m $Record 'summary'
    $tenant = & $m $Record 'tenant'
    # Coverage reasons as one line, for example "2 geen licentie, 1 geen recht".
    $gapText = {
        param($Gaps)
        (@('NotLicensed', 'PermissionDenied', 'Skipped', 'Unsupported', 'Error') | Where-Object { [int](& $m $Gaps $_) -gt 0 } |
            ForEach-Object { '{0} {1}' -f [int](& $m $Gaps $_), $script:JorStatusLabels[$_].ToLowerInvariant() }) -join ', '
    }
    $features = & $m $Record 'features'
    $missing = @(@('EntraP1', 'EntraP2', 'Intune', 'DefenderO365') | Where-Object { $false -eq (& $m $features $_) } | ForEach-Object { Get-JorAssessmentFeatureLabel -Name $_ })
    $started = [datetime]::Parse([string](& $m $Record 'startedAt'), [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime()
    [pscustomobject]@{
        Client     = [string](& $m $tenant 'displayName')
        Domain     = [string](& $m $tenant 'primaryDomain')
        Date       = $started.ToString('d MMMM yyyy', [cultureinfo]::GetCultureInfo('nl-NL'))
        DateTime   = $started.ToString('d MMMM yyyy HH:mm', [cultureinfo]::GetCultureInfo('nl-NL'))
        Summary    = $summary
        Findings   = $findings
        Open       = $open
        Top        = @($open | Where-Object { $_.severity -ne 'Info' } | Select-Object -First 5)
        Plan       = $plan
        Accepted   = @($findings | Where-Object { & $m $_ 'exception' })
        Adjusted   = @($findings | Where-Object { & $m $_ 'defaultSeverity' })
        Frameworks = @(& $m $Record 'frameworks' | Where-Object { $null -ne $_ })
        Trend      = @($Context.Trend | Where-Object { $null -ne (& $m $_ 'score') })
        NewChecks  = [bool]$Context.NewChecks
        Partial    = [bool](& $m $Record 'partial')
        Categories = @(& $m $Record 'categories' | Where-Object { $null -ne $_ })
        Comparison = & $m $Record 'comparison'
        Coverage   = & $m $Record 'coverage'
        GapText    = $gapText
        Missing    = $missing
        Exchange   = & $m $Record 'exchange'
        Style      = Get-JorReportStyle
        IsAccepted = $accepted
    }
}

function ConvertTo-JorSvgGauge {
    <#
    .SYNOPSIS
        The total score as a half circle with the figure in the middle.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        $Score
    )

    $value = if ($null -ne $Score) { [Math]::Max(0, [Math]::Min(100, [double]$Score)) } else { 0 }
    $angle = [Math]::PI * (1 - $value / 100)
    $x = 100 + 80 * [Math]::Cos($angle)
    $y = 100 - 80 * [Math]::Sin($angle)
    $color = Get-JorScoreColor $Score
    $text = if ($null -ne $Score) { "$Score" } else { '-' }
    $culture = [cultureinfo]::InvariantCulture
    $arc = if ($value -gt 0) { '<path d="M20 100 A80 80 0 0 1 {0} {1}" fill="none" stroke="{2}" stroke-width="16" stroke-linecap="round"/>' -f $x.ToString('0.0', $culture), $y.ToString('0.0', $culture), $color } else { '' }
    '<svg class="gauge" viewBox="0 0 200 120" role="img" aria-label="Score {0} van 100"><path d="M20 100 A80 80 0 0 1 180 100" fill="none" stroke="#E5E7EB" stroke-width="16" stroke-linecap="round"/>{1}<text x="100" y="92" text-anchor="middle" font-size="40" font-weight="700" fill="#111827">{0}</text><text x="100" y="114" text-anchor="middle" font-size="12" fill="#6B7280">van 100</text></svg>' -f $text, $arc
}

function ConvertTo-JorSvgBarChart {
    <#
    .SYNOPSIS
        Horizontal bars (0-100) with their label and value, for categories or frameworks.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Items,

        [string]
        $Color
    )

    $culture = [cultureinfo]::InvariantCulture
    $height = 26 * [Math]::Max(1, $Items.Count)
    $builder = [System.Text.StringBuilder]::new(('<svg class="bars" viewBox="0 0 520 {0}" role="img" aria-label="{1}">' -f $height, (ConvertTo-JorHtmlText (@($Items | ForEach-Object { "$($_.Label): $($_.Text)" }) -join ', '))))
    $row = 0
    foreach ($item in $Items) {
        $y = $row * 26
        $width = if ($null -ne $item.Value) { 2.6 * [Math]::Max(0, [Math]::Min(100, [double]$item.Value)) } else { 0 }
        $fill = if ($Color) { $Color } else { Get-JorScoreColor $item.Value }
        $null = $builder.Append(('<text x="0" y="{0}" font-size="12" fill="#374151">{1}</text>' -f ($y + 16), (ConvertTo-JorHtmlText $item.Label)))
        $null = $builder.Append(('<rect x="190" y="{0}" width="260" height="10" rx="5" fill="#E5E7EB"/>' -f ($y + 7)))
        if ($width -gt 0) { $null = $builder.Append(('<rect x="190" y="{0}" width="{1}" height="10" rx="5" fill="{2}"/>' -f ($y + 7), $width.ToString('0.0', $culture), $fill)) }
        $null = $builder.Append(('<text x="460" y="{0}" font-size="12" fill="#111827">{1}</text>' -f ($y + 16), (ConvertTo-JorHtmlText $item.Text)))
        $row++
    }
    $null = $builder.Append('</svg>')
    $builder.ToString()
}

function ConvertTo-JorSvgTrend {
    <#
    .SYNOPSIS
        The score of the last assessments as a line with dots, old to new; empty below 2 points.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Points,

        [string]
        $Color
    )

    if ($Points.Count -lt 2) { return '' }
    $culture = [cultureinfo]::InvariantCulture
    $step = 240 / ($Points.Count - 1)
    $coordinates = for ($i = 0; $i -lt $Points.Count; $i++) {
        $x = 20 + $i * $step
        $y = 70 - 0.6 * [double]$Points[$i].score
        '{0},{1}' -f $x.ToString('0.0', $culture), $y.ToString('0.0', $culture)
    }
    $label = 'Scoreverloop: ' + (@($Points | ForEach-Object { "$($_.score)" }) -join ', ')
    $dots = ($coordinates | ForEach-Object { $xy = $_ -split ','; '<circle cx="{0}" cy="{1}" r="3" fill="{2}"/>' -f $xy[0], $xy[1], $Color }) -join ''
    '<svg class="trend" viewBox="0 0 280 80" role="img" aria-label="{0}"><line x1="20" y1="70" x2="260" y2="70" stroke="#E5E7EB"/><polyline points="{1}" fill="none" stroke="{2}" stroke-width="2"/>{3}</svg>' -f $label, ($coordinates -join ' '), $Color, $dots
}

function ConvertTo-JorAssessmentHtml {
    <#
    .SYNOPSIS
        The report as one self-contained HTML file: cover, management summary, action plan,
        findings per category, accepted risks, comparison and an appendix of affected objects.
    .PARAMETER Print
        The print version for the PDF: A4 with header and footer, everything expanded, no script.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $Record,

        [switch]
        $Print,

        $Context
    )

    $model = Get-JorReportModel -Record $Record -Context $Context
    $m = { param($Object, $Name) Get-JorMemberValue -InputObject $Object -Name $Name }
    $e = { param($Value) ConvertTo-JorHtmlText -Value $Value }
    $severity = { param($Value) '<span class="badge" style="border-color:{0};color:{0}">{1}</span>' -f $script:JorSeverityColors[[string]$Value], $script:JorSeverityLabels[[string]$Value] }
    $status = { param($Value) '<span class="status" style="color:{0}">&#9679; {1}</span>' -f $script:JorStatusColors[[string]$Value], $script:JorStatusLabels[[string]$Value] }
    $accent = $model.Style.Accent
    $summary = $model.Summary
    $html = [System.Text.StringBuilder]::new()
    $add = { param([string]$Text) $null = $html.Append($Text) }

    $csp = if ($Print) { "default-src 'none'; style-src 'unsafe-inline'; img-src data:" } else { "default-src 'none'; style-src 'unsafe-inline'; img-src data:; script-src 'unsafe-inline'" }
    $css = @"
:root { --accent: $accent; }
* { box-sizing: border-box; }
body { margin: 0; background: #F8FAFC; color: #111827; font: 14px/1.55 "Segoe UI", system-ui, sans-serif; }
main { max-width: 1000px; margin: 0 auto; padding: 32px 28px 64px; background: #FFFFFF; }
h1 { font-size: 28px; margin: 0 0 6px; } h2 { font-size: 20px; margin: 0 0 14px; padding-bottom: 6px; border-bottom: 2px solid var(--accent); }
h3 { font-size: 15px; margin: 18px 0 8px; } p { margin: 6px 0; }
.chapter { margin-top: 36px; }
.cover { min-height: 60vh; display: flex; flex-direction: column; justify-content: center; border-left: 8px solid var(--accent); padding-left: 28px; }
.cover .kicker { color: var(--accent); font-weight: 600; text-transform: uppercase; letter-spacing: .08em; font-size: 12px; }
.muted { color: #6B7280; } .small { font-size: 12px; } .note { background: #FEF3C7; border-radius: 6px; padding: 8px 12px; }
.row { display: flex; flex-wrap: wrap; gap: 24px; align-items: center; }
.gauge { width: 220px; } .trend { width: 280px; } .bars { width: 100%; max-width: 560px; }
.badge { display: inline-block; border: 1px solid; border-radius: 5px; padding: 0 6px; font-size: 12px; font-weight: 600; white-space: nowrap; }
.status { font-size: 12px; font-weight: 600; white-space: nowrap; }
table { width: 100%; border-collapse: collapse; margin: 6px 0 14px; } th, td { text-align: left; padding: 6px 8px; border-bottom: 1px solid #E5E7EB; vertical-align: top; }
th { font-size: 12px; color: #6B7280; font-weight: 600; }
.id { font-family: Consolas, monospace; font-size: 12px; color: #6B7280; white-space: nowrap; }
.risk { border: 1px solid #E5E7EB; background: #F9FAFB; border-radius: 6px; padding: 8px 12px; margin: 8px 0; }
.finding { border: 1px solid #E5E7EB; border-radius: 8px; margin: 8px 0; }
.finding > summary, .finding > .head { display: flex; gap: 10px; align-items: center; padding: 8px 12px; cursor: pointer; }
.finding .title { flex: 1; font-weight: 600; } .finding .body { padding: 0 12px 10px; }
.objects { font-family: Consolas, monospace; font-size: 12px; white-space: pre-wrap; background: #F3F4F6; border-radius: 6px; padding: 8px 10px; }
a { color: var(--accent); }
"@
    if ($Print) {
        $css += @"
@page { size: A4; margin: 18mm 16mm 20mm; @top-left { content: $(ConvertTo-JorCssString "$($model.Client) - $($model.Date)"); font: 9pt "Segoe UI", system-ui, sans-serif; color: #6B7280; } @bottom-right { content: "Pagina " counter(page) " van " counter(pages); font: 9pt "Segoe UI", system-ui, sans-serif; color: #6B7280; } }
@page :first { @top-left { content: none; } @bottom-right { content: none; } }
body { background: #FFFFFF; font-size: 10.5pt; } main { max-width: none; padding: 0; }
.chapter { break-before: page; margin-top: 0; } .finding, .risk, tr { break-inside: avoid; }
.cover { min-height: 230mm; }
"@
    }

    & $add "<!DOCTYPE html>`n<html lang=`"nl`"><head><meta charset=`"utf-8`"><meta http-equiv=`"Content-Security-Policy`" content=`"$csp`"><meta name=`"viewport`" content=`"width=device-width, initial-scale=1`">"
    & $add "<title>$(& $e "Assessment $($model.Client) - $($model.Date)")</title><style>$css</style></head><body><main>"

    # Cover.
    & $add '<section class="cover"><div class="kicker">Beveiligingsassessment Microsoft 365</div>'
    & $add "<h1>$(& $e $model.Client)</h1><p class=`"muted`">$(& $e $model.Domain)</p><p>$(& $e $model.DateTime)</p>"
    if ($model.Style.CompanyName) { & $add "<p>Opgesteld door $(& $e $model.Style.CompanyName)</p>" }
    if ($model.Partial) { & $add "<p class=`"note`">Gedeeltelijk assessment: alleen $(& $e ($model.Categories -join ', ')).</p>" }
    & $add '</section>'

    # Management summary.
    & $add '<section class="chapter"><h2>Managementsamenvatting</h2>'
    if ($model.Partial) { & $add "<p class=`"note`">Gedeeltelijk assessment: alleen $(& $e ($model.Categories -join ', ')).</p>" }
    & $add "<div class=`"row`">$(ConvertTo-JorSvgGauge -Score $summary.score)"
    if (-not $model.Partial -and $model.Trend.Count -ge 2) { & $add "<div><div class=`"muted small`">Laatste $($model.Trend.Count) assessments</div>$(ConvertTo-JorSvgTrend -Points $model.Trend -Color $accent)</div>" }
    $counts = $summary.counts
    $acceptedCount = [int](& $m $summary 'accepted')
    & $add "<div class=`"small`">$(& $status 'Fail') $([int]$counts.Fail - [int](& $m (& $m $summary 'acceptedByStatus') 'Fail'))<br>$(& $status 'Warning') $([int]$counts.Warning - [int](& $m (& $m $summary 'acceptedByStatus') 'Warning'))<br>$(& $status 'Pass') $([int]$counts.Pass)$(if ($acceptedCount -gt 0) { "<br>Geaccepteerd: $acceptedCount" })</div></div>"
    & $add '<h3>Score per categorie</h3>'
    $categoryBars = @(@($summary.categories) | ForEach-Object { [pscustomobject]@{ Label = $_.name; Value = $_.score; Text = $(if ($null -ne $_.score) { "$($_.score)%" } else { 'n.v.t.' }) } })
    & $add (ConvertTo-JorSvgBarChart -Items $categoryBars)
    if ($model.Frameworks.Count -gt 0) {
        & $add '<h3>Framework-dekking</h3>'
        $frameworkBars = @($model.Frameworks | ForEach-Object { [pscustomobject]@{ Label = $_.label; Value = $(if ($_.total) { 100 * $_.passed / $_.total } else { 0 }); Text = "$($_.passed) van $($_.total)" } })
        & $add (ConvertTo-JorSvgBarChart -Items $frameworkBars -Color $accent)
        & $add '<p class="muted small">Gecontroleerde punten in orde. Geen volledige audit: alleen de punten die JorShell controleert.</p>'
    }
    & $add '<h3>De vijf belangrijkste risico&#39;s</h3>'
    if ($model.Top.Count -eq 0) { & $add '<p class="muted">Geen openstaande risico&#39;s.</p>' }
    foreach ($finding in $model.Top) {
        $why = [string](& $m $finding 'impact')
        if (-not $why) { $why = [string]$finding.detail }
        & $add "<div class=`"risk`"><div>$(& $severity $finding.severity) <strong>$(& $e $finding.title)</strong></div><div class=`"small`"><strong>Waarom dit ertoe doet:</strong> $(& $e $why)</div></div>"
    }
    & $add '</section>'

    # Action plan.
    & $add '<section class="chapter"><h2>Actieplan</h2>'
    if ($model.Plan.Count -eq 0) { & $add '<p class="muted">Geen open bevindingen.</p>' }
    foreach ($group in $model.Plan.Keys) {
        & $add "<h3>$(& $e $group)</h3><table><tr><th>Id</th><th>Bevinding</th><th>Ernst</th><th>Status</th><th>Advies</th></tr>"
        foreach ($finding in $model.Plan[$group]) {
            & $add "<tr><td class=`"id`">$(& $e $finding.id)</td><td>$(& $e $finding.title)</td><td>$(& $severity $finding.severity)</td><td>$(& $status $finding.status)</td><td class=`"small`">$(& $e $finding.recommendation)</td></tr>"
        }
        & $add '</table>'
    }
    & $add '</section>'

    # Findings per category; checks that did not run at the bottom with their reason.
    & $add '<section class="chapter"><h2>Bevindingen</h2>'
    foreach ($category in @($summary.categories)) {
        $items = @($model.Findings | Where-Object { $_.category -eq $category.name })
        $checked = @($items | Where-Object { $_.status -in 'Fail', 'Warning', 'Partial', 'Pass' })
        $skipped = @($items | Where-Object { $_.status -notin 'Fail', 'Warning', 'Partial', 'Pass' })
        & $add "<h3>$(& $e $category.name)$(if ($null -ne $category.score) { " &middot; $($category.score)%" })</h3>"
        foreach ($finding in $checked) {
            $tag = if ($Print) { 'div' } else { 'details' }
            $head = if ($Print) { 'div class="head"' } else { 'summary' }
            $headEnd = if ($Print) { 'div' } else { 'summary' }
            $openAttr = if (-not $Print -and $finding.status -in 'Fail', 'Warning', 'Partial') { ' open' } else { '' }
            $was = if (& $m $finding 'defaultSeverity') { " <span class=`"muted small`">(was $($script:JorSeverityLabels[[string](& $m $finding 'defaultSeverity')].ToLowerInvariant()))</span>" } else { '' }
            & $add "<$tag class=`"finding`" id=`"$(& $e $finding.id)`"$openAttr><$head><span class=`"id`">$(& $e $finding.id)</span>$(& $severity $finding.severity)<span class=`"title`">$(& $e $finding.title)$was</span>$(& $status $finding.status)</$headEnd><div class=`"body`">"
            if ($finding.detail) { & $add "<p>$(& $e $finding.detail)</p>" }
            $evidence = & $m $finding 'evidence'
            if ($evidence) { & $add "<p class=`"small`"><strong>Gemeten:</strong> $(& $e (& $m $evidence 'observed'))<br><strong>Verwacht:</strong> $(& $e (& $m $evidence 'expected'))</p>" }
            if ($finding.status -in 'Fail', 'Warning', 'Partial') {
                $impact = & $m $finding 'impact'
                if ($impact) { & $add "<p class=`"small`"><strong>Waarom dit ertoe doet:</strong> $(& $e $impact)</p>" }
                if ($finding.recommendation) { & $add "<p class=`"small`"><strong>Advies:</strong> $(& $e $finding.recommendation)</p>" }
            }
            if ($finding.reference) { & $add "<p class=`"small`"><a href=`"$(& $e $finding.reference)`" rel=`"noreferrer`">Documentatie van Microsoft</a></p>" }
            & $add "</div></$tag>"
        }
        if ($skipped.Count -gt 0) {
            & $add '<p class="muted small"><strong>Niet gecontroleerd</strong> (telt niet mee):</p><table>'
            foreach ($finding in $skipped) { & $add "<tr><td class=`"id`">$(& $e $finding.id)</td><td class=`"small`">$(& $e $finding.title)</td><td class=`"small muted`">$(& $e $finding.detail)</td></tr>" }
            & $add '</table>'
        }
    }
    & $add '</section>'

    # Accepted risks and adjusted severities, as they were when the assessment ran.
    & $add "<section class=`"chapter`"><h2>Geaccepteerde risico&#39;s</h2>"
    if ($model.Accepted.Count -eq 0 -and $model.Adjusted.Count -eq 0) { & $add '<p class="muted">Geen uitzonderingen in dit assessment.</p>' }
    else {
        & $add '<table><tr><th>Id</th><th>Bevinding</th><th>Soort</th><th>Reden</th><th>Tot en met</th></tr>'
        foreach ($finding in $model.Accepted) {
            $exception = & $m $finding 'exception'
            $kind = if (& $m $exception 'expired') { '<strong style="color:#B42318">Verlopen</strong>' } else { 'Geaccepteerd' }
            & $add "<tr><td class=`"id`">$(& $e $finding.id)</td><td>$(& $e $finding.title)</td><td>$kind</td><td class=`"small`">$(& $e (& $m $exception 'reason'))</td><td>$(& $e (& $m $exception 'until'))</td></tr>"
        }
        foreach ($finding in $model.Adjusted) {
            & $add "<tr><td class=`"id`">$(& $e $finding.id)</td><td>$(& $e $finding.title)</td><td>Ernst aangepast: $($script:JorSeverityLabels[[string](& $m $finding 'defaultSeverity')]) &rarr; $($script:JorSeverityLabels[[string]$finding.severity])</td><td></td><td></td></tr>"
        }
        & $add '</table>'
    }
    & $add '</section>'

    # Comparison with the previous assessment.
    & $add '<section class="chapter"><h2>Vergelijking met het vorige assessment</h2>'
    $comparison = $model.Comparison
    if (-not $comparison) { & $add '<p class="muted">Geen vorig assessment.</p>' }
    else {
        if ($model.NewChecks) { & $add '<p class="note">Deze versie bevat nieuwe controles; nieuwe bevindingen kunnen daardoor komen.</p>' }
        $previousScore = & $m $comparison 'previousScore'
        & $add "<p>Vorige score: $(if ($null -ne $previousScore) { "$previousScore%" } else { '-' }); nu: $(if ($null -ne $summary.score) { "$($summary.score)%" } else { '-' }).</p>"
        foreach ($part in @(@('new', 'Nieuw'), @('resolved', 'Opgelost'), @('unchanged', 'Nog open'))) {
            $items = @(& $m $comparison $part[0] | Where-Object { $null -ne $_ })
            & $add "<h3>$($part[1]) ($($items.Count))</h3>"
            if ($items.Count -gt 0) {
                & $add '<table>'
                foreach ($item in $items) { & $add "<tr><td class=`"id`">$(& $e $item.id)</td><td>$(& $e $item.title)$(if (& $m $item 'accepted') { ' <span class="badge" style="border-color:#64748B;color:#64748B">Geaccepteerd</span>' })</td><td>$(& $severity $item.severity)</td></tr>" }
                & $add '</table>'
            }
        }
    }
    & $add '</section>'

    # Coverage: what could be judged, and why the rest could not.
    & $add '<section class="chapter"><h2>Dekking en beperkingen</h2>'
    $coverage = $model.Coverage
    if (-not $coverage) {
        & $add '<p class="muted">Dit assessment is gemaakt met een versie van JorShell die de dekking nog niet vastlegde. Zie bij de bevindingen welke controles niet zijn uitgevoerd.</p>'
    }
    else {
        & $add "<p>JorShell kon $([int]$coverage.assessed) van de $([int]$coverage.total) controles beoordelen ($(if ($null -ne $coverage.percent) { "$($coverage.percent)%" } else { '-' })). Niet beoordeelde controles tellen niet mee in de score.</p>"
        & $add '<table><tr><th>Categorie</th><th>Controles</th><th>Beoordeeld</th><th>Dekking</th><th>Niet beoordeeld</th></tr>'
        foreach ($category in @($coverage.categories | Where-Object { $null -ne $_ })) {
            $gaps = & $model.GapText $category.notAssessed
            & $add "<tr><td>$(& $e $category.name)</td><td>$([int]$category.total)</td><td>$([int]$category.assessed)</td><td>$(if ($null -ne $category.percent) { "$($category.percent)%" } else { '-' })</td><td class=`"small`">$(if ($gaps) { & $e $gaps } else { '<span class="muted">-</span>' })</td></tr>"
        }
        & $add '</table>'
    }
    & $add "<p class=`"small`"><strong>Ontbrekende licenties:</strong> $(if ($model.Missing.Count -gt 0) { & $e ($model.Missing -join ', ') } else { 'geen' })<br><strong>Exchange Online:</strong> $(if ($model.Exchange) { 'verbonden' } else { 'niet verbonden; de Exchange-controles zijn overgeslagen' })</p>"
    & $add '<p class="muted small">Geen licentie: de tenant heeft de licentie niet. Geen recht: het account of de Reader-app mist een recht of rol. Overgeslagen: de dienst was niet verbonden. Fout: een technische fout.</p>'
    & $add '</section>'

    # Appendix: affected objects, at most 25 per check.
    & $add '<section class="chapter"><h2>Bijlage: getroffen objecten</h2>'
    $withObjects = @($model.Findings | Where-Object { @($_.affectedObjects).Count -gt 0 -and $_.status -in 'Fail', 'Warning', 'Partial' })
    if ($withObjects.Count -eq 0) { & $add '<p class="muted">Geen getroffen objecten.</p>' }
    foreach ($finding in $withObjects) {
        $objects = @($finding.affectedObjects | Select-Object -First $script:JorReportObjectLimit)
        & $add "<h3><span class=`"id`">$(& $e $finding.id)</span> $(& $e $finding.title) ($([int]$finding.affectedCount))</h3><div class=`"objects`">$(& $e ($objects -join "`n"))</div>"
        if ([int]$finding.affectedCount -gt $objects.Count) { & $add "<p class=`"muted small`">Eerste $($objects.Count) van $([int]$finding.affectedCount); volledige lijst in de Excel.</p>" }
    }
    & $add "<p class=`"muted small`" style=`"margin-top:32px`">Gemaakt met JorShell $(& $e (& $m $Record 'version')). Alleen-lezen assessment; er is niets gewijzigd in de tenant. Assessment $(& $e (& $m $Record 'id')).</p>"
    & $add '</section></main></body></html>'
    $html.ToString()
}

function Find-JorEdge {
    <#
    .SYNOPSIS
        The path of msedge.exe (App Paths in the registry, then Program Files), or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $candidates = [System.Collections.Generic.List[string]]::new()
    try {
        $registered = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe' -ErrorAction Stop).'(default)'
        if ($registered) { $candidates.Add(([string]$registered).Trim('"')) }
    }
    catch {
        Write-Verbose "Edge niet in App Paths: $($_.Exception.Message)"
    }
    foreach ($root in @(${env:ProgramFiles(x86)}, $env:ProgramFiles)) {
        if ($root) { $candidates.Add((Join-Path $root 'Microsoft\Edge\Application\msedge.exe')) }
    }
    $candidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}

function Start-JorEdgeProcess {
    <#
    .SYNOPSIS
        Starts Edge headless with the given arguments; returns the process.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts a headless browser that only prints a local file.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path,

        [Parameter(Mandatory)]
        [string[]]
        $ArgumentList
    )

    Start-Process -FilePath $Path -ArgumentList $ArgumentList -PassThru -WindowStyle Hidden
}

function ConvertTo-JorAssessmentPdf {
    <#
    .SYNOPSIS
        Prints the print version of the report to a PDF with Microsoft Edge (headless), in a
        temporary folder with its own empty profile. Throws a clear Dutch error when it fails.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Record,

        [Parameter(Mandatory)]
        [string]
        $Path,

        $Context,

        [int]
        $TimeoutSeconds = 25
    )

    $edge = Find-JorEdge
    if (-not $edge) { throw 'PDF maken lukte niet: Microsoft Edge niet gevonden.' }
    # A space in the folder name on purpose: every path argument is quoted.
    $work = Join-Path ([System.IO.Path]::GetTempPath()) ("JorShell pdf $([guid]::NewGuid().ToString('N'))")
    $profileFolder = Join-Path $work 'profiel'
    $null = New-Item -ItemType Directory -Path $profileFolder -Force
    try {
        $htmlPath = Join-Path $work 'rapport.html'
        $pdfPath = Join-Path $work 'rapport.pdf'
        [System.IO.File]::WriteAllText($htmlPath, (ConvertTo-JorAssessmentHtml -Record $Record -Print -Context $Context), [System.Text.UTF8Encoding]::new($false))
        $arguments = @(
            '--headless', '--disable-gpu', '--no-first-run', '--disable-extensions', '--no-pdf-header-footer',
            "--user-data-dir=`"$profileFolder`"", "--print-to-pdf=`"$pdfPath`"", "`"$(([uri]$htmlPath).AbsoluteUri)`""
        )
        $deadline = [datetime]::UtcNow.AddSeconds($TimeoutSeconds)
        $process = Start-JorEdgeProcess -Path $edge -ArgumentList $arguments
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            try { $process.Kill($true) } catch { Write-JorLog -Level Warn -Message "Edge kon niet worden gestopt: $($_.Exception.Message)" }
            throw "PDF maken lukte niet binnen $TimeoutSeconds seconden."
        }
        # msedge.exe can hand the work to another Edge process and exit at once: wait until the
        # file is there and stops growing.
        $lastSize = -1L
        while ([datetime]::UtcNow -lt $deadline) {
            if (Test-Path -LiteralPath $pdfPath) {
                $size = (Get-Item -LiteralPath $pdfPath).Length
                if ($size -gt 0 -and $size -eq $lastSize) { break }
                $lastSize = $size
            }
            Start-Sleep -Milliseconds 250
        }
        if (-not (Test-Path -LiteralPath $pdfPath) -and [datetime]::UtcNow -ge $deadline) {
            throw "PDF maken lukte niet binnen $TimeoutSeconds seconden."
        }
        $ok = (Test-Path -LiteralPath $pdfPath) -and [System.Text.Encoding]::ASCII.GetString(([System.IO.File]::ReadAllBytes($pdfPath) | Select-Object -First 4)) -eq '%PDF'
        if (-not $ok) { throw 'PDF maken lukte niet: Edge gaf geen PDF.' }
        Write-JorFileAtomic -Path $Path -Bytes ([System.IO.File]::ReadAllBytes($pdfPath))
    }
    finally {
        try { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction Stop }
        catch { Write-JorLog -Level Warn -Message "Tijdelijke map van de PDF niet opgeruimd: $($_.Exception.Message)" }
    }
}

function Write-JorFileAtomic {
    <#
    .SYNOPSIS
        Writes text or bytes to a temporary file next to -Path and then replaces it, so a reader
        never sees half a file (the last writer wins).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes JorShell data files only.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path,

        [string]
        $Text,

        [byte[]]
        $Bytes
    )

    $temp = '{0}.{1}.tmp' -f $Path, [guid]::NewGuid().ToString('N')
    if ($PSBoundParameters.ContainsKey('Bytes')) { [System.IO.File]::WriteAllBytes($temp, $Bytes) }
    else { [System.IO.File]::WriteAllText($temp, $Text, [System.Text.UTF8Encoding]::new($false)) }
    [System.IO.File]::Move($temp, $Path, $true)
}

function ConvertTo-JorAssessmentExcel {
    <#
    .SYNOPSIS
        The report as an .xlsx with always the same seven sheets: Samenvatting (with charts),
        Actieplan, Bevindingen, Getroffen objecten, Vergelijking, Uitzonderingen and Dekking. Cells are
        filled one by one through EPPlus: text never becomes a formula.
    #>
    [CmdletBinding()]
    [OutputType([byte[]])]
    param(
        [Parameter(Mandatory)]
        $Record,

        $Context
    )

    Import-JorDependency -Name 'ImportExcel'
    $model = Get-JorReportModel -Record $Record -Context $Context
    $m = { param($Object, $Name) Get-JorMemberValue -InputObject $Object -Name $Name }
    $accent = [System.Drawing.ColorTranslator]::FromHtml($model.Style.Accent)
    $headerText = ('{0} - {1}' -f $model.Client, $model.Date) -replace '&', '&&'
    $package = [OfficeOpenXml.ExcelPackage]::new()

    $finish = {
        param($Sheet, [int]$Columns, [int]$Rows)
        $Sheet.PrinterSettings.PaperSize = [OfficeOpenXml.ePaperSize]::A4
        $Sheet.PrinterSettings.Orientation = [OfficeOpenXml.eOrientation]::Landscape
        $Sheet.PrinterSettings.FitToPage = $true
        $Sheet.PrinterSettings.FitToWidth = 1
        $Sheet.PrinterSettings.FitToHeight = 0
        $Sheet.HeaderFooter.OddHeader.CenteredText = $headerText
        $Sheet.HeaderFooter.OddFooter.RightAlignedText = 'Pagina &P van &N'
        if ($Columns -gt 0) {
            $range = $Sheet.Cells[1, 1, [Math]::Max(2, $Rows), $Columns]
            $range.AutoFitColumns(8, 60)
            for ($c = 1; $c -le $Columns; $c++) { if ($Sheet.Column($c).Width -gt 60) { $Sheet.Column($c).Width = 60 } }
            $range.Style.WrapText = $true
            $range.Style.VerticalAlignment = [OfficeOpenXml.Style.ExcelVerticalAlignment]::Top
        }
    }
    $headerStyle = {
        param($Range)
        $Range.Style.Font.Bold = $true
        $Range.Style.Font.Color.SetColor([System.Drawing.Color]::White)
        $Range.Style.Fill.PatternType = [OfficeOpenXml.Style.ExcelFillStyle]::Solid
        $Range.Style.Fill.BackgroundColor.SetColor($accent)
    }
    # A sheet with a header, rows as an Excel table with filters, or one line of text when empty.
    $table = {
        param([string]$Name, [string[]]$Header, [object[]]$Rows, [string]$Empty, [string[]]$Highlight)
        $sheet = $package.Workbook.Worksheets.Add($Name)
        for ($c = 0; $c -lt $Header.Count; $c++) { $col = $c + 1; $sheet.Cells[1, $col].Value = $Header[$c] }
        & $headerStyle $sheet.Cells[1, 1, 1, $Header.Count]
        $sheet.View.FreezePanes(2, 1)
        if ($Rows.Count -eq 0) {
            $sheet.Cells[2, 1].Value = $Empty
            & $finish $sheet $Header.Count 2
            return
        }
        $r = 1
        foreach ($row in $Rows) {
            $r++
            for ($c = 0; $c -lt $Header.Count; $c++) {
                $col = $c + 1
                $value = $row[$c]
                if ($value -is [string] -and $value.Length -gt 32000) { $value = $value.Substring(0, 32000) + ' …' }
                if ($null -ne $value -and '' -ne $value) { $sheet.Cells[$r, $col].Value = $value }
            }
        }
        $excelTable = $sheet.Tables.Add($sheet.Cells[1, 1, $r, $Header.Count], ($Name -replace '[^A-Za-z]', ''))
        $excelTable.TableStyle = [OfficeOpenXml.Table.TableStyles]::None
        $excelTable.ShowFilter = $true
        foreach ($column in $Highlight) {
            $index = [array]::IndexOf($Header, $column) + 1
            if ($index -lt 1) { continue }
            $range = $sheet.Cells[2, $index, $r, $index]
            $colors = if ($column -like '*rnst*') { @{ 'Kritiek' = $script:JorSeverityColors.Critical; 'Hoog' = $script:JorSeverityColors.High; 'Gemiddeld' = $script:JorSeverityColors.Medium } } else { @{ 'Niet in orde' = $script:JorStatusColors.Fail; 'Aandachtspunt' = $script:JorStatusColors.Warning; 'Gedeeltelijk' = $script:JorStatusColors.Partial; 'In orde' = $script:JorStatusColors.Pass } }
            foreach ($text in $colors.Keys) {
                $rule = $sheet.ConditionalFormatting.AddEqual($range)
                $rule.Formula = '"{0}"' -f $text
                $rule.Style.Font.Color.Color = [System.Drawing.ColorTranslator]::FromHtml($colors[$text])
                $rule.Style.Font.Bold = $true
            }
        }
        & $finish $sheet $Header.Count $r
    }
    $severityText = { param($Value) if ($Value) { $script:JorSeverityLabels[[string]$Value] } else { '' } }
    $statusText = { param($Value) if ($Value) { $script:JorStatusLabels[[string]$Value] } else { '' } }
    $tags = { param($Finding, [string]$Framework) (@(& $m $Finding 'tags') | Where-Object { ([string]$_).StartsWith("${Framework}:") } | ForEach-Object { ([string]$_).Substring($Framework.Length + 1) }) -join ', ' }

    try {
        # Samenvatting: figures, categories with a bar chart, frameworks, trend with a line chart.
        $summary = $model.Summary
        $sheet = $package.Workbook.Worksheets.Add('Samenvatting')
        $acceptedByStatus = & $m $summary 'acceptedByStatus'
        $lines = [System.Collections.Generic.List[object]]::new()
        $lines.Add(@('Klant', $model.Client))
        $lines.Add(@('Domein', $model.Domain))
        $lines.Add(@('Datum', $model.DateTime))
        if ($model.Style.CompanyName) { $lines.Add(@('Opgesteld door', $model.Style.CompanyName)) }
        if ($model.Partial) { $lines.Add(@('Gedeeltelijk assessment', ($model.Categories -join ', '))) }
        $lines.Add(@('Score', $(if ($null -ne $summary.score) { [int]$summary.score } else { '-' })))
        $lines.Add(@('Niet in orde', ([int]$summary.counts.Fail - [int](& $m $acceptedByStatus 'Fail'))))
        $lines.Add(@('Aandachtspunt', ([int]$summary.counts.Warning - [int](& $m $acceptedByStatus 'Warning'))))
        $lines.Add(@('In orde', [int]$summary.counts.Pass))
        $lines.Add(@('Geaccepteerd', [int](& $m $summary 'accepted')))
        $lines.Add(@('Niet van toepassing', [int]$summary.counts.NotApplicable))
        $lines.Add(@('Fout', [int]$summary.counts.Error))
        $row = 0
        foreach ($line in $lines) {
            $row++
            $sheet.Cells[$row, 1].Value = [string]$line[0]
            $sheet.Cells[$row, 1].Style.Font.Bold = $true
            $sheet.Cells[$row, 2].Value = $line[1]
        }
        $row += 2
        $sheet.Cells[$row, 1].Value = 'Categorie'
        $sheet.Cells[$row, 2].Value = 'Score'
        & $headerStyle $sheet.Cells[$row, 1, $row, 2]
        $firstCategory = $row + 1
        foreach ($category in @($summary.categories)) {
            $row++
            $sheet.Cells[$row, 1].Value = [string]$category.name
            if ($null -ne $category.score) { $sheet.Cells[$row, 2].Value = [int]$category.score }
        }
        if ($row -ge $firstCategory) {
            $chart = $sheet.Drawings.AddChart('Categorieen', [OfficeOpenXml.Drawing.Chart.eChartType]::BarClustered)
            $chart.Title.Text = 'Score per categorie'
            $null = $chart.Series.Add($sheet.Cells[$firstCategory, 2, $row, 2], $sheet.Cells[$firstCategory, 1, $row, 1])
            $chart.Legend.Remove()
            $chart.SetPosition(0, 0, 3, 0)
            $chart.SetSize(520, 300)
        }
        if ($model.Frameworks.Count -gt 0) {
            $row += 2
            $sheet.Cells[$row, 1].Value = 'Framework'
            $sheet.Cells[$row, 2].Value = 'In orde'
            $sheet.Cells[$row, 3].Value = 'Gecontroleerd'
            & $headerStyle $sheet.Cells[$row, 1, $row, 3]
            foreach ($framework in $model.Frameworks) {
                $row++
                $sheet.Cells[$row, 1].Value = [string]$framework.label
                $sheet.Cells[$row, 2].Value = [int]$framework.passed
                $sheet.Cells[$row, 3].Value = [int]$framework.total
            }
            $row++
            $sheet.Cells[$row, 1].Value = 'Geen volledige audit: alleen de punten die JorShell controleert.'
        }
        if ($model.Trend.Count -gt 0) {
            $row += 2
            $sheet.Cells[$row, 1].Value = 'Assessment'
            $sheet.Cells[$row, 2].Value = 'Score'
            & $headerStyle $sheet.Cells[$row, 1, $row, 2]
            $firstTrend = $row + 1
            foreach ($point in $model.Trend) {
                $row++
                $sheet.Cells[$row, 1].Value = [string]$point.id
                $sheet.Cells[$row, 2].Value = [int]$point.score
            }
            if ($model.Trend.Count -ge 2) {
                $chart = $sheet.Drawings.AddChart('Trend', [OfficeOpenXml.Drawing.Chart.eChartType]::LineMarkers)
                $chart.Title.Text = 'Scoreverloop'
                $null = $chart.Series.Add($sheet.Cells[$firstTrend, 2, $row, 2], $sheet.Cells[$firstTrend, 1, $row, 1])
                $chart.Legend.Remove()
                $chart.SetPosition(17, 0, 3, 0)
                $chart.SetSize(520, 260)
            }
        }
        & $finish $sheet 3 $row

        # Actieplan: the open findings per effort group.
        $rows = [System.Collections.Generic.List[object]]::new()
        foreach ($group in $model.Plan.Keys) {
            foreach ($finding in $model.Plan[$group]) {
                $rows.Add(@($group, [string]$finding.id, [string]$finding.title, (& $severityText $finding.severity), (& $statusText $finding.status), [string](& $m $finding 'impact'), [string]$finding.recommendation))
            }
        }
        & $table 'Actieplan' @('Groep', 'Id', 'Titel', 'Ernst', 'Status', 'Impact', 'Advies') $rows.ToArray() 'Geen open bevindingen' @('Ernst', 'Status')

        # Bevindingen: every finding.
        $rows = [System.Collections.Generic.List[object]]::new()
        foreach ($finding in $model.Findings) {
            $effort = [string](& $m $finding 'effort')
            $rows.Add(@([string]$finding.id, [string]$finding.category, [string]$finding.title, (& $severityText $finding.severity), (& $severityText (& $m $finding 'defaultSeverity')),
                    (& $statusText $finding.status), $(if ($effort) { $script:JorEffortLabels[$effort] } else { '' }), (& $tags $finding 'CIS'), (& $tags $finding 'SCuBA'),
                    [string]$finding.detail, [string]$finding.recommendation, [string]$finding.reference, [int]$finding.affectedCount,
                    [string](& $m (& $m $finding 'evidence') 'observed'), [string](& $m (& $m $finding 'evidence') 'expected')))
        }
        & $table 'Bevindingen' @('Id', 'Categorie', 'Titel', 'Ernst', 'Oorspronkelijke ernst', 'Status', 'Inspanning', 'CIS', 'SCuBA', 'Detail', 'Advies', 'Link', 'Aantal getroffen', 'Gemeten', 'Verwacht') $rows.ToArray() 'Geen bevindingen' @('Ernst', 'Status')

        # Getroffen objecten: one row per stored object.
        $rows = [System.Collections.Generic.List[object]]::new()
        foreach ($finding in $model.Findings) {
            foreach ($object in @($finding.affectedObjects)) { $rows.Add(@([string]$finding.id, [string]$finding.title, [string]$object)) }
        }
        & $table 'Getroffen objecten' @('Id', 'Titel', 'Object') $rows.ToArray() 'Geen getroffen objecten' @()

        # Vergelijking.
        $comparison = $model.Comparison
        $rows = [System.Collections.Generic.List[object]]::new()
        if ($comparison) {
            foreach ($part in @(@('new', 'Nieuw'), @('resolved', 'Opgelost'), @('unchanged', 'Nog open'))) {
                foreach ($item in @(& $m $comparison $part[0] | Where-Object { $null -ne $_ })) {
                    $rows.Add(@($part[1], [string]$item.id, [string]$item.title, [string]$item.category, (& $severityText $item.severity), (& $statusText (& $m $item 'before')), (& $statusText $item.after), $(if (& $m $item 'accepted') { 'Ja' } else { '' })))
                }
            }
        }
        $empty = if ($comparison) { 'Geen verschillen met het vorige assessment' } else { 'Geen vorig assessment' }
        & $table 'Vergelijking' @('Verandering', 'Id', 'Titel', 'Categorie', 'Ernst', 'Vorige keer', 'Nu', 'Geaccepteerd') $rows.ToArray() $empty @('Ernst')

        # Uitzonderingen: the snapshot in the assessment.
        $rows = [System.Collections.Generic.List[object]]::new()
        foreach ($finding in $model.Accepted) {
            $exception = & $m $finding 'exception'
            $rows.Add(@([string]$finding.id, [string]$finding.title, $(if (& $m $exception 'expired') { 'Verlopen' } else { 'Geaccepteerd' }), [string](& $m $exception 'reason'), [string](& $m $exception 'until')))
        }
        foreach ($finding in $model.Adjusted) {
            $rows.Add(@([string]$finding.id, [string]$finding.title, 'Ernst aangepast', '', ''))
        }
        & $table 'Uitzonderingen' @('Id', 'Titel', 'Soort', 'Reden', 'Tot en met') $rows.ToArray() 'Geen uitzonderingen' @()

        # Dekking: per category what could be judged, then the checks that were not, with their reason.
        $rows = [System.Collections.Generic.List[object]]::new()
        $coverage = $model.Coverage
        if ($coverage) {
            foreach ($category in @($coverage.categories | Where-Object { $null -ne $_ })) {
                $rows.Add(@([string]$category.name, '', [int]$category.total, [int]$category.assessed, $(if ($null -ne $category.percent) { [int]$category.percent } else { '' }), (& $model.GapText $category.notAssessed)))
            }
            $rows.Add(@('Totaal', '', [int]$coverage.total, [int]$coverage.assessed, $(if ($null -ne $coverage.percent) { [int]$coverage.percent } else { '' }), (& $model.GapText $coverage.notAssessed)))
            foreach ($finding in @($model.Findings | Where-Object { $_.status -in 'NotLicensed', 'PermissionDenied', 'Skipped', 'Unsupported', 'Error' })) {
                $rows.Add(@([string]$finding.category, "$($finding.id) $($finding.title)", '', '', '', "$(& $statusText $finding.status): $($finding.detail)"))
            }
        }
        & $table 'Dekking' @('Categorie', 'Controle', 'Controles', 'Beoordeeld', 'Dekking (%)', 'Niet beoordeeld') $rows.ToArray() 'Dekking niet vastgelegd (assessment van een oudere versie)' @()

        , $package.GetAsByteArray()
    }
    finally {
        $package.Dispose()
    }
}

function Update-JorAssessmentReport {
    <#
    .SYNOPSIS
        Remakes rapport.html and rapport.xlsx of a stored assessment from assessment.json when they
        are of an older report version, and records reportVersion 2. Returns the record.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Rewrites JorShell report files only.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Folder
    )

    $file = Join-Path $Folder 'assessment.json'
    $record = Get-Content -LiteralPath $file -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -Depth 30
    if ([int]$record['reportVersion'] -ge $script:JorReportVersion) { return $record }
    $context = Get-JorReportContext -Record $record
    Write-JorFileAtomic -Path (Join-Path $Folder 'rapport.html') -Text (ConvertTo-JorAssessmentHtml -Record $record -Context $context)
    Write-JorFileAtomic -Path (Join-Path $Folder 'rapport.xlsx') -Bytes (ConvertTo-JorAssessmentExcel -Record $record -Context $context)
    $record['reportVersion'] = $script:JorReportVersion
    Write-JorFileAtomic -Path $file -Text ($record | ConvertTo-Json -Depth 20)
    $record
}
