function Publish-JorRunFile {
    <#
    .SYNOPSIS
        Puts a file an action made (such as a report) with its run, as a download in the web app.
    .DESCRIPTION
        The file is copied into the run folder (data/<tenant>/runs/<runId>/files/) and listed
        in the run record. The web app shows it as a download in the result panel. The original
        file stays where it is.
    .PARAMETER Path
        The file to publish.
    .PARAMETER Name
        File name to show; default the name of Path. Only letters, digits, dot, dash and
        underscore are kept.
    .EXAMPLE
        Publish-JorRunFile -Path $reportPath -Name 'offboarding-jan.html'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Path,

        [string]
        $Name
    )

    $full = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
        throw "Bestand '$full' bestaat niet."
    }
    if (-not $Name) {
        $Name = [System.IO.Path]::GetFileName($full)
    }
    if ($script:JorFileHandler) {
        & $script:JorFileHandler ([ordered]@{ path = $full; name = $Name })
    }
    elseif ($script:JorConsoleRunState) {
        $null = Add-JorRunFile -State $script:JorConsoleRunState -Path $full -Name $Name
    }
    else {
        Write-JorLog -Message "Bestand: $full"
    }
}
