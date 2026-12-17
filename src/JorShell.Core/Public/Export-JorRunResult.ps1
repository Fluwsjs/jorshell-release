function Export-JorRunResult {
    <#
    .SYNOPSIS
        Exports the result of a run to CSV, Excel or JSON.
    .DESCRIPTION
        Exports all rows and all columns of the run, default columns first.
        - Csv: semicolon-separated UTF-8 with BOM, which Dutch Excel opens directly. Values that
          start with = + - @ get a leading apostrophe, so a spreadsheet never runs them as a
          formula (data from a customer tenant is not trusted).
        - Excel: one sheet 'Resultaat' as a table plus a sheet 'Run' with tenant, action, time and
          parameters. Text is always stored as text, never as a formula. Needs ImportExcel.
        - Json: an array of row objects.
        Without -Path the file is returned in memory (FileName, ContentType, Bytes), which is
        what the web app sends to the browser.
    .PARAMETER Tenant
        Tenant profile id.
    .PARAMETER RunId
        Run id.
    .PARAMETER Format
        Csv, Excel or Json.
    .PARAMETER Path
        File or folder to write to. A folder gets the default file name.
    .OUTPUTS
        System.IO.FileInfo with -Path, otherwise PSCustomObject with FileName, ContentType and Bytes.
    .EXAMPLE
        Export-JorRunResult -Tenant contoso-test -RunId 20261209-143201-ab12cd -Format Excel -Path ~\Downloads
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo], [pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^(?:_local|[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9]))$')]
        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [string]
        $RunId,

        [Parameter(Mandatory)]
        [ValidateSet('Csv', 'Excel', 'Json')]
        [string]
        $Format,

        [string]
        $Path
    )

    $folder = Get-JorRunFolder -Tenant $Tenant -RunId $RunId
    $record = Read-JorRunRecord -Folder $folder
    if (-not $record) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Run $RunId van $Tenant bestaat niet.")
    }
    $result = Get-JorRunResult -Tenant $Tenant -RunId $RunId
    if (-not $result) {
        throw [System.InvalidOperationException]::new('Deze run heeft geen resultaat om te exporteren.')
    }
    $columns = @($result.columns)
    $rows = @($result.rows)

    $started = [datetime]::Parse($record.startedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime()
    $baseName = '{0}_{1}_{2}' -f $record.tenant, $record.action, $started.ToString('yyyyMMdd-HHmm')

    switch ($Format) {
        'Csv' {
            $fileName = "$baseName.csv"
            $contentType = 'text/csv; charset=utf-8'
            $builder = [System.Text.StringBuilder]::new()
            $quote = {
                param($Value)
                $text = if ($null -eq $Value) { '' } elseif ($Value -is [bool]) { if ($Value) { 'True' } else { 'False' } } elseif ($Value -is [string]) {
                    if ($Value -match $script:JorIsoDatePattern) { ConvertTo-JorLocalDateText -Value $Value } else { $Value }
                }
                else { [string]::Format([cultureinfo]::GetCultureInfo('nl-NL'), '{0}', $Value) }
                if ($Value -is [string] -and $text -match '^[=+\-@\t\r]') {
                    $text = "'" + $text
                }
                '"' + $text.Replace('"', '""') + '"'
            }
            $null = $builder.AppendLine((($columns | ForEach-Object { & $quote $_ }) -join ';'))
            foreach ($row in $rows) {
                $null = $builder.AppendLine((($columns | ForEach-Object { & $quote $row.$_ }) -join ';'))
            }
            $bytes = [System.Text.UTF8Encoding]::new($true).GetPreamble() + [System.Text.Encoding]::UTF8.GetBytes($builder.ToString())
        }
        'Json' {
            $fileName = "$baseName.json"
            $contentType = 'application/json; charset=utf-8'
            $list = [System.Collections.Generic.List[object]]::new()
            foreach ($row in $rows) {
                $item = [ordered]@{}
                foreach ($column in $columns) { $item[$column] = $row.$column }
                $list.Add($item)
            }
            $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $list.ToArray() -Depth 4))
        }
        'Excel' {
            $fileName = "$baseName.xlsx"
            $contentType = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
            $bytes = ConvertTo-JorExcelContent -Record $record -Columns $columns -Rows $rows
        }
    }

    if (-not $Path) {
        return [pscustomobject]@{ FileName = $fileName; ContentType = $contentType; Bytes = [byte[]]$bytes }
    }
    $target = if (Test-Path -LiteralPath $Path -PathType Container) { Join-Path $Path $fileName } else { $Path }
    # .NET resolves relative paths against the process folder, not the PowerShell location.
    $fullPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($target)
    [System.IO.File]::WriteAllBytes($fullPath, [byte[]]$bytes)
    Get-Item -LiteralPath $fullPath
}
