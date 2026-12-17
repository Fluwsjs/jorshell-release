<#
.SYNOPSIS
    Runs Pester tests quietly: only the failures and one summary line.
.DESCRIPTION
    For working on one part: give the test files that belong to it. The full check
    (Invoke-JorQualityCheck.ps1) runs in CI on every push. Tests run in their own pwsh process,
    so the "What if:" lines that previews write to the console can be left out.
.PARAMETER Path
    Test files or folders; default the whole tests folder.
.PARAMETER Analyzer
    Also run PSScriptAnalyzer on these files (or on src, tests and actions when Path is the default).
.EXAMPLE
    .\tests\Invoke-JorTests.ps1 tests\JorShell.Tools.Tests.ps1 -Analyzer
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0, ValueFromRemainingArguments)]
    [string[]]
    $Path = @(Join-Path $PSScriptRoot '.'),

    [switch]
    $Analyzer
)

$repoRoot = Split-Path -Parent $PSScriptRoot
$paths = @($Path | ForEach-Object { (Resolve-Path $_).Path })
$script = @'
param([string]$Paths)
$c = New-PesterConfiguration
$c.Run.Path = $Paths -split ';'
$c.Output.Verbosity = 'None'
$c.Run.PassThru = $true
$r = Invoke-Pester -Configuration $c
foreach ($test in $r.Failed) { "FOUT  $($test.ExpandedPath)`n      $($test.ErrorRecord.Exception.Message)" }
foreach ($container in $r.Containers | Where-Object Result -EQ 'Failed') { foreach ($e in $container.ErrorRecord) { "FOUT  $($container.Item): $($e.Exception.Message)" } }
"Tests: $($r.PassedCount) geslaagd, $($r.FailedCount) mislukt, $($r.SkippedCount) overgeslagen ($([int]$r.Duration.TotalSeconds) s)"
exit [int]($r.FailedCount -gt 0 -or $r.Result -ne 'Passed')
'@
$runner = Join-Path ([System.IO.Path]::GetTempPath()) ('jor-tests-' + [guid]::NewGuid().ToString('N') + '.ps1')
Set-Content -LiteralPath $runner -Value $script
try {
    & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $runner -Paths ($paths -join ';') 2>&1 |
        ForEach-Object { "$_" } | Where-Object { $_ -notmatch '^What if:' -and $_ -notmatch 'WARNING:' }
    $failed = $LASTEXITCODE -ne 0
}
finally {
    Remove-Item -LiteralPath $runner -ErrorAction SilentlyContinue
}

if ($Analyzer) {
    $targets = if ($PSBoundParameters.ContainsKey('Path')) { $paths } else { 'src', 'tests', 'actions' | ForEach-Object { Join-Path $repoRoot $_ } }
    $generated = Join-Path $repoRoot 'tests' 'out' '*'
    $findings = @(foreach ($target in $targets) {
            Invoke-ScriptAnalyzer -Path $target -Recurse -Settings (Join-Path $repoRoot 'PSScriptAnalyzerSettings.psd1') | Where-Object { $_.ScriptPath -notlike $generated }
        })
    foreach ($finding in $findings) { "PSSA  $($finding.ScriptName):$($finding.Line) $($finding.RuleName): $($finding.Message)" }
    "PSScriptAnalyzer: $($findings.Count) bevinding(en)"
    $failed = $failed -or $findings.Count -gt 0
}
if ($failed) { exit 1 }
