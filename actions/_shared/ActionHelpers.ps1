<#
.SYNOPSIS
    Shared helpers of the shipped actions (dot-sourced by their action.ps1).
.DESCRIPTION
    The folder starts with an underscore, so the action loader skips it. The helpers only read:
    every change stays in the action itself, inside Invoke-JorChange.
#>
param()

$ActionGuidPattern = '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$'

function Get-ActionNameList {
    <#
    .SYNOPSIS
        Splits a list parameter (one per line, or separated by commas or semicolons) into unique names.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [AllowEmptyString()]
        [string]
        $Value,

        [Parameter(Mandatory)]
        [int]
        $Maximum,

        [string]
        $What = 'gebruiker(s)',

        [switch]
        $AllowEmpty
    )

    $names = @($Value -split '[\r\n,;]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
    if ($names.Count -eq 0 -and -not $AllowEmpty) {
        throw "Geef minstens één $($What -replace '\(s\)$', '') op."
    }
    if ($names.Count -gt $Maximum) {
        throw "Maximaal $Maximum $What per keer; je gaf er $($names.Count)."
    }
    , $names
}

function Get-ActionUser {
    <#
    .SYNOPSIS
        A user by UPN or object id, or $null when it does not exist.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $Identity,

        [string]
        $Select = 'id,displayName,userPrincipalName,accountEnabled,onPremisesSyncEnabled'
    )

    try {
        Invoke-JorGraph -JorContext $JorContext -Uri "users/$([uri]::EscapeDataString($Identity.Trim()))?`$select=$Select"
    }
    catch {
        if ($_.Exception.Message -notmatch '^Graph-fout (400|404)') { throw }
        $null
    }
}

function Test-ActionOwnAccount {
    <#
    .SYNOPSIS
        True when the user is the account the run is signed in with.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [AllowNull()]
        $User
    )

    $account = $JorContext.PSObject.Properties['Account']
    [bool]($User -and $account -and $account.Value -and [string]::Equals([string]$account.Value, [string]$User.userPrincipalName, [System.StringComparison]::OrdinalIgnoreCase))
}

function Resolve-ActionGroup {
    <#
    .SYNOPSIS
        One group by object id, e-mail address or exact display name. Throws when there is none or more than one.
    .PARAMETER EditableMembers
        Also refuse groups whose members JorShell cannot change: dynamic groups, groups from
        on-premises AD and mail-enabled groups other than Microsoft 365 groups.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $Group,

        [switch]
        $EditableMembers
    )

    $fields = 'id,displayName,mail,groupTypes,mailEnabled,securityEnabled,onPremisesSyncEnabled'
    $Group = $Group.Trim()
    if ($Group -match $ActionGuidPattern) {
        try {
            $found = @(Invoke-JorGraph -JorContext $JorContext -Uri "groups/$($Group)?`$select=$fields")
        }
        catch {
            if ($_.Exception.Message -notmatch '^Graph-fout 404') { throw }
            $found = @()
        }
    }
    else {
        $property = if ($Group -match '@') { 'mail' } else { 'displayName' }
        $filter = [uri]::EscapeDataString("$property eq '$($Group.Replace("'", "''"))'")
        $found = @(Invoke-JorGraph -JorContext $JorContext -Uri "groups?`$select=$fields&`$filter=$filter" -All)
    }
    if ($found.Count -eq 0) {
        throw "Groep '$Group' niet gevonden."
    }
    if ($found.Count -gt 1) {
        throw "Er zijn $($found.Count) groepen met de naam '$Group'. Gebruik het object-ID van de juiste groep."
    }
    $groupObject = $found[0]
    if ($EditableMembers) {
        $types = @($groupObject.groupTypes)
        if ($types -contains 'DynamicMembership') {
            throw "Groep '$($groupObject.displayName)' heeft dynamisch lidmaatschap: de leden volgen uit de regel van de groep."
        }
        if ($groupObject.onPremisesSyncEnabled) {
            throw "Groep '$($groupObject.displayName)' komt uit on-prem AD: beheer de leden daar."
        }
        if ($groupObject.mailEnabled -and $types -notcontains 'Unified') {
            throw "Groep '$($groupObject.displayName)' is een distributielijst of beveiligingsgroep met e-mail: beheer de leden in Exchange Online."
        }
    }
    $groupObject
}

function Resolve-ActionDevice {
    <#
    .SYNOPSIS
        The Intune devices for one name: by device id, Entra device id or exact device name.
    .OUTPUTS
        The matching managed devices (none, one or more).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $Name
    )

    $fields = 'id,deviceName,azureADDeviceId,operatingSystem,osVersion,userPrincipalName,lastSyncDateTime,managedDeviceOwnerType,complianceState'
    $Name = $Name.Trim()
    if ($Name -match $ActionGuidPattern) {
        $byId = $null
        try {
            $byId = Invoke-JorGraph -JorContext $JorContext -Uri "deviceManagement/managedDevices/$($Name)?`$select=$fields"
        }
        catch {
            if ($_.Exception.Message -notmatch '^Graph-fout (400|404)') { throw }
        }
        if ($byId) { return $byId }
        $filter = [uri]::EscapeDataString("azureADDeviceId eq '$Name'")
    }
    else {
        $filter = [uri]::EscapeDataString("deviceName eq '$($Name.Replace("'", "''"))'")
    }
    Invoke-JorGraph -JorContext $JorContext -Uri "deviceManagement/managedDevices?`$select=$fields&`$filter=$filter" -All
}

function ConvertTo-ActionHtml {
    <#
    .SYNOPSIS
        Plain text to simple HTML: special characters escaped, line breaks kept.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyString()]
        [string]
        $Text
    )

    if (-not $Text) { return '' }
    ([System.Net.WebUtility]::HtmlEncode($Text.Trim()) -replace '\r?\n', '<br>')
}

function Get-ActionMailbox {
    <#
    .SYNOPSIS
        One mailbox by address, UPN or alias. Throws when there is none.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Identity,

        [string[]]
        $Properties = @('RecipientTypeDetails', 'GrantSendOnBehalfTo', 'ForwardingAddress', 'ForwardingSmtpAddress', 'DeliverToMailboxAndForward')
    )

    $mailbox = @(Get-EXOMailbox -Identity $Identity.Trim() -Properties $Properties -ErrorAction SilentlyContinue) | Select-Object -First 1
    if (-not $mailbox) {
        throw "Mailbox '$Identity' niet gevonden."
    }
    $mailbox
}

function Get-ActionRecipient {
    <#
    .SYNOPSIS
        A recipient (user, mailbox, group or contact) by address, UPN or alias, or $null.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Identity
    )

    @(Get-EXORecipient -Identity $Identity.Trim() -Properties Alias, RecipientTypeDetails -ErrorAction SilentlyContinue) | Select-Object -First 1
}

function Test-ActionSameRecipient {
    <#
    .SYNOPSIS
        True when a value from Exchange (an address, alias, name or identity) refers to the recipient.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowEmptyString()]
        [string]
        $Value,

        [Parameter(Mandatory)]
        $Recipient
    )

    if (-not $Value) { return $false }
    $value = $Value.Trim() -replace '^(smtp|SMTP):', ''
    foreach ($candidate in @($Recipient.PrimarySmtpAddress, $Recipient.Alias, $Recipient.DisplayName, $Recipient.Name, $Recipient.Identity, $Recipient.ExternalDirectoryObjectId)) {
        if ($candidate -and [string]::Equals([string]$candidate, $value, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    $false
}

function Get-ActionProperty {
    <#
    .SYNOPSIS
        A property of a Graph object, or $null when it is missing (StrictMode-safe).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        $InputObject,

        [Parameter(Mandatory)]
        [string]
        $Name
    )

    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) {
        if ($InputObject.Contains($Name)) { return $InputObject[$Name] }
        return $null
    }
    $property = $InputObject.PSObject.Properties[$Name]
    if ($property) { $property.Value } else { $null }
}

function Get-ActionForwardTarget {
    <#
    .SYNOPSIS
        The addresses an inbox rule forwards or redirects to (ForwardTo, ForwardAsAttachmentTo, RedirectTo).
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        $Rule
    )

    foreach ($entry in @($Rule.ForwardTo) + @($Rule.ForwardAsAttachmentTo) + @($Rule.RedirectTo)) {
        $text = [string]$entry
        if ($text -match '\[SMTP:([^\]]+)\]') { $Matches[1] }
        elseif ($text) { $text }
    }
}

function Get-ActionRuleInfo {
    <#
    .SYNOPSIS
        What an inbox rule does, where it forwards to, and why it looks suspicious.
    .DESCRIPTION
        Suspicious, the usual signs of a compromised mailbox: forwarding or redirecting to an
        address outside the accepted domains, deleting messages, moving them to RSS Feeds,
        Conversation History or Archive, marking them as read while moving or deleting them, or
        a name of only punctuation. Reasons is empty for a rule that looks normal.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $Rule,

        [AllowEmptyCollection()]
        [string[]]
        $Domains = @()
    )

    $targets = @(Get-ActionForwardTarget -Rule $Rule | Where-Object { $_ })
    $external = @($targets | Where-Object { $_ -match '@([^@]+)$' -and $Domains -notcontains $Matches[1].ToLowerInvariant() })
    $actions = [System.Collections.Generic.List[string]]::new()
    $reasons = [System.Collections.Generic.List[string]]::new()
    if ($targets) { $actions.Add("doorsturen naar $($targets -join ', ')") }
    if ($external) { $reasons.Add('stuurt extern door') }
    $delete = Get-ActionProperty -InputObject $Rule -Name DeleteMessage
    $move = [string](Get-ActionProperty -InputObject $Rule -Name MoveToFolder)
    if ($delete) { $actions.Add('verwijderen'); $reasons.Add('verwijdert mail') }
    if ($move) {
        $folder = $move -replace '^.*:\\', ''
        $actions.Add("verplaatsen naar $folder")
        if ($folder -match '^(RSS Feeds|RSS-feeds|Conversation History|Gespreksgeschiedenis|Archive|Archief)$') { $reasons.Add("verbergt mail in $folder") }
    }
    if (Get-ActionProperty -InputObject $Rule -Name MarkAsRead) { $actions.Add('markeren als gelezen'); if ($move -or $delete) { $reasons.Add('markeert als gelezen') } }
    if ([string]$Rule.Name -match '^[\W_]*$') { $reasons.Add('naam zonder letters') }
    [pscustomobject]@{ Actions = @($actions); Targets = $targets; External = $external; Reasons = @($reasons) }
}
