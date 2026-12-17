function Get-JorRunResult {
    <#
    .SYNOPSIS
        Returns the result table of a finished run: its columns and rows.
    .DESCRIPTION
        Reads data/<tenant>/runs/<runId>/result.json. The columns follow the default columns of
        the manifest, then the other properties. A workflow that failed keeps the rows of its
        steps.
    .PARAMETER Tenant
        Tenant profile id.
    .PARAMETER RunId
        Run id.
    .PARAMETER Raw
        Return result.json as text (what the web app sends to the browser).
    .OUTPUTS
        PSCustomObject with columns and rows, or the JSON text with -Raw. Nothing when the run
        has no result (still running, failed or stopped).
    .EXAMPLE
        (Get-JorRunResult -Tenant contoso-test -RunId 20261209-143201-ab12cd).rows | Format-Table
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [string])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^(?:_local|[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9]))$')]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [string]
        $RunId,

        [switch]
        $Raw
    )

    $file = Join-Path (Get-JorRunFolder -Tenant $Tenant -RunId $RunId) 'result.json'
    if (-not (Test-Path -LiteralPath $file)) {
        return
    }
    $text = [System.IO.File]::ReadAllText($file, [System.Text.Encoding]::UTF8)
    if ($Raw) {
        return $text
    }
    $text | ConvertFrom-Json -DateKind String
}
