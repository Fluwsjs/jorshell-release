function Add-JorJsonLine {
    <#
    .SYNOPSIS
        Appends one line to a JSONL file, safely across threads and processes.
    .DESCRIPTION
        Uses a named mutex so that parallel runs (separate processes) never interleave
        partial lines in the same file. The file is written as UTF-8 without BOM.
        With -LineFactory the line is made while the mutex is held: the audit chain reads the
        last hash and appends the next line in one step.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path,

        [string]
        $Line,

        # Called with the path under the mutex; returns the line to append.
        [scriptblock]
        $LineFactory,

        [Parameter(Mandatory)]
        [ValidatePattern('^[\w.-]+$')]
        [string]
        $MutexName
    )

    $directory = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $directory)) {
        $null = New-Item -ItemType Directory -Path $directory -Force
    }

    $mutex = [System.Threading.Mutex]::new($false, "Local\$MutexName")
    $acquired = $false
    try {
        try {
            $acquired = $mutex.WaitOne([timespan]::FromSeconds(15))
        }
        catch [System.Threading.AbandonedMutexException] {
            # A previous holder crashed; we now own the mutex and the file is still consistent
            # because each write is a single append call.
            $acquired = $true
        }
        if (-not $acquired) {
            throw "Kon geen schrijftoegang krijgen tot '$Path' (time-out na 15 seconden)."
        }
        if ($LineFactory) { $Line = & $LineFactory $Path }
        if (-not $Line) { throw 'Add-JorJsonLine: geen regel om toe te voegen.' }
        [System.IO.File]::AppendAllText($Path, $Line + "`n", [System.Text.UTF8Encoding]::new($false))
    }
    finally {
        if ($acquired) {
            $mutex.ReleaseMutex()
        }
        $mutex.Dispose()
    }
}
