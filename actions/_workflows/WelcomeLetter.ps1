<#
.SYNOPSIS
    The welcome letter of an onboarding: one self-contained, printable HTML file for the manager
    or the new employee (dot-sourced by the workflow.onboarding action). It never holds the
    password or the Temporary Access Pass: those are handed over separately.
#>
param()

function ConvertTo-WelcomeHtml {
    <#
    .SYNOPSIS
        Builds the HTML of the welcome letter.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Letter
    )

    $e = { param($Value) [System.Net.WebUtility]::HtmlEncode([string]$Value) }
    $start = if ($Letter.startDate) { ([datetime]::ParseExact($Letter.startDate, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture)).ToString('dddd d MMMM yyyy', [cultureinfo]'nl-NL') }
    $welcome = if ($Letter.company) { "Welkom bij $($Letter.company), $($Letter.firstName)" } else { "Welkom, $($Letter.firstName)" }
    $html = [System.Text.StringBuilder]::new()
    $null = $html.Append(@'
<!DOCTYPE html>
<html lang="nl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>
'@).Append((& $e "Welkom $($Letter.displayName)")).Append(@'
</title>
<style>
:root { color-scheme: light; }
body { font-family: "Segoe UI", system-ui, sans-serif; color: #0E1E38; margin: 0; background: #F4F6FA; line-height: 1.5; }
main { max-width: 760px; margin: 0 auto; padding: 40px 32px 48px; background: #fff; }
h1 { font-size: 24px; margin: 0 0 4px; border-bottom: 3px solid #F0A830; padding-bottom: 12px; }
h2 { font-size: 16px; margin: 28px 0 8px; }
table { border-collapse: collapse; font-size: 14px; }
th { text-align: left; font-weight: 600; color: #5B6B85; padding: 4px 24px 4px 0; vertical-align: top; }
td { padding: 4px 0; }
.mono { font-family: Consolas, "Cascadia Mono", monospace; }
ol, ul { font-size: 14px; padding-left: 20px; }
li { margin: 4px 0; }
.note { margin-top: 28px; border: 1px solid #D5DCE8; border-radius: 6px; padding: 10px 14px; font-size: 13px; color: #5B6B85; }
@media print { body { background: #fff; } main { padding: 0; } }
</style>
</head>
<body><main>
'@)
    $null = $html.Append('<h1>').Append((& $e $welcome)).Append('</h1>')

    $null = $html.Append('<h2>Je account</h2><table>')
    foreach ($row in @(
            @('Naam', $Letter.displayName, $false), @('Aanmeldnaam', $Letter.upn, $true), @('E-mailadres', $Letter.mail, $true),
            @('Functie', ((@($Letter.jobTitle, $Letter.department) | Where-Object { $_ }) -join ', '), $false), @('Manager', $Letter.manager, $false), @('Eerste werkdag', $start, $false))) {
        if (-not $row[1]) { continue }
        $null = $html.Append('<tr><th>').Append($row[0]).Append('</th><td').Append($(if ($row[2]) { ' class="mono"' } else { '' })).Append('>').Append((& $e $row[1])).Append('</td></tr>')
    }
    $null = $html.Append('</table>')

    $null = $html.Append('<h2>De eerste keer aanmelden</h2><ol>')
    $steps = if ($Letter.signInMethod -eq 'tap') {
        @(
            'Ga op je eerste werkdag naar https://aka.ms/mysecurityinfo en meld je aan met je aanmeldnaam.',
            'Vul de tijdelijke toegangspas in die je apart krijgt. Die werkt vanaf je eerste werkdag, een paar uur lang.',
            'Installeer de app Microsoft Authenticator op je telefoon en volg de stappen op het scherm. Daarmee meld je je voortaan veilig aan.',
            'Daarna kun je overal aan de slag, bijvoorbeeld via https://www.office.com.'
        )
    }
    else {
        @(
            'Ga naar https://www.office.com en meld je aan met je aanmeldnaam en het tijdelijke wachtwoord dat je apart krijgt.',
            'Kies een eigen wachtwoord: minstens 12 tekens, en nergens anders gebruikt.',
            'Vraagt Microsoft om meer informatie, installeer dan de app Microsoft Authenticator op je telefoon en volg de stappen. Daarmee meld je je voortaan veilig aan.'
        )
    }
    foreach ($step in $steps) { $null = $html.Append('<li>').Append((& $e $step)).Append('</li>') }
    $null = $html.Append('</ol>')

    $access = [ordered]@{
        'Teams'              = @($Letter.teams | Where-Object { $_ })
        'Gedeelde mailboxen' = @($Letter.sharedMailboxes | Where-Object { $_ })
        'Distributielijsten' = @($Letter.distributionLists | Where-Object { $_ })
    }
    $filled = @($access.Keys | Where-Object { $access[$_].Count -gt 0 })
    if ($filled.Count -gt 0) {
        $null = $html.Append('<h2>Waar je bij kunt</h2><ul>')
        foreach ($key in $filled) {
            $null = $html.Append('<li><strong>').Append($key).Append(':</strong> ').Append((& $e ($access[$key] -join ', '))).Append('</li>')
        }
        $null = $html.Append('</ul>')
    }

    $null = $html.Append('<p class="note">Je inloggegevens staan bewust niet in deze brief: je krijgt ze apart. Deel ze met niemand; ICT vraagt er nooit om. Lukt aanmelden niet, neem dan contact op met ICT of je manager.</p>')
    $null = $html.Append('</main></body></html>')
    $html.ToString()
}
