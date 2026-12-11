<#
.SYNOPSIS
    __DESCRIPTION__
.DESCRIPTION
    Template of an action that changes something (risk change or destructive). On top of a
    read action (see read.ps1):

    - Every change goes through Invoke-JorChange. In the preview (-WhatIf) it only plans the
      change; on execution it runs only the changes of the approved preview. Graph writes
      outside Invoke-JorChange are refused.
    - Read and decide first, change last. Skip what is already as it should be, so the action
      can safely run twice and the preview shows only real changes.
    - Give Invoke-JorChange the same Target and Operation in the preview and on execution:
      that is how JorShell matches a change to the approved preview.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Users,

    [Parameter(Mandatory)]
    [string]
    $Department
)

$names = @($Users -split '[\r\n,;]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
if ($names.Count -eq 0) {
    throw 'Geef minstens één gebruiker op.'
}

foreach ($name in $names) {
    $user = $null
    try {
        $user = Invoke-JorGraph -JorContext $JorContext -Uri "users/$([uri]::EscapeDataString($name))?`$select=id,displayName,userPrincipalName,department"
    }
    catch {
        if ($_.Exception.Message -notmatch '^Graph-fout (400|404)') { throw }
    }
    if (-not $user) {
        Write-JorLog -Level Warn -Message "Gebruiker '$name' niet gevonden."
        [pscustomobject]@{ UserPrincipalName = $name; Department = $null; Result = 'Niet gevonden' }
        continue
    }
    if ($user.department -ceq $Department) {
        [pscustomobject]@{ UserPrincipalName = $user.userPrincipalName; Department = $user.department; Result = 'Al goed' }
        continue
    }

    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName `
        -Operation "Afdeling instellen op '$Department'" -PassThru -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Method PATCH -Uri "users/$($user.id)" -Body @{ department = $Department }
    }
    [pscustomobject]@{ UserPrincipalName = $user.userPrincipalName; Department = $Department; Result = $change.Label }
}
