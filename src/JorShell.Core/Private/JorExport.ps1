function ConvertTo-JorLocalDateText {
    <#
    .SYNOPSIS
        '2026-12-09T13:47:45Z' -> '2026-12-09 14:47:45' in local time, for exports.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Value
    )

    $date = [datetime]::MinValue
    if ([datetime]::TryParse($Value, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$date)) {
        return $date.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss', [cultureinfo]::InvariantCulture)
    }
    $Value
}

function ConvertTo-JorExcelContent {
    <#
    .SYNOPSIS
        Builds an .xlsx in memory with a result sheet (as a table) and a sheet about the run.
    .DESCRIPTION
        Cells are filled one by one through EPPlus (shipped with ImportExcel) instead of
        Export-Excel, because Export-Excel turns text that starts with '=' into a formula.
    #>
    [CmdletBinding()]
    [OutputType([byte[]])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Record,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]
        $Columns,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Rows
    )

    Import-JorDependency -Name 'ImportExcel'
    $package = [OfficeOpenXml.ExcelPackage]::new()
    try {
        $sheet = $package.Workbook.Worksheets.Add('Resultaat')
        # Note: inside [] a comma binds before +, so cell coordinates are computed first.
        $columnCount = $Columns.Count
        $lastRow = $Rows.Count + 1
        for ($c = 0; $c -lt $columnCount; $c++) {
            $col = $c + 1
            $sheet.Cells[1, $col].Value = [string]$Columns[$c]
        }
        $r = 2
        foreach ($row in $Rows) {
            for ($c = 0; $c -lt $columnCount; $c++) {
                $value = $row.($Columns[$c])
                $col = $c + 1
                $cell = $sheet.Cells[$r, $col]
                $date = [datetime]::MinValue
                if ($value -is [string] -and $value -match $script:JorIsoDatePattern -and
                    [datetime]::TryParse($value, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$date)) {
                    $cell.Value = $date.ToLocalTime()
                    $cell.Style.Numberformat.Format = 'yyyy-mm-dd hh:mm'
                }
                elseif ($value -is [string]) {
                    $cell.Value = $value
                }
                elseif ($null -ne $value) {
                    $cell.Value = $value
                }
            }
            $r++
        }
        if ($columnCount -gt 0) {
            $header = $sheet.Cells[1, 1, 1, $columnCount]
            $header.Style.Font.Bold = $true
            if ($Rows.Count -gt 0) {
                $table = $sheet.Tables.Add($sheet.Cells[1, 1, $lastRow, $columnCount], 'Resultaat')
                $table.TableStyle = [OfficeOpenXml.Table.TableStyles]::Medium2
            }
            $sheet.View.FreezePanes(2, 1)
            $sheet.Cells[1, 1, [Math]::Max(2, $lastRow), $columnCount].AutoFitColumns(8, 60)
        }

        $info = $package.Workbook.Worksheets.Add('Run')
        $parameters = $Record['parameters']
        $parameterText = if ($parameters -is [System.Collections.IDictionary] -and $parameters.Count -gt 0) {
            ($parameters.Keys | ForEach-Object { "$_ = $($parameters[$_])" }) -join '; '
        }
        else { '(geen)' }
        $lines = [ordered]@{
            'Tenant'          = '{0} ({1})' -f $Record['tenantName'], $Record['tenantDomain']
            'Tenant-ID'       = [string]$Record['tenantGuid']
            'Actie'           = '{0} ({1})' -f $Record['actionName'], $Record['action']
            'Parameters'      = $parameterText
            'Gestart'         = ConvertTo-JorLocalDateText -Value ([string]$Record['startedAt'])
            'Rijen'           = [string]$Rows.Count
            'Uitgevoerd door' = '{0} op {1}{2}' -f $Record['user'], $Record['computer'], $(if ($Record['account']) { ", als $($Record['account'])" })
            'Run-id'          = [string]$Record['runId']
        }
        $lineCount = $lines.Count
        $infoRow = 0
        foreach ($label in $lines.Keys) {
            $infoRow++
            $info.Cells[$infoRow, 1].Value = $label
            $info.Cells[$infoRow, 1].Style.Font.Bold = $true
            $info.Cells[$infoRow, 2].Value = [string]$lines[$label]
        }
        $info.Cells[1, 1, $lineCount, 2].AutoFitColumns(10, 90)
        , $package.GetAsByteArray()
    }
    finally {
        $package.Dispose()
    }
}
