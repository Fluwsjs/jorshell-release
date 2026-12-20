# Reports of the tenant assessment (spec 003, phase 3): one self-contained HTML report (light,
# interactive), a print version for the PDF, and an Excel workbook with seven sheets. Both start from
# Get-JorReportModel, so they always tell the same story.

$script:JorSeverityLabels = [ordered]@{ Critical = 'Kritiek'; High = 'Hoog'; Medium = 'Gemiddeld'; Low = 'Laag'; Info = 'Info' }
$script:JorStatusLabels = [ordered]@{
    Fail = 'Niet in orde'; Warning = 'Aandachtspunt'; Partial = 'Gedeeltelijk'; Pass = 'In orde'; NotApplicable = 'Niet van toepassing'
    NotLicensed = 'Geen licentie'; PermissionDenied = 'Geen recht'; Skipped = 'Overgeslagen'; Unsupported = 'Niet ondersteund'; Error = 'Fout'
}
# Fixed colours per severity and status (always with their label, never colour alone).
$script:JorSeverityColors = @{ Critical = '#B42318'; High = '#C4320A'; Medium = '#B54708'; Low = '#3E5C99'; Info = '#667085' }
$script:JorStatusColors = @{
    Fail = '#B42318'; Warning = '#B54708'; Partial = '#B54708'; Pass = '#067647'; NotApplicable = '#667085'
    NotLicensed = '#667085'; PermissionDenied = '#667085'; Skipped = '#667085'; Unsupported = '#667085'; Error = '#B42318'
}
$script:JorReportDefaultAccent = '#2563EB'
# Objects per check in the appendix of the report; the Excel has them all.
$script:JorReportObjectLimit = 25
# 3: the redesigned report (cover, dashboard, roadmap, method chapter); older reports are remade.
$script:JorReportVersion = 3
# Font and mark of the report as data URIs, read once (Get-JorReportAsset).
$script:JorReportAssets = $null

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

    if ($null -eq $Score) { '#667085' }
    elseif ($Score -ge 80) { '#067647' }
    elseif ($Score -ge 50) { '#B54708' }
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

function Get-JorReportAsset {
    <#
    .SYNOPSIS
        The embedded assets of the report as data URIs: the Inter font (OFL, src/assets/fonts) and the
        JorShell mark. Read once per session; a missing file gives an empty string (system font, no mark).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    if (-not $script:JorReportAssets) {
        $assets = @{}
        foreach ($entry in @(@('Font', 'fonts/inter-latin-wght-normal.woff2', 'font/woff2'), @('Logo', 'branding/jorshell-icon-256.png', 'image/png'))) {
            $path = Join-Path $script:JorRepoRoot "src/assets/$($entry[1])"
            $assets[$entry[0]] = if (Test-Path -LiteralPath $path) { "data:$($entry[2]);base64,$([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($path)))" } else { '' }
        }
        $script:JorReportAssets = $assets
    }
    $script:JorReportAssets
}

function ConvertTo-JorSvgGauge {
    <#
    .SYNOPSIS
        The total score as a half circle with the figure in the middle and ticks at 50 and 80, the
        borders of the score colours.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        $Score
    )

    $culture = [cultureinfo]::InvariantCulture
    $point = {
        param([double]$Value, [double]$Radius)
        $angle = [Math]::PI * (1 - $Value / 100)
        '{0} {1}' -f (110 + $Radius * [Math]::Cos($angle)).ToString('0.0', $culture), (112 - $Radius * [Math]::Sin($angle)).ToString('0.0', $culture)
    }
    $value = if ($null -ne $Score) { [Math]::Max(0, [Math]::Min(100, [double]$Score)) } else { 0 }
    $text = if ($null -ne $Score) { "$Score" } else { '-' }
    $arc = if ($value -gt 0) { '<path d="M20 112 A90 90 0 0 1 {0}" fill="none" stroke="{1}" stroke-width="14"/>' -f (& $point $value 90), (Get-JorScoreColor $Score) } else { '' }
    $ticks = (@(50, 80) | ForEach-Object { '<path d="M{0} L{1}" stroke="#98A2B3" stroke-width="1.5"/>' -f (& $point $_ 100), (& $point $_ 108) }) -join ''
    '<svg class="gauge" viewBox="0 0 220 126" role="img" aria-label="Score {0} van 100"><path d="M20 112 A90 90 0 0 1 200 112" fill="none" stroke="#EAEEF4" stroke-width="14"/>{1}{2}<text x="110" y="100" text-anchor="middle" class="gauge-value">{0}</text><text x="110" y="122" text-anchor="middle" class="gauge-unit">van 100</text></svg>' -f $text, $arc, $ticks
}

function ConvertTo-JorSvgTrend {
    <#
    .SYNOPSIS
        The score of the last assessments as a line on a fixed 0-100 scale with the date and the score
        at every point, old to new; empty below 2 points.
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
    $dutch = [cultureinfo]::GetCultureInfo('nl-NL')
    $y = { param([double]$Value) (98 - 0.8 * $Value).ToString('0.0', $culture) }
    $step = 290 / ($Points.Count - 1)
    $grid = (@(0, 50, 80, 100) | ForEach-Object { '<line x1="40" y1="{0}" x2="350" y2="{0}" stroke="#EAEEF4"/><text x="32" y="{1}" text-anchor="end" class="axis">{2}</text>' -f (& $y $_), ([double](& $y $_) + 3).ToString('0.0', $culture), $_ }) -join ''
    $coordinates = [System.Collections.Generic.List[string]]::new()
    $marks = [System.Text.StringBuilder]::new()
    for ($i = 0; $i -lt $Points.Count; $i++) {
        $x = (50 + $i * $step).ToString('0.0', $culture)
        $score = [double]$Points[$i].score
        $coordinates.Add("$x,$(& $y $score)")
        $last = $i -eq $Points.Count - 1
        $null = $marks.Append(('<circle cx="{0}" cy="{1}" r="{2}" fill="{3}" stroke="{4}" stroke-width="2"/>' -f $x, (& $y $score), $(if ($last) { '4.5' } else { '3.5' }), $(if ($last) { $Color } else { '#FFFFFF' }), $Color))
        $null = $marks.Append(('<text x="{0}" y="{1}" text-anchor="middle" class="{2}">{3}</text>' -f $x, ([double](& $y $score) - 9).ToString('0.0', $culture), $(if ($last) { 'point last' } else { 'point' }), $Points[$i].score))
        $date = [datetime]::MinValue
        $label = if ([datetime]::TryParse([string](Get-JorMemberValue -InputObject $Points[$i] -Name 'startedAt'), $culture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$date)) { $date.ToLocalTime().ToString('d MMM', $dutch) } else { '' }
        $null = $marks.Append(('<text x="{0}" y="118" text-anchor="middle" class="axis">{1}</text>' -f $x, (ConvertTo-JorHtmlText $label)))
    }
    $label = 'Scoreverloop: ' + (@($Points | ForEach-Object { "$($_.score)" }) -join ', ')
    '<svg class="trend" viewBox="0 0 360 124" role="img" aria-label="{0}">{1}<polyline points="{2}" fill="none" stroke="{3}" stroke-width="2"/>{4}</svg>' -f $label, $grid, ($coordinates -join ' '), $Color, $marks.ToString()
}

function Get-JorReportCss {
    <#
    .SYNOPSIS
        The design system of the report: one set of tokens and components for the browser and the
        print version. Sizes are in rem: the print version scales the whole system down to A4.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Accent,

        [string]
        $Font
    )

    $css = @'
@font-face { font-family: "Inter"; font-style: normal; font-weight: 100 900; font-display: swap; src: url(__FONT__) format("woff2"); }
:root { --accent: __ACCENT__; --navy: #101827; --navy-2: #17243A; --tint: #EFF5FF; --paper: #FFFFFF; --wash: #F6F8FC; --ink: #172033; --ink-2: #3A4559; --muted: #667085; --faint: #98A2B3; --line: #E5E9F0; --line-2: #D0D5DD; --track: #EAEEF4;
  --sans: "Inter", "Segoe UI Variable Text", "Segoe UI", system-ui, sans-serif; --mono: "Cascadia Mono", "Cascadia Code", Consolas, ui-monospace, monospace; }
* { box-sizing: border-box; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
html { font-size: 15px; -webkit-text-size-adjust: 100%; }
body { margin: 0; background: var(--wash); color: var(--ink); font-family: var(--sans); font-size: 1rem; line-height: 1.6; -webkit-font-smoothing: antialiased; }
h1, h2, h3, h4 { color: var(--navy); margin: 0; font-weight: 650; line-height: 1.2; letter-spacing: -0.015em; }
h2 { font-size: 2.1rem; letter-spacing: -0.025em; }
h3 { font-size: 1.15rem; }
h4 { font-size: .75rem; font-weight: 600; letter-spacing: .1em; text-transform: uppercase; color: var(--muted); margin: 2rem 0 .7rem; }
p { margin: 0 0 .7rem; }
a { color: var(--accent); text-decoration: none; } a:hover { text-decoration: underline; }
strong { font-weight: 600; }
.id, .mono { font-family: var(--mono); font-size: .84em; letter-spacing: -0.01em; }
.id { color: var(--ink-2); white-space: nowrap; }
.muted { color: var(--muted); } .small { font-size: .87rem; }
.kpi-value, .tile-value, .row-value, .cat-score, td.num, .road-count, .rank, .count, .cell-bar b, .gauge, .trend, .weight b { font-variant-numeric: tabular-nums; }
.print-only { display: none; }
.wrap { max-width: 1240px; margin: 0 auto; padding: 0 4.25rem; }
.note { background: #FFFAEB; border: 1px solid #FEDF89; color: #7A2E0E; border-radius: 8px; padding: .65rem 1rem; font-size: .9rem; margin: 1rem 0; }

/* Cover */
.cover { background: var(--navy); color: #FFFFFF; }
.cover-head { position: relative; overflow: hidden; }
.cover-band { position: relative; padding-top: 2.4rem; padding-bottom: 5.5rem; }
.cover-top { display: flex; justify-content: space-between; align-items: center; position: relative; z-index: 1; }
.brand { display: flex; align-items: center; gap: .65rem; font-size: 1.1rem; font-weight: 650; letter-spacing: -0.01em; color: #FFFFFF; }
.brand img { width: 1.9rem; height: 1.9rem; }
.classification { font-size: .7rem; font-weight: 600; letter-spacing: .14em; text-transform: uppercase; color: rgba(255,255,255,.82); border: 1px solid rgba(255,255,255,.28); border-radius: 999px; padding: .3rem .8rem; }
.cover-title { margin-top: 5rem; max-width: 62%; position: relative; z-index: 1; }
.kicker { display: flex; align-items: center; gap: .8rem; font-size: .8rem; font-weight: 600; letter-spacing: .16em; text-transform: uppercase; color: #9DBEFF; }
.kicker::before { content: ""; width: 2rem; height: 2px; background: var(--accent); }
.cover h1 { color: #FFFFFF; font-size: 3.5rem; line-height: 1.04; letter-spacing: -0.035em; margin: 1.1rem 0 .7rem; overflow-wrap: anywhere; }
.cover h1.long { font-size: 2.6rem; }
.cover-domain { margin: 0; font-size: 1.1rem; color: rgba(255,255,255,.68); }
.cover-art { position: absolute; right: 3rem; bottom: -2.5rem; width: 19rem; height: 19rem; opacity: .95; }
.cover-rule { position: absolute; left: 0; right: 0; bottom: 0; height: 1px; background: rgba(255,255,255,.1); }
.cover-body { background: var(--paper); padding-bottom: 2.6rem; border-bottom: 1px solid var(--line); }
.cover-kpis { display: grid; grid-template-columns: repeat(4, 1fr); background: var(--paper); border: 1px solid var(--line); border-radius: 10px; position: relative; top: -2.4rem; margin-bottom: -.8rem; box-shadow: 0 1px 2px rgba(16,24,40,.05), 0 8px 24px -12px rgba(16,24,40,.12); }
.kpi { padding: 1.15rem 1.4rem; border-left: 1px solid var(--line); }
.kpi:first-child { border-left: 0; }
.kpi-label { display: block; font-size: .78rem; font-weight: 500; color: var(--muted); }
.kpi-value { display: block; font-size: 2.2rem; font-weight: 650; letter-spacing: -0.025em; line-height: 1.15; color: var(--navy); margin-top: .35rem; }
.kpi-value small { font-size: .95rem; font-weight: 500; color: var(--faint); margin-left: .15rem; letter-spacing: 0; }
.kpi-sub { display: block; font-size: .8rem; color: var(--muted); }
.cover-meta { display: grid; grid-template-columns: repeat(3, 1fr); gap: 1.2rem 2.2rem; margin: 0; }
.cover-meta dt, .facts dt { font-size: .68rem; font-weight: 600; letter-spacing: .12em; text-transform: uppercase; color: var(--muted); }
.cover-meta dd, .facts dd { margin: .2rem 0 0; font-size: .93rem; color: var(--ink); overflow-wrap: anywhere; }
.cover-by { margin: 1.8rem 0 0; font-size: .87rem; color: var(--muted); }

/* Page frame (browser) */
.layout { display: grid; grid-template-columns: 250px minmax(0, 1fr); max-width: 1240px; margin: 0 auto; }
.toc { position: sticky; top: 0; align-self: start; max-height: 100vh; overflow: auto; padding: 2.2rem 1.2rem 2rem 1.6rem; font-size: .85rem; }
.toc-label { font-size: .68rem; font-weight: 600; letter-spacing: .12em; text-transform: uppercase; color: var(--faint); margin: 0 0 .6rem .55rem; }
.toc ol { list-style: none; margin: 0; padding: 0; }
.toc a { display: flex; gap: .6rem; padding: .32rem .55rem; border-radius: 6px; color: var(--ink-2); line-height: 1.35; }
.toc a:hover { background: var(--paper); text-decoration: none; color: var(--navy); }
.toc .n { font-family: var(--mono); font-size: .7rem; color: var(--faint); width: 1.3rem; flex: none; padding-top: .12rem; }
.toc .sub a { padding-left: 2.45rem; justify-content: space-between; font-size: .8rem; color: var(--muted); }
.toc .sub b { font-weight: 600; font-size: .75rem; }
main { background: var(--paper); padding: 3.7rem 4.25rem 5rem; min-width: 0; border-left: 1px solid var(--line); border-right: 1px solid var(--line); }

/* Chapters */
.chapter { margin-top: 6rem; }
.chapter:first-child { margin-top: 0; }
.ch-head { padding-bottom: 1.4rem; margin-bottom: 2.2rem; border-bottom: 1px solid var(--line); }
.ch-num { font-family: var(--mono); font-size: .78rem; font-weight: 600; letter-spacing: .08em; color: var(--accent); margin-bottom: .7rem; }
.lead { font-size: 1.12rem; line-height: 1.6; color: var(--ink-2); max-width: 46rem; margin: .9rem 0 0; }
.lead strong { color: var(--navy); }
.section-title { display: flex; align-items: baseline; gap: .65rem; margin: 2.6rem 0 .3rem; }
.section-title + .section-desc { margin: 0 0 1rem; color: var(--muted); font-size: .9rem; }
.count { font-size: .75rem; font-weight: 600; color: var(--accent); background: var(--tint); border-radius: 999px; padding: .1rem .55rem; letter-spacing: 0; }

/* Panels and charts */
.panel { border: 1px solid var(--line); border-radius: 10px; padding: 1.45rem 1.6rem; background: var(--paper); break-inside: avoid; }
.panel h3 { font-size: .93rem; margin: 0 0 1.05rem; }
.panel-note { font-size: .8rem; color: var(--muted); margin: .9rem 0 0; }
.dash { display: grid; grid-template-columns: 17.5rem minmax(0, 1fr); gap: 1.05rem; }
.score-panel { display: flex; flex-direction: column; align-items: center; justify-content: center; text-align: center; }
.gauge { width: 13.5rem; display: block; }
.gauge-value { font-size: 46px; font-weight: 650; fill: var(--navy); letter-spacing: -1.5px; }
.gauge-unit { font-size: 12px; fill: var(--muted); }
.band { display: inline-block; margin-top: .6rem; font-size: .85rem; font-weight: 600; color: var(--c); background: color-mix(in srgb, var(--c) 10%, #FFFFFF); border-radius: 999px; padding: .2rem .8rem; }
.thresholds { font-size: .74rem; color: var(--muted); margin: .7rem 0 0; }
.tiles { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); border: 1px solid var(--line); border-radius: 10px; overflow: hidden; }
.tile { padding: 1.15rem 1.3rem; box-shadow: -1px -1px 0 var(--line); }
.tile-label { display: flex; align-items: center; gap: .45rem; font-size: .8rem; color: var(--muted); }
.tile-label i { width: .5rem; height: .5rem; border-radius: 50%; background: var(--c, var(--faint)); flex: none; }
.tile-value { font-size: 2.1rem; font-weight: 650; letter-spacing: -0.025em; line-height: 1.2; color: var(--navy); margin-top: .3rem; }
.tile-value small { font-size: .95rem; font-weight: 500; color: var(--faint); margin-left: .1rem; letter-spacing: 0; }
.tile-sub { font-size: .77rem; color: var(--muted); }
.stack { display: flex; gap: 2px; height: .95rem; border-radius: 4px; overflow: hidden; background: var(--track); }
.stack i { display: block; height: 100%; background: var(--c); }
.legend { display: flex; flex-wrap: wrap; gap: .5rem 1.4rem; list-style: none; margin: .95rem 0 0; padding: 0; font-size: .82rem; color: var(--ink-2); }
.legend li { display: flex; align-items: center; gap: .45rem; }
.legend li::before { content: ""; width: .65rem; height: .65rem; border-radius: 2px; background: var(--c); }
.legend b { color: var(--navy); font-weight: 600; }
.hatch { --c: repeating-linear-gradient(135deg, #98A2B3 0 2px, #FFFFFF 2px 4px); }
.spaced { margin-top: 1.05rem; }
.trio { display: grid; grid-template-columns: repeat(auto-fit, minmax(16rem, 1fr)); gap: 1.05rem; margin-top: 1.8rem; }
.col { display: grid; gap: 1.05rem; align-content: start; }
.rows { display: grid; gap: .8rem; }
.row { display: grid; grid-template-columns: 9.5rem minmax(0, 1fr) 2.6rem; gap: .9rem; align-items: center; font-size: .88rem; }
.row-label { font-weight: 500; color: var(--ink); line-height: 1.3; }
.row-label a { color: inherit; }
.row-label small { display: block; font-size: .74rem; font-weight: 400; color: var(--muted); margin-top: .1rem; }
.row-value { text-align: right; font-weight: 600; color: var(--navy); white-space: nowrap; }
.row-value small { color: var(--faint); font-weight: 500; }
.rows.compact .row { grid-template-columns: 5.5rem minmax(0, 1fr) 2.6rem; }
.rows.stacked .row { grid-template-columns: minmax(0, 1fr) auto; gap: .35rem .9rem; }
.rows.stacked .row-value { order: 2; } .rows.stacked .bar { order: 3; grid-column: 1 / -1; }
.bar { position: relative; display: block; height: .5rem; border-radius: 999px; background: var(--track); }
.bar i { display: block; height: 100%; border-radius: 999px; }
.bar.ticks::before, .bar.ticks::after { content: ""; position: absolute; top: -3px; bottom: -3px; width: 1px; background: rgba(16,24,40,.28); left: 50%; }
.bar.ticks::after { left: 80%; }
.scale { position: relative; height: .9rem; font-size: .68rem; color: var(--faint); margin-top: .1rem; }
.scale span { position: absolute; transform: translateX(-50%); }
.scale-row { display: grid; grid-template-columns: 9.5rem minmax(0, 1fr) 2.6rem; gap: .9rem; }
.trend { width: 100%; max-width: 26rem; display: block; }
.trend .axis { font-size: 9.5px; fill: var(--faint); }
.trend .point { font-size: 10px; fill: var(--ink-2); font-weight: 600; }
.trend .point.last { fill: var(--navy); font-size: 11px; }

/* Badges */
.sev { display: inline-flex; align-items: center; font-size: .74rem; font-weight: 600; line-height: 1; letter-spacing: .01em; color: var(--c); background: color-mix(in srgb, var(--c) 10%, #FFFFFF); border-radius: 4px; padding: .3rem .5rem; white-space: nowrap; }
.sev-strong { background: var(--c); color: #FFFFFF; }
.st { display: inline-flex; align-items: center; gap: .4rem; font-size: .78rem; font-weight: 600; color: var(--c); white-space: nowrap; }
.st::before { content: ""; width: .45rem; height: .45rem; border-radius: 50%; background: var(--c); flex: none; }
.pill { display: inline-flex; font-size: .72rem; font-weight: 600; color: #475467; background: #F2F4F7; border-radius: 4px; padding: .25rem .5rem; white-space: nowrap; line-height: 1; }
.tag { font-family: var(--mono); font-size: .72rem; color: var(--ink-2); border: 1px solid var(--line); border-radius: 4px; padding: .05rem .4rem; white-space: nowrap; }

/* Top risks */
.top-risks { list-style: none; margin: 0; padding: 0; border-top: 1px solid var(--line); }
.top-risks li { display: grid; grid-template-columns: 2.4rem minmax(0, 1fr); gap: 1rem; padding: 1.1rem 0; border-bottom: 1px solid var(--line); break-inside: avoid; }
.rank { font-size: 1.45rem; font-weight: 600; color: var(--faint); line-height: 1.2; }
.risk-title { display: flex; flex-wrap: wrap; align-items: center; gap: .3rem .65rem; font-size: 1.02rem; font-weight: 600; color: var(--navy); line-height: 1.35; }
.risk-meta { font-size: .78rem; color: var(--muted); margin: .2rem 0 .5rem; }
.top-risks p { font-size: .92rem; color: var(--ink-2); margin: 0; }

/* Action plan */
.roadmap { display: grid; grid-template-columns: repeat(auto-fit, minmax(10rem, 1fr)); border: 1px solid var(--line); border-radius: 10px; overflow: hidden; }
.road { position: relative; display: block; padding: 1.2rem 1.3rem 1.1rem; color: inherit; box-shadow: -1px 0 0 var(--line); }
.road:hover { text-decoration: none; background: var(--wash); }
.road::before { content: ""; position: absolute; left: 0; right: 0; top: 0; height: 3px; background: var(--accent); opacity: var(--o, 1); }
.road-step { font-family: var(--mono); font-size: .7rem; font-weight: 600; letter-spacing: .06em; color: var(--accent); }
.road-name { display: block; margin-top: .35rem; font-size: .98rem; font-weight: 600; color: var(--navy); }
.road-count { display: block; font-size: 2rem; font-weight: 650; letter-spacing: -0.025em; color: var(--navy); line-height: 1.2; margin: .3rem 0 .2rem; }
.road-desc { display: block; font-size: .78rem; color: var(--muted); line-height: 1.45; }
.road-sev { display: flex; flex-wrap: wrap; gap: .3rem; margin-top: .7rem; }

/* Tables */
table { width: 100%; border-collapse: collapse; table-layout: fixed; font-size: .88rem; margin: 0 0 1rem; }
thead th { text-align: left; font-size: .68rem; font-weight: 600; letter-spacing: .1em; text-transform: uppercase; color: var(--muted); background: var(--wash); padding: .6rem .8rem; border-bottom: 1px solid var(--line-2); border-top: 1px solid var(--line); }
tbody td { padding: .8rem; border-bottom: 1px solid var(--line); vertical-align: top; overflow-wrap: break-word; }
tbody tr { break-inside: avoid; }
td.num, th.num { text-align: right; }
table.dense tbody td { padding-top: .45rem; padding-bottom: .45rem; }
.plan td:first-child .t { display: block; margin-top: .2rem; font-weight: 600; color: var(--navy); line-height: 1.35; }
.plan .cat-label { font-size: .76rem; color: var(--muted); margin-left: .45rem; }
.plan td:nth-child(2) .st { display: flex; margin-top: .55rem; }
.plan td:last-child { color: var(--ink-2); line-height: 1.55; }
.cell-bar { display: grid; grid-template-columns: minmax(0, 1fr) 2.6rem; gap: .6rem; align-items: center; }
.cell-bar b { text-align: right; font-weight: 600; color: var(--navy); }

/* Categories and findings */
.cat { margin-top: 3.8rem; }
.cat:first-of-type { margin-top: 0; }
.cat-head { display: flex; justify-content: space-between; align-items: flex-end; gap: 1.5rem; padding-bottom: .9rem; border-bottom: 2px solid var(--navy); }
.eyebrow { display: block; font-size: .68rem; font-weight: 600; letter-spacing: .12em; text-transform: uppercase; color: var(--muted); margin-bottom: .4rem; }
.cat-head h3 { font-size: 1.6rem; letter-spacing: -0.02em; }
.cat-score { white-space: nowrap; line-height: 1; }
.cat-score b { font-size: 2.2rem; font-weight: 650; letter-spacing: -0.025em; }
.cat-score small { font-size: .9rem; color: var(--faint); margin-left: .15rem; }
.cat-sub { display: grid; grid-template-columns: 13rem minmax(0, 1fr); gap: 1.5rem; align-items: center; padding: .9rem 0 .2rem; }
.cat-counts { display: flex; flex-wrap: wrap; gap: .3rem 1.3rem; list-style: none; margin: 0; padding: 0; font-size: .85rem; color: var(--muted); }
.cat-counts b { color: var(--navy); font-weight: 600; }
.finding { border: 1px solid var(--line); border-left: 3px solid var(--c, var(--line-2)); border-radius: 8px; background: var(--paper); margin: .8rem 0; break-inside: avoid; }
.f-head { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: .25rem 1.2rem; padding: 1rem 1.3rem; list-style: none; cursor: pointer; }
.f-head::-webkit-details-marker { display: none; }
.f-head::marker { content: ""; }
details > .f-head:hover { background: var(--wash); }
.f-meta { grid-column: 1; font-size: .78rem; color: var(--muted); }
.f-title { grid-column: 1; font-size: 1.05rem; font-weight: 600; color: var(--navy); line-height: 1.35; }
.f-title .was { font-size: .78rem; font-weight: 400; color: var(--muted); margin-left: .35rem; }
.f-tags { grid-column: 2; grid-row: 1 / span 2; display: flex; flex-direction: column; align-items: flex-end; gap: .5rem; }
.f-body { padding: 0 1.3rem 1.15rem; }
.f-detail { color: var(--ink); }
.evidence { display: grid; grid-template-columns: 1fr 1fr; background: var(--wash); border: 1px solid var(--line); border-radius: 6px; margin: .8rem 0 .9rem; }
.evidence > div { padding: .65rem .95rem; min-width: 0; }
.evidence > div + div { border-left: 1px solid var(--line); }
.lbl { display: block; font-size: .66rem; font-weight: 600; letter-spacing: .12em; text-transform: uppercase; color: var(--muted); margin-bottom: .15rem; }
.val { display: block; font-size: .9rem; font-weight: 500; color: var(--navy); overflow-wrap: anywhere; }
.impact { font-size: .93rem; color: var(--ink-2); }
.impact strong, .advice strong, .accepted-note strong { color: var(--navy); }
.advice { background: var(--tint); border-radius: 6px; padding: .8rem 1.05rem; font-size: .93rem; color: var(--ink); margin: .8rem 0 0; }
.accepted-note { background: #F2F4F7; border-radius: 6px; padding: .6rem 1rem; font-size: .87rem; color: var(--ink-2); margin: .8rem 0 0; }
.f-foot { display: flex; flex-wrap: wrap; align-items: center; gap: .4rem 1.2rem; font-size: .78rem; color: var(--muted); margin-top: .95rem; padding-top: .8rem; border-top: 1px dashed var(--line); }
.f-foot .url, .compact .url { margin-left: .45rem; font-family: var(--mono); font-size: .7rem; color: var(--faint); overflow-wrap: anywhere; }
h4.passed-head { padding-bottom: .55rem; margin-bottom: 0; border-bottom: 1px solid var(--line); }
.finding.compact { border: 0; border-bottom: 1px solid var(--line); border-radius: 0; margin: 0; }
.compact .f-head { grid-template-columns: 4.6rem minmax(0, 1fr) auto; align-items: baseline; gap: .8rem; padding: .6rem .3rem; }
.compact .f-title { grid-column: auto; font-size: .92rem; font-weight: 500; color: var(--ink); }
.compact .f-body { padding: 0 .3rem .75rem 5.7rem; font-size: .85rem; color: var(--ink-2); }
.compact .f-body p { margin: 0 0 .25rem; }
.na-table td:nth-child(3) { white-space: nowrap; }

/* Comparison, coverage and closing */
.compare { display: grid; grid-template-columns: repeat(6, minmax(0, 1fr)); border: 1px solid var(--line); border-radius: 10px; overflow: hidden; margin-bottom: 1rem; }
.delta-up { color: #067647; } .delta-down { color: #B42318; }
.facts { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 1.1rem 2rem; margin: 0 0 1rem; }
.prose { max-width: 46rem; }
.prose h3 { margin: 2.2rem 0 .6rem; }
.prose p, .prose li { color: var(--ink-2); }
.prose ul { padding-left: 1.2rem; margin: 0 0 .8rem; }
.weights { display: flex; flex-wrap: wrap; gap: .5rem 1.4rem; list-style: none; margin: .4rem 0 1rem; padding: 0; }
.weight { display: flex; align-items: center; gap: .5rem; font-size: .88rem; color: var(--ink-2); }
.weight b { color: var(--navy); font-weight: 600; }
.obj-block { margin: 0 0 2rem; }
.obj-head { display: flex; flex-wrap: wrap; align-items: baseline; gap: .3rem .7rem; padding-bottom: .55rem; margin-bottom: .4rem; border-bottom: 1px solid var(--line); }
.obj-head h3 { font-size: 1rem; }
ol.objects { columns: 2; column-gap: 2rem; list-style: none; margin: 0; padding: 0; counter-reset: obj; font-size: .82rem; }
ol.objects li { counter-increment: obj; position: relative; padding: .28rem 0 .28rem 2.2rem; border-bottom: 1px solid #F0F2F6; break-inside: avoid; overflow-wrap: anywhere; color: var(--ink); }
ol.objects li::before { content: counter(obj); position: absolute; left: 0; width: 1.6rem; text-align: right; font-family: var(--mono); font-size: .7rem; color: var(--faint); top: .38rem; }
.colophon { display: flex; align-items: center; gap: .8rem; margin-top: 4rem; padding-top: 1.1rem; border-top: 1px solid var(--line); font-size: .8rem; color: var(--muted); }
.colophon img { width: 1.5rem; height: 1.5rem; }

@media screen and (max-width: 1080px) {
  .layout { display: block; }
  .toc { position: static; max-height: none; padding: .9rem 1.6rem; background: var(--paper); border-bottom: 1px solid var(--line); }
  .toc-label, .toc .sub { display: none; }
  .toc > ol { display: flex; flex-wrap: wrap; gap: .2rem .4rem; }
  main { padding: 2.6rem 1.8rem 4rem; border: 0; }
  .wrap { padding-left: 1.8rem; padding-right: 1.8rem; }
  .cover-art { width: 12rem; height: 12rem; right: 1.5rem; }
}
@media screen and (max-width: 760px) {
  .cover-title { max-width: none; } .cover h1, .cover h1.long { font-size: 2.2rem; } .cover-art { display: none; }
  h2 { font-size: 1.55rem; overflow-wrap: break-word; }
  .cover-kpis, .tiles { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .kpi { box-shadow: -1px -1px 0 var(--line); border: 0; }
  .cover-meta, .facts { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .dash, .cat-sub, .evidence { grid-template-columns: minmax(0, 1fr); }
  .evidence > div + div { border-left: 0; border-top: 1px solid var(--line); }
  .compare { grid-template-columns: repeat(3, minmax(0, 1fr)); }
  ol.objects { columns: 1; }
  table.plan colgroup, table.plan thead { display: none; }
  table.plan, table.plan tbody, table.plan tr, table.plan td { display: block; width: auto; }
  table.plan td { border: 0; padding: .3rem .8rem; } table.plan tr { border-bottom: 1px solid var(--line); padding: .5rem 0; }
}
'@
    $css.Replace('__ACCENT__', $Accent).Replace('__FONT__', $(if ($Font) { $Font } else { 'about:invalid' }))
}

function Get-JorReportPrintCss {
    <#
    .SYNOPSIS
        The print layer on top of the design system: A4 with running header and footer, a full-bleed
        cover, every chapter on a new page and no heading left alone at the bottom of a page.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Header
    )

    $box = 'font-family: "Inter", "Segoe UI", sans-serif; font-size: 7.5pt; color: #667085;'
    @"
@page { size: A4; margin: 21mm 17mm 19mm 17mm;
  @top-left { content: $Header; $box vertical-align: bottom; padding-bottom: 5mm; }
  @top-right { content: "VERTROUWELIJK"; $box letter-spacing: .12em; vertical-align: bottom; padding-bottom: 5mm; }
  @bottom-left { content: "JorShell \B7  Beveiligingsassessment Microsoft 365"; $box vertical-align: top; padding-top: 5mm; }
  @bottom-right { content: "Pagina " counter(page) " van " counter(pages); $box vertical-align: top; padding-top: 5mm; } }
@page :first { margin: 0; @top-left { content: none; } @top-right { content: none; } @bottom-left { content: none; } @bottom-right { content: none; } }
html { font-size: 12.6px; }
body { background: #FFFFFF; line-height: 1.5; }
main { padding: 0; border: 0; max-width: none; }
.wrap { max-width: none; padding-left: 17mm; padding-right: 17mm; }
.print-only { display: inline; }
.cover { height: 296mm; display: flex; flex-direction: column; background: #FFFFFF; break-after: page; }
.cover-head { background: var(--navy); height: 178mm; display: flex; flex-direction: column; position: relative; overflow: hidden; }
.cover-band { flex: 1; width: 100%; display: flex; flex-direction: column; padding-top: 15mm; padding-bottom: 24mm; }
.cover-body > .wrap { flex: 1; display: flex; flex-direction: column; }
.chapter.is-short + .chapter { break-before: auto; margin-top: 16mm; }
.keep { break-inside: avoid; }
.cover-title { margin-top: auto; max-width: 62%; }
.cover h1 { font-size: 3.6rem; } .cover h1.long { font-size: 2.5rem; }
.cover-art { width: 74mm; height: 74mm; right: 14mm; bottom: 26mm; }
.cover-body { flex: 1; display: flex; flex-direction: column; border: 0; padding-bottom: 14mm; }
.cover-kpis { top: -11mm; margin-bottom: 0; box-shadow: none; }
.cover-meta { margin-top: 2mm; }
.cover-by { margin-top: auto; padding-top: 5mm; border-top: 1px solid var(--line); }
.chapter { break-before: page; margin-top: 0; }
.ch-head { margin-bottom: 6.5mm; padding-bottom: 4.5mm; }
h2 { font-size: 1.95rem; }
.lead { font-size: 1.08rem; }
.dash { grid-template-columns: 58mm minmax(0, 1fr); }
.panel { padding: 1.15rem 1.3rem; }
.top-risks li { padding: .85rem 0; }
.cat { margin-top: 9mm; }
.cat-head, .cat-sub, h3, h4, .section-title, .section-desc, .obj-head { break-after: avoid; }
.panel, .finding, tr, .top-risks li, .road, .evidence, .compare, .facts, .roadmap, .dash, .tiles { break-inside: avoid; }
thead { display: table-header-group; }
.finding { margin: 2.6mm 0; }
.f-head { padding: .85rem 1.1rem; }
.f-body { padding: 0 1.1rem 1rem; }
.compact .f-head { padding: .45rem .2rem; }
.compact .f-body { padding-bottom: .55rem; }
a { color: var(--ink-2); }
.f-foot a, .toc a, .row-label a { color: var(--accent); }
.colophon { margin-top: 10mm; }
"@
}

function ConvertTo-JorAssessmentHtml {
    <#
    .SYNOPSIS
        The report as one self-contained HTML file: cover, management summary, action plan,
        findings per category, accepted risks, comparison, coverage, the method and an appendix of
        affected objects.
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
    $invariant = [cultureinfo]::InvariantCulture
    $severity = {
        param($Value)
        $key = [string]$Value
        '<span class="sev{0}" style="--c:{1}">{2}</span>' -f $(if ($key -eq 'Critical') { ' sev-strong' } else { '' }), $script:JorSeverityColors[$key], $script:JorSeverityLabels[$key]
    }
    $status = { param($Value) '<span class="st" style="--c:{0}">{1}</span>' -f $script:JorStatusColors[[string]$Value], $script:JorStatusLabels[[string]$Value] }
    $percent = { param($Value) if ($null -ne $Value) { "$Value%" } else { '&ndash;' } }
    $bar = {
        param($Value, [string]$Color, [switch]$Ticks)
        $class = if ($Ticks) { 'bar ticks' } else { 'bar' }
        if ($null -eq $Value) { return "<span class=`"$class`"></span>" }
        $width = [Math]::Max(0, [Math]::Min(100, [double]$Value)).ToString('0.#', $invariant)
        '<span class="{0}"><i style="width:{1}%;background:{2}"></i></span>' -f $class, $width, $(if ($Color) { $Color } else { Get-JorScoreColor $Value })
    }
    $tile = {
        param([string]$Label, [string]$Value, [string]$Sub, [string]$Color)
        $dot = if ($Color) { "<i style=`"--c:$Color`"></i>" } else { '' }
        "<div class=`"tile`"><div class=`"tile-label`">$dot$Label</div><div class=`"tile-value`">$Value</div><div class=`"tile-sub`">$Sub</div></div>"
    }
    $open = { param($Finding) [string]$Finding.status -in 'Fail', 'Warning', 'Partial' }
    $gapStatuses = @('NotLicensed', 'PermissionDenied', 'Skipped', 'Unsupported', 'Error')
    $effortLabels = @{ QuickWin = 'Snelle winst'; ShortTerm = 'Korte termijn'; Project = 'Project' }
    $accent = $model.Style.Accent
    $summary = $model.Summary
    $counts = $summary.counts
    $assets = Get-JorReportAsset
    $html = [System.Text.StringBuilder]::new()
    $add = { param([string]$Text) $null = $html.Append($Text) }

    # The figures of the summary, as the assessment counted them; accepted risks apart.
    $acceptedBy = & $m $summary 'acceptedByStatus'
    $acceptedOpen = [int](& $m $acceptedBy 'Fail') + [int](& $m $acceptedBy 'Warning')
    $failOpen = [int](& $m $counts 'Fail') - [int](& $m $acceptedBy 'Fail')
    $warningOpen = [int](& $m $counts 'Warning') + [int](& $m $counts 'Partial') - [int](& $m $acceptedBy 'Warning')
    $passCount = [int](& $m $counts 'Pass')
    $naCount = [int](& $m $counts 'NotApplicable')
    $gapCount = [int](($gapStatuses | ForEach-Object { [int](& $m $counts $_) } | Measure-Object -Sum).Sum)
    $total = $model.Findings.Count
    $acceptedCount = [int](& $m $summary 'accepted')
    $coverage = $model.Coverage
    $score = $summary.score
    $scoreColor = Get-JorScoreColor $score
    $band = if ($null -eq $score) { 'Geen score' } elseif ($score -ge 80) { 'Op orde' } elseif ($score -ge 50) { 'Verbetering nodig' } else { 'Onvoldoende' }
    $categories = @($summary.categories | Where-Object { $null -ne $_ })
    $tenantId = [string](& $m (& $m $Record 'tenant') 'tenantId')
    $chapters = @(
        @('samenvatting', 'Managementsamenvatting'), @('actieplan', 'Actieplan'), @('bevindingen', 'Bevindingen'),
        @('geaccepteerd', 'Geaccepteerde risico&#39;s'), @('vergelijking', 'Vergelijking met het vorige assessment'),
        @('dekking', 'Dekking en beperkingen'), @('verantwoording', 'Verantwoording'), @('bijlage', 'Bijlage: getroffen objecten')
    )
    $chapter = {
        param([int]$Index, [string]$Lead, [switch]$Short)
        $number = if ($Index -eq $chapters.Count - 1) { 'A' } else { '{0:00}' -f ($Index + 1) }
        $leadHtml = if ($Lead) { '<p class="lead">{0}</p>' -f $Lead } else { '' }
        # A short chapter (nothing to show) lets the next one follow on the same page in print.
        '<section class="chapter{4}" id="{0}"><header class="ch-head"><div class="ch-num">{1}</div><h2>{2}</h2>{3}</header>' -f $chapters[$Index][0], $number, $chapters[$Index][1], $leadHtml, $(if ($Short) { ' is-short' } else { '' })
    }

    $csp = if ($Print) { "default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:" } else { "default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; script-src 'unsafe-inline'" }
    $css = Get-JorReportCss -Accent $accent -Font $assets.Font
    if ($Print) { $css += Get-JorReportPrintCss -Header (ConvertTo-JorCssString "$($model.Client) - $($model.Date)") }
    & $add "<!DOCTYPE html>`n<html lang=`"nl`"><head><meta charset=`"utf-8`"><meta http-equiv=`"Content-Security-Policy`" content=`"$csp`"><meta name=`"viewport`" content=`"width=device-width, initial-scale=1`">"
    & $add "<title>$(& $e "Assessment $($model.Client) - $($model.Date)")</title><style>$css</style></head><body class=`"$(if ($Print) { 'print' } else { 'screen' })`">"

    # Cover: who, when and the four figures that matter.
    $mark = if ($assets.Logo) { "<img src=`"$($assets.Logo)`" alt=`"`">" } else { '' }
    $partialNote = if ($model.Partial) { "<p class=`"note`">Gedeeltelijk assessment: alleen $(& $e ($model.Categories -join ', ')).</p>" } else { '' }
    & $add "<header class=`"cover`"><div class=`"cover-head`"><div class=`"cover-band wrap`"><div class=`"cover-top`"><div class=`"brand`">$mark<span>JorShell</span></div><div class=`"classification`">Vertrouwelijk</div></div>"
    & $add "<div class=`"cover-title`"><div class=`"kicker`">Beveiligingsassessment Microsoft 365</div><h1$(if ($model.Client.Length -gt 26) { ' class="long"' })>$(& $e $model.Client)</h1><p class=`"cover-domain`">$(& $e $model.Domain)</p></div></div>"
    if ($assets.Logo) { & $add "<img class=`"cover-art`" src=`"$($assets.Logo)`" alt=`"`">" }
    & $add '<div class="cover-rule"></div></div><div class="cover-body"><div class="wrap">'
    $assessedText = if ($coverage) { "$([int]$coverage.assessed)<small>/$([int]$coverage.total)</small>" } else { '&ndash;' }
    & $add "<div class=`"cover-kpis`"><div class=`"kpi`"><span class=`"kpi-label`">Beveiligingsscore</span><span class=`"kpi-value`" style=`"color:$scoreColor`">$(if ($null -ne $score) { "$score<small>/100</small>" } else { '&ndash;' })</span><span class=`"kpi-sub`">$band</span></div>"
    & $add "<div class=`"kpi`"><span class=`"kpi-label`">Controles beoordeeld</span><span class=`"kpi-value`">$assessedText</span><span class=`"kpi-sub`">$(if ($coverage) { "$(& $percent $coverage.percent) dekking" } else { 'dekking niet vastgelegd' })</span></div>"
    & $add "<div class=`"kpi`"><span class=`"kpi-label`">Niet in orde</span><span class=`"kpi-value`">$failOpen</span><span class=`"kpi-sub`">open bevindingen</span></div>"
    & $add "<div class=`"kpi`"><span class=`"kpi-label`">Aandachtspunten</span><span class=`"kpi-value`">$warningOpen</span><span class=`"kpi-sub`">open bevindingen</span></div></div>"
    & $add "<dl class=`"cover-meta`"><div><dt>Assessmentdatum</dt><dd>$(& $e $model.DateTime)</dd></div><div><dt>Referentie</dt><dd class=`"mono`">$(& $e (& $m $Record 'id'))</dd></div><div><dt>Primair domein</dt><dd>$(& $e $model.Domain)</dd></div>"
    & $add "<div><dt>Tenant-ID</dt><dd class=`"mono`">$(if ($tenantId) { & $e $tenantId } else { '&ndash;' })</dd></div><div><dt>Classificatie</dt><dd>Vertrouwelijk, alleen voor de opdrachtgever</dd></div><div><dt>Gemaakt met</dt><dd>JorShell $(& $e (& $m $Record 'version'))</dd></div></dl>"
    & $add $partialNote
    & $add "<p class=`"cover-by`">$(if ($model.Style.CompanyName) { "Opgesteld door $(& $e $model.Style.CompanyName)" } else { 'Opgesteld met JorShell' }). Alleen-lezen assessment: er is niets gewijzigd in de tenant.</p></div></div></header>"

    # Navigation in the browser: the chapters and the categories with their score.
    if (-not $Print) {
        & $add '<div class="layout"><nav class="toc" aria-label="Inhoud"><p class="toc-label">Inhoud</p><ol>'
        for ($i = 0; $i -lt $chapters.Count; $i++) {
            & $add "<li><a href=`"#$($chapters[$i][0])`"><span class=`"n`">$(if ($i -eq $chapters.Count - 1) { 'A' } else { '{0:00}' -f ($i + 1) })</span><span>$($chapters[$i][1])</span></a>"
            if ($chapters[$i][0] -eq 'bevindingen' -and $categories.Count -gt 0) {
                & $add '<ol class="sub">'
                foreach ($category in $categories) { & $add "<li><a href=`"#cat-$(& $e $category.key)`"><span>$(& $e $category.name)</span><b style=`"color:$(Get-JorScoreColor $category.score)`">$(if ($null -ne $category.score) { $category.score } else { '&ndash;' })</b></a></li>" }
                & $add '</ol>'
            }
            & $add '</li>'
        }
        & $add '</ol></nav>'
    }
    & $add '<main>'

    # 01 Management summary.
    $lead = if ($null -ne $score) { "De tenant scoort <strong>$score van 100</strong>: $($band.ToLowerInvariant()). " } else { 'Er is geen score: geen enkele controle kon worden beoordeeld. ' }
    $lead += "Van de $total controles $(if ($failOpen -eq 1) { 'staat' } else { 'staan' }) er <strong>$failOpen</strong> op niet in orde en <strong>$warningOpen</strong> op aandachtspunt"
    if ($acceptedCount -gt 0) { $lead += "; $acceptedCount $(if ($acceptedCount -eq 1) { 'risico is' } else { 'risico&#39;s zijn' }) geaccepteerd" }
    $lead += '.'
    if ($coverage) { $lead += " JorShell kon $([int]$coverage.assessed) van de $([int]$coverage.total) controles beoordelen ($(& $percent $coverage.percent))." }
    & $add (& $chapter 0 $lead)
    & $add $partialNote
    & $add "<div class=`"dash`"><div class=`"panel score-panel`">$(ConvertTo-JorSvgGauge -Score $score)<span class=`"band`" style=`"--c:$scoreColor`">$band</span><p class=`"thresholds`">80 en hoger op orde &middot; 50 tot 80 verbetering nodig &middot; onder 50 onvoldoende</p></div><div class=`"tiles`">"
    & $add (& $tile 'Controles' "$total" "$($categories.Count) categorie&euml;n$(if ($acceptedCount -gt 0) { " &middot; $acceptedCount geaccepteerd" })" '')
    & $add (& $tile 'In orde' "$passCount" 'voldoen aan de norm' $script:JorStatusColors.Pass)
    & $add (& $tile 'Aandachtspunten' "$warningOpen" 'deels in orde' $script:JorStatusColors.Warning)
    & $add (& $tile 'Niet in orde' "$failOpen" 'voldoen niet' $script:JorStatusColors.Fail)
    & $add (& $tile 'Niet beoordeeld' "$gapCount" "$naCount niet van toepassing" '#98A2B3')
    & $add (& $tile 'Dekking' "$(if ($coverage -and $null -ne $coverage.percent) { "$($coverage.percent)<small>%</small>" } else { '&ndash;' })" "$(if ($coverage) { "$([int]$coverage.assessed) van $([int]$coverage.total) beoordeeld" } else { 'niet vastgelegd' })" $accent)
    & $add '</div></div>'

    # Every check in one bar, so the reader sees the whole picture at once.
    $segments = @(
        @('Niet in orde', $failOpen, "--c:$($script:JorStatusColors.Fail)", ''), @('Aandachtspunt', $warningOpen, "--c:$($script:JorStatusColors.Warning)", ''),
        @('Geaccepteerd', $acceptedOpen, '--c:#7C8BA5', ''), @('In orde', $passCount, "--c:$($script:JorStatusColors.Pass)", ''),
        @('Niet van toepassing', $naCount, '--c:#D0D5DD', ''), @('Niet beoordeeld', $gapCount, '', 'hatch')
    )
    & $add '<div class="panel spaced"><h3>Verdeling van alle controles</h3><div class="stack" role="img" aria-label="'
    & $add ((@($segments | ForEach-Object { "$($_[0]): $($_[1])" }) -join ', ') + '">')
    foreach ($segment in $segments) {
        if ($segment[1] -gt 0 -and $total -gt 0) { & $add ('<i class="{0}" style="{1};width:{2}%"></i>' -f $segment[3], $segment[2], (100 * $segment[1] / $total).ToString('0.##', $invariant)) }
    }
    & $add '</div><ul class="legend">'
    foreach ($segment in $segments) {
        if ($segment[1] -gt 0 -or $segment[0] -in 'Niet in orde', 'Aandachtspunt', 'In orde') { & $add ('<li class="{0}" style="{1}">{2} <b>{3}</b></li>' -f $segment[3], $segment[2], $segment[0], $segment[1]) }
    }
    & $add '</ul></div>'

    # Categories against the score thresholds; open findings by severity; frameworks and trend.
    & $add '<div class="panel spaced"><h3>Score per categorie</h3><div class="rows">'
    foreach ($category in $categories) {
        $c = $category.counts
        $parts = @()
        if ([int](& $m $c 'Fail') -gt 0) { $parts += "$([int](& $m $c 'Fail')) niet in orde" }
        if ([int](& $m $c 'Warning') + [int](& $m $c 'Partial') -gt 0) { $parts += "$([int](& $m $c 'Warning') + [int](& $m $c 'Partial')) aandacht" }
        if ($parts.Count -eq 0) { $parts = @('alles in orde') }
        $name = if ($Print) { & $e $category.name } else { "<a href=`"#cat-$(& $e $category.key)`">$(& $e $category.name)</a>" }
        & $add "<div class=`"row`"><div class=`"row-label`">$name<small>$($parts -join ' &middot; ')</small></div>$(& $bar $category.score -Ticks)<div class=`"row-value`">$(if ($null -ne $category.score) { $category.score } else { '<small>n.v.t.</small>' })</div></div>"
    }
    & $add '<div class="scale-row"><span></span><div class="scale"><span style="left:0;transform:none">0</span><span style="left:50%">50</span><span style="left:80%">80</span><span style="left:100%;transform:translateX(-100%)">100</span></div><span></span></div>'
    & $add '</div></div>'

    & $add '<h3 class="section-title">De vijf belangrijkste risico&#39;s</h3><p class="section-desc">De open bevindingen met de hoogste ernst, met wat ze voor de organisatie betekenen.</p>'
    if ($model.Top.Count -eq 0) { & $add '<p class="muted">Geen openstaande risico&#39;s.</p>' }
    else {
        & $add '<ol class="top-risks">'
        $rank = 1
        foreach ($finding in $model.Top) {
            $why = [string](& $m $finding 'impact')
            if (-not $why) { $why = [string]$finding.detail }
            $link = if ($Print) { "<span class=`"id`">$(& $e $finding.id)</span>" } else { "<a class=`"id`" href=`"#$(& $e $finding.id)`">$(& $e $finding.id)</a>" }
            & $add "<li><span class=`"rank`">$rank</span><div><div class=`"risk-title`">$(& $e $finding.title) $(& $severity $finding.severity)</div><div class=`"risk-meta`">$link &middot; $(& $e $finding.category) &middot; $($script:JorStatusLabels[[string]$finding.status])</div><p><strong>Waarom dit ertoe doet:</strong> $(& $e $why)</p></div></li>"
            $rank++
        }
        & $add '</ol>'
    }

    # Open findings by severity, framework coverage and the trend, side by side.
    & $add '<div class="trio"><div class="col"><div class="panel"><h3>Open bevindingen naar ernst</h3><div class="rows compact">'
    $bySeverity = [ordered]@{}
    foreach ($key in $script:JorSeverityLabels.Keys) { $bySeverity[$key] = @($model.Open | Where-Object { $_.severity -eq $key }).Count }
    $maxSeverity = [Math]::Max(1, ($bySeverity.Values | Measure-Object -Maximum).Maximum)
    foreach ($key in $bySeverity.Keys) {
        & $add "<div class=`"row`"><div class=`"row-label`">$($script:JorSeverityLabels[$key])</div>$(& $bar (100 * $bySeverity[$key] / $maxSeverity) $script:JorSeverityColors[$key])<div class=`"row-value`">$($bySeverity[$key])</div></div>"
    }
    & $add "</div><p class=`"panel-note`">$($model.Open.Count) open, zonder geaccepteerde risico&#39;s. De balken zijn relatief ten opzichte van de grootste groep.</p></div>"
    if ($model.Frameworks.Count -gt 0) {
        & $add '<div class="panel"><h3>Framework-dekking</h3><div class="rows stacked">'
        foreach ($framework in $model.Frameworks) {
            $share = if ([int]$framework.total -gt 0) { 100 * [int]$framework.passed / [int]$framework.total } else { $null }
            & $add "<div class=`"row`"><div class=`"row-label`">$(& $e $framework.label)</div>$(& $bar $share $accent)<div class=`"row-value`">$([int]$framework.passed) <small>van $([int]$framework.total)</small></div></div>"
        }
        & $add '</div><p class="panel-note">Gecontroleerde punten in orde. Geen volledige audit: alleen de punten die JorShell controleert.</p></div>'
    }
    & $add '</div>'
    if (-not $model.Partial) {
        & $add '<div class="panel"><h3>Scoreverloop</h3>'
        if ($model.Trend.Count -ge 2) { & $add "$(ConvertTo-JorSvgTrend -Points $model.Trend -Color $accent)<p class=`"panel-note`">Laatste $($model.Trend.Count) volledige assessments van deze tenant.</p>" }
        else { & $add '<p class="panel-note">Nog geen verloop: er is geen eerder volledig assessment van deze tenant om mee te vergelijken.</p>' }
        & $add '</div>'
    }
    & $add '</div></section>'

    # 02 Action plan: a roadmap by effort, then one table per step.
    $groupText = @{
        'Snelle winst'  = 'Weinig inspanning, direct effect. Begin hier.'
        'Korte termijn' = 'Beperkte inspanning; plan deze als volgende stap.'
        'Project'       = 'Vraagt voorbereiding, afstemming of een andere werkwijze.'
        'Overig'        = 'Nog zonder inschatting van de inspanning.'
    }
    & $add (& $chapter 1 "$($model.Open.Count) open $(if ($model.Open.Count -eq 1) { 'bevinding' } else { 'bevindingen' }), gegroepeerd naar inspanning. Binnen elke stap staan ze op volgorde van ernst: de belangrijkste eerst.")
    if ($model.Plan.Count -eq 0) { & $add '<p class="muted">Geen open bevindingen.</p>' }
    else {
        & $add '<div class="roadmap">'
        $step = 0
        foreach ($group in $model.Plan.Keys) {
            $items = @($model.Plan[$group])
            $mix = foreach ($key in @('Critical', 'High', 'Medium', 'Low', 'Info')) {
                $n = @($items | Where-Object { $_.severity -eq $key }).Count
                if ($n -gt 0) { '<span class="sev" style="--c:{0}">{1} {2}</span>' -f $script:JorSeverityColors[$key], $n, $script:JorSeverityLabels[$key].ToLowerInvariant() }
            }
            $opacity = @('1', '.7', '.45', '.25')[[Math]::Min($step, 3)]
            & $add "<a class=`"road`" href=`"#plan-$step`" style=`"--o:$opacity`"><span class=`"road-step`">STAP $($step + 1)</span><span class=`"road-name`">$(& $e $group)</span><span class=`"road-count`">$($items.Count)</span><span class=`"road-desc`">$($groupText[$group])</span><span class=`"road-sev`">$($mix -join '')</span></a>"
            $step++
        }
        & $add '</div>'
        $step = 0
        foreach ($group in $model.Plan.Keys) {
            & $add "<h3 class=`"section-title`" id=`"plan-$step`">$(& $e $group) <span class=`"count`">$(@($model.Plan[$group]).Count)</span></h3><p class=`"section-desc`">$($groupText[$group])</p>"
            & $add '<table class="plan"><colgroup><col style="width:33%"><col style="width:17%"><col style="width:50%"></colgroup><thead><tr><th>Bevinding</th><th>Ernst en status</th><th>Aanbevolen actie</th></tr></thead><tbody>'
            foreach ($finding in $model.Plan[$group]) {
                $id = if ($Print) { "<span class=`"id`">$(& $e $finding.id)</span>" } else { "<a class=`"id`" href=`"#$(& $e $finding.id)`">$(& $e $finding.id)</a>" }
                & $add "<tr><td>$id<span class=`"cat-label`">$(& $e $finding.category)</span><span class=`"t`">$(& $e $finding.title)</span></td><td>$(& $severity $finding.severity)$(& $status $finding.status)</td><td>$(& $e $finding.recommendation)</td></tr>"
            }
            & $add '</tbody></table>'
            $step++
        }
    }
    & $add '</section>'

    # 03 Findings per category: open findings in full, passed checks compact, the rest with their reason.
    $findingBlock = {
        param($Finding)
        $isOpen = & $open $Finding
        $tag = if ($Print) { 'div' } else { 'details' }
        $headTag = if ($Print) { 'div' } else { 'summary' }
        $openAttr = if (-not $Print -and $isOpen) { ' open' } else { '' }
        $was = if (& $m $Finding 'defaultSeverity') { "<span class=`"was`">(was $($script:JorSeverityLabels[[string](& $m $Finding 'defaultSeverity')].ToLowerInvariant()))</span>" } else { '' }
        $exception = & $m $Finding 'exception'
        $accepted = & $model.IsAccepted $Finding
        $evidence = & $m $Finding 'evidence'
        $reference = [string]$Finding.reference
        $referenceText = ''
        if ($reference) {
            $uri = $null
            $short = if ([uri]::TryCreate($reference, [UriKind]::Absolute, [ref]$uri)) { $uri.Host + $uri.AbsolutePath.TrimEnd('/') } else { $reference }
            $referenceText = "<a href=`"$(& $e $reference)`" rel=`"noreferrer`">Documentatie van Microsoft</a><span class=`"url print-only`">$(& $e $short)</span>"
        }
        if (-not $isOpen) {
            & $add "<$tag class=`"finding compact`" id=`"$(& $e $Finding.id)`"><$headTag class=`"f-head`"><span class=`"id`">$(& $e $Finding.id)</span><span class=`"f-title`">$(& $e $Finding.title)$was</span>$(& $status $Finding.status)</$headTag><div class=`"f-body`">"
            if ($Finding.detail) { & $add "<p>$(& $e $Finding.detail)</p>" }
            if ($evidence) { & $add "<p class=`"muted`">Gemeten: $(& $e (& $m $evidence 'observed')) &middot; Verwacht: $(& $e (& $m $evidence 'expected'))</p>" }
            if ($referenceText) { & $add "<p class=`"small`">$referenceText</p>" }
            & $add "</div></$tag>"
            return
        }
        $badges = "$(& $severity $Finding.severity)$(& $status $Finding.status)$(if ($accepted) { '<span class="pill">Geaccepteerd</span>' })"
        & $add "<$tag class=`"finding`" id=`"$(& $e $Finding.id)`" style=`"--c:$(if ($accepted) { '#98A2B3' } else { $script:JorSeverityColors[[string]$Finding.severity] })`"$openAttr><$headTag class=`"f-head`"><span class=`"f-meta`"><span class=`"id`">$(& $e $Finding.id)</span> &middot; $(& $e $Finding.category)</span><span class=`"f-title`">$(& $e $Finding.title)$was</span><span class=`"f-tags`">$badges</span></$headTag><div class=`"f-body`">"
        if ($Finding.detail) { & $add "<p class=`"f-detail`">$(& $e $Finding.detail)</p>" }
        if ($evidence) { & $add "<div class=`"evidence`"><div><span class=`"lbl`">Gemeten</span><span class=`"val`">$(& $e (& $m $evidence 'observed'))</span></div><div><span class=`"lbl`">Verwacht</span><span class=`"val`">$(& $e (& $m $evidence 'expected'))</span></div></div>" }
        $impact = & $m $Finding 'impact'
        if ($impact) { & $add "<p class=`"impact`"><strong>Waarom dit ertoe doet:</strong> $(& $e $impact)</p>" }
        if ($Finding.recommendation) { & $add "<div class=`"advice`"><strong>Advies:</strong> $(& $e $Finding.recommendation)</div>" }
        if ($exception) {
            $what = if (& $m $exception 'expired') { 'Uitzondering verlopen' } else { 'Geaccepteerd risico' }
            & $add "<p class=`"accepted-note`"><strong>$what</strong> (tot en met $(& $e (& $m $exception 'until'))): $(& $e (& $m $exception 'reason'))</p>"
        }
        $foot = @()
        $effort = [string](& $m $Finding 'effort')
        if ($effortLabels.ContainsKey($effort)) { $foot += "Inspanning: $($effortLabels[$effort])" }
        $affected = [int](& $m $Finding 'affectedCount')
        if ($affected -gt 0) { $foot += "$affected getroffen $(if ($affected -eq 1) { 'object' } else { 'objecten' }) (<a href=`"#obj-$(& $e $Finding.id)`">bijlage</a>)" }
        $tags = @(& $m $Finding 'tags' | Where-Object { $_ } | ForEach-Object { "<span class=`"tag`">$(& $e (([string]$_) -replace ':', ' '))</span>" })
        if ($tags.Count -gt 0) { $foot += ($tags -join ' ') }
        if ($referenceText) { $foot += $referenceText }
        if ($foot.Count -gt 0) { & $add "<div class=`"f-foot`">$(($foot | ForEach-Object { "<span>$_</span>" }) -join '')</div>" }
        & $add "</div></$tag>"
    }
    $rankOf = { param($Finding) [array]::IndexOf(@('Critical', 'High', 'Medium', 'Low', 'Info'), [string]$Finding.severity) * 2 + $(if ($Finding.status -eq 'Fail') { 0 } else { 1 }) }
    & $add (& $chapter 2 "Alle $total controles per categorie. Open bevindingen zijn uitgewerkt met de meting, de impact en het advies; controles die in orde zijn staan compact, met wat er gemeten is.")
    $index = 0
    foreach ($category in $categories) {
        $index++
        $items = @($model.Findings | Where-Object { $_.category -eq $category.name })
        $openItems = @($items | Where-Object { & $open $_ } | Sort-Object -Property @{ Expression = { & $rankOf $_ } }, id)
        $passed = @($items | Where-Object { $_.status -eq 'Pass' })
        $skipped = @($items | Where-Object { $_.status -notin 'Fail', 'Warning', 'Partial', 'Pass' })
        $categoryCoverage = @($coverage | Where-Object { $_ } | ForEach-Object { @($_.categories) } | Where-Object { $_ -and $_.key -eq $category.key }) | Select-Object -First 1
        # The intro of a category, and every heading, stays on the page of its first finding.
        & $add "<section class=`"cat`" id=`"cat-$(& $e $category.key)`"><div class=`"keep`"><div class=`"cat-head`"><div><span class=`"eyebrow`">Categorie $index van $($categories.Count)</span><h3>$(& $e $category.name)</h3></div>"
        & $add "<div class=`"cat-score`"><b style=`"color:$(Get-JorScoreColor $category.score)`">$(if ($null -ne $category.score) { $category.score } else { 'n.v.t.' })</b>$(if ($null -ne $category.score) { '<small>/100</small>' })</div></div>"
        $c = $category.counts
        & $add "<div class=`"cat-sub`">$(& $bar $category.score -Ticks)<ul class=`"cat-counts`"><li><b>$([int](& $m $c 'Fail'))</b> niet in orde</li><li><b>$([int](& $m $c 'Warning') + [int](& $m $c 'Partial'))</b> aandachtspunt</li><li><b>$([int](& $m $c 'Pass'))</b> in orde</li><li><b>$($skipped.Count)</b> niet beoordeeld of n.v.t.</li>$(if ($categoryCoverage) { "<li>dekking <b>$(& $percent $categoryCoverage.percent)</b></li>" })</ul></div>"
        $keepOpen = $true
        foreach ($group in @(@('', $openItems, "Open bevindingen ($($openItems.Count))"), @(' class="passed-head"', $passed, "In orde ($($passed.Count))"))) {
            if ($group[1].Count -eq 0) { continue }
            if (-not $keepOpen) { & $add '<div class="keep">' }
            & $add "<h4$($group[0])>$($group[2])</h4>"
            $first = $true
            foreach ($finding in $group[1]) {
                & $findingBlock $finding
                if ($first) { & $add '</div>'; $first = $false }
            }
            $keepOpen = $false
        }
        if ($skipped.Count -gt 0) {
            if (-not $keepOpen) { & $add '<div class="keep">' }
            & $add "<h4>Niet beoordeeld of niet van toepassing ($($skipped.Count))</h4><p class=`"muted small`">Telt niet mee in de score.</p>"
            # A short table stays whole with its heading; a long one may break (its header repeats).
            if ($skipped.Count -gt 8) { & $add '</div>' }
            & $add '<table class="na-table dense"><colgroup><col style="width:11%"><col style="width:33%"><col style="width:19%"><col style="width:37%"></colgroup><thead><tr><th>Id</th><th>Controle</th><th>Status</th><th>Reden</th></tr></thead><tbody>'
            foreach ($finding in $skipped) { & $add "<tr id=`"$(& $e $finding.id)`"><td class=`"id`">$(& $e $finding.id)</td><td>$(& $e $finding.title)</td><td>$(& $status $finding.status)</td><td class=`"small muted`">$(& $e $finding.detail)</td></tr>" }
            & $add '</tbody></table>'
            if ($skipped.Count -le 8) { & $add '</div>' }
            $keepOpen = $false
        }
        if ($keepOpen) { & $add '</div>' }
        & $add '</section>'
    }
    & $add '</section>'

    # 04 Accepted risks and adjusted severities, as they were when the assessment ran.
    & $add (& $chapter 3 'Risico&#39;s die bewust zijn geaccepteerd en ernstniveaus die voor deze tenant zijn aangepast. Geaccepteerde risico&#39;s tellen niet mee in de score.' -Short:($model.Accepted.Count -eq 0 -and $model.Adjusted.Count -eq 0))
    if ($model.Accepted.Count -eq 0 -and $model.Adjusted.Count -eq 0) { & $add '<p class="muted">Geen uitzonderingen in dit assessment.</p>' }
    else {
        & $add '<table><colgroup><col style="width:11%"><col style="width:29%"><col style="width:20%"><col style="width:26%"><col style="width:14%"></colgroup><thead><tr><th>Id</th><th>Bevinding</th><th>Soort</th><th>Reden</th><th>Tot en met</th></tr></thead><tbody>'
        foreach ($finding in $model.Accepted) {
            $exception = & $m $finding 'exception'
            $kind = if (& $m $exception 'expired') { "<span class=`"st`" style=`"--c:$($script:JorStatusColors.Fail)`">Verlopen</span>" } else { '<span class="pill">Geaccepteerd</span>' }
            & $add "<tr><td class=`"id`">$(& $e $finding.id)</td><td>$(& $e $finding.title)</td><td>$kind</td><td class=`"small`">$(& $e (& $m $exception 'reason'))</td><td>$(& $e (& $m $exception 'until'))</td></tr>"
        }
        foreach ($finding in $model.Adjusted) {
            & $add "<tr><td class=`"id`">$(& $e $finding.id)</td><td>$(& $e $finding.title)</td><td>Ernst aangepast: $($script:JorSeverityLabels[[string](& $m $finding 'defaultSeverity')]) &rarr; $($script:JorSeverityLabels[[string]$finding.severity])</td><td></td><td></td></tr>"
        }
        & $add '</tbody></table>'
    }
    & $add '</section>'

    # 05 Comparison with the previous assessment.
    $comparison = $model.Comparison
    & $add (& $chapter 4 $(if ($comparison) { 'Wat er sinds het vorige assessment van deze tenant is veranderd.' } else { '' }) -Short:(-not $comparison))
    if (-not $comparison) { & $add '<p class="muted">Geen vorig assessment.</p>' }
    else {
        if ($model.NewChecks) { & $add '<p class="note">Deze versie bevat nieuwe controles; nieuwe bevindingen kunnen daardoor komen.</p>' }
        $previousScore = & $m $comparison 'previousScore'
        $parts = foreach ($part in @(@('new', 'Nieuw'), @('resolved', 'Opgelost'), @('unchanged', 'Nog open'))) { , @($part[1], @(& $m $comparison $part[0] | Where-Object { $null -ne $_ })) }
        $delta = if ($null -ne $previousScore -and $null -ne $score) { [int]$score - [int]$previousScore } else { $null }
        $deltaText = if ($null -eq $delta) { '&ndash;' } elseif ($delta -gt 0) { "<span class=`"delta-up`">+$delta</span>" } elseif ($delta -lt 0) { "<span class=`"delta-down`">$delta</span>" } else { '0' }
        & $add '<div class="compare">'
        & $add (& $tile 'Vorige score' $(if ($null -ne $previousScore) { "$previousScore<small>/100</small>" } else { '&ndash;' }) 'vorig assessment' '')
        & $add (& $tile 'Score nu' $(if ($null -ne $score) { "$score<small>/100</small>" } else { '&ndash;' }) 'dit assessment' $scoreColor)
        & $add (& $tile 'Verschil' $deltaText 'punten' '')
        & $add (& $tile 'Nieuw' "$($parts[0][1].Count)" 'nieuwe bevindingen' $script:JorStatusColors.Fail)
        & $add (& $tile 'Opgelost' "$($parts[1][1].Count)" 'sinds de vorige keer' $script:JorStatusColors.Pass)
        & $add (& $tile 'Nog open' "$($parts[2][1].Count)" 'ongewijzigd' $script:JorStatusColors.Warning)
        & $add '</div>'
        foreach ($part in $parts) {
            & $add "<h3 class=`"section-title`">$($part[0]) <span class=`"count`">$($part[1].Count)</span></h3>"
            if ($part[1].Count -gt 0) {
                & $add '<table class="dense"><colgroup><col style="width:13%"><col style="width:67%"><col style="width:20%"></colgroup><thead><tr><th>Id</th><th>Bevinding</th><th>Ernst</th></tr></thead><tbody>'
                foreach ($item in $part[1]) { & $add "<tr><td class=`"id`">$(& $e $item.id)</td><td>$(& $e $item.title)$(if (& $m $item 'accepted') { ' <span class="pill">Geaccepteerd</span>' })</td><td>$(& $severity $item.severity)</td></tr>" }
                & $add '</tbody></table>'
            }
            else { & $add '<p class="muted small">Geen.</p>' }
        }
    }
    & $add '</section>'

    # 06 Coverage: what could be judged, and why the rest could not.
    & $add (& $chapter 5 'Wat JorShell kon beoordelen, en waarom de rest niet. Controles die niet zijn beoordeeld, tellen niet mee in de score; ze zijn dus geen bewijs dat iets in orde is.')
    if (-not $coverage) {
        & $add '<p class="muted">Dit assessment is gemaakt met een versie van JorShell die de dekking nog niet vastlegde. Zie bij de bevindingen welke controles niet zijn uitgevoerd.</p>'
    }
    else {
        & $add "<p>JorShell kon $([int]$coverage.assessed) van de $([int]$coverage.total) controles beoordelen ($(& $percent $coverage.percent)). Niet beoordeelde controles tellen niet mee in de score.</p>"
        & $add '<table class="dense"><colgroup><col style="width:24%"><col style="width:11%"><col style="width:12%"><col style="width:25%"><col style="width:28%"></colgroup><thead><tr><th>Categorie</th><th class="num">Controles</th><th class="num">Beoordeeld</th><th>Dekking</th><th>Niet beoordeeld</th></tr></thead><tbody>'
        foreach ($category in @($coverage.categories | Where-Object { $null -ne $_ })) {
            $gaps = & $model.GapText $category.notAssessed
            & $add "<tr><td>$(& $e $category.name)</td><td class=`"num`">$([int]$category.total)</td><td class=`"num`">$([int]$category.assessed)</td><td><div class=`"cell-bar`">$(& $bar $category.percent $accent)<b>$(& $percent $category.percent)</b></div></td><td class=`"small`">$(if ($gaps) { & $e $gaps } else { '<span class="muted">&ndash;</span>' })</td></tr>"
        }
        & $add '</tbody></table>'
    }
    $gapFindings = @($model.Findings | Where-Object { $_.status -in $gapStatuses })
    & $add "<h3 class=`"section-title`">Niet beoordeelde controles <span class=`"count`">$($gapFindings.Count)</span></h3>"
    if ($gapFindings.Count -eq 0) { & $add '<p class="muted small">Alle controles konden worden beoordeeld.</p>' }
    else {
        & $add '<table class="na-table dense"><colgroup><col style="width:11%"><col style="width:29%"><col style="width:17%"><col style="width:17%"><col style="width:26%"></colgroup><thead><tr><th>Id</th><th>Controle</th><th>Categorie</th><th>Reden</th><th>Toelichting</th></tr></thead><tbody>'
        foreach ($finding in $gapFindings) { & $add "<tr><td class=`"id`">$(& $e $finding.id)</td><td>$(& $e $finding.title)</td><td class=`"small`">$(& $e $finding.category)</td><td>$(& $status $finding.status)</td><td class=`"small muted`">$(& $e $finding.detail)</td></tr>" }
        & $add '</tbody></table>'
    }
    & $add "<dl class=`"facts`"><div><dt>Ontbrekende licenties</dt><dd>$(if ($model.Missing.Count -gt 0) { & $e ($model.Missing -join ', ') } else { 'geen' })</dd></div><div><dt>Exchange Online</dt><dd>$(if ($model.Exchange) { 'verbonden' } else { 'niet verbonden; de Exchange-controles zijn overgeslagen' })</dd></div></dl>"
    & $add '<p class="muted small">Geen licentie: de tenant heeft de licentie niet. Geen recht: het account of de Reader-app mist een recht of rol. Overgeslagen: de dienst was niet verbonden. Niet ondersteund: de controle werkt niet voor deze tenant. Fout: een technische fout.</p>'
    & $add '</section>'

    # 07 The method: scope, how the score works, when the data was collected and the limits.
    $started = [string](& $m $Record 'startedAt')
    $finished = [string](& $m $Record 'finishedAt')
    $toLocal = {
        param([string]$Value)
        $date = [datetime]::MinValue
        if ($Value -and [datetime]::TryParse($Value, $invariant, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$date)) { $date.ToLocalTime().ToString('d MMMM yyyy HH:mm:ss', [cultureinfo]::GetCultureInfo('nl-NL')) } else { '&ndash;' }
    }
    $duration = & $m $Record 'durationMs'
    & $add (& $chapter 6 'De reikwijdte van dit assessment, hoe de score tot stand komt en wat dit rapport wel en niet zegt.')
    & $add "<dl class=`"facts`"><div><dt>Tenant</dt><dd>$(& $e $model.Client)</dd></div><div><dt>Primair domein</dt><dd>$(& $e $model.Domain)</dd></div><div><dt>Tenant-ID</dt><dd class=`"mono`">$(if ($tenantId) { & $e $tenantId } else { '&ndash;' })</dd></div>"
    & $add "<div><dt>Gestart</dt><dd>$(& $toLocal $started)</dd></div><div><dt>Afgerond</dt><dd>$(& $toLocal $finished)</dd></div><div><dt>Duur</dt><dd>$(if ($null -ne $duration) { '{0} seconden' -f [Math]::Round([double]$duration / 1000) } else { '&ndash;' })</dd></div>"
    & $add "<div><dt>Categorie&euml;n</dt><dd>$(& $e (@($categories | ForEach-Object { $_.name }) -join ', '))</dd></div><div><dt>Controles</dt><dd>$total</dd></div><div><dt>Referentie</dt><dd class=`"mono`">$(& $e (& $m $Record 'id'))</dd></div></dl>"
    & $add '<div class="prose"><h3>Methode</h3><p>JorShell leest de configuratie van de tenant uit via Microsoft Graph en, als die verbonden is, Exchange Online. Het assessment is alleen-lezen: er is niets gewijzigd in de tenant. Elke controle vergelijkt de gemeten instelling met de verwachte instelling en krijgt een status.</p>'
    & $add '<h3>Hoe de score werkt</h3><p>Elke controle weegt mee naar haar ernst. Een controle die in orde is, telt volledig; een aandachtspunt telt voor de helft; niet in orde telt niet. Controles die niet zijn beoordeeld of niet van toepassing zijn, en geaccepteerde risico&#39;s, tellen niet mee. De score per categorie werkt op dezelfde manier.</p>'
    & $add '<ul class="weights" aria-label="Gewicht per ernst">'
    foreach ($key in $script:JorSeverityLabels.Keys) { & $add "<li class=`"weight`">$(& $severity $key)<span>gewicht <b>$($script:JorSeverityWeight[$key])</b></span></li>" }
    & $add '</ul>'
    if ($model.Frameworks.Count -gt 0) {
        & $add "<h3>Frameworks</h3><p>Een deel van de controles verwijst naar een punt uit een framework. $(& $e (@($model.Frameworks | ForEach-Object { "$($_.label): $([int]$_.passed) van $([int]$_.total) gecontroleerde punten in orde" }) -join '; ')). Dit is geen volledige audit tegen het framework: alleen de punten die JorShell controleert.</p>"
    }
    & $add '<h3>Beperkingen</h3><ul><li>Dit rapport is een momentopname van de configuratie op het moment van het assessment.</li><li>Het beoordeelt alleen de punten die JorShell controleert. Het is geen volledige audit en geen certificering.</li><li>Controles zonder licentie, recht of verbinding zijn niet beoordeeld; zie hoofdstuk Dekking en beperkingen.</li><li>Uitzonderingen en aangepaste ernstniveaus zijn vastgelegd zoals ze golden toen het assessment liep.</li></ul></div>'
    & $add '</section>'

    # Appendix: affected objects, at most 25 per check.
    & $add (& $chapter 7 "Per open bevinding de getroffen objecten, ten hoogste $script:JorReportObjectLimit per controle. De volledige lijsten staan in de Excel.")
    $withObjects = @($model.Findings | Where-Object { @($_.affectedObjects).Count -gt 0 -and $_.status -in 'Fail', 'Warning', 'Partial' })
    if ($withObjects.Count -eq 0) { & $add '<p class="muted">Geen getroffen objecten.</p>' }
    foreach ($finding in $withObjects) {
        $objects = @($finding.affectedObjects | Select-Object -First $script:JorReportObjectLimit)
        & $add "<div class=`"obj-block`" id=`"obj-$(& $e $finding.id)`"><div class=`"obj-head`"><span class=`"id`">$(& $e $finding.id)</span><h3>$(& $e $finding.title)</h3>$(& $severity $finding.severity)<span class=`"count`">$([int]$finding.affectedCount)</span></div><ol class=`"objects`">"
        foreach ($object in $objects) { & $add "<li>$(& $e $object)</li>" }
        & $add '</ol>'
        if ([int]$finding.affectedCount -gt $objects.Count) { & $add "<p class=`"muted small`">Eerste $($objects.Count) van $([int]$finding.affectedCount); volledige lijst in de Excel.</p>" }
        & $add '</div>'
    }
    & $add "<p class=`"colophon`">$mark<span>Gemaakt met JorShell $(& $e (& $m $Record 'version')). Alleen-lezen assessment; er is niets gewijzigd in de tenant. Assessment $(& $e (& $m $Record 'id')).</span></p>"
    & $add "</section></main>$(if (-not $Print) { '</div>' })</body></html>"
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
        are of an older report version, removes the PDF of the old version (made again on request) and
        records the current reportVersion. Returns the record.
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
    Remove-Item -LiteralPath (Join-Path $Folder 'rapport.pdf') -Force -ErrorAction SilentlyContinue
    $record['reportVersion'] = $script:JorReportVersion
    Write-JorFileAtomic -Path $file -Text ($record | ConvertTo-Json -Depth 20)
    $record
}
