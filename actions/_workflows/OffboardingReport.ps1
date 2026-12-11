<#
.SYNOPSIS
    The offboarding report: one self-contained, printable HTML file (dot-sourced by the
    workflow.offboarding action).
#>
param()

. (Join-Path $PSScriptRoot 'WorkflowReport.ps1')

function ConvertTo-OffboardingHtml {
    <#
    .SYNOPSIS
        Builds the HTML of the offboarding report from the snapshot and the workflow steps.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Snapshot,

        [Parameter(Mandatory)]
        [object[]]
        $Steps,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Header
    )

    $request = $Snapshot.request
    $meta = @(
        $Header.date
        "uitgevoerd door $($Header.by)"
        $(if ($request -and $request.ticket) { "ticket $($request.ticket)" })
        $(if ($request -and $request.requestedBy) { "aangevraagd door $($request.requestedBy)" })
        $(if ($request -and $request.lastWorkingDay) { "laatste werkdag $($request.lastWorkingDay)" })
        "JorShell $($Header.version)"
    )
    $cards = [ordered]@{
        Groepen        = @($Snapshot.groups).Count
        Licenties      = @($Snapshot.licenses).Count
        Beheerrollen   = @($Snapshot.roles).Count
        Apparaten      = @($Snapshot.devices).Count
        'MFA-methodes' = @($Snapshot.authenticationMethods).Count
    }
    $lists = [ordered]@{
        'Groepen'                                       = @($Snapshot.groups | ForEach-Object { "$($_.displayName)$(if ($_.kind) { " ($($_.kind))" })" })
        'Licenties'                                     = @($Snapshot.licenses | ForEach-Object { "$($_.sku)$(if ($_.viaGroup) { ' (via groep)' })" })
        'Beheerrollen'                                  = @($Snapshot.roles | ForEach-Object { $_.displayName })
        'Eigenaar van groepen'                          = @($Snapshot.ownedGroups | ForEach-Object { "$($_.displayName)$(if ($_.soleOwner) { ' (enige eigenaar)' })" })
        'Directe medewerkers (geef ze een nieuwe manager)' = @($Snapshot.directReports | ForEach-Object { "$($_.displayName) ($($_.userPrincipalName))" })
        'Rechten op de mailbox'                         = @($Snapshot.mailboxPermissions | ForEach-Object { "$($_.user): $($_.rights)" })
        'Rechten op gedeelde mailboxen'                 = @($Snapshot.sharedMailboxAccess | ForEach-Object { "$($_.mailbox): $($_.rights)" })
        'Inboxregels die doorsturen'                    = @($Snapshot.forwardingRules | ForEach-Object { "$($_.name): naar $($_.targets -join ', ')$(if ($_.external) { ' (extern)' })$(if (-not $_.enabled) { ', stond al uit' })" })
        'Apparaten'                                     = @($Snapshot.devices | ForEach-Object { "$($_.deviceName) ($($_.operatingSystem), $($_.ownerType))" })
        'MFA-methodes'                                  = @($Snapshot.authenticationMethods | ForEach-Object { $_.type })
    }
    if ($Snapshot.mailbox) {
        $mailbox = $Snapshot.mailbox
        $lists['Mailbox'] = @("Type: $($mailbox.type)", "Grootte: $($mailbox.size)", "Archief: $($mailbox.archive)", "Bewaring (litigation hold): $($mailbox.litigationHold)", $(if ($mailbox.forwarding) { "Doorsturen: $($mailbox.forwarding)" }))
    }
    ConvertTo-WorkflowReportHtml -Title "Offboarding $($Header.displayName)" -Subtitle "$($Header.user) `u{00B7} $($Header.tenant)" -Meta $meta -Steps $Steps `
        -CardsTitle "Snapshot v`u{00F3}`u{00F3}r de offboarding" -Cards $cards -Lists $lists -Footer 'De volledige snapshot staat als snapshot.json naast dit rapport.'
}
