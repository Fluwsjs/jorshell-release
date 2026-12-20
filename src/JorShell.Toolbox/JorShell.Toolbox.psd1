@{
    RootModule           = 'JorShell.Toolbox.psm1'
    ModuleVersion        = '0.2.0'
    GUID                 = '3f6b1c2a-8d4e-4b7f-a915-2c0e7d5f9b41'
    Author               = 'Jordy'
    CompanyName          = 'JorShell'
    Copyright            = '(c) Jordy. All rights reserved.'
    Description          = 'JorShell Toolbox: DNS, TCP and HTTP helpers for tools, each checking the destination first and with a time limit. Loaded only in the process of a tool run; needs JorShell.Core.'
    PowerShellVersion    = '7.4'
    CompatiblePSEditions = @('Core')
    FunctionsToExport    = @(
        'Resolve-JorDns'
        'Test-JorTcpPort'
        'Invoke-JorHttpProbe'
        'Send-JorPing'
        'Get-JorTlsCertificate'
        'Get-JorLocalNetwork'
        'Get-JorWifiStatus'
        'Get-JorHttpText'
        'Invoke-JorWhois'
        'Test-JorDnsBlocklist'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
}
