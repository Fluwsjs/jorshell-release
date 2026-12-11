<#
.SYNOPSIS
    Shared helpers of the on- and offboarding workflows (dot-sourced by their action.ps1).
.DESCRIPTION
    The folder starts with an underscore, so the action loader skips it. Every helper that
    changes something takes the -Cmdlet of the action and goes through Invoke-JorChange.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'WorkflowMethodPaths', Justification = 'Used by the workflows that dot-source this file.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes go through Invoke-JorChange with the PSCmdlet of the calling action.')]
param()

$WorkflowGuidPattern = '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$'
$WorkflowUserFields = 'id,displayName,givenName,surname,userPrincipalName,mail,accountEnabled,department,jobTitle,mobilePhone,companyName,officeLocation,employeeId,usageLocation,employeeHireDate,createdDateTime,onPremisesSyncEnabled'
$WorkflowGroupFields = 'id,displayName,mail,groupTypes,mailEnabled,securityEnabled,onPremisesSyncEnabled,resourceProvisioningOptions'
# MFA methods a workflow can remove: Graph type -> path segment and Dutch name.
$WorkflowMethodPaths = [ordered]@{
    '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod'  = @('microsoftAuthenticatorMethods', 'Microsoft Authenticator')
    '#microsoft.graph.fido2AuthenticationMethod'                    = @('fido2Methods', 'Passkey (FIDO2)')
    '#microsoft.graph.windowsHelloForBusinessAuthenticationMethod'  = @('windowsHelloForBusinessMethods', 'Windows Hello for Business')
    '#microsoft.graph.softwareOathAuthenticationMethod'             = @('softwareOathMethods', 'Authenticator-app (OATH)')
    '#microsoft.graph.temporaryAccessPassAuthenticationMethod'      = @('temporaryAccessPassMethods', 'Tijdelijke toegangspas')
    '#microsoft.graph.emailAuthenticationMethod'                    = @('emailMethods', 'E-mail')
    '#microsoft.graph.platformCredentialAuthenticationMethod'       = @('platformCredentialMethods', 'Platformreferentie')
    # Phone last: the default method can only go when it is the last one.
    '#microsoft.graph.phoneAuthenticationMethod'                    = @('phoneMethods', 'Telefoon')
}

function ConvertTo-WorkflowNamePart {
    <#
    .SYNOPSIS
        A name as part of an address: no accents, spaces or odd characters, lowercase.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyString()]
        [string]
        $Text
    )

    $decomposed = $Text.Normalize([System.Text.NormalizationForm]::FormD)
    $builder = [System.Text.StringBuilder]::new()
    foreach ($char in $decomposed.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($char) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) {
            $null = $builder.Append($char)
        }
    }
    $plain = $builder.ToString().ToLowerInvariant().Replace([string][char]0x00DF, 'ss').Replace([string][char]0x00F8, 'o').Replace([string][char]0x00E6, 'ae')
    ($plain -replace '[^a-z0-9-]', '').Trim('-')
}

function Get-WorkflowUpnCandidate {
    <#
    .SYNOPSIS
        The addresses to try for a new account: the format, then the format with 2..9 appended.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]
        $FirstName,

        [Parameter(Mandatory)]
        [string]
        $LastName,

        [Parameter(Mandatory)]
        [string]
        $Format,

        [Parameter(Mandatory)]
        [string]
        $Domain
    )

    $first = ConvertTo-WorkflowNamePart -Text $FirstName
    $last = ConvertTo-WorkflowNamePart -Text $LastName
    if (-not $first -or -not $last) {
        throw 'Voornaam en achternaam moeten letters of cijfers bevatten.'
    }
    $local = $Format.Replace('{voornaam}', $first).Replace('{achternaam}', $last).Replace('{v}', $first.Substring(0, 1))
    $local = ($local -replace '\.{2,}', '.').Trim('.')
    if ($local.Length -gt 60) {
        $local = $local.Substring(0, 60).TrimEnd('.')
    }
    "$local@$Domain"
    foreach ($number in 2..9) {
        "$local$number@$Domain"
    }
}

function Get-WorkflowUser {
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
        $Select = $WorkflowUserFields
    )

    try {
        Invoke-JorGraph -JorContext $JorContext -Uri "users/$([uri]::EscapeDataString($Identity.Trim()))?`$select=$Select"
    }
    catch {
        if ($_.Exception.Message -notmatch '^Graph-fout (400|404)') { throw }
        $null
    }
}

function Test-WorkflowAddressTaken {
    <#
    .SYNOPSIS
        True when an address is in use by a user (UPN) or any Exchange recipient (mail or alias).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $Address,

        # The object id of the account that may own it (a re-run of the same onboarding).
        [string]
        $Owner
    )

    $user = Get-WorkflowUser -JorContext $JorContext -Identity $Address -Select 'id'
    if ($user -and $user.id -ne $Owner) {
        return $true
    }
    $recipient = @(Get-EXORecipient -Identity $Address -ErrorAction SilentlyContinue) | Select-Object -First 1
    [bool]($recipient -and [string]$recipient.ExternalDirectoryObjectId -ne $Owner)
}

function Resolve-WorkflowGroup {
    <#
    .SYNOPSIS
        A group by object id, e-mail address or exact display name; throws when it is missing
        or ambiguous.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [Parameter(Mandatory)]
        [string]
        $Identity
    )

    $Identity = $Identity.Trim()
    if ($Identity -match $WorkflowGuidPattern) {
        try {
            $found = @(Invoke-JorGraph -JorContext $JorContext -Uri "groups/$($Identity)?`$select=$WorkflowGroupFields")
        }
        catch {
            if ($_.Exception.Message -notmatch '^Graph-fout 404') { throw }
            $found = @()
        }
    }
    else {
        $property = if ($Identity -match '@') { 'mail' } else { 'displayName' }
        $filter = [uri]::EscapeDataString("$property eq '$($Identity.Replace("'", "''"))'")
        $found = @(Invoke-JorGraph -JorContext $JorContext -Uri "groups?`$select=$WorkflowGroupFields&`$filter=$filter" -All)
    }
    if ($found.Count -eq 0) {
        throw "'$Identity' niet gevonden."
    }
    if ($found.Count -gt 1) {
        throw "'$Identity' is niet uniek ($($found.Count) groepen); gebruik het object-ID."
    }
    $found[0]
}

function Resolve-WorkflowProfileObject {
    <#
    .SYNOPSIS
        Resolves the groups, directly assigned licences, teams, distribution lists and shared
        mailboxes of a job profile. Collects every problem and throws once with all of them.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [Parameter(Mandatory)]
        $Template
    )

    $problems = [System.Collections.Generic.List[string]]::new()
    $result = [ordered]@{ Groups = @(); Licenses = @(); Teams = @(); DistributionLists = @(); SharedMailboxes = @() }

    if (@($Template.licenses).Count -gt 0) {
        $skus = @(Invoke-JorGraph -JorContext $JorContext -Uri 'subscribedSkus?$select=skuId,skuPartNumber,prepaidUnits,consumedUnits' -All)
        $result.Licenses = @(foreach ($name in @($Template.licenses)) {
                $sku = @($skus | Where-Object { [string]$_.skuPartNumber -eq $name -or [string]$_.skuId -eq $name }) | Select-Object -First 1
                if (-not $sku) {
                    $problems.Add("Licentie '$name' heeft de tenant niet. Wel: $((@($skus.skuPartNumber) | Sort-Object) -join ', ').")
                    continue
                }
                [pscustomobject]@{ SkuId = [string]$sku.skuId; Name = [string]$sku.skuPartNumber; Free = [int]$sku.prepaidUnits.enabled - [int]$sku.consumedUnits }
            })
    }

    $groups = foreach ($name in @($Template.groups)) {
        try {
            $group = Resolve-WorkflowGroup -JorContext $JorContext -Identity $name
            $types = @($group.groupTypes)
            if ($types -contains 'DynamicMembership') { $problems.Add("Groep '$($group.displayName)' heeft dynamisch lidmaatschap.") }
            elseif ($group.onPremisesSyncEnabled) { $problems.Add("Groep '$($group.displayName)' komt uit on-prem AD: zet hem in adGroups.") }
            elseif ($group.mailEnabled -and $types -notcontains 'Unified') { $problems.Add("Groep '$($group.displayName)' is een distributielijst of beveiligingsgroep met e-mail: zet hem in distributionLists.") }
            else { $group }
        }
        catch { $problems.Add("Groep $($_.Exception.Message)") }
    }
    $result.Groups = @($groups)

    $teams = foreach ($name in @($Template.teams)) {
        try {
            $group = Resolve-WorkflowGroup -JorContext $JorContext -Identity $name
            if (@($group.resourceProvisioningOptions) -notcontains 'Team') { $problems.Add("'$($group.displayName)' is geen team.") }
            elseif ($group.onPremisesSyncEnabled) { $problems.Add("Team '$($group.displayName)' komt uit on-prem AD.") }
            else { $group }
        }
        catch { $problems.Add("Team $($_.Exception.Message)") }
    }
    $result.Teams = @($teams)

    $lists = foreach ($name in @($Template.distributionLists)) {
        try {
            $group = Resolve-WorkflowGroup -JorContext $JorContext -Identity $name
            if (-not $group.mailEnabled -or @($group.groupTypes) -contains 'Unified') { $problems.Add("'$($group.displayName)' is geen distributielijst of beveiligingsgroep met e-mail.") }
            elseif ($group.onPremisesSyncEnabled) { $problems.Add("Distributielijst '$($group.displayName)' komt uit on-prem AD: zet hem in adGroups.") }
            else { $group }
        }
        catch { $problems.Add("Distributielijst $($_.Exception.Message)") }
    }
    $result.DistributionLists = @($lists)

    $mailboxes = foreach ($entry in @($Template.sharedMailboxes)) {
        $mailbox = @(Get-EXOMailbox -Identity $entry.mailbox -Properties RecipientTypeDetails -ErrorAction SilentlyContinue) | Select-Object -First 1
        if (-not $mailbox) { $problems.Add("Gedeelde mailbox '$($entry.mailbox)' niet gevonden.") }
        elseif ([string]$mailbox.RecipientTypeDetails -ne 'SharedMailbox') { $problems.Add("'$($entry.mailbox)' is geen gedeelde mailbox ($($mailbox.RecipientTypeDetails)).") }
        else { [pscustomobject]@{ Address = [string]$mailbox.PrimarySmtpAddress; Name = [string]$mailbox.DisplayName; SendAs = [bool]$entry.sendAs } }
    }
    $result.SharedMailboxes = @($mailboxes)

    if ($problems.Count -gt 0) {
        throw "Het functieprofiel klopt niet met de tenant: $($problems -join ' ')"
    }
    $result
}

function Get-WorkflowMemberOf {
    <#
    .SYNOPSIS
        The ids of the groups a user is a direct member of (empty for a user that does not exist yet).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [AllowNull()]
        $User
    )

    $ids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($User -and $User.id) {
        foreach ($group in Invoke-JorGraph -JorContext $JorContext -Uri "users/$($User.id)/memberOf/microsoft.graph.group?`$select=id&`$top=999" -All) {
            $null = $ids.Add([string]$group.id)
        }
    }
    , $ids
}

function Add-WorkflowGroupMember {
    <#
    .SYNOPSIS
        Adds a user to cloud groups or teams it is not a member of yet (Graph).
    .OUTPUTS
        A detail string for the step.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [Parameter(Mandatory)]
        [System.Management.Automation.PSCmdlet]
        $Cmdlet,

        [AllowNull()]
        $User,

        [Parameter(Mandatory)]
        [string]
        $Upn,

        [AllowEmptyCollection()]
        [object[]]
        $Groups,

        [ValidateSet('groep', 'team')]
        [string]
        $Kind = 'groep'
    )

    if (@($Groups).Count -eq 0) {
        return 'Geen in het functieprofiel.'
    }
    $member = Get-WorkflowMemberOf -JorContext $JorContext -User $User
    $already = 0
    foreach ($group in $Groups) {
        if ($member.Contains([string]$group.id)) {
            $already++
            continue
        }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $Cmdlet -Target $Upn -Operation "Toevoegen aan $Kind '$($group.displayName)'" -ScriptBlock {
            $id = if ($User) { $User.id } else { (Get-WorkflowUser -JorContext $JorContext -Identity $Upn -Select 'id').id }
            Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "groups/$($group.id)/members/`$ref" `
                -Body @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$id" }
        }
    }
    if ($already -eq @($Groups).Count) {
        return "Al lid van alle $already."
    }
    if ($already -gt 0) { "$already al lid." } else { $null }
}

function Wait-WorkflowMailbox {
    <#
    .SYNOPSIS
        Waits until the mailbox of a user exists, at most -Minutes (0 = check once).
    .OUTPUTS
        The mailbox, or $null when it is not there in time.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Upn,

        [ValidateRange(0, 30)]
        [int]
        $Minutes = 15
    )

    $deadline = [datetime]::UtcNow.AddMinutes($Minutes)
    $announced = $false
    while ($true) {
        $mailbox = @(Get-EXOMailbox -Identity $Upn -ErrorAction SilentlyContinue) | Select-Object -First 1
        if ($mailbox) {
            return $mailbox
        }
        if ([datetime]::UtcNow -ge $deadline) {
            return $null
        }
        if (-not $announced) {
            Write-JorLog -Message "Wachten tot de mailbox van $Upn bestaat (maximaal $Minutes min). De licentie via een groep kan even duren."
            $announced = $true
        }
        Start-Sleep -Seconds 30
    }
}

function Add-WorkflowDistributionListMember {
    <#
    .SYNOPSIS
        Adds a user to distribution lists (and mail-enabled security groups) through Exchange Online.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [Parameter(Mandatory)]
        [System.Management.Automation.PSCmdlet]
        $Cmdlet,

        [AllowNull()]
        $User,

        [Parameter(Mandatory)]
        [string]
        $Upn,

        [AllowEmptyCollection()]
        [object[]]
        $Lists
    )

    if (@($Lists).Count -eq 0) {
        return 'Geen in het functieprofiel.'
    }
    $member = Get-WorkflowMemberOf -JorContext $JorContext -User $User
    $already = 0
    foreach ($list in $Lists) {
        if ($member.Contains([string]$list.id)) {
            $already++
            continue
        }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $Cmdlet -Target $Upn -Operation "Toevoegen aan distributielijst '$($list.displayName)'" -ScriptBlock {
            Add-DistributionGroupMember -Identity $list.mail -Member $Upn -BypassSecurityGroupManagerCheck -Confirm:$false -ErrorAction Stop
        }
    }
    if ($already -eq @($Lists).Count) { "Al lid van alle $already." } elseif ($already -gt 0) { "$already al lid." } else { $null }
}

function Add-WorkflowSharedMailboxAccess {
    <#
    .SYNOPSIS
        Gives a user full access (and send as, when the profile says so) to shared mailboxes.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        $JorContext,

        [Parameter(Mandatory)]
        [System.Management.Automation.PSCmdlet]
        $Cmdlet,

        [Parameter(Mandatory)]
        [string]
        $Upn,

        # The user has a mailbox (an Exchange recipient) already, so its permissions can be read.
        [bool]
        $Exists,

        [AllowEmptyCollection()]
        [object[]]
        $Mailboxes
    )

    if (@($Mailboxes).Count -eq 0) {
        return 'Geen in het functieprofiel.'
    }
    $already = 0
    $wanted = 0
    foreach ($mailbox in $Mailboxes) {
        $wanted++
        $hasFull = $Exists -and @(Get-EXOMailboxPermission -Identity $mailbox.Address -User $Upn -ErrorAction SilentlyContinue |
                Where-Object { @($_.AccessRights) -contains 'FullAccess' -and -not $_.Deny }).Count -gt 0
        if ($hasFull) {
            $already++
        }
        else {
            $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $Cmdlet -Target $Upn -Operation "Volledige toegang tot gedeelde mailbox '$($mailbox.Address)'" -ScriptBlock {
                $null = Add-MailboxPermission -Identity $mailbox.Address -User $Upn -AccessRights FullAccess -InheritanceType All -AutoMapping $true -Confirm:$false -ErrorAction Stop
            }
        }
        if ($mailbox.SendAs) {
            $wanted++
            $hasSendAs = $Exists -and @(Get-EXORecipientPermission -Identity $mailbox.Address -Trustee $Upn -ErrorAction SilentlyContinue |
                    Where-Object { @($_.AccessRights) -contains 'SendAs' }).Count -gt 0
            if ($hasSendAs) {
                $already++
            }
            else {
                $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $Cmdlet -Target $Upn -Operation "Verzenden als gedeelde mailbox '$($mailbox.Address)'" -ScriptBlock {
                    $null = Add-RecipientPermission -Identity $mailbox.Address -Trustee $Upn -AccessRights SendAs -Confirm:$false -ErrorAction Stop
                }
            }
        }
    }
    if ($already -eq $wanted) { "Alle $already rechten waren er al." } elseif ($already -gt 0) { "$already recht(en) waren er al." } else { $null }
}
