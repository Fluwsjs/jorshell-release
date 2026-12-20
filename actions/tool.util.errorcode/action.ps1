<#
.SYNOPSIS
    Explains an error code: its parts (HRESULT), the text Windows has for it, and the advice from errorcodes.json.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'JorContext', Justification = 'Offline: the tool connects to nothing.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [ValidateLength(1, 40)]
    [string]
    $Code
)

$table = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'errorcodes.json') -Raw | ConvertFrom-Json -AsHashtable
$text = ($Code.Trim() -replace '\s', '')
$found = 0

function Get-TableHit([string]$Key) {
    # The check of a code in errorcodes.json, or nothing.
    $entry = @($table['codes'] | Where-Object { $_['code'] -eq $Key }) | Select-Object -First 1
    if (-not $entry) { return }
    $family = $table['families'][$entry['family']]
    New-JorCheckResult -Check "errorcode.$($entry['family'])" -Target $Key -Status Info `
        -Summary "$($family['name']): $($entry['title']). $($entry['advice'])" `
        -Evidence ([ordered]@{ code = $Key; family = $family['name']; title = $entry['title']; source = $family['source'] })
}

if ($text -match '^(?i)AADSTS(\d{5,7})$') {
    $key = "AADSTS$($Matches[1])"
    $hit = Get-TableHit $key
    if ($hit) { $hit }
    else {
        New-JorCheckResult -Check 'errorcode.unknown' -Target $key -Status Info `
            -Summary "$key staat niet in de lijst van JorShell. Zoek hem op in de Entra-documentatie (AADSTS-foutcodes) of in de aanmeldlogboeken; daar staat de foutcode met uitleg."
    }
    return
}

# Hexadecimal as 0x... or exactly 8 hex digits; otherwise decimal, also negative (how .NET and Intune often show it).
$value = [uint32]0
$valid = if ($text -match '^(?i)0x([0-9a-f]{1,8})$' -or $text -match '^(?i)([0-9a-f]{8})$') {
    [uint32]::TryParse($Matches[1], [System.Globalization.NumberStyles]::HexNumber, [cultureinfo]::InvariantCulture, [ref]$value)
}
elseif ($text -match '^-\d{1,10}$') {
    $signed = 0
    if ([int]::TryParse($text, [ref]$signed)) { $value = [BitConverter]::ToUInt32([BitConverter]::GetBytes($signed), 0); $true } else { $false }
}
elseif ($text -match '^\d{1,10}$') {
    [uint32]::TryParse($text, [ref]$value)
}
else { $false }
if (-not $valid) {
    throw "'$Code' is geen foutcode die JorShell kan lezen. Gebruik 0x80070005, 80070005, een decimaal getal of AADSTS50126."
}

$hex = '0x{0:X8}' -f $value
$signedValue = [BitConverter]::ToInt32([BitConverter]::GetBytes($value), 0)
$facility = ($value -shr 16) -band 0x7FF
$isError = ($value -band 0x80000000) -ne 0
$parts = if ($value -lt 0x10000) { "Win32-foutcode $value." }
else {
    $facilityName = switch ($facility) { 7 { ' (Win32)' } 36 { ' (Windows Update)' } default { '' } }
    $kind = if (($value -band 0xC0000000) -eq 0xC0000000) { 'HRESULT of NTSTATUS' } else { 'HRESULT' }
    "$kind, ernst: $(if ($isError) { 'fout' } else { 'geslaagd of waarschuwing' }), facility $facility$facilityName, code $($value -band 0xFFFF)."
}
New-JorCheckResult -Check 'errorcode.decoded' -Target $hex -Status Info -Summary "$hex = $value (met teken: $signedValue). $parts" `
    -Evidence ([ordered]@{ hex = $hex; unsigned = $value; signed = $signedValue; facility = $facility; code = $value -band 0xFFFF })

# Windows knows Win32 codes and many HRESULTs; "Unknown error (0x...)" means it does not.
$message = ([System.ComponentModel.Win32Exception]::new($signedValue).Message -replace '\s+', ' ').Trim()
if ($message -and $message -notmatch '^(Unknown error|Onbekende fout)') {
    $found++
    New-JorCheckResult -Check 'errorcode.windows' -Target $hex -Status Info -Summary "Windows: $message"
}
# A decimal number of 5 to 7 digits may also be an AADSTS code written without its prefix.
$hits = @(Get-TableHit $hex) + @(if ($text -match '^\d{5,7}$') { Get-TableHit "AADSTS$text" })
$found += $hits.Count
$hits

if ($found -eq 0) {
    New-JorCheckResult -Check 'errorcode.unknown' -Target $hex -Status Info `
        -Summary "Geen uitleg gevonden voor $hex. Bij een Win32-app in Intune is het vaak de exitcode van het installatieprogramma: zoek hem op bij de leverancier. Anders: zoek op de hexadecimale code in de documentatie van het product."
}
