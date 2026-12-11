<#
.SYNOPSIS
    The offboarding report: one self-contained, printable HTML file (dot-sourced by the
    workflow.offboarding action).
#>
param()

function ConvertTo-OffboardingHtml {
    <#
    .SYNOPSIS
        Builds the HTML of the offboarding report from the snapshot and the workflow steps.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Snapshot,

        [Parameter(Mandatory)]
        [object[]]
        $Steps,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Header
    )

    $e = { param($Value) [System.Net.WebUtility]::HtmlEncode([string]$Value) }
    $html = [System.Text.StringBuilder]::new()
    $null = $html.Append(@'
<!DOCTYPE html>
<html lang="nl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>
'@)
    $null = $html.Append((& $e "Offboarding $($Header.user)")).Append(@'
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
    $null = $html.Append('<header><div><h1>Offboarding ').Append((& $e $Header.displayName)).Append('</h1><div class="muted">').
    Append((& $e $Header.user)).Append(' &middot; ').Append((& $e $Header.tenant)).Append('</div></div><div class="meta">').
    Append((& $e $Header.date)).Append('<br>uitgevoerd door ').Append((& $e $Header.by))
    $request = $Snapshot.request
    if ($request -and $request.ticket) { $null = $html.Append('<br>ticket ').Append((& $e $request.ticket)) }
    if ($request -and $request.requestedBy) { $null = $html.Append('<br>aangevraagd door ').Append((& $e $request.requestedBy)) }
    if ($request -and $request.lastWorkingDay) { $null = $html.Append('<br>laatste werkdag ').Append((& $e $request.lastWorkingDay)) }
    $null = $html.Append('<br>JorShell ').Append((& $e $Header.version)).Append('</div></header>')

    $null = $html.Append('<h2>Stappen</h2><table><thead><tr><th>Stap</th><th>Onderdeel</th><th>Status</th><th>Details</th></tr></thead><tbody>')
    foreach ($step in $Steps) {
        $class = ([string]$step.Label).Split(' ')[0]
        $null = $html.Append('<tr><td>').Append($step.Number).Append('</td><td>').Append((& $e $step.Name)).Append('</td><td class="status s-').Append($class).Append('">').
        Append((& $e $step.Label)).Append('</td><td>').Append((& $e $step.Detail)).Append('</td></tr>')
    }
    $null = $html.Append('</tbody></table>')

    $list = {
        param([string]$Title, $Items)
        $items = @($Items | Where-Object { $_ })
        $null = $html.Append('<h2>').Append((& $e $Title)).Append(' (').Append($items.Count).Append(')</h2>')
        if ($items.Count -eq 0) {
            $null = $html.Append('<p class="muted">Geen.</p>')
            return
        }
        $null = $html.Append('<ul>')
        foreach ($item in $items) { $null = $html.Append('<li>').Append((& $e $item)).Append('</li>') }
        $null = $html.Append('</ul>')
    }

    $null = $html.Append('<h2>Snapshot v&oacute;&oacute;r de offboarding</h2><div class="grid">')
    foreach ($card in @(
            @('Groepen', @($Snapshot.groups).Count), @('Licenties', @($Snapshot.licenses).Count), @('Beheerrollen', @($Snapshot.roles).Count),
            @('Apparaten', @($Snapshot.devices).Count), @('MFA-methodes', @($Snapshot.authenticationMethods).Count))) {
        $null = $html.Append('<div class="card"><span class="muted">').Append($card[0]).Append('</span><b>').Append($card[1]).Append('</b></div>')
    }
    $null = $html.Append('</div>')
    & $list 'Groepen' @($Snapshot.groups | ForEach-Object { "$($_.displayName)$(if ($_.kind) { " ($($_.kind))" })" })
    & $list 'Licenties' @($Snapshot.licenses | ForEach-Object { "$($_.sku)$(if ($_.viaGroup) { ' (via groep)' })" })
    & $list 'Beheerrollen' @($Snapshot.roles | ForEach-Object { $_.displayName })
    & $list 'Eigenaar van groepen' @($Snapshot.ownedGroups | ForEach-Object { "$($_.displayName)$(if ($_.soleOwner) { ' (enige eigenaar)' })" })
    & $list 'Directe medewerkers (geef ze een nieuwe manager)' @($Snapshot.directReports | ForEach-Object { "$($_.displayName) ($($_.userPrincipalName))" })
    & $list 'Rechten op de mailbox' @($Snapshot.mailboxPermissions | ForEach-Object { "$($_.user): $($_.rights)" })
    & $list 'Rechten op gedeelde mailboxen' @($Snapshot.sharedMailboxAccess | ForEach-Object { "$($_.mailbox): $($_.rights)" })
    & $list 'Inboxregels die doorsturen' @($Snapshot.forwardingRules | ForEach-Object { "$($_.name): naar $($_.targets -join ', ')$(if ($_.external) { ' (extern)' })$(if (-not $_.enabled) { ', stond al uit' })" })
    & $list 'Apparaten' @($Snapshot.devices | ForEach-Object { "$($_.deviceName) ($($_.operatingSystem), $($_.ownerType))" })
    & $list 'MFA-methodes' @($Snapshot.authenticationMethods | ForEach-Object { $_.type })
    if ($Snapshot.mailbox) {
        $mailbox = $Snapshot.mailbox
        & $list 'Mailbox' @("Type: $($mailbox.type)", "Grootte: $($mailbox.size)", "Archief: $($mailbox.archive)", "Bewaring (litigation hold): $($mailbox.litigationHold)", $(if ($mailbox.forwarding) { "Doorsturen: $($mailbox.forwarding)" }))
    }
    $null = $html.Append('<footer>De volledige snapshot staat als snapshot.json naast dit rapport. Gemaakt door JorShell; deze pagina heeft geen externe onderdelen.</footer></main></body></html>')
    $html.ToString()
}
