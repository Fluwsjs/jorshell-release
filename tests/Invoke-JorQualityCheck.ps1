#Requires -Version 7.4
<#
.SYNOPSIS
    Runs the JorShell quality checks: PSScriptAnalyzer (no errors or warnings) and Pester.
.PARAMETER SkipIntegration
    Skip tests tagged Integration (they start a real server process).
.EXAMPLE
    .\tests\Invoke-JorQualityCheck.ps1
#>
[CmdletBinding()]
param(
    [switch]
    $SkipIntegration
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$settings = Join-Path $repoRoot 'PSScriptAnalyzerSettings.psd1'

$targets = @(
    Join-Path $repoRoot 'src'
    Join-Path $repoRoot 'tests'
    Join-Path $repoRoot 'setup'
    Join-Path $repoRoot 'actions'
    Join-Path $repoRoot 'assessment'
    Join-Path $repoRoot 'Start-JorShell.ps1'
) | Where-Object { Test-Path -LiteralPath $_ }

# tests/out holds generated output (the e2e environment, startup measurements), not source.
$generated = Join-Path $repoRoot 'tests' 'out' '*'
$findings = foreach ($target in $targets) {
    Invoke-ScriptAnalyzer -Path $target -Recurse -Settings $settings | Where-Object { $_.ScriptPath -notlike $generated }
}

if ($findings) {
    $findings | Sort-Object ScriptName, Line | Format-Table Severity, RuleName, ScriptName, Line, Message -AutoSize -Wrap | Out-String | Write-Output
}
else {
    Write-Output 'PSScriptAnalyzer: geen bevindingen.'
}

$pesterConfig = New-PesterConfiguration
$pesterConfig.Run.Path = Join-Path $repoRoot 'tests'
$pesterConfig.Run.PassThru = $true
$pesterConfig.Output.Verbosity = 'Normal'
if ($SkipIntegration) {
    $pesterConfig.Filter.ExcludeTag = @('Integration')
}
$result = Invoke-Pester -Configuration $pesterConfig

if ($findings -or $result.FailedCount -gt 0) {
    throw ('Kwaliteitscontrole mislukt: {0} analyzer-bevinding(en), {1} mislukte test(s).' -f @($findings).Count, $result.FailedCount)
}
Write-Output 'Kwaliteitscontrole geslaagd.'
