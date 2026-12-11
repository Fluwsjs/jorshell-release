# Reports of the tenant assessment: one self-contained HTML file and an Excel workbook.

$script:JorSeverityLabels = [ordered]@{ Critical = 'Kritiek'; High = 'Hoog'; Medium = 'Gemiddeld'; Low = 'Laag'; Info = 'Info' }
$script:JorStatusLabels = [ordered]@{ Fail = 'Niet in orde'; Warning = 'Aandachtspunt'; Pass = 'In orde'; NotApplicable = 'Niet van toepassing'; Error = 'Fout' }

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

function Get-JorScoreColor {
    <#
    .SYNOPSIS
        Color of a score: green from 80, amber from 50, red below.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        $Score
    )

    if ($null -eq $Score) { '#677E9F' }
    elseif ($Score -ge 80) { '#3CCB84' }
    elseif ($Score -ge 50) { '#F0A830' }
    else { '#F45F67' }
}

function ConvertTo-JorAssessmentHtml {
    <#
    .SYNOPSIS
        The report as one HTML file without external assets, scripts or fonts, in JorShell style.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $Record
    )

    $e = { param($Value) ConvertTo-JorHtmlText -Value $Value }
    $date = {
        param($Value)
        if (-not $Value) { return '' }
        $parsed = [datetime]::Parse([string]$Value, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)
        $parsed.ToLocalTime().ToString('d MMMM yyyy HH:mm', [cultureinfo]::GetCultureInfo('nl-NL'))
    }
    $findings = @($Record.findings)
    $summary = $Record.summary
    $html = [System.Text.StringBuilder]::new()

    $css = @'
:root { color-scheme: dark; }
* { box-sizing: border-box; }
body { margin: 0; background: #0A1730; color: #E8EEF7; font: 14px/1.5 "Segoe UI", system-ui, sans-serif; }
main { max-width: 1100px; margin: 0 auto; padding: 32px 24px 64px; }
header { display: flex; align-items: center; gap: 14px; border-bottom: 1px solid #1F3A66; padding-bottom: 18px; }
.mark { width: 40px; height: 40px; border-radius: 10px; background: #F0A830; color: #0A1730; display: grid; place-items: center; font-weight: 700; font-size: 18px; }
h1 { margin: 0; font-size: 22px; } h2 { font-size: 17px; margin: 32px 0 12px; } h3 { margin: 0; font-size: 15px; }
.muted { color: #8DA1BF; } .small { font-size: 12px; }
.grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(190px, 1fr)); gap: 12px; }
.grid.wide { grid-template-columns: repeat(auto-fill, minmax(300px, 1fr)); }
.card { background: #0E1E38; border: 1px solid #1F3A66; border-radius: 10px; padding: 14px 16px; }
.score { font-size: 34px; font-weight: 700; line-height: 1.1; }
.bar { height: 6px; border-radius: 3px; background: #183056; overflow: hidden; margin-top: 8px; } .bar > span { display: block; height: 100%; }
table { width: 100%; border-collapse: collapse; } th, td { text-align: left; padding: 7px 10px; border-bottom: 1px solid #183056; vertical-align: top; }
th { color: #8DA1BF; font-weight: 600; font-size: 12px; text-transform: uppercase; letter-spacing: .04em; }
.badge { display: inline-block; border-radius: 5px; padding: 1px 7px; font-size: 12px; font-weight: 600; white-space: nowrap; }
.s-Critical { background: #F45F6733; color: #FF9BA1; } .s-High { background: #FA8A4533; color: #FFB585; } .s-Medium { background: #F0A83033; color: #F6BE5A; }
.s-Low { background: #7CB8FF33; color: #A9D0FF; } .s-Info { background: #677E9F33; color: #B2C1D8; }
.t-Fail { color: #F45F67; } .t-Warning { color: #F0A830; } .t-Pass { color: #3CCB84; } .t-NotApplicable { color: #8DA1BF; } .t-Error { color: #FF9BA1; }
details.finding { background: #0E1E38; border: 1px solid #1F3A66; border-radius: 10px; margin: 8px 0; }
details.finding > summary { cursor: pointer; padding: 10px 14px; display: flex; gap: 10px; align-items: center; list-style: none; }
details.finding > summary::-webkit-details-marker { display: none; }
details.finding .body { padding: 0 14px 14px; border-top: 1px solid #183056; }
.id { font-family: Consolas, monospace; color: #8DA1BF; font-size: 12px; min-width: 56px; white-space: nowrap; }
.objects { max-height: 260px; overflow: auto; background: #071226; border-radius: 6px; padding: 8px 10px; font-family: Consolas, monospace; font-size: 12px; white-space: pre-wrap; }
a { color: #7CB8FF; } .grow { flex: 1; }
@media print { body { background: #fff; color: #000; } .card, details.finding { border-color: #ccc; background: #fff; } details.finding > .body { display: block; } }
'@

    $score = $summary.score
    $scoreText = if ($null -ne $score) { "$score%" } else { '-' }
    $counts = $summary.counts
    $title = 'Tenant-assessment {0}' -f $Record.tenant.displayName
    $null = $html.Append("<!DOCTYPE html>`n<html lang=`"nl`"><head><meta charset=`"utf-8`"><meta name=`"viewport`" content=`"width=device-width, initial-scale=1`">")
    $null = $html.Append("<title>$(& $e $title)</title><style>$css</style></head><body><main>")
    $null = $html.Append("<header><div class=`"mark`">J</div><div class=`"grow`"><h1>$(& $e $title)</h1>")
    $null = $html.Append("<div class=`"muted`">$(& $e $Record.tenant.primaryDomain) &middot; tenant-ID $(& $e $Record.tenant.tenantId)</div></div>")
    $null = $html.Append("<div class=`"muted small`" style=`"text-align:right`">$(& $e (& $date $Record.startedAt))<br>door $(& $e $Record.user)$(if ($Record.account) { ', als ' + (& $e $Record.account) })<br>JorShell $(& $e $Record.version)</div></header>")
    if ($Record.partial) {
        $null = $html.Append("<p class=`"muted`">Gedeeltelijk assessment: alleen $(& $e (@($Record.categories) -join ', ')).</p>")
    }
    if (-not $Record.exchange) {
        $null = $html.Append('<p class="muted">Exchange Online was niet verbonden; de Exchange-controles zijn niet uitgevoerd.</p>')
    }

    # Summary: total score, counts per status, score per category.
    $null = $html.Append('<h2>Samenvatting</h2><div class="grid">')
    $null = $html.Append("<div class=`"card`"><div class=`"muted small`">Totaalscore</div><div class=`"score`" style=`"color:$(Get-JorScoreColor $score)`">$scoreText</div>")
    if ($Record.comparison -and $null -ne $Record.comparison.previousScore -and $null -ne $score) {
        $delta = [int]$score - [int]$Record.comparison.previousScore
        $null = $html.Append("<div class=`"muted small`">vorige keer $($Record.comparison.previousScore)% ($(if ($delta -ge 0) { '+' })$delta)</div>")
    }
    $null = $html.Append('</div><div class="card small">')
    foreach ($status in $script:JorStatusLabels.Keys) {
        $null = $html.Append("<div><span class=`"t-$status`">&#9679;</span> $($script:JorStatusLabels[$status]): <strong>$($counts.$status)</strong></div>")
    }
    $null = $html.Append('</div>')
    foreach ($category in @($summary.categories)) {
        $categoryScore = $category.score
        $width = if ($null -ne $categoryScore) { $categoryScore } else { 0 }
        $null = $html.Append("<div class=`"card`"><div class=`"muted small`">$(& $e $category.name)</div><div class=`"score`" style=`"font-size:24px;color:$(Get-JorScoreColor $categoryScore)`">$(if ($null -ne $categoryScore) { "$categoryScore%" } else { '-' })</div>")
        $null = $html.Append("<div class=`"bar`"><span style=`"width:$width%;background:$(Get-JorScoreColor $categoryScore)`"></span></div>")
        $null = $html.Append("<div class=`"muted small`" style=`"margin-top:6px`">$($category.counts.Fail) niet in orde &middot; $($category.counts.Warning) aandacht</div></div>")
    }
    $null = $html.Append('</div>')

    # Comparison with the previous assessment.
    $comparison = $Record.comparison
    if ($comparison) {
        $null = $html.Append("<h2>Sinds het vorige assessment</h2><p class=`"muted`">Vergeleken met $(& $e (& $date $comparison.previousAt)).</p><div class=`"grid wide`">")
        foreach ($part in @(@('new', 'Nieuw', 't-Fail'), @('resolved', 'Opgelost', 't-Pass'), @('unchanged', 'Nog open', 't-Warning'))) {
            $items = @($comparison.($part[0]))
            $null = $html.Append("<div class=`"card`"><div class=`"muted small`">$($part[1])</div><div class=`"score $($part[2])`" style=`"font-size:24px`">$($items.Count)</div>")
            foreach ($item in ($items | Select-Object -First 8)) {
                $null = $html.Append("<div class=`"small`"><span class=`"id`">$(& $e $item.id)</span> $(& $e $item.title)</div>")
            }
            if ($items.Count -gt 8) { $null = $html.Append("<div class=`"muted small`">en nog $($items.Count - 8)</div>") }
            $null = $html.Append('</div>')
        }
        $null = $html.Append('</div>')
    }

    # Top 10 risks: open findings, most severe first.
    $open = @($findings | Where-Object { $_.status -in 'Fail', 'Warning' -and $_.severity -ne 'Info' } | Sort-Object -Property @{ Expression = { Get-JorFindingRank -Finding $_ } }, id | Select-Object -First 10)
    $null = $html.Append('<h2>Top 10 risico&#39;s</h2>')
    if ($open.Count -eq 0) {
        $null = $html.Append('<p class="muted">Geen openstaande risico&#39;s gevonden.</p>')
    }
    else {
        $null = $html.Append('<div class="card" style="padding:4px 6px"><table><tr><th>Id</th><th>Ernst</th><th>Status</th><th>Bevinding</th><th>Aanbeveling</th></tr>')
        foreach ($finding in $open) {
            $null = $html.Append("<tr><td class=`"id`"><a href=`"#$(& $e $finding.id)`">$(& $e $finding.id)</a></td><td><span class=`"badge s-$($finding.severity)`">$($script:JorSeverityLabels[[string]$finding.severity])</span></td>")
            $null = $html.Append("<td class=`"t-$($finding.status)`">$($script:JorStatusLabels[[string]$finding.status])</td><td>$(& $e $finding.title)<div class=`"muted small`">$(& $e $finding.detail)</div></td><td class=`"small`">$(& $e $finding.recommendation)</td></tr>")
        }
        $null = $html.Append('</table></div>')
    }

    # Details per category.
    foreach ($category in @($summary.categories)) {
        $null = $html.Append("<h2>$(& $e $category.name)</h2>")
        foreach ($finding in @($findings | Where-Object { $_.category -eq $category.name })) {
            $null = $html.Append("<details class=`"finding`" id=`"$(& $e $finding.id)`"$(if ($finding.status -in 'Fail', 'Warning') { ' open' })><summary>")
            $null = $html.Append("<span class=`"id`">$(& $e $finding.id)</span><span class=`"badge s-$($finding.severity)`">$($script:JorSeverityLabels[[string]$finding.severity])</span>")
            $null = $html.Append("<h3 class=`"grow`">$(& $e $finding.title)</h3><span class=`"t-$($finding.status)`">$($script:JorStatusLabels[[string]$finding.status])</span></summary><div class=`"body`">")
            if ($finding.detail) { $null = $html.Append("<p>$(& $e $finding.detail)</p>") }
            if ($finding.recommendation -and $finding.status -in 'Fail', 'Warning') {
                $null = $html.Append("<p><strong>Aanbeveling:</strong> $(& $e $finding.recommendation)</p>")
            }
            $objects = @($finding.affectedObjects)
            if ($objects.Count -gt 0) {
                $more = [int]$finding.affectedCount - $objects.Count
                $null = $html.Append("<p class=`"muted small`">Objecten ($($finding.affectedCount)):</p><div class=`"objects`">$(& $e ($objects -join "`n"))$(if ($more -gt 0) { "`n&hellip; en nog $more" })</div>")
            }
            if ($finding.reference) {
                $null = $html.Append("<p class=`"small`"><a href=`"$(& $e $finding.reference)`" rel=`"noreferrer`">Documentatie van Microsoft</a></p>")
            }
            $null = $html.Append('</div></details>')
        }
    }
    $null = $html.Append("<p class=`"muted small`" style=`"margin-top:40px`">Gemaakt met JorShell. Alleen-lezen assessment; er is niets gewijzigd in de tenant. Assessment $(& $e $Record.id).</p>")
    $null = $html.Append('</main></body></html>')
    $html.ToString()
}

function ConvertTo-JorAssessmentExcel {
    <#
    .SYNOPSIS
        The report as an .xlsx: a summary sheet, one sheet per category and, when there is a
        previous assessment, a comparison sheet. Text is never turned into a formula.
    #>
    [CmdletBinding()]
    [OutputType([byte[]])]
    param(
        [Parameter(Mandatory)]
        $Record
    )

    Import-JorDependency -Name 'ImportExcel'
    $package = [OfficeOpenXml.ExcelPackage]::new()
    $write = {
        param($Sheet, [string[]]$Header, [object[]]$Rows, [string]$TableName)
        for ($c = 0; $c -lt $Header.Count; $c++) {
            $col = $c + 1
            $Sheet.Cells[1, $col].Value = $Header[$c]
        }
        $r = 1
        foreach ($row in $Rows) {
            $r++
            for ($c = 0; $c -lt $Header.Count; $c++) {
                $col = $c + 1
                $value = $row[$c]
                # Excel cells hold at most 32767 characters.
                if ($value -is [string] -and $value.Length -gt 32000) { $value = $value.Substring(0, 32000) + ' …' }
                $Sheet.Cells[$r, $col].Value = $value
            }
        }
        $headerCount = $Header.Count
        $Sheet.Cells[1, 1, 1, $headerCount].Style.Font.Bold = $true
        if ($r -gt 1) {
            $table = $Sheet.Tables.Add($Sheet.Cells[1, 1, $r, $headerCount], $TableName)
            $table.TableStyle = [OfficeOpenXml.Table.TableStyles]::Medium2
        }
        $Sheet.View.FreezePanes(2, 1)
        $Sheet.Cells[1, 1, [Math]::Max(2, $r), $headerCount].AutoFitColumns(8, 70)
    }

    try {
        $summary = $Record.summary
        $sheet = $package.Workbook.Worksheets.Add('Samenvatting')
        $lines = [System.Collections.Generic.List[object]]::new()
        $lines.Add(@('Tenant', ('{0} ({1})' -f $Record.tenant.displayName, $Record.tenant.primaryDomain)))
        $lines.Add(@('Tenant-ID', [string]$Record.tenant.tenantId))
        $lines.Add(@('Assessment', [string]$Record.id))
        $lines.Add(@('Uitgevoerd door', ('{0} op {1}{2}' -f $Record.user, $Record.computer, $(if ($Record.account) { ", als $($Record.account)" }))))
        $lines.Add(@('Totaalscore', $(if ($null -ne $summary.score) { "$($summary.score)%" } else { '-' })))
        foreach ($status in $script:JorStatusLabels.Keys) {
            $lines.Add(@($script:JorStatusLabels[$status], [int]$summary.counts.$status))
        }
        foreach ($category in @($summary.categories)) {
            $lines.Add(@("Score $($category.name)", $(if ($null -ne $category.score) { "$($category.score)%" } else { '-' })))
        }
        if ($Record.comparison) {
            $lines.Add(@('Vergeleken met', [string]$Record.comparison.previousId))
            $lines.Add(@('Nieuw / opgelost / nog open', ('{0} / {1} / {2}' -f @($Record.comparison.new).Count, @($Record.comparison.resolved).Count, @($Record.comparison.unchanged).Count)))
        }
        $row = 0
        foreach ($line in $lines) {
            $row++
            $sheet.Cells[$row, 1].Value = $line[0]
            $sheet.Cells[$row, 1].Style.Font.Bold = $true
            $sheet.Cells[$row, 2].Value = $line[1]
        }
        $sheet.Cells[1, 1, $row, 2].AutoFitColumns(10, 80)

        $header = @('Id', 'Titel', 'Ernst', 'Status', 'Detail', 'Aanbeveling', 'Aantal objecten', 'Objecten', 'Documentatie')
        $index = 0
        foreach ($category in @($summary.categories)) {
            $index++
            $rows = [System.Collections.Generic.List[object]]::new()
            foreach ($finding in @($Record.findings | Where-Object { $_.category -eq $category.name })) {
                $rows.Add(@(
                    [string]$finding.id, [string]$finding.title, $script:JorSeverityLabels[[string]$finding.severity], $script:JorStatusLabels[[string]$finding.status],
                    [string]$finding.detail, [string]$finding.recommendation, [int]$finding.affectedCount, (@($finding.affectedObjects) -join "`n"), [string]$finding.reference
                ))
            }
            $name = ([string]$category.name -replace '[\[\]\*\?/\\:]', '')
            if ($name.Length -gt 31) { $name = $name.Substring(0, 31) }
            & $write ($package.Workbook.Worksheets.Add($name)) $header $rows.ToArray() "Bevindingen$index"
        }

        if ($Record.comparison) {
            $rows = [System.Collections.Generic.List[object]]::new()
            foreach ($part in @(@('new', 'Nieuw'), @('resolved', 'Opgelost'), @('unchanged', 'Nog open'))) {
                foreach ($item in @($Record.comparison.($part[0]))) {
                    $rows.Add(@($part[1], [string]$item.id, [string]$item.title, [string]$item.category, $script:JorSeverityLabels[[string]$item.severity],
                            $(if ($item.before) { $script:JorStatusLabels[[string]$item.before] } else { '' }), $script:JorStatusLabels[[string]$item.after]))
                }
            }
            & $write ($package.Workbook.Worksheets.Add('Vergelijking')) @('Verandering', 'Id', 'Titel', 'Categorie', 'Ernst', 'Vorige keer', 'Nu') $rows.ToArray() 'Vergelijking'
        }
        , $package.GetAsByteArray()
    }
    finally {
        $package.Dispose()
    }
}
