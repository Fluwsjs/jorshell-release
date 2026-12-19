@{
    RootModule           = 'JorShell.Server.psm1'
    ModuleVersion        = '0.4.0'
    GUID                 = 'f4621e9e-7805-4447-8fd6-92f7e5a1eda5'
    Author               = 'Jordy'
    CompanyName          = 'JorShell'
    Copyright            = '(c) Jordy. All rights reserved.'
    Description          = 'JorShell web shell: Pode server that exposes the JorShell modules over a local API (127.0.0.1 only) and serves the frontend.'
    PowerShellVersion    = '7.4'
    CompatiblePSEditions = @('Core')
    RequiredModules      = @(
        @{ ModuleName = 'Pode'; ModuleVersion = '2.14.0' }
    )
    FunctionsToExport    = @(
        'Start-JorShellServer'
        'New-JorSessionToken'
        'Test-JorSessionToken'
        'Test-JorApiRequest'
        'Find-JorFreePort'
        'Invoke-JorApiHandler'
        'Invoke-JorRunWorker'
        'Start-JorRunTask'
        'Get-JorRunStreamSnapshot'
        'Open-JorAppWindow'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
}
