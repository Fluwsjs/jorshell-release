@{
    RootModule           = 'JorShell.Cases.psm1'
    ModuleVersion        = '0.1.0'
    GUID                 = '7d3c2b8e-5a41-4f0e-9c2d-6b1e8f4a9d07'
    Author               = 'Jordy'
    CompanyName          = 'JorShell'
    Copyright            = '(c) Jordy. All rights reserved.'
    Description          = 'JorShell Dossiers: one case per ticket, with notes and links to runs, assessments and on-/offboarding. Loaded on first use; needs JorShell.Core.'
    PowerShellVersion    = '7.4'
    CompatiblePSEditions = @('Core')
    FunctionsToExport    = @(
        'New-JorCase'
        'Get-JorCase'
        'Set-JorCase'
        'Add-JorCaseNote'
        'Add-JorCaseLink'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
}
