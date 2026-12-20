[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'A mock body cannot see the variables of this file; the fake process lives there.')]
param()

# The reports of the tenant assessment (spec 003, phase 3): HTML and its print version, the PDF
# through Edge, the Excel workbook, the branding in the config, and remaking old reports.
BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    $hasEdge = [bool](& (Get-Module JorShell.Core) { Find-JorEdge })
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'support' 'JorTestServer.ps1')
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force
    Import-Module (Join-Path $repoRoot 'src' 'JorShell.Server' 'JorShell.Server.psd1') -Force
    $environment = Initialize-JorTestEnvironment -Path (Join-Path $TestDrive 'env') -Seed
    $saved = @{}
    foreach ($name in 'JORSHELL_CONFIG_PATH', 'JORSHELL_DATA_PATH') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
    $env:JORSHELL_CONFIG_PATH = $environment.ConfigPath
    $env:JORSHELL_DATA_PATH = $environment.DataPath
    $fixtureId = '2026-12-13_154453'
    $fixture = Join-Path $repoRoot 'tests' 'fixtures' '0.26' 'data' 'contoso-test' 'assessments' $fixtureId 'assessment.json'
    $context = [pscustomobject]@{ Trend = @(); NewChecks = $false }

    # A record as this version writes it, from the 0.26 fixture plus the Assessment 2.0 fields.
    function Get-TestRecord([string]$Name = 'Contoso <script>alert(1)</script>') {
        $record = Get-Content -LiteralPath $fixture -Raw | ConvertFrom-Json -AsHashtable
        $record['tenant']['displayName'] = $Name
        $record['version'] = '0.33.0'
        $record['frameworks'] = @([ordered]@{ key = 'SCuBA'; label = 'CISA SCuBA'; passed = 3; total = 5 })
        $record['trend'] = @([ordered]@{ id = 'a'; startedAt = '2026-12-01T10:00:00Z'; score = 50 }, [ordered]@{ id = $record['id']; startedAt = $record['startedAt']; score = 60 })
        $first = $record['findings'] | Where-Object { $_['status'] -eq 'Fail' } | Select-Object -First 1
        $first['detail'] = '=HYPERLINK("http://evil.example","klik")'
        $first['effort'] = 'QuickWin'
        $first['impact'] = 'Een aanvaller komt zo binnen.'
        $first['tags'] = @('SCuBA:MS.AAD.1.1v1')
        $record
    }

    function Get-TestHtml([switch]$Print) {
        InModuleScope JorShell.Core -Parameters @{ R = (Get-TestRecord); C = $context; P = $Print.IsPresent } { param($R, $C, $P) ConvertTo-JorAssessmentHtml -Record $R -Context $C -Print:$P }
    }

    function Open-TestWorkbook([byte[]]$Bytes) {
        Import-Module ImportExcel
        $stream = [System.IO.MemoryStream]::new($Bytes)
        [OfficeOpenXml.ExcelPackage]::new($stream)
    }
}

AfterAll {
    foreach ($entry in $saved.GetEnumerator()) { [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value) }
}

Describe 'HTML report' {
    It 'has the chapters in order, the CSP and escaped names' {
        $html = Get-TestHtml
        # The chapter names are also in the navigation, so the order is checked on the headings.
        $order = @('Beveiligingsassessment Microsoft 365', '<h2>Managementsamenvatting', '<h2>Actieplan', '<h2>Bevindingen', '<h2>Geaccepteerde risico', '<h2>Vergelijking met het vorige assessment', '<h2>Dekking en beperkingen', '<h2>Verantwoording', '<h2>Bijlage: getroffen objecten')
        $positions = @($order | ForEach-Object { $html.IndexOf($_) })
        $positions | Should -Not -Contain -1
        ($positions | Sort-Object) | Should -Be $positions
        $html | Should -Match '<meta http-equiv="Content-Security-Policy" content="default-src ''none''; style-src ''unsafe-inline''; img-src data:; font-src data:; script-src ''unsafe-inline''">'
        $html | Should -Match 'Contoso &lt;script&gt;alert\(1\)&lt;/script&gt;'
        $html | Should -Not -Match '<script'
        $html | Should -Match 'Waarom dit ertoe doet:</strong> Een aanvaller komt zo binnen.'
        $html | Should -Match 'CISA SCuBA'
        $html | Should -Match '<details class="finding"'
        # A record from before 0.36: no coverage, said so honestly.
        $html | Should -Match 'die de dekking nog niet vastlegde'
    }

    It 'has no script in the print version, with page numbers and the client name escaped in the CSS' {
        $html = Get-TestHtml -Print
        $html | Should -Not -Match '<script|script-src|<details'
        $html | Should -Match 'counter\(page\) " van " counter\(pages\)'
        $html | Should -Match '@page :first'
        $html | Should -Not -Match 'content: "Contoso <'
    }

    It 'shows the real figures on the cover, a trend only from two assessments, and every check that was not assessed with its reason' {
        $record = Get-TestRecord
        $record['trend'] = @($record['trend'][1])
        $record['coverage'] = [ordered]@{ total = 2; assessed = 1; percent = 50; notAssessed = [ordered]@{ PermissionDenied = 1 }; categories = @() }
        $gap = $record['findings'] | Where-Object { $_['status'] -eq 'Pass' } | Select-Object -First 1
        $gap['status'] = 'PermissionDenied'
        $gap['detail'] = 'Mist de rol Security Reader.'
        $html = InModuleScope JorShell.Core -Parameters @{ R = $record; C = $context } { param($R, $C) ConvertTo-JorAssessmentHtml -Record $R -Context $C -Print }
        $fails = [int]$record['summary']['counts']['Fail']
        $html | Should -Match ('<span class="kpi-label">Niet in orde</span><span class="kpi-value">{0}</span>' -f $fails)
        $html | Should -Match 'Nog geen verloop'
        $html | Should -Not -Match '<svg class="trend"'
        $html.Substring($html.IndexOf('Niet beoordeelde controles')) | Should -Match ([regex]::Escape($gap['id']) + '</td>.*?Geen recht</span></td><td class="small muted">Mist de rol Security Reader\.')
    }

    It 'adds the company name to the cover and falls back to the default colour for an invalid accent colour' {
        @{ report = @{ companyName = 'Voorbeeld & Co'; accentColor = 'blauw' } } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $environment.ConfigPath 'jorshell.json')
        try {
            Mock -ModuleName JorShell.Core Write-JorLog { }
            { Get-JorConfig } | Should -Not -Throw
            $html = Get-TestHtml
            $html | Should -Match 'Opgesteld door Voorbeeld &amp; Co'
            $html | Should -Match '--accent: #2563EB'
            Should -Invoke -ModuleName JorShell.Core Write-JorLog -ParameterFilter { $Level -eq 'Warn' -and $Message -like '*accentColor*' } -Times 1
        }
        finally {
            Remove-Item -LiteralPath (Join-Path $environment.ConfigPath 'jorshell.json')
        }
    }
}

Describe 'Excel report' {
    It 'always has the seven sheets, also without a previous assessment or exceptions, keeps = as text and has a chart' {
        $record = Get-TestRecord
        $record['comparison'] = $null
        $bytes = InModuleScope JorShell.Core -Parameters @{ R = $record; C = $context } { param($R, $C) ConvertTo-JorAssessmentExcel -Record $R -Context $C }
        $package = Open-TestWorkbook $bytes
        try {
            @($package.Workbook.Worksheets | ForEach-Object Name) | Should -Be @('Samenvatting', 'Actieplan', 'Bevindingen', 'Getroffen objecten', 'Vergelijking', 'Uitzonderingen', 'Dekking')
            # A record from before 0.36 has no coverage.
            $package.Workbook.Worksheets['Dekking'].Cells[2, 1].Value | Should -BeLike 'Dekking niet vastgelegd*'
            $package.Workbook.Worksheets['Vergelijking'].Cells[2, 1].Value | Should -Be 'Geen vorig assessment'
            $package.Workbook.Worksheets['Uitzonderingen'].Cells[2, 1].Value | Should -Be 'Geen uitzonderingen'
            $findings = $package.Workbook.Worksheets['Bevindingen']
            $cell = @($findings.Cells | Where-Object { [string]$_.Value -like '=HYPERLINK*' })[0]
            $cell | Should -Not -BeNullOrEmpty
            $cell.Formula | Should -BeNullOrEmpty
            $package.Workbook.Worksheets['Samenvatting'].Drawings.Count | Should -BeGreaterOrEqual 1
            $findings.PrinterSettings.Orientation | Should -Be ([OfficeOpenXml.eOrientation]::Landscape)
        }
        finally {
            $package.Dispose()
        }
    }
}

Describe 'PDF' {
    It 'prints a PDF of more than one page with Edge, through a temporary folder with a space' -Skip:(-not $hasEdge) {
        $target = Join-Path $TestDrive 'map met spatie'
        $null = New-Item -ItemType Directory -Path $target -Force
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        InModuleScope JorShell.Core -Parameters @{ R = (Get-TestRecord); C = $context; P = (Join-Path $target 'rapport.pdf') } { param($R, $C, $P) ConvertTo-JorAssessmentPdf -Record $R -Path $P -Context $C }
        Write-Information "PDF in $([Math]::Round($stopwatch.Elapsed.TotalSeconds, 1)) s" -InformationAction Continue
        $bytes = [System.IO.File]::ReadAllBytes((Join-Path $target 'rapport.pdf'))
        $text = [System.Text.Encoding]::ASCII.GetString($bytes)
        $text.Substring(0, 4) | Should -Be '%PDF'
        [regex]::Matches($text, '/Type\s*/Page[^s]').Count | Should -BeGreaterThan 1
    }

    It 'says Edge is missing, and the assessment is still saved without the PDF' {
        Mock -ModuleName JorShell.Core Find-JorEdge { $null }
        Mock -ModuleName JorShell.Core Write-JorLog { }
        { InModuleScope JorShell.Core -Parameters @{ R = (Get-TestRecord); C = $context } { param($R, $C) ConvertTo-JorAssessmentPdf -Record $R -Path (Join-Path $TestDrive 'x.pdf') -Context $C } } |
            Should -Throw 'PDF maken lukte niet: Microsoft Edge niet gevonden.'
        $record = Get-TestRecord -Name 'Contoso (test)'
        $record['id'] = '2026-12-19_120000'
        $folder = InModuleScope JorShell.Core -Parameters @{ R = $record } { param($R) Save-JorAssessment -Record $R }
        foreach ($name in 'assessment.json', 'summary.json', 'rapport.html', 'rapport.xlsx') { Join-Path $folder $name | Should -Exist }
        Join-Path $folder 'rapport.pdf' | Should -Not -Exist
        (Get-Content -LiteralPath (Join-Path $folder 'assessment.json') -Raw | ConvertFrom-Json).reportVersion | Should -Be 3
        Should -Invoke -ModuleName JorShell.Core Write-JorLog -ParameterFilter { $Level -eq 'Warn' -and $Message -like '*Edge niet gevonden*' } -Times 1
    }

    It 'stops the process tree at the time limit' {
        Mock -ModuleName JorShell.Core Find-JorEdge { 'C:\Edge\msedge.exe' }
        Mock -ModuleName JorShell.Core Write-JorLog { }
        Mock -ModuleName JorShell.Core Start-JorEdgeProcess {
            $process = [pscustomobject]@{ Killed = $false }
            $process | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { $false }
            $process | Add-Member -MemberType ScriptMethod -Name Kill -Value { param($Tree) $this.Killed = $Tree }
            $global:JorTestEdgeProcess = $process
            $process
        }
        try {
            { InModuleScope JorShell.Core -Parameters @{ R = (Get-TestRecord); C = $context } { param($R, $C) ConvertTo-JorAssessmentPdf -Record $R -Path (Join-Path $TestDrive 'y.pdf') -Context $C } } |
                Should -Throw 'PDF maken lukte niet binnen 25 seconden.'
            $global:JorTestEdgeProcess.Killed | Should -BeTrue
        }
        finally {
            Remove-Variable -Name JorTestEdgeProcess -Scope Global -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Reports of older assessments through the report route' {
    It 'remakes the 0.26 reports in the new style; a failing PDF gives 500 and HTML and Excel stay available' {
        Mock -ModuleName JorShell.Core Find-JorEdge { $null }
        Mock -ModuleName JorShell.Core Write-JorLog { }
        # A PDF of the old report version is removed, not served.
        $folder = Join-Path (Get-JorTenantDataPath -Tenant 'contoso-test' -ChildPath 'assessments') $fixtureId
        Set-Content -LiteralPath (Join-Path $folder 'rapport.pdf') -Value 'oud'
        $pdf = Invoke-JorApiHandler -Name AssessmentReport -Id 'contoso-test' -AssessmentId $fixtureId -Format pdf
        $pdf.StatusCode | Should -Be 500
        $pdf.Body.error | Should -Be 'PDF maken lukte niet: Microsoft Edge niet gevonden.'
        Join-Path $folder 'rapport.pdf' | Should -Not -Exist
        (Get-Content -LiteralPath (Join-Path $folder 'assessment.json') -Raw | ConvertFrom-Json).reportVersion | Should -Be 3
        $html = Invoke-JorApiHandler -Name AssessmentReport -Id 'contoso-test' -AssessmentId $fixtureId -Format html
        $html.StatusCode | Should -Be 200
        [System.Text.Encoding]::UTF8.GetString($html.File.Bytes) | Should -Match 'Managementsamenvatting'
        (Invoke-JorApiHandler -Name AssessmentReport -Id 'contoso-test' -AssessmentId $fixtureId -Format xlsx).StatusCode | Should -Be 200
    }
}
