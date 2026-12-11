<#
.SYNOPSIS
    The printable report of a workflow (offboarding, compromised account): one self-contained
    HTML file with the steps, key figures and lists. Dot-sourced by the report builders.
#>
param()

function ConvertTo-WorkflowReportHtml {
    <#
    .SYNOPSIS
        Builds the HTML of a workflow report: a header, the steps, cards with figures and lists.
    .PARAMETER Meta
        Lines in the top right corner: date, who ran it, ticket, version.
    .PARAMETER Cards
        Title of a key figure and its value, shown as tiles under CardsTitle.
    .PARAMETER Lists
        Title and items of each list after the cards, in order; an empty list shows 'Geen.'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Title,

        [Parameter(Mandatory)]
        [string]
        $Subtitle,

        [string[]]
        $Meta = @(),

        [Parameter(Mandatory)]
        [object[]]
        $Steps,

        [string]
        $CardsTitle,

        [System.Collections.IDictionary]
        $Cards = [ordered]@{},

        [System.Collections.IDictionary]
        $Lists = [ordered]@{},

        [string]
        $Footer
    )

    $e = { param($Value) [System.Net.WebUtility]::HtmlEncode([string]$Value) }
    $html = [System.Text.StringBuilder]::new()
    $null = $html.Append('<!DOCTYPE html><html lang="nl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>').
    Append((& $e $Title)).Append(@'
</title>
<style>
:root { color-scheme: light; }
body { font-family: "Segoe UI", system-ui, sans-serif; color: #0E1E38; margin: 0; background: #F4F6FA; }
main { max-width: 980px; margin: 0 auto; padding: 32px 24px 48px; background: #fff; }
header { display: flex; justify-content: space-between; gap: 24px; border-bottom: 3px solid #F0A830; padding-bottom: 16px; }
h1 { font-size: 22px; margin: 0 0 4px; }
h2 { font-size: 16px; margin: 28px 0 8px; color: #0E1E38; }
.muted { color: #5B6B85; font-size: 13px; }
.meta { text-align: right; font-size: 12px; color: #5B6B85; line-height: 1.6; }
table { width: 100%; border-collapse: collapse; font-size: 13px; }
th { text-align: left; font-weight: 600; color: #5B6B85; border-bottom: 1px solid #D5DCE8; padding: 6px 8px; }
td { border-bottom: 1px solid #EEF1F6; padding: 6px 8px; vertical-align: top; }
.status { font-weight: 600; white-space: nowrap; }
.s-Gelukt { color: #15803D; } .s-Overgeslagen { color: #5B6B85; } .s-Mislukt { color: #B91C1C; } .s-Gepland { color: #B45309; } .s-Niet { color: #B91C1C; }
.grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(200px, 1fr)); gap: 8px; }
.card { border: 1px solid #D5DCE8; border-radius: 6px; padding: 10px 12px; }
.card b { display: block; font-size: 18px; }
ul { margin: 4px 0; padding-left: 18px; font-size: 13px; }
footer { margin-top: 32px; font-size: 11px; color: #5B6B85; }
@media print { body { background: #fff; } main { padding: 0; } h2 { break-after: avoid; } tr { break-inside: avoid; } }
</style>
</head>
<body><main>
'@)
    $null = $html.Append('<header><div><h1>').Append((& $e $Title)).Append('</h1><div class="muted">').Append((& $e $Subtitle)).Append('</div></div><div class="meta">').
    Append((@($Meta | Where-Object { $_ } | ForEach-Object { & $e $_ }) -join '<br>')).Append('</div></header>')

    $null = $html.Append('<h2>Stappen</h2><table><thead><tr><th>Stap</th><th>Onderdeel</th><th>Status</th><th>Details</th></tr></thead><tbody>')
    foreach ($step in $Steps) {
        $class = ([string]$step.Label).Split(' ')[0]
        $null = $html.Append('<tr><td>').Append($step.Number).Append('</td><td>').Append((& $e $step.Name)).Append('</td><td class="status s-').Append($class).Append('">').
        Append((& $e $step.Label)).Append('</td><td>').Append((& $e $step.Detail)).Append('</td></tr>')
    }
    $null = $html.Append('</tbody></table>')

    if ($Cards.Count -gt 0) {
        $null = $html.Append('<h2>').Append((& $e $CardsTitle)).Append('</h2><div class="grid">')
        foreach ($name in $Cards.Keys) {
            $null = $html.Append('<div class="card"><span class="muted">').Append((& $e $name)).Append('</span><b>').Append((& $e $Cards[$name])).Append('</b></div>')
        }
        $null = $html.Append('</div>')
    }
    foreach ($name in $Lists.Keys) {
        $items = @($Lists[$name] | Where-Object { $_ })
        $null = $html.Append('<h2>').Append((& $e $name)).Append(' (').Append($items.Count).Append(')</h2>')
        if ($items.Count -eq 0) {
            $null = $html.Append('<p class="muted">Geen.</p>')
            continue
        }
        $null = $html.Append('<ul>')
        foreach ($item in $items) { $null = $html.Append('<li>').Append((& $e $item)).Append('</li>') }
        $null = $html.Append('</ul>')
    }
    $null = $html.Append('<footer>').Append((& $e $Footer)).Append(' Gemaakt door JorShell; deze pagina heeft geen externe onderdelen.</footer></main></body></html>')
    $html.ToString()
}
