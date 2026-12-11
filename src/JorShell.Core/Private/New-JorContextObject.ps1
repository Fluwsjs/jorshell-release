function New-JorContextObject {
    <#
    .SYNOPSIS
        Creates the explicit tenant context that is passed to every action (-JorContext).
    .DESCRIPTION
        AuthMode:
          AppOnly      certificate of the role's app registration
          Interactive  own account, signed in in this process (console use)
          AccessToken  own account, tokens handed over by the JorShell sign-in session
          None         no service connections (an action without services)
        Role (Reader/Operator) always decides whether writes are allowed (Invoke-JorGraph).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory object only.')]
    [CmdletBinding()]
    [OutputType('JorShell.Context')]
    param(
        [Parameter(Mandatory)]
        $TenantProfile,

        [Parameter(Mandatory)]
        [ValidateSet('Reader', 'Operator')]
        [string]
        $Role,

        [ValidateSet('AppOnly', 'Interactive', 'AccessToken', 'None')]
        [string]
        $AuthMode = 'AppOnly',

        [string]
        $Account
    )

    $appId = $null
    if ($AuthMode -eq 'AppOnly') {
        $app = $TenantProfile.apps.($Role.ToLowerInvariant())
        if (-not $app) {
            throw ("Voor tenant '{0}' is geen {1}-app ingesteld. Voer setup/New-JorShellTenantApp.ps1 uit, of verbind met je eigen account." -f $TenantProfile.displayName, $Role)
        }
        $appId = $app.appId
    }

    [pscustomobject]@{
        PSTypeName = 'JorShell.Context'
        Tenant     = $TenantProfile
        Role       = $Role
        AuthMode   = $AuthMode
        AppId      = $appId
        Account    = if ($Account) { $Account } else { $null }
        Services   = [ordered]@{}
        CreatedAt  = [datetime]::UtcNow.ToString('o')
        # Set by the run engine for actions that change (see Invoke-JorChange):
        # WhatIf          the run is a preview: nothing may change
        # ChangeGuard     Graph writes are only allowed inside Invoke-JorChange
        # ActiveChange    > 0 while the script block of Invoke-JorChange runs
        # ApprovedChanges keys of the changes of the approved preview, or $null
        # Changes         counts per status
        WhatIf          = $false
        ChangeGuard     = $false
        ActiveChange    = 0
        ApprovedChanges = $null
        Changes         = [ordered]@{ planned = 0; done = 0; skipped = 0; failed = 0; declined = 0 }
    }
}
