function Get-JorAuditEntry {
    <#
    .SYNOPSIS
        Reads records from the JorShell audit log.
    .DESCRIPTION
        Reads the monthly audit-<yyyy-MM>.jsonl files, oldest first, and returns the records
        as objects. Damaged lines are skipped with a warning. Every record gets a Kind:
        - Read     a run of an action that only reads
        - Preview  a WhatIf preview of an action that changes
        - Change   the execution of an action that changes (or a refused attempt)
        - Admin    JorShell itself: tenant profiles, sign-ins, exports
    .PARAMETER Tenant
        Only records for this tenant profile id.
    .PARAMETER Action
        Only records for this action id.
    .PARAMETER From
        Only records at or after this moment.
    .PARAMETER To
        Only records at or before this moment.
    .PARAMETER Result
        Only records with one of these results (Success, Failed, Cancelled, Blocked).
    .PARAMETER Kind
        Only records of these kinds (Read, Preview, Change, Admin).
    .PARAMETER Search
        Only records whose action, user, computer, tenant, run id, detail or parameter values
        contain this text (so a UPN finds the runs that were about that user).
    .PARAMETER Last
        Return only the newest N matching records.
    .EXAMPLE
        Get-JorAuditEntry -Tenant contoso-test -Kind Change -Last 20
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]
        $Tenant,

        [string]
        $Action,

        [datetime]
        $From,

        [datetime]
        $To,

        [ValidateSet('Success', 'Failed', 'Cancelled', 'Blocked')]
        [string[]]
        $Result,

        [ValidateSet('Read', 'Preview', 'Change', 'Admin')]
        [string[]]
        $Kind,

        [string]
        $Search,

        [ValidateRange(1, 1000000)]
        [int]
        $Last
    )

    $auditPath = (Get-JorConfig).AuditPath
    if (-not (Test-Path -LiteralPath $auditPath)) {
        return
    }

    $files = Get-ChildItem -LiteralPath $auditPath -Filter 'audit-*.jsonl' -File | Sort-Object Name
    if ($PSBoundParameters.ContainsKey('From')) {
        $firstMonth = 'audit-{0}.jsonl' -f $From.ToUniversalTime().ToString('yyyy-MM')
        $files = $files | Where-Object { $_.Name -ge $firstMonth }
    }

    $fromUtc = if ($PSBoundParameters.ContainsKey('From')) { $From.ToUniversalTime() } else { [datetime]::MinValue }
    $toUtc = if ($PSBoundParameters.ContainsKey('To')) { $To.ToUniversalTime() } else { [datetime]::MaxValue }
    $needle = if ($Search) { $Search.Trim() } else { '' }
    # Parsing a line is the slow part (about 0.6 ms), so first check text a match must contain in the raw
    # JSON. Only text that ConvertTo-Json writes as is (no quote, backslash or control character) qualifies.
    $mustContain = @($Tenant, $Action, $needle | Where-Object { $_ -and $_ -notmatch '["\\\p{Cc}]' })

    $entries = foreach ($file in $files) {
        $lineNumber = 0
        foreach ($line in [System.IO.File]::ReadLines($file.FullName)) {
            $lineNumber++
            if ([string]::IsNullOrWhiteSpace($line)) {
                continue
            }
            $missing = $false
            foreach ($text in $mustContain) {
                $missing = $missing -or $line.IndexOf($text, [System.StringComparison]::OrdinalIgnoreCase) -lt 0
            }
            if ($missing) {
                continue
            }
            try {
                $record = $line | ConvertFrom-Json -DateKind Utc
            }
            catch {
                Write-Warning ("Beschadigde regel {0} in {1} overgeslagen." -f $lineNumber, $file.Name)
                continue
            }
            if ($Tenant -and $record.tenant -ne $Tenant) { continue }
            if ($Action -and $record.action -ne $Action) { continue }
            $timestamp = [datetime]$record.timestamp
            if ($timestamp -lt $fromUtc -or $timestamp -gt $toUtc) { continue }
            if ($Result -and $Result -notcontains [string]$record.result) { continue }

            $risk = [string](Get-JorMemberValue -InputObject $record -Name 'risk')
            $recordKind = if ([string]$record.action -like 'jorshell.*') { 'Admin' }
            elseif ($record.whatIf -eq $true) { 'Preview' }
            elseif ($risk -in 'change', 'destructive') { 'Change' }
            else { 'Read' }
            if ($Kind -and $Kind -notcontains $recordKind) { continue }
            if ($needle) {
                $parameters = Get-JorMemberValue -InputObject $record -Name 'parameters'
                $parameterText = if ($parameters) { $parameters | ConvertTo-Json -Compress -Depth 4 -WarningAction Ignore } else { '' }
                $haystack = @($record.action, $record.user, $record.computer, $record.tenant, $record.runId, (Get-JorMemberValue -InputObject $record -Name 'detail'), $parameterText) -join "`n"
                if ($haystack.IndexOf($needle, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
            }
            # The hash chain is for Test-JorAuditChain, not for the people reading the log.
            $record.PSObject.Properties.Remove('prevHash')
            $record.PSObject.Properties.Remove('hash')
            $record | Add-Member -NotePropertyName 'kind' -NotePropertyValue $recordKind -Force -PassThru
        }
    }

    if ($PSBoundParameters.ContainsKey('Last')) {
        $entries | Select-Object -Last $Last
    }
    else {
        $entries
    }
}
