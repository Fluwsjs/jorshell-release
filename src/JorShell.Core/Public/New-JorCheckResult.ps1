function New-JorCheckResult {
    <#
    .SYNOPSIS
        One result of a diagnosis: what was checked, the verdict and what was found, in plain language.
    .DESCRIPTION
        Tools and checks (manifest output.type 'checks') return these objects. JorShell stores
        them in the run result and also shows them as rows (Status, Check, Samenvatting, Doel), so
        the result table, the exports and the run history work for them as they do for actions.
        Evidence holds the raw data for "Technische details". Secret-looking keys are masked, and
        evidence larger than 32 KB as JSON is replaced by a note, so a result stays small.
    .PARAMETER Check
        Id of the check, for example 'dns.resolve'.
    .PARAMETER Target
        What was checked, for example 'mail.contoso.nl'.
    .PARAMETER Status
        Pass, Warning, Fail, Error or Info.
    .PARAMETER Summary
        What was found, in plain Dutch, for a servicedesk employee.
    .PARAMETER Evidence
        Raw data (a dictionary or object).
    .PARAMETER DurationMs
        How long the check took.
    .OUTPUTS
        JorShell.CheckResult
    .EXAMPLE
        New-JorCheckResult -Check 'dns.resolve' -Target 'mail.contoso.nl' -Status Pass -Summary 'mail.contoso.nl verwijst naar 1 adres.' -Evidence @{ addresses = @('52.1.2.3') }
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory object only.')]
    [OutputType('JorShell.CheckResult')]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9]+(\.[a-z0-9-]+){0,4}$')]
        [string]
        $Check,

        [Parameter(Mandatory)]
        [ValidateLength(1, 512)]
        [string]
        $Target,

        [Parameter(Mandatory)]
        [ValidateSet('Pass', 'Warning', 'Fail', 'Error', 'Info')]
        [string]
        $Status,

        [Parameter(Mandatory)]
        [ValidateLength(1, 1000)]
        [string]
        $Summary,

        [AllowNull()]
        $Evidence,

        [ValidateRange(0, [int]::MaxValue)]
        [int]
        $DurationMs = 0
    )

    $safe = if ($null -eq $Evidence) { $null } else { ConvertTo-JorRedactedValue -InputObject $Evidence }
    if ($null -ne $safe) {
        $size = [System.Text.Encoding]::UTF8.GetByteCount((ConvertTo-Json -InputObject $safe -Depth 10 -Compress))
        if ($size -gt 32KB) {
            $safe = [ordered]@{ ingekort = $true; message = "De ruwe gegevens waren $([math]::Round($size / 1KB)) KB en zijn niet bewaard (maximaal 32 KB)." }
        }
    }
    [pscustomobject][ordered]@{
        PSTypeName = 'JorShell.CheckResult'
        check      = $Check
        target     = $Target
        status     = (Get-Culture).TextInfo.ToTitleCase($Status.ToLowerInvariant())
        summary    = $Summary
        evidence   = $safe
        durationMs = $DurationMs
    }
}
