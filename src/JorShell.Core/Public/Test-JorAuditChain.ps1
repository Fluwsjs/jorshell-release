function Test-JorAuditChain {
    <#
    .SYNOPSIS
        Checks the hash chain of the audit log: no line changed, removed, moved or added in between.
    .DESCRIPTION
        Walks every audit-<yyyy-MM>.jsonl file, oldest first. Lines of JorShell 0.26 and older,
        before the chain starts, have no hash and count as Legacy. After that every line must
        carry the hash of the line before it (prevHash) and its own correct hash.
        Limit: someone who can write the files can rewrite the whole chain, and removing the
        last lines leaves no trace. The chain shows tampering, it does not prevent it
        (docs/adr/0006-auditketen.md).
    .OUTPUTS
        PSCustomObject with Valid, Entries (lines in the chain), Legacy and Problems
        ({ file, line, message }).
    .EXAMPLE
        Test-JorAuditChain | Select-Object Valid, Entries, Problems
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $folder = (Get-JorConfig).AuditPath
    $problems = [System.Collections.Generic.List[object]]::new()
    $entries = 0
    $legacy = 0
    $previous = $null
    $started = $false
    $files = @(if (Test-Path -LiteralPath $folder) { Get-ChildItem -LiteralPath $folder -Filter 'audit-*.jsonl' -File | Sort-Object Name })
    foreach ($file in $files) {
        $number = 0
        foreach ($line in [System.IO.File]::ReadLines($file.FullName)) {
            $number++
            if (-not $line.Trim()) { continue }
            $problem = { param($Message) $problems.Add([pscustomobject]@{ file = $file.Name; line = $number; message = $Message }) }
            if ($line -notmatch $script:JorChainSuffix) {
                if ($started) { & $problem 'Regel zonder hash in de keten: toegevoegd of aangepast.' } else { $legacy++ }
                continue
            }
            $hash = $Matches['hash']
            $body = $Matches['body'] + '}'
            $linePrevious = if ($body -match '"prevHash":"([0-9a-f]{64})"') { $Matches[1] } else { $null }
            if ($linePrevious -ne $previous) {
                & $problem 'De keten is onderbroken: een regel ervoor is verwijderd, verplaatst of ingevoegd.'
            }
            elseif ((Get-JorAuditHash -PreviousHash $linePrevious -Body $body) -ne $hash) {
                & $problem 'Deze regel is gewijzigd: de hash klopt niet.'
            }
            $previous = $hash
            $started = $true
            $entries++
        }
    }
    [pscustomobject]@{
        Valid    = $problems.Count -eq 0
        Entries  = $entries
        Legacy   = $legacy
        Problems = $problems.ToArray()
    }
}
