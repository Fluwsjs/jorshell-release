<#
.SYNOPSIS
    Publishes a package of the library as Win32 app in Intune and assigns it.
.DESCRIPTION
    An app with the same name and version that already exists is not created again; only the
    assignment is added. Existing assignments of the app stay; one to the same target is replaced.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $Package,

    [ValidateSet('none', 'required', 'available', 'uninstall')]
    [string]
    $Intent = 'required',

    [ValidateSet('group', 'allUsers', 'allDevices')]
    [string]
    $Target = 'group',

    [string]
    $Group
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$item = Get-JorIntunePackage -Id $Package
$label = "$($item.displayName) $($item.version)"

$groupObject = $null
if ($Intent -ne 'none') {
    if ($Target -eq 'group') {
        if (-not $Group) { throw "Kies een groep, of kies bij 'Voor' alle gebruikers of alle apparaten." }
        $groupObject = Resolve-ActionGroup -JorContext $JorContext -Group $Group
    }
    if ($Intent -eq 'available' -and $Target -eq 'allDevices') {
        throw "'Beschikbaar in de Bedrijfsportal' kan niet voor alle apparaten; kies alle gebruikers of een groep."
    }
}

$existing = @(
    Invoke-JorGraph -JorContext $JorContext -ApiVersion beta -All -Uri "deviceAppManagement/mobileApps?`$filter=$([uri]::EscapeDataString("isof('microsoft.graph.win32LobApp')"))" |
        Where-Object { $_.displayName -eq $item.displayName -and [string](Get-ActionProperty -InputObject $_ -Name 'displayVersion') -eq [string]$item.version }
)

$appId = $null
if ($existing.Count -gt 0) {
    $appId = $existing[0].id
    Write-JorLog -Message "'$label' staat al in Intune (id $appId); de app wordt niet opnieuw aangemaakt."
    [pscustomobject]@{ App = $item.displayName; Version = $item.version; Step = 'Win32-app'; Result = 'Bestaat al'; AppId = $appId }
}
else {
    $sizeMB = [math]::Round($item.encryptedSize / 1MB, 1)
    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $label -Operation "Win32-app aanmaken en inhoud uploaden ($sizeMB MB)" -PassThru -ScriptBlock {
        Publish-JorIntunePackage -JorContext $JorContext -Id $item.id
    }
    $published = @($change.Output) | Where-Object { $_ -and $_.PSObject.Properties['id'] } | Select-Object -First 1
    if ($published) { $appId = $published.id }
    [pscustomobject]@{ App = $item.displayName; Version = $item.version; Step = 'Win32-app'; Result = $change.Label; AppId = $appId }
}

if ($Intent -ne 'none') {
    $intentLabel = @{ required = 'Vereist'; available = 'Beschikbaar'; uninstall = 'Verwijderen' }[$Intent]
    $targetLabel = switch ($Target) {
        'group' { "groep '$($groupObject.displayName)'" }
        'allUsers' { 'alle gebruikers' }
        'allDevices' { 'alle apparaten' }
    }
    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $label -Operation "Toewijzen: $intentLabel voor $targetLabel" -PassThru -ScriptBlock {
        if (-not $appId) { throw 'De app is niet aangemaakt; toewijzen kan niet.' }
        Set-JorIntuneAppAssignment -JorContext $JorContext -AppId $appId -Intent $Intent -Target $Target -GroupId $(if ($groupObject) { $groupObject.id } else { '' })
    }
    [pscustomobject]@{ App = $item.displayName; Version = $item.version; Step = "Toewijzing: $intentLabel voor $targetLabel"; Result = $change.Label; AppId = $appId }
}
