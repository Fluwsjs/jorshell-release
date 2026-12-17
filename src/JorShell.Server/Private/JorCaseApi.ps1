# Dossiers (/api/cases, feature flag cases): handlers over the JorShell.Cases module, which is
# imported on the first request in a server thread, not at start.

function Import-JorCasesModule {
    if (-not (Get-Command New-JorCase -ErrorAction SilentlyContinue)) {
        Import-Module (Join-Path $PSScriptRoot '..' '..' 'JorShell.Cases' 'JorShell.Cases.psd1') -Global
    }
}

function Invoke-JorCaseCommand {
    <#
    .SYNOPSIS
        Runs one Cases command and turns its errors into API answers: 400 for invalid input, 404 when missing.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [scriptblock]
        $Command,

        [int]
        $StatusCode = 200
    )

    Import-JorCasesModule
    try {
        $result = & $Command
        New-JorApiResult -StatusCode $StatusCode -Body $result
    }
    catch [System.ArgumentException] {
        New-JorApiResult -StatusCode 400 -Body @{ error = $_.Exception.Message }
    }
    catch [System.Management.Automation.ItemNotFoundException] {
        New-JorApiResult -StatusCode 404 -Body @{ error = $_.Exception.Message }
    }
    catch {
        if ($_.Exception.Message -match 'bestaat niet') { return New-JorApiResult -StatusCode 404 -Body @{ error = $_.Exception.Message } }
        throw
    }
}

function Invoke-JorCaseHandler {
    <#
    .SYNOPSIS
        GET/POST /api/cases, GET/PATCH /api/cases/:caseId, POST /api/cases/:caseId/notes and /links.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Body', Justification = 'Read by the $field scriptblock.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('CaseList', 'CaseCreate', 'CaseGet', 'CaseUpdate', 'CaseNote', 'CaseLink')]
        [string]
        $Name,

        [string]
        $CaseId,

        [System.Collections.IDictionary]
        $Query = @{},

        $Body
    )

    $field = { param($Key) Get-JorApiBodyValue -Body $Body -Name $Key }
    $given = {
        param([string[]]$Keys)
        $splat = @{}
        foreach ($key in $Keys) {
            $value = & $field $key.ToLowerInvariant()
            if ($null -ne $value) { $splat[$key] = [string]$value }
        }
        $splat
    }
    switch ($Name) {
        'CaseList' {
            $status = [string]$Query['status']
            Invoke-JorCaseCommand { [ordered]@{ cases = @(if ($status -in 'open', 'closed') { Get-JorCase -Status $status } else { Get-JorCase }) } }
        }
        'CaseCreate' {
            $splat = & $given 'Title', 'Ticket', 'Tenant', 'User', 'Device'
            Invoke-JorCaseCommand -StatusCode 201 { [ordered]@{ case = New-JorCase @splat -Confirm:$false } }
        }
        'CaseGet' { Invoke-JorCaseCommand { [ordered]@{ case = Get-JorCase -Id $CaseId } } }
        'CaseUpdate' {
            $splat = & $given 'Title', 'Ticket', 'Tenant', 'User', 'Device', 'Status'
            if ($splat.ContainsKey('Status') -and $splat['Status'] -cnotin 'open', 'closed') {
                return New-JorApiResult -StatusCode 400 -Body @{ error = "'status' moet open of closed zijn." }
            }
            Invoke-JorCaseCommand { [ordered]@{ case = Set-JorCase -Id $CaseId @splat -Confirm:$false } }
        }
        'CaseNote' {
            $text = [string](& $field 'text')
            Invoke-JorCaseCommand -StatusCode 201 { [ordered]@{ case = Add-JorCaseNote -Id $CaseId -Text $text -Confirm:$false } }
        }
        'CaseLink' {
            $kind = [string](& $field 'kind')
            if ($kind -cnotin 'run', 'toolRun', 'assessment', 'dossier') {
                return New-JorApiResult -StatusCode 400 -Body @{ error = "'kind' moet run, toolRun, assessment of dossier zijn." }
            }
            $splat = @{ Id = $CaseId; Kind = $kind; TargetId = [string](& $field 'id') }
            $tenant = [string](& $field 'tenant')
            if ($tenant) { $splat['Tenant'] = $tenant }
            Invoke-JorCaseCommand -StatusCode 201 { [ordered]@{ case = Add-JorCaseLink @splat -Confirm:$false } }
        }
    }
}
