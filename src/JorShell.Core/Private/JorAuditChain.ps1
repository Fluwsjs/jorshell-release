# Hash chain of the audit log (docs/adr/0006-auditketen.md). Every new line carries prevHash, the
# hash of the line before it, and ends with "hash": SHA-256 over the previous hash and the exact
# JSON text of the line without its hash. The chain runs on over the monthly files. Lines of
# JorShell 0.26 and older have no hash; the chain starts at the first line with one.
$script:JorChainSuffix = '^(?<body>.*),"hash":"(?<hash>[0-9a-f]{64})"\}$'

function Get-JorAuditHash {
    <#
    .SYNOPSIS
        The hash of one audit line: SHA-256 (hex) over the previous hash and the line's JSON text.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]
        $PreviousHash,

        [Parameter(Mandatory)]
        [string]
        $Body
    )

    $bytes = [System.Text.Encoding]::UTF8.GetBytes("$PreviousHash`n$Body")
    [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
}

function ConvertTo-JorChainedLine {
    <#
    .SYNOPSIS
        The JSON line of an audit record with its hash appended as the last field.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Body,

        [AllowNull()]
        [AllowEmptyString()]
        [string]
        $PreviousHash
    )

    $hash = Get-JorAuditHash -PreviousHash $PreviousHash -Body $Body
    $Body.Substring(0, $Body.Length - 1) + ',"hash":"' + $hash + '"}'
}

function Get-JorAuditChainHead {
    <#
    .SYNOPSIS
        The hash of the last line in the audit log, or $null when the chain has not started yet.
    .DESCRIPTION
        Looks at the last line of the given month file, or else of the newest earlier month file.
        Call it with the audit mutex held.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $File
    )

    $folder = Split-Path -Parent $File
    $candidates = @(if (Test-Path -LiteralPath $folder) {
            Get-ChildItem -LiteralPath $folder -Filter 'audit-*.jsonl' -File | Where-Object { $_.Name -le (Split-Path -Leaf $File) } | Sort-Object Name -Descending
        })
    foreach ($candidate in $candidates) {
        $last = Get-JorLastLine -Path $candidate.FullName
        if ($null -eq $last) { continue }
        if ($last -match $script:JorChainSuffix) { return $Matches['hash'] }
        return $null
    }
    $null
}

function Get-JorLastLine {
    <#
    .SYNOPSIS
        The last non-empty line of a text file, read from its end; $null for an empty file.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path
    )

    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $size = [Math]::Min($stream.Length, 1MB)
        if ($size -eq 0) { return $null }
        $null = $stream.Seek(-$size, [System.IO.SeekOrigin]::End)
        $buffer = [byte[]]::new($size)
        $read = 0
        while ($read -lt $size) { $read += $stream.Read($buffer, $read, $size - $read) }
        $lines = [System.Text.Encoding]::UTF8.GetString($buffer).Split("`n") | Where-Object { $_.Trim() }
        if (@($lines).Count -eq 0) { return $null }
        @($lines)[-1].TrimEnd("`r")
    }
    finally {
        $stream.Dispose()
    }
}
