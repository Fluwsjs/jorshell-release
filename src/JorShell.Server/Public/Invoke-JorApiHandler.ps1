function Invoke-JorApiHandler {
    <#
    .SYNOPSIS
        Runs one REST API handler and returns its status code and body.
    .DESCRIPTION
        The Pode routes stay thin: they pass route parameters and the parsed body here and write
        the returned body as JSON. Handlers can be tested without a running server. Unexpected
        errors become a 500 with a readable message (no stack traces to the browser).
    .PARAMETER Name
        Handler name.
    .PARAMETER Id
        Route parameter :id.
    .PARAMETER RunId
        Route parameter :runId.
    .PARAMETER AssessmentId
        Route parameter :assessmentId.
    .PARAMETER CheckId
        Route parameter :checkId of an assessment exception.
    .PARAMETER FileName
        Route parameter :name of a run file.
    .PARAMETER UserId
        Route parameter :user (UPN or object id) of the user overview.
    .PARAMETER PackageId
        Route parameter :packageId of a library package.
    .PARAMETER DossierId
        Route parameter :dossierId of an on- or offboarding dossier.
    .PARAMETER Format
        Export format (query string): csv, xlsx or json; for an assessment report pdf, html, xlsx or json.
    .PARAMETER Query
        Query string values (the audit log filters, or kind and q of a directory search).
    .PARAMETER Body
        Parsed request body.
    .OUTPUTS
        PSCustomObject with StatusCode and Body (RawJson or File for results and exports).
    .EXAMPLE
        Invoke-JorApiHandler -Name TenantList
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('TenantList', 'TenantCreate', 'TenantUpdate', 'TenantRemove', 'TenantTest', 'TenantConnection', 'TenantSignIn', 'TenantSignOut', 'TenantDiscover', 'TenantDiscoverCancel', 'CertificateList',
            'ActionList', 'RunStart', 'RunList', 'RunningList', 'RunGet', 'RunResult', 'RunExport', 'RunCancel', 'AuditList', 'DirectorySearch',
            'AssessmentList', 'AssessmentGet', 'AssessmentReport', 'AssessmentRemove', 'AssessmentExceptionList', 'AssessmentExceptionSave', 'AssessmentExceptionRemove', 'RunSecret', 'RunFile', 'RoleTemplateList', 'RoleTemplateSave', 'PackageList', 'PackageRemove', 'PackagePick', 'PackageInspect', 'UserOverview', 'ExpiringList', 'UpdateStatus', 'UpdateInstall', 'UpdateChannel', 'Restart',
            'ToolList', 'ToolRunStart', 'ToolRunList', 'ToolRunGet', 'ToolRunResult', 'ToolRunExport', 'ToolRunCancel',
            'CaseList', 'CaseCreate', 'CaseGet', 'CaseUpdate', 'CaseNote', 'CaseLink',
            'DossierList', 'DossierCreate', 'DossierUpdate', 'DossierRemove')]
        [string]
        $Name,

        [string]
        $Id,

        [string]
        $RunId,

        [string]
        $AssessmentId,

        [string]
        $CheckId,

        [string]
        $FileName,

        [string]
        $PackageId,

        [string]
        $UserId,

        [string]
        $DossierId,

        [string]
        $CaseId,

        [string]
        $Format,

        [System.Collections.IDictionary]
        $Query = @{},

        $Body
    )

    # Dossiers (/api/cases): only with its feature flag.
    if ($Name -like 'Case*') {
        if (-not (Test-JorFeature -Name cases)) {
            return New-JorApiResult -StatusCode 404 -Body @{ error = 'De werkruimte Dossiers staat uit.'; code = 'feature-off' }
        }
        if ($Name -in 'CaseGet', 'CaseUpdate', 'CaseNote', 'CaseLink' -and $CaseId -notmatch '^\d{8}-\d{6}-[0-9a-f]{6}$') {
            return New-JorApiResult -StatusCode 400 -Body @{ error = 'Ongeldig dossier-id.' }
        }
    }
    # The Toolbox (/api/tools): only with its feature flag. Tool runs use the run handlers with the
    # pseudo tenant '_local', which no tenant route accepts (the id check below refuses '_').
    if ($Name -like 'Tool*') {
        if (-not (Test-JorFeature -Name toolbox)) {
            return New-JorApiResult -StatusCode 404 -Body @{ error = 'De Toolbox staat uit.'; code = 'feature-off' }
        }
        if ($Name -ne 'ToolList') {
            $Id = '_local'
            $Name = $Name -replace '^ToolRun', 'Run'
        }
    }
    elseif ($Name -in 'TenantUpdate', 'TenantRemove', 'TenantTest', 'TenantConnection', 'TenantSignIn', 'TenantSignOut', 'RunStart', 'RunList', 'RunGet', 'RunResult', 'RunExport', 'RunCancel',
        'AssessmentList', 'AssessmentGet', 'AssessmentReport', 'AssessmentRemove', 'RunSecret', 'RunFile', 'RoleTemplateList', 'RoleTemplateSave', 'PackageRemove', 'UserOverview', 'ExpiringList',
        'AssessmentExceptionList', 'AssessmentExceptionSave', 'AssessmentExceptionRemove', 'DossierList', 'DossierCreate', 'DossierUpdate', 'DossierRemove' -and
        $Id -notmatch '^[a-zA-Z0-9-]{1,40}$') {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Ongeldig tenant-id.' }
    }
    if ($Name -in 'RunGet', 'RunResult', 'RunExport', 'RunCancel', 'RunSecret', 'RunFile' -and $RunId -notmatch '^\d{8}-\d{6}-[0-9a-f]{6}$') {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Ongeldig run-id.' }
    }
    if ($Name -in 'DossierUpdate', 'DossierRemove' -and $DossierId -notmatch '^\d{8}-\d{6}-[0-9a-f]{6}$') {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Ongeldig dossier-id.' }
    }
    if ($Name -in 'AssessmentGet', 'AssessmentReport', 'AssessmentRemove' -and $AssessmentId -notmatch '^\d{4}-\d{2}-\d{2}_\d{6}(-\d{1,2})?$') {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Ongeldig assessment-id.' }
    }
    try {
        switch ($Name) {
            'TenantList' { Invoke-JorTenantListHandler }
            'ToolList' { Invoke-JorToolListHandler }
            { $_ -like 'Case*' } { Invoke-JorCaseHandler -Name $Name -CaseId $CaseId -Query $Query -Body $Body }
            'TenantCreate' { Invoke-JorTenantSaveHandler -Body $Body }
            'TenantUpdate' { Invoke-JorTenantSaveHandler -Id $Id -Body $Body }
            'TenantRemove' { Invoke-JorTenantRemoveHandler -Id $Id -Body $Body }
            'TenantTest' { Invoke-JorTenantTestHandler -Id $Id -Body $Body }
            'TenantConnection' { Invoke-JorTenantConnectionHandler -Id $Id }
            'TenantSignIn' { Invoke-JorTenantSignInHandler -Id $Id -Body $Body }
            'TenantSignOut' { Invoke-JorTenantSignOutHandler -Id $Id }
            'TenantDiscover' { Invoke-JorTenantDiscoverHandler -Body $Body }
            'TenantDiscoverCancel' { Invoke-JorTenantDiscoverCancelHandler }
            'CertificateList' { Invoke-JorCertificateListHandler }
            'ActionList' { Invoke-JorActionListHandler }
            'RunStart' { Invoke-JorRunStartHandler -Id $Id -Body $Body }
            'RunList' { Invoke-JorRunListHandler -Id $Id }
            'RunningList' { Invoke-JorRunningListHandler }
            'RunGet' { Invoke-JorRunGetHandler -Id $Id -RunId $RunId }
            'RunResult' { Invoke-JorRunResultHandler -Id $Id -RunId $RunId }
            'RunExport' { Invoke-JorRunExportHandler -Id $Id -RunId $RunId -Format $Format }
            'RunCancel' { Invoke-JorRunCancelHandler -Id $Id -RunId $RunId }
            'AuditList' { Invoke-JorAuditListHandler -Query $Query }
            'DirectorySearch' { Invoke-JorDirectorySearchHandler -Id $Id -Query $Query }
            'AssessmentList' { Invoke-JorAssessmentListHandler -Id $Id }
            'AssessmentGet' { Invoke-JorAssessmentGetHandler -Id $Id -AssessmentId $AssessmentId }
            'AssessmentReport' { Invoke-JorAssessmentReportHandler -Id $Id -AssessmentId $AssessmentId -Format $Format }
            'AssessmentRemove' { Invoke-JorAssessmentRemoveHandler -Id $Id -AssessmentId $AssessmentId }
            'AssessmentExceptionList' { Invoke-JorAssessmentExceptionHandler -Operation List -Id $Id }
            'AssessmentExceptionSave' { Invoke-JorAssessmentExceptionHandler -Operation Save -Id $Id -CheckId $CheckId -Body $Body }
            'AssessmentExceptionRemove' { Invoke-JorAssessmentExceptionHandler -Operation Remove -Id $Id -CheckId $CheckId }
            'RunSecret' { Invoke-JorRunSecretHandler -Id $Id -RunId $RunId }
            'RunFile' { Invoke-JorRunFileHandler -Id $Id -RunId $RunId -FileName $FileName }
            'RoleTemplateList' { Invoke-JorRoleTemplateListHandler -Id $Id }
            'RoleTemplateSave' { Invoke-JorRoleTemplateSaveHandler -Id $Id -Body $Body }
            'PackageList' { Invoke-JorPackageListHandler }
            'PackagePick' { Invoke-JorPackagePickHandler }
            'PackageInspect' { Invoke-JorPackageInspectHandler -Body $Body }
            'UpdateStatus' { Invoke-JorUpdateStatusHandler -Query $Query }
            'UpdateInstall' { Invoke-JorUpdateInstallHandler }
            'UpdateChannel' { Invoke-JorUpdateChannelHandler -Body $Body }
            'Restart' { Invoke-JorRestartHandler }
            'UserOverview' { Invoke-JorUserOverviewHandler -Id $Id -UserId $UserId -Query $Query }
            'ExpiringList' { Invoke-JorExpiringListHandler -Id $Id }
            'PackageRemove' { Invoke-JorPackageRemoveHandler -Id $Id -PackageId $PackageId }
            'DossierList' { Invoke-JorDossierListHandler -Id $Id }
            'DossierCreate' { Invoke-JorDossierCreateHandler -Id $Id -Body $Body }
            'DossierUpdate' { Invoke-JorDossierUpdateHandler -Id $Id -DossierId $DossierId -Body $Body }
            'DossierRemove' { Invoke-JorDossierRemoveHandler -Id $Id -DossierId $DossierId }
        }
    }
    catch {
        Write-JorLog -Level Error -Message "API-fout in ${Name}: $($_.Exception.Message)"
        New-JorApiResult -StatusCode 500 -Body @{ error = $_.Exception.Message }
    }
}
