function Set-JorIntuneAppAssignment {
    <#
    .SYNOPSIS
        Assigns an Intune app to a group, to all devices or to all users, next to its existing
        assignments.
    .DESCRIPTION
        Reads the current assignments and adds the new one (Graph 'assign' replaces the whole list).
        An assignment to the same target is replaced. Must run inside Invoke-JorChange.
    .PARAMETER JorContext
        Context of an action that changes (Operator role).
    .PARAMETER AppId
        Id of the mobile app.
    .PARAMETER Intent
        required (install automatically), available (in the Company Portal) or uninstall.
    .PARAMETER Target
        group, allDevices or allUsers.
    .PARAMETER GroupId
        Object id of the group, for Target group.
    .EXAMPLE
        Set-JorIntuneAppAssignment -JorContext $JorContext -AppId $app.id -Intent required -Target group -GroupId $group.id
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Runs inside Invoke-JorChange, which applies -WhatIf and -Confirm of the calling action.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')]
        [string]
        $AppId,

        [Parameter(Mandatory)]
        [ValidateSet('required', 'available', 'uninstall')]
        [string]
        $Intent,

        [Parameter(Mandatory)]
        [ValidateSet('group', 'allDevices', 'allUsers')]
        [string]
        $Target,

        [ValidatePattern('^$|^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')]
        [string]
        $GroupId
    )

    if ($Target -eq 'group' -and -not $GroupId) {
        throw 'Kies een groep.'
    }
    if ($Intent -eq 'available' -and $Target -eq 'allDevices') {
        throw "'Beschikbaar in de Bedrijfsportal' kan niet voor alle apparaten; kies alle gebruikers of een groep."
    }

    $newTarget = switch ($Target) {
        'group' { @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = $GroupId } }
        'allDevices' { @{ '@odata.type' = '#microsoft.graph.allDevicesAssignmentTarget' } }
        'allUsers' { @{ '@odata.type' = '#microsoft.graph.allLicensedUsersAssignmentTarget' } }
    }
    $sameTarget = {
        param($Existing)
        $type = [string](Get-JorMemberValue -InputObject $Existing.target -Name '@odata.type')
        $type -eq $newTarget['@odata.type'] -and ($Target -ne 'group' -or [string](Get-JorMemberValue -InputObject $Existing.target -Name 'groupId') -eq $GroupId)
    }

    $assignments = [System.Collections.Generic.List[object]]::new()
    foreach ($existing in @(Invoke-JorGraph -JorContext $JorContext -ApiVersion beta -Uri "deviceAppManagement/mobileApps/$AppId/assignments" -All)) {
        if (-not (& $sameTarget $existing)) {
            $assignments.Add(@{
                    '@odata.type' = '#microsoft.graph.mobileAppAssignment'
                    intent        = $existing.intent
                    target        = $existing.target
                    settings      = Get-JorMemberValue -InputObject $existing -Name 'settings'
                })
        }
    }
    $assignments.Add(@{
            '@odata.type' = '#microsoft.graph.mobileAppAssignment'
            intent        = $Intent
            target        = $newTarget
            settings      = @{
                '@odata.type'                = '#microsoft.graph.win32LobAppAssignmentSettings'
                notifications                = 'showAll'
                deliveryOptimizationPriority = 'notConfigured'
            }
        })
    $null = Invoke-JorGraph -JorContext $JorContext -Method POST -ApiVersion beta -Uri "deviceAppManagement/mobileApps/$AppId/assign" -Body @{ mobileAppAssignments = $assignments.ToArray() }
}
