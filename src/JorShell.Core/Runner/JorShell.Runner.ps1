#Requires -Version 7.4
<#
.SYNOPSIS
    Child-process entry point: runs one whitelisted JorShell operation in a fresh pwsh process.
.DESCRIPTION
    Started by Invoke-JorChildProcess. Reads one JSON request from stdin:
        { "operation": "<command>", "parameters": { ... },
          "session": { "account": "...", "tokens": { "Graph": "...", "Exchange": "..." } } }
    The optional session holds short-lived access tokens of the user's own-account sign-in.
    They are passed to the operation as -AccessToken (SecureString per service) and -Account,
    and are never written to stdout, a file or a log.
    Protocol lines on stdout:
        ##JOR:LOG <json>     a Write-JorLog entry (streamed while running)
        ##JOR:RESULT <json>  the operation's result
        ##JOR:ERROR <json>   { "message": "..." } when the operation failed
        ##JOR:SECRET <json>  { target, name, value }: a value to show once (Write-JorSecret);
                             the caller keeps it in memory only, never in a log or file
        ##JOR:FILE <json>    { path, name }: a file the run publishes (Publish-JorRunFile)
    A failed action that already produced rows sends RESULT (the partial table) before ERROR.
    Every run gets its own process, so connections, tokens and module state never leak
    between runs or tenants. The exit code is 0 on success and 1 on failure.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)

# Operation -> allowed parameters. Anything else is refused.
$operations = @{
    'Test-JorTenantConnection' = @('Tenant', 'Role', 'SkipService')
    # One action run (private module function; checks tenant, action and parameters itself).
    'Invoke-JorActionCore'     = @('Tenant', 'Action', 'Parameters', 'Preview', 'ApprovedChange')
}
# Operations that accept session tokens (-AccessToken, -Account).
$sessionOperations = @('Test-JorTenantConnection', 'Invoke-JorActionCore')

function Write-JorRunnerMessage {
    param(
        [Parameter(Mandatory)]
        [ValidateSet('LOG', 'RESULT', 'ERROR', 'SECRET', 'FILE')]
        [string]
        $Kind,

        $Value
    )

    [Console]::Out.WriteLine('##JOR:' + $Kind + ' ' + (ConvertTo-Json -InputObject $Value -Depth 12 -Compress))
    [Console]::Out.Flush()
}

try {
    $request = [Console]::In.ReadToEnd() | ConvertFrom-Json -AsHashtable
    $operation = [string]$request['operation']
    if (-not $operations.ContainsKey($operation)) {
        throw "Onbekende of niet-toegestane bewerking '$operation'."
    }

    $module = Import-Module (Join-Path $PSScriptRoot '..' 'JorShell.Core.psd1') -Force -PassThru
    Register-JorLogHandler -Name 'JorRunner' -ScriptBlock {
        param($Entry)
        Write-JorRunnerMessage -Kind LOG -Value $Entry
    }
    & $module {
        param($Secret, $File)
        $script:JorSecretHandler = $Secret
        $script:JorFileHandler = $File
    } { param($Item) Write-JorRunnerMessage -Kind SECRET -Value $Item } { param($Item) Write-JorRunnerMessage -Kind FILE -Value $Item }

    $parameters = @{}
    $requested = $request['parameters']
    if ($requested) {
        foreach ($key in $requested.Keys) {
            if ($key -notin $operations[$operation]) {
                throw "Parameter '$key' is niet toegestaan voor $operation."
            }
            $parameters[$key] = $requested[$key]
        }
    }

    $session = $request['session']
    $request = $null
    if ($session) {
        if ($operation -notin $sessionOperations) {
            throw "$operation accepteert geen aanmeldsessie."
        }
        $tokens = @{}
        foreach ($name in @($session['tokens'].Keys)) {
            $tokens[$name] = [System.Net.NetworkCredential]::new('', [string]$session['tokens'][$name]).SecurePassword
        }
        $parameters['AccessToken'] = $tokens
        $parameters['Account'] = [string]$session['account']
        $session = $null
    }

    # Run inside the module scope, so whitelisted private functions resolve too.
    $result = & $module { param($Name, $Splat) & $Name @Splat } $operation $parameters
    Write-JorRunnerMessage -Kind RESULT -Value $result
    exit 0
}
catch {
    $partial = $_.Exception.Data['JorPartialResult']
    if ($null -ne $partial) {
        Write-JorRunnerMessage -Kind RESULT -Value $partial
    }
    Write-JorRunnerMessage -Kind ERROR -Value @{ message = $_.Exception.Message }
    exit 1
}
