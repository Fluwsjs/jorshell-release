function Complete-JorRun {
    <#
    .SYNOPSIS
        Closes a registered run that will never start as failed, with its audit record.
    .DESCRIPTION
        For a run that Register-JorRun registered but that could not be handed to a run process,
        such as when the server fails to queue it. A run that has started closes itself
        (Invoke-JorRun).
    .PARAMETER Run
        The run returned by Register-JorRun.
    .PARAMETER ErrorMessage
        Why the run failed; shown in the run list and written to the audit log.
    .EXAMPLE
        Complete-JorRun -Run $run -ErrorMessage 'De run kon niet worden gestart.'
    #>
    [CmdletBinding()]
    [OutputType('JorShell.RunRecord')]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Run')]
        $Run,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $ErrorMessage
    )

    $final = Complete-JorRunRecord -State $Run.State -Status failed -ErrorMessage $ErrorMessage
    ConvertTo-JorRunRecordObject -Record $final
}
