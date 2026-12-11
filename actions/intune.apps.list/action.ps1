<#
.SYNOPSIS
    Lists the apps in Intune with their assignments.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [ValidateSet('win32', 'all')]
    [string]
    $Kind = 'win32'
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')

$uri = 'deviceAppManagement/mobileApps?$expand=assignments'
if ($Kind -eq 'win32') {
    $uri += '&$filter=' + [uri]::EscapeDataString("isof('microsoft.graph.win32LobApp')")
}
$intentLabel = @{ required = 'Vereist'; available = 'Beschikbaar'; uninstall = 'Verwijderen'; availableWithoutEnrollment = 'Beschikbaar' }

foreach ($app in Invoke-JorGraph -JorContext $JorContext -ApiVersion beta -Uri $uri -All) {
    $assignments = foreach ($assignment in @(Get-ActionProperty -InputObject $app -Name 'assignments')) {
        if ($null -eq $assignment) { continue }
        $type = [string](Get-ActionProperty -InputObject $assignment.target -Name '@odata.type')
        $who = switch -Wildcard ($type) {
            '*allDevicesAssignmentTarget' { 'alle apparaten' }
            '*allLicensedUsersAssignmentTarget' { 'alle gebruikers' }
            '*exclusionGroupAssignmentTarget' { "uitgesloten groep $(Get-ActionProperty -InputObject $assignment.target -Name 'groupId')" }
            '*groupAssignmentTarget' { "groep $(Get-ActionProperty -InputObject $assignment.target -Name 'groupId')" }
            default { $type -replace '^#microsoft\.graph\.', '' }
        }
        $intent = [string]$assignment.intent
        "$(if ($intentLabel.ContainsKey($intent)) { $intentLabel[$intent] } else { $intent }): $who"
    }
    [pscustomobject]@{
        Name        = $app.displayName
        Version     = Get-ActionProperty -InputObject $app -Name 'displayVersion'
        Publisher   = $app.publisher
        Type        = ([string](Get-ActionProperty -InputObject $app -Name '@odata.type')) -replace '^#microsoft\.graph\.', ''
        Assignments = (@($assignments) -join '; ')
        Created     = $app.createdDateTime
        Modified    = $app.lastModifiedDateTime
        Id          = $app.id
    }
}
