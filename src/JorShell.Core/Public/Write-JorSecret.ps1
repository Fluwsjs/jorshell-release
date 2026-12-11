function Write-JorSecret {
    <#
    .SYNOPSIS
        Shows a secret value of a run (such as a temporary password) once, without logging it.
    .DESCRIPTION
        The value never goes to Write-JorLog, the run log, the run record, the result table or
        the audit log.
        - In the web app the run process hands it to the server, which keeps it in memory. The
          browser can fetch it once; after that, or after an hour, it is gone.
        - In the console it is written to the host once.
        Use it only for values the operator must pass on, such as the temporary password of a
        new account. Never call it during a WhatIf preview.
    .PARAMETER Target
        Whom the value belongs to, for example a user principal name.
    .PARAMETER Name
        What the value is, in Dutch, for example 'Tijdelijk wachtwoord'.
    .PARAMETER Value
        The secret value.
    .EXAMPLE
        Write-JorSecret -Target $upn -Name 'Tijdelijk wachtwoord' -Value $password
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'In the console the secret must reach the operator once, without entering any output stream, log or transcript of the run.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateLength(1, 300)]
        [string]
        $Target,

        [Parameter(Mandatory)]
        [ValidateLength(1, 100)]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [ValidateLength(1, 1000)]
        [string]
        $Value
    )

    if ($script:JorSecretHandler) {
        & $script:JorSecretHandler ([ordered]@{ target = $Target; name = $Name; value = $Value })
    }
    else {
        Write-Host ''
        Write-Host "$Name voor ${Target} (wordt maar één keer getoond):" -ForegroundColor Yellow
        Write-Host "    $Value" -ForegroundColor Yellow
        Write-Host ''
    }
    Write-JorLog -Message "$Name voor $Target is eenmalig getoond (niet opgeslagen)."
}
