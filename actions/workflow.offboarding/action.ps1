<#
.SYNOPSIS
    Offboarding of an employee: snapshot, block, revoke, mailbox, OneDrive, groups, licences, devices, report.
.DESCRIPTION
    Numbered, idempotent steps (see New-JorWorkflow). The snapshot of groups, licences, roles,
    mailbox rights, devices and MFA methods is saved first, in
    data/<tenant>/offboarding/<date_time>-<name>/snapshot.json, next to the report.

    Accounts synchronized from on-premises AD are blocked, reset and removed from synchronized
    groups in AD (the tenant must be hybrid: isHybrid with adServer); a delta synchronization
    is started at the end.

    When the mailbox needs its licence as a shared mailbox (larger than 50 GB, an active
    archive or a litigation hold), licences and groups that assign licences are kept and the
    step says so.

    Forwarding outside the organization (the mailbox setting and inbox rules) is always
    switched off; internal forwarding is only reported. Wiping only resets company devices:
    personal devices are retired, so a private phone is never reset.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Parameters are used inside the workflow step script blocks, which run in this scope.')]
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $User,

    [string]
    $Successor,

    [string]
    $Ticket,

    [string]
    $RequestedBy,

    [string]
    $LastWorkingDay,

    [bool]
    $ConvertMailbox = $true,

    [bool]
    $HideFromAddressList = $false,

    [bool]
    $RemoveMfa = $false,

    [string]
    $AutoReply,

    [bool]
    $ForwardMail = $false,

    [bool]
    $CancelMeetings = $false,

    [bool]
    $ShareOneDrive = $true,

    [bool]
    $TransferOwnership = $true,

    [ValidateSet('none', 'retire', 'wipe')]
    [string]
    $DeviceAction = 'none'
)

. (Join-Path $PSScriptRoot '..' '_shared' 'ActionHelpers.ps1')
. (Join-Path $PSScriptRoot '..' '_workflows' 'WorkflowHelpers.ps1')
. (Join-Path $PSScriptRoot '..' '_workflows' 'OffboardingReport.ps1')

$tenantProfile = $JorContext.Tenant
$preview = [bool]$JorContext.WhatIf
$workflow = New-JorWorkflow -JorContext $JorContext -Name 'Offboarding' -Subject $User
$methodPaths = [ordered]@{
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

# Values the steps share (the steps are dot-sourced into this scope).
$account = $null
$upn = $null
$synced = $false
$adAccount = $null
$ad = @{}
$successorUser = $null
$groups = @()
$roles = @()
$licenses = @()
$mailbox = $null
$mailboxBytes = $null
$keepLicenses = $false
$keepReason = $null
$devices = $null
$devicesNote = $null
$methods = @()
$domains = @()
$forwardRules = @()
$rulesNote = $null
$ownedGroups = @()
$reports = @()
$snapshot = $null
$folder = $null
$adChanged = $false
# An address outside the accepted domains of the tenant.
$isExternal = { param($Address) ([string]$Address) -match '@([^@\s>\]]+)$' -and $domains -notcontains $Matches[1].ToLowerInvariant() }

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Gegevens controleren' -ScriptBlock {
    $script:account = Get-WorkflowUser -JorContext $JorContext -Identity $User -Select "$WorkflowUserFields,assignedLicenses,licenseAssignmentStates,onPremisesSecurityIdentifier"
    if (-not $account) {
        throw "Medewerker '$User' niet gevonden."
    }
    $script:upn = [string]$account.userPrincipalName
    $script:synced = [bool]$account.onPremisesSyncEnabled
    $notes = [System.Collections.Generic.List[string]]::new()
    if ($synced) {
        if (-not $tenantProfile.isHybrid) {
            throw 'Dit account wordt gesynchroniseerd vanuit on-prem AD, maar de tenant staat niet als hybride ingesteld. Zet isHybrid en adServer in het tenantprofiel, zodat JorShell het account in AD kan uitschakelen.'
        }
        $script:ad = Get-JorAdParameter -JorContext $JorContext
        $script:adAccount = Get-ADUser -Identity ([string]$account.onPremisesSecurityIdentifier) -Properties Enabled, MemberOf @ad -ErrorAction Stop
        $notes.Add("Gesynchroniseerd vanuit AD ($($adAccount.SamAccountName)).")
        if ($HideFromAddressList -and -not $tenantProfile.exchangeHybrid) {
            # Without Exchange hybrid the address list setting comes from this AD attribute; check it exists before anything changes.
            try {
                $null = Get-ADUser -Identity $adAccount.DistinguishedName -Properties msExchHideFromAddressLists @ad -ErrorAction Stop
            }
            catch {
                throw "Verbergen in de adreslijst kan niet: on-prem AD kent het attribuut msExchHideFromAddressLists niet (geen Exchange-schema). Zet die optie uit. ($($_.Exception.Message))"
            }
        }
    }

    if ($Successor) {
        $script:successorUser = Get-WorkflowUser -JorContext $JorContext -Identity $Successor -Select 'id,displayName,userPrincipalName,mail'
        if (-not $successorUser) { throw "Overnemer '$Successor' niet gevonden." }
    }
    else {
        try {
            $script:successorUser = Invoke-JorGraph -JorContext $JorContext -Uri "users/$($account.id)/manager?`$select=id,displayName,userPrincipalName,mail"
            if ($successorUser) { $notes.Add("Overnemer: de manager, $($successorUser.displayName).") }
        }
        catch {
            if ($_.Exception.Message -notmatch '^Graph-fout 404') { throw }
        }
    }
    if ($successorUser -and $successorUser.id -eq $account.id) {
        throw 'De overnemer kan niet de medewerker zelf zijn.'
    }
    if (-not $successorUser) {
        $notes.Add('Geen overnemer en geen manager: mailbox- en OneDrive-toegang en doorsturen worden overgeslagen.')
    }

    $skuNames = @{}
    foreach ($sku in Invoke-JorGraph -JorContext $JorContext -Uri 'subscribedSkus?$select=skuId,skuPartNumber' -All) { $skuNames[[string]$sku.skuId] = [string]$sku.skuPartNumber }
    $script:groups = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($account.id)/memberOf/microsoft.graph.group?`$select=$WorkflowGroupFields,onPremisesSecurityIdentifier,assignedLicenses&`$top=999" -All)
    $script:roles = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($account.id)/memberOf/microsoft.graph.directoryRole?`$select=id,displayName" -All)
    $states = @($account.licenseAssignmentStates | Where-Object { $_ })
    $script:licenses = @(foreach ($license in @($account.assignedLicenses | Where-Object { $_ })) {
            $skuId = [string]$license.skuId
            $via = @($states | Where-Object { [string]$_.skuId -eq $skuId -and $_.assignedByGroup } | ForEach-Object { [string]$_.assignedByGroup })
            $direct = @($states | Where-Object { [string]$_.skuId -eq $skuId -and -not $_.assignedByGroup }).Count -gt 0 -or ($states.Count -eq 0)
            [pscustomobject]@{ skuId = $skuId; sku = $(if ($skuNames[$skuId]) { $skuNames[$skuId] } else { $skuId }); direct = $direct; viaGroup = $via.Count -gt 0; groupIds = $via }
        })
    if ($roles.Count -gt 0) {
        $notes.Add("Let op: heeft beheerrol(len) $(($roles.displayName) -join ', '). Die haalt deze workflow niet weg.")
    }

    # Groups the employee owns, and whether someone else owns them too.
    $script:ownedGroups = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($account.id)/ownedObjects" -All | Where-Object { [string]$_.'@odata.type' -eq '#microsoft.graph.group' } | ForEach-Object {
            $group = $_
            $others = @(Invoke-JorGraph -JorContext $JorContext -Uri "groups/$($group.id)/owners?`$select=id" -All | Where-Object { [string]$_.id -ne [string]$account.id })
            [pscustomobject]@{
                id = [string]$group.id; displayName = [string]$group.displayName; groupTypes = @($group.groupTypes); mailEnabled = [bool]$group.mailEnabled
                onPremisesSyncEnabled = [bool]$group.onPremisesSyncEnabled; soleOwner = $others.Count -eq 0
            }
        })
    $sole = @($ownedGroups | Where-Object { $_.soleOwner })
    if ($sole.Count -gt 0) {
        $notes.Add("Enige eigenaar van $($sole.Count) groep(en): $(($sole.displayName) -join ', ').")
    }
    $script:reports = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($account.id)/directReports?`$select=id,displayName,userPrincipalName" -All)
    if ($reports.Count -gt 0) {
        $notes.Add("Is manager van $($reports.Count) medewerker(s): geef ze een nieuwe manager (zie het rapport).")
    }

    $script:mailbox = @(Get-EXOMailbox -Identity $upn -Properties RecipientTypeDetails, ArchiveStatus, LitigationHoldEnabled, ForwardingAddress, ForwardingSmtpAddress, DeliverToMailboxAndForward, HiddenFromAddressListsEnabled -ErrorAction SilentlyContinue) | Select-Object -First 1
    if ($mailbox) {
        try {
            $script:domains = @(Get-AcceptedDomain -ErrorAction Stop | ForEach-Object { ([string]$_.DomainName).ToLowerInvariant() })
            $script:forwardRules = @(Get-InboxRule -Mailbox $upn -ErrorAction Stop | ForEach-Object {
                    $rule = $_
                    $targets = @(Get-ActionForwardTarget -Rule $rule | Where-Object { $_ })
                    if ($targets.Count -gt 0) {
                        [pscustomobject]@{
                            id = $(if ($rule.RuleIdentity) { [string]$rule.RuleIdentity } else { [string]$rule.Name }); name = [string]$rule.Name; enabled = [bool]$rule.Enabled
                            targets = $targets; external = @($targets | Where-Object { & $isExternal $_ }).Count -gt 0
                        }
                    }
                })
        }
        catch {
            $script:rulesNote = "Doorsturen niet gecontroleerd: inboxregels of domeinen niet gelezen ($($_.Exception.Message))."
        }
        $statistics = @(Get-EXOMailboxStatistics -Identity $upn -ErrorAction SilentlyContinue) | Select-Object -First 1
        if ($statistics -and [string]$statistics.TotalItemSize -match '\(([\d,.]+) bytes\)') {
            $script:mailboxBytes = [long]($Matches[1] -replace '[,.]', '')
        }
        $reasons = @()
        if ($mailboxBytes -gt 50GB) { $reasons += 'groter dan 50 GB' }
        if ([string]$mailbox.ArchiveStatus -eq 'Active') { $reasons += 'archief actief' }
        if ($mailbox.LitigationHoldEnabled) { $reasons += 'litigation hold' }
        if ($reasons.Count -gt 0 -and $ConvertMailbox) {
            $script:keepLicenses = $true
            $script:keepReason = "De gedeelde mailbox heeft een licentie nodig ($($reasons -join ', '))"
            $notes.Add("$keepReason`: licenties en licentiegroepen blijven staan.")
        }
    }
    else {
        $notes.Add('Geen mailbox in Exchange Online.')
    }

    try {
        $script:devices = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($account.id)/managedDevices?`$select=id,deviceName,operatingSystem,managedDeviceOwnerType,managementState" -All)
    }
    catch {
        $script:devices = @()
        $script:devicesNote = "Apparaten niet gelezen: $($_.Exception.Message)"
    }
    $script:methods = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($account.id)/authentication/methods" -All | Where-Object { $methodPaths.Contains([string]$_.'@odata.type') })

    $summary = "$($account.displayName) ($upn): $($groups.Count) groep(en), $($licenses.Count) licentie(s), $(@($devices).Count) apparaat/apparaten, $($methods.Count) MFA-methode(s)."
    @{ Status = 'Done'; Detail = (@($summary) + $notes) -join ' ' }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Snapshot opslaan' -ScriptBlock {
    $stamp = Get-Date -Format 'yyyy-MM-dd_HHmmss'
    $script:folder = Join-Path (Get-JorTenantDataPath -Tenant $tenantProfile.id -ChildPath 'offboarding') "$stamp-$(ConvertTo-WorkflowNamePart -Text $upn.Split('@')[0])"
    $permissions = @()
    $sendAs = @()
    $sharedAccess = @()
    if (-not $preview -and $mailbox) {
        $permissions = @(Get-EXOMailboxPermission -Identity $upn -ErrorAction SilentlyContinue | Where-Object { -not $_.IsInherited -and [string]$_.User -notmatch '^NT AUTHORITY\\' } |
                ForEach-Object { [ordered]@{ user = [string]$_.User; rights = (@($_.AccessRights) -join ', ') } })
        $sendAs = @(Get-EXORecipientPermission -Identity $upn -ErrorAction SilentlyContinue | Where-Object { [string]$_.Trustee -notmatch '^NT AUTHORITY\\' } |
                ForEach-Object { [ordered]@{ user = [string]$_.Trustee; rights = (@($_.AccessRights) -join ', ') } })
        $sharedAccess = @(Get-EXOMailbox -RecipientTypeDetails SharedMailbox -ResultSize 500 -ErrorAction SilentlyContinue | ForEach-Object {
                $shared = $_
                Get-EXOMailboxPermission -Identity $shared.PrimarySmtpAddress -User $upn -ErrorAction SilentlyContinue |
                    ForEach-Object { [ordered]@{ mailbox = [string]$shared.PrimarySmtpAddress; rights = (@($_.AccessRights) -join ', ') } }
            })
    }
    $kind = {
        param($Group)
        $types = @($Group.groupTypes)
        if ($types -contains 'DynamicMembership') { 'dynamisch' }
        elseif ($Group.onPremisesSyncEnabled) { 'uit on-prem AD' }
        elseif ($types -contains 'Unified') { 'Microsoft 365' }
        elseif ($Group.mailEnabled -and $Group.securityEnabled) { 'beveiliging met e-mail' }
        elseif ($Group.mailEnabled) { 'distributielijst' }
        else { 'beveiliging' }
    }
    $script:snapshot = [ordered]@{
        schema                = 1
        createdAt             = [datetime]::UtcNow.ToString('o')
        tenant                = $tenantProfile.id
        user                  = [ordered]@{
            id = $account.id; userPrincipalName = $upn; displayName = $account.displayName; department = $account.department; jobTitle = $account.jobTitle
            accountEnabled = $account.accountEnabled; synced = $synced
        }
        successor             = if ($successorUser) { [ordered]@{ id = $successorUser.id; userPrincipalName = $successorUser.userPrincipalName; displayName = $successorUser.displayName } } else { $null }
        request               = [ordered]@{ ticket = $Ticket.Trim(); requestedBy = $RequestedBy.Trim(); lastWorkingDay = $LastWorkingDay.Trim() }
        groups                = @($groups | ForEach-Object { [ordered]@{ id = $_.id; displayName = $_.displayName; mail = $_.mail; kind = (& $kind $_); assignsLicenses = @($_.assignedLicenses | Where-Object { $_ }).Count -gt 0 } })
        licenses              = @($licenses | ForEach-Object { [ordered]@{ skuId = $_.skuId; sku = $_.sku; direct = $_.direct; viaGroup = $_.viaGroup; groupIds = @($_.groupIds) } })
        roles                 = @($roles | ForEach-Object { [ordered]@{ id = $_.id; displayName = $_.displayName } })
        ownedGroups           = @($ownedGroups | ForEach-Object { [ordered]@{ id = $_.id; displayName = $_.displayName; soleOwner = $_.soleOwner } })
        directReports         = @($reports | ForEach-Object { [ordered]@{ id = $_.id; userPrincipalName = $_.userPrincipalName; displayName = $_.displayName } })
        mailbox               = if ($mailbox) {
            [ordered]@{
                type = [string]$mailbox.RecipientTypeDetails; size = $(if ($null -ne $mailboxBytes) { '{0:N1} GB' -f ($mailboxBytes / 1GB) } else { 'onbekend' })
                archive = [string]$mailbox.ArchiveStatus; litigationHold = [bool]$mailbox.LitigationHoldEnabled
                forwarding = (@($mailbox.ForwardingAddress, $mailbox.ForwardingSmtpAddress) | Where-Object { $_ }) -join ', '
                hiddenFromAddressLists = [bool]$mailbox.HiddenFromAddressListsEnabled
            }
        }
        else { $null }
        mailboxPermissions    = $permissions + $sendAs
        sharedMailboxAccess   = $sharedAccess
        forwardingRules       = @($forwardRules | ForEach-Object { [ordered]@{ name = $_.name; enabled = $_.enabled; targets = @($_.targets); external = $_.external } })
        devices               = @(@($devices) | Where-Object { $_ } | ForEach-Object { [ordered]@{ id = $_.id; deviceName = $_.deviceName; operatingSystem = $_.operatingSystem; ownerType = $_.managedDeviceOwnerType } })
        authenticationMethods = @($methods | ForEach-Object { [ordered]@{ id = $_.id; type = $methodPaths[[string]$_.'@odata.type'][1] } })
    }
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Snapshot opslaan in JorShell' -ScriptBlock {
        $null = New-Item -ItemType Directory -Path $folder -Force
        [System.IO.File]::WriteAllText((Join-Path $folder 'snapshot.json'), ($snapshot | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))
    }
    if (-not $preview) {
        "Opgeslagen in $folder."
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Aanmelden blokkeren' -ScriptBlock {
    if ($synced) {
        if (-not $adAccount.Enabled) {
            return @{ Status = 'Skipped'; Detail = 'Al uitgeschakeld in AD.' }
        }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Account uitschakelen in AD' -ScriptBlock {
            Disable-ADAccount -Identity $adAccount.DistinguishedName @ad -ErrorAction Stop
        }
        $script:adChanged = $true
        return
    }
    if ($account.accountEnabled -eq $false) {
        return @{ Status = 'Skipped'; Detail = 'Aanmelden was al geblokkeerd.' }
    }
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Aanmelden blokkeren' -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Method PATCH -Uri "users/$($account.id)" -Body @{ accountEnabled = $false }
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Sessies intrekken' -ScriptBlock {
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Alle sessies en vernieuwingstokens intrekken' -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "users/$($account.id)/revokeSignInSessions"
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Wachtwoord resetten' -ScriptBlock {
    # A random password nobody gets to see: it is never shown or stored.
    if ($synced) {
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Wachtwoord resetten in AD (willekeurig, niet bewaard)' -ScriptBlock {
            $secret = [System.Net.NetworkCredential]::new('', (New-JorPassword -Length 32)).SecurePassword
            Set-ADAccountPassword -Identity $adAccount.DistinguishedName -Reset -NewPassword $secret @ad -ErrorAction Stop
        }
        $script:adChanged = $true
        return
    }
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Wachtwoord resetten (willekeurig, niet bewaard)' -ScriptBlock {
        Invoke-JorGraph -JorContext $JorContext -Method PATCH -Uri "users/$($account.id)" -Body @{ passwordProfile = @{ forceChangePasswordNextSignIn = $true; password = (New-JorPassword -Length 32) } }
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'MFA-methodes verwijderen' -SkipReason $(if (-not $RemoveMfa) { 'Niet gekozen.' }) -ScriptBlock {
    if ($methods.Count -eq 0) {
        return @{ Status = 'Skipped'; Detail = 'Geen MFA-methodes.' }
    }
    $ordered = foreach ($type in $methodPaths.Keys) { $methods | Where-Object { [string]$_.'@odata.type' -eq $type } }
    foreach ($method in $ordered) {
        $path = $methodPaths[[string]$method.'@odata.type']
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "MFA-methode verwijderen: $($path[1]) ($($method.id))" -ScriptBlock {
            Invoke-JorGraph -JorContext $JorContext -Method DELETE -Uri "users/$($account.id)/authentication/$($path[0])/$($method.id)"
        }
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Mailbox naar gedeeld en toegang overnemer' -SkipReason $(if (-not $mailbox) { 'Geen mailbox.' }) -ScriptBlock {
    $notes = [System.Collections.Generic.List[string]]::new()
    if (-not $ConvertMailbox) {
        $notes.Add('Omzetten niet gekozen.')
    }
    elseif ([string]$mailbox.RecipientTypeDetails -eq 'SharedMailbox') {
        $notes.Add('Is al een gedeelde mailbox.')
    }
    else {
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Mailbox omzetten naar gedeeld' -ScriptBlock {
            Set-Mailbox -Identity $upn -Type Shared -Confirm:$false -ErrorAction Stop
        }
        if ($synced -and $tenantProfile.exchangeHybrid) {
            $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Externe mailbox op gedeeld zetten (Exchange on-prem)' -ScriptBlock {
                Invoke-JorExchangeOnPrem -JorContext $JorContext -ArgumentList $upn -ScriptBlock { param($Identity) Set-RemoteMailbox -Identity $Identity -Type Shared }
            }
        }
    }
    if (-not $successorUser) {
        $notes.Add('Geen overnemer.')
    }
    else {
        $hasAccess = @(Get-EXOMailboxPermission -Identity $upn -User $successorUser.userPrincipalName -ErrorAction SilentlyContinue |
                Where-Object { @($_.AccessRights) -contains 'FullAccess' -and -not $_.Deny }).Count -gt 0
        if ($hasAccess) {
            $notes.Add("$($successorUser.displayName) had al volledige toegang.")
        }
        else {
            $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Volledige toegang voor $($successorUser.userPrincipalName)" -ScriptBlock {
                $null = Add-MailboxPermission -Identity $upn -User $successorUser.userPrincipalName -AccessRights FullAccess -InheritanceType All -AutoMapping $true -Confirm:$false -ErrorAction Stop
            }
        }
    }
    if ($notes.Count -gt 0) { $notes -join ' ' }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Extern doorsturen uitzetten' -SkipReason $(if (-not $mailbox) { 'Geen mailbox.' }) -ScriptBlock {
    if ($rulesNote) {
        throw $rulesNote
    }
    $notes = [System.Collections.Generic.List[string]]::new()
    $smtp = [string]$mailbox.ForwardingSmtpAddress -replace '^smtp:', ''
    if ($smtp -and (& $isExternal $smtp)) {
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Doorsturen naar $smtp uitzetten" -ScriptBlock {
            Set-Mailbox -Identity $upn -ForwardingSmtpAddress $null -Confirm:$false -ErrorAction Stop
        }
    }
    elseif ($smtp) {
        $notes.Add("Stuurt intern door naar $smtp; blijft staan.")
    }
    if ($mailbox.ForwardingAddress -and -not $ForwardMail) {
        $notes.Add("Stuurt door naar $($mailbox.ForwardingAddress); controleer of dat nog moet.")
    }
    foreach ($rule in @($forwardRules | Where-Object { $_.enabled })) {
        if (-not $rule.external) {
            $notes.Add("Inboxregel '$($rule.name)' stuurt intern door naar $($rule.targets -join ', '); blijft staan.")
            continue
        }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Inboxregel '$($rule.name)' uitzetten (stuurt door naar $($rule.targets -join ', '))" -ScriptBlock {
            # -Force: the rule is changed outside Outlook, which drops client-only Outlook rules of this mailbox without asking.
            Disable-InboxRule -Identity $rule.id -Mailbox $upn -Force -Confirm:$false -ErrorAction Stop
        }
    }
    if ($notes.Count -gt 0) { $notes -join ' ' }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Automatisch antwoord' -SkipReason $(if (-not $AutoReply) { 'Niet gekozen.' } elseif (-not $mailbox) { 'Geen mailbox.' }) -ScriptBlock {
    $message = $AutoReply.Trim()
    $current = Get-MailboxAutoReplyConfiguration -Identity $upn -ErrorAction Stop
    if ([string]$current.AutoReplyState -eq 'Enabled' -and ([string]$current.ExternalMessage).Contains([System.Net.WebUtility]::HtmlEncode($message).Split("`n")[0].Trim())) {
        return @{ Status = 'Skipped'; Detail = 'Staat al aan met deze tekst.' }
    }
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Automatisch antwoord aanzetten' -ScriptBlock {
        $html = ($message -split "`r?`n" | ForEach-Object { [System.Net.WebUtility]::HtmlEncode($_) }) -join '<br>'
        Set-MailboxAutoReplyConfiguration -Identity $upn -AutoReplyState Enabled -InternalMessage $html -ExternalMessage $html -ExternalAudience All -Confirm:$false -ErrorAction Stop
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Mail doorsturen naar overnemer' -SkipReason $(if (-not $ForwardMail) { 'Niet gekozen.' } elseif (-not $mailbox) { 'Geen mailbox.' } elseif (-not $successorUser) { 'Geen overnemer.' }) -ScriptBlock {
    $target = [string]$successorUser.userPrincipalName
    $forwarding = [string]$mailbox.ForwardingAddress
    $recipient = @(Get-EXORecipient -Identity $target -ErrorAction SilentlyContinue) | Select-Object -First 1
    if ($forwarding -and $recipient -and ($forwarding -eq [string]$recipient.Name -or $forwarding -eq [string]$recipient.Identity -or $forwarding -eq $target)) {
        return @{ Status = 'Skipped'; Detail = "Stuurt al door naar $target." }
    }
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Mail doorsturen naar $target (en bewaren)" -ScriptBlock {
        Set-Mailbox -Identity $upn -ForwardingAddress $target -DeliverToMailboxAndForward $true -Confirm:$false -ErrorAction Stop
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Vergaderingen annuleren' -SkipReason $(if (-not $CancelMeetings) { 'Niet gekozen.' } elseif (-not $mailbox) { 'Geen mailbox.' }) -ScriptBlock {
    # Exchange cancels only meetings this mailbox organizes; a second run finds none left.
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Vergaderingen annuleren die de medewerker organiseert (komende 5 jaar)' -ScriptBlock {
        Remove-CalendarEvents -Identity $upn -CancelOrganizedMeetings -QueryWindowInDays 1825 -Confirm:$false -ErrorAction Stop
    }
    'De deelnemers krijgen een annulering.'
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Verbergen in adreslijst' -SkipReason $(if (-not $HideFromAddressList) { 'Niet gekozen.' } elseif (-not $mailbox) { 'Geen mailbox.' }) -ScriptBlock {
    if ($mailbox.HiddenFromAddressListsEnabled) {
        return @{ Status = 'Skipped'; Detail = 'Al verborgen.' }
    }
    # A synchronized account takes this setting from on-premises: the remote mailbox, or the AD attribute without Exchange hybrid.
    if ($synced -and $tenantProfile.exchangeHybrid) {
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Verbergen in de adreslijst (Exchange on-prem)' -ScriptBlock {
            Invoke-JorExchangeOnPrem -JorContext $JorContext -ArgumentList $upn -ScriptBlock { param($Identity) Set-RemoteMailbox -Identity $Identity -HiddenFromAddressListsEnabled $true }
        }
        $script:adChanged = $true
    }
    elseif ($synced) {
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Verbergen in de adreslijst (msExchHideFromAddressLists in AD)' -ScriptBlock {
            Set-ADUser -Identity $adAccount.DistinguishedName -Replace @{ msExchHideFromAddressLists = $true } @ad -ErrorAction Stop
        }
        $script:adChanged = $true
    }
    else {
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Verbergen in de adreslijst' -ScriptBlock {
            Set-Mailbox -Identity $upn -HiddenFromAddressListsEnabled $true -Confirm:$false -ErrorAction Stop
        }
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'OneDrive-toegang voor overnemer' -SkipReason $(if (-not $ShareOneDrive) { 'Niet gekozen.' } elseif (-not $successorUser) { 'Geen overnemer.' }) -ScriptBlock {
    $operation = "OneDrive delen met $($successorUser.userPrincipalName) (bewerken)"
    $drive = $null
    try {
        $drive = Invoke-JorGraph -JorContext $JorContext -Uri "users/$($account.id)/drive?`$select=id,webUrl"
    }
    catch {
        $message = $_.Exception.Message
        if ($message -match '^Graph-fout 404') {
            return @{ Status = 'Skipped'; Detail = 'Heeft geen OneDrive.' }
        }
        if ($message -notmatch '^Graph-fout (401|403)') { throw }
        if ($preview) {
            # The preview reads with the Reader role, which may not open someone else's OneDrive.
            $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation $operation -ScriptBlock { }
            return @{ Status = 'Planned'; Detail = 'De preview kan de OneDrive niet lezen; bij het uitvoeren wordt hij gedeeld als hij bestaat.' }
        }
        return @{ Status = 'Skipped'; Detail = 'Geen toegang tot deze OneDrive (met je eigen account ben je meestal geen eigenaar). Geef de overnemer toegang via het SharePoint-beheercentrum.' }
    }
    $granted = @(Invoke-JorGraph -JorContext $JorContext -Uri "drives/$($drive.id)/root/permissions" -All | Where-Object {
            $identities = @($_.grantedToV2) + @($_.grantedToIdentitiesV2) | Where-Object { $_ }
            @($identities | Where-Object { $_.user -and [string]$_.user.id -eq [string]$successorUser.id }).Count -gt 0
        })
    if ($granted.Count -gt 0) {
        return @{ Status = 'Skipped'; Detail = "$($successorUser.displayName) heeft al toegang." }
    }
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation $operation -ScriptBlock {
        $email = if ($successorUser.mail) { $successorUser.mail } else { $successorUser.userPrincipalName }
        Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "drives/$($drive.id)/root/invite" -Body @{
            requireSignIn = $true; sendInvitation = $false; roles = @('write'); recipients = @(@{ email = $email })
        }
    }
    if ($drive.webUrl) { "OneDrive: $($drive.webUrl)" }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Eigenaarschap naar overnemer' -SkipReason $(if (-not $TransferOwnership) { 'Niet gekozen.' } elseif (-not $successorUser) { 'Geen overnemer.' }) -ScriptBlock {
    $sole = @($ownedGroups | Where-Object { $_.soleOwner })
    if ($sole.Count -eq 0) {
        return @{ Status = 'Skipped'; Detail = $(if ($ownedGroups.Count -gt 0) { "Elke groep van de $($ownedGroups.Count) heeft nog een andere eigenaar." } else { 'Is van geen groep eigenaar.' }) }
    }
    $notes = [System.Collections.Generic.List[string]]::new()
    $memberOf = Get-WorkflowMemberOf -JorContext $JorContext -User $successorUser
    $successorRef = @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$($successorUser.id)" }
    foreach ($group in $sole) {
        $unified = $group.groupTypes -contains 'Unified'
        # Graph only manages owners of Microsoft 365 and cloud security groups.
        if ($group.onPremisesSyncEnabled) {
            $notes.Add("$($group.displayName): komt uit on-prem AD, regel de eigenaar daar.")
            continue
        }
        if ($group.mailEnabled -and -not $unified) {
            $notes.Add("$($group.displayName): distributielijst of beveiligingsgroep met e-mail, regel de eigenaar in Exchange.")
            continue
        }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "$($successorUser.userPrincipalName) eigenaar maken van '$($group.displayName)'" -ScriptBlock {
            Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "groups/$($group.id)/owners/`$ref" -Body $successorRef
        }
        # A team owner must also be a member to show up in Teams (a dynamic group sets its members itself).
        if ($unified -and $group.groupTypes -notcontains 'DynamicMembership' -and -not $memberOf.Contains($group.id)) {
            $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "$($successorUser.userPrincipalName) lid maken van '$($group.displayName)'" -ScriptBlock {
                Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "groups/$($group.id)/members/`$ref" -Body $successorRef
            }
        }
    }
    if ($notes.Count -gt 0) { $notes -join ' ' }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Uit groepen halen' -ScriptBlock {
    if ($groups.Count -eq 0) {
        return @{ Status = 'Skipped'; Detail = 'Geen groepen.' }
    }
    $notes = [System.Collections.Generic.List[string]]::new()
    foreach ($group in $groups) {
        $types = @($group.groupTypes)
        if ($types -contains 'DynamicMembership') {
            $notes.Add("$($group.displayName): dynamisch, pas de regel of de attributen aan.")
            continue
        }
        if ($keepLicenses -and @($group.assignedLicenses | Where-Object { $_ }).Count -gt 0) {
            $notes.Add("$($group.displayName): blijft (wijst licenties toe; $keepReason).")
            continue
        }
        if ($group.onPremisesSyncEnabled) {
            if (-not $synced -and -not $tenantProfile.isHybrid) {
                $notes.Add("$($group.displayName): komt uit on-prem AD en de tenant is niet hybride ingesteld.")
                continue
            }
            $adGroups = if ($ad.Count -gt 0) { $ad } else { Get-JorAdParameter -JorContext $JorContext }
            $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Verwijderen uit AD-groep '$($group.displayName)'" -ScriptBlock {
                $member = if ($adAccount) { $adAccount.DistinguishedName } else { (Get-ADUser -Filter "UserPrincipalName -eq '$upn'" @adGroups).DistinguishedName }
                Remove-ADGroupMember -Identity ([string]$group.onPremisesSecurityIdentifier) -Members $member -Confirm:$false @adGroups -ErrorAction Stop
            }
            $script:adChanged = $true
            continue
        }
        if ($group.mailEnabled -and $types -notcontains 'Unified') {
            $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Verwijderen uit distributielijst '$($group.displayName)'" -ScriptBlock {
                Remove-DistributionGroupMember -Identity $group.mail -Member $upn -BypassSecurityGroupManagerCheck -Confirm:$false -ErrorAction Stop
            }
            continue
        }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Verwijderen uit groep '$($group.displayName)'" -ScriptBlock {
            Invoke-JorGraph -JorContext $JorContext -Method DELETE -Uri "groups/$($group.id)/members/$($account.id)/`$ref"
        }
    }
    if ($notes.Count -gt 0) { $notes -join ' ' }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Licenties verwijderen' -ScriptBlock {
    if ($licenses.Count -eq 0) {
        return @{ Status = 'Skipped'; Detail = 'Geen licenties.' }
    }
    if ($keepLicenses) {
        return @{ Status = 'Skipped'; Detail = "$keepReason. Controleer de mailbox en verwijder de licenties daarna zelf." }
    }
    $direct = @($licenses | Where-Object { $_.direct })
    $viaGroup = @($licenses | Where-Object { $_.viaGroup -and -not $_.direct })
    $notes = [System.Collections.Generic.List[string]]::new()
    if ($viaGroup.Count -gt 0) {
        $notes.Add("$(($viaGroup.sku) -join ', ') via groepen: vervalt met het groepslidmaatschap.")
    }
    if ($mailbox -and -not $ConvertMailbox -and [string]$mailbox.RecipientTypeDetails -ne 'SharedMailbox') {
        $notes.Add('Let op: de mailbox is niet omgezet; zonder licentie wordt hij na 30 dagen verwijderd.')
    }
    if ($direct.Count -gt 0) {
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Licenties verwijderen: $(($direct.sku | Sort-Object) -join ', ')" -ScriptBlock {
            Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "users/$($account.id)/assignLicense" -Body @{ addLicenses = @(); removeLicenses = @($direct.skuId) }
        }
    }
    elseif ($notes.Count -gt 0) {
        return @{ Status = 'Skipped'; Detail = $notes -join ' ' }
    }
    if ($notes.Count -gt 0) { $notes -join ' ' }
}

$deviceLabel = @{ retire = 'Buiten gebruik stellen'; wipe = 'Wissen (fabrieksinstellingen)' }
$ownerLabel = @{ company = 'bedrijf'; personal = 'privé' }
Invoke-JorWorkflowStep -Workflow $workflow -Name 'Intune-apparaten' -SkipReason $(if ($DeviceAction -eq 'none') { 'Niet gekozen.' }) -ScriptBlock {
    if ($devicesNote) {
        throw $devicesNote
    }
    $list = @(@($devices) | Where-Object { $_ })
    if ($list.Count -eq 0) {
        return @{ Status = 'Skipped'; Detail = 'Geen apparaten in Intune.' }
    }
    $pending = 0
    $personal = 0
    foreach ($device in $list) {
        if ([string]$device.managementState -match 'Pending|retire|wipe') {
            $pending++
            continue
        }
        # Never reset a private phone: only company devices are wiped, the rest (personal, unknown) is retired.
        $action = $DeviceAction
        if ($action -eq 'wipe' -and [string]$device.managedDeviceOwnerType -ne 'company') {
            $action = 'retire'
            $personal++
        }
        $owner = if ($ownerLabel[[string]$device.managedDeviceOwnerType]) { $ownerLabel[[string]$device.managedDeviceOwnerType] } else { 'eigenaar onbekend' }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "$($deviceLabel[$action]): $($device.deviceName) ($($device.operatingSystem), $owner)" -ScriptBlock {
            if ($action -eq 'wipe') {
                Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "deviceManagement/managedDevices/$($device.id)/wipe" -Body @{ keepEnrollmentData = $false; keepUserData = $false }
            }
            else {
                Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "deviceManagement/managedDevices/$($device.id)/retire"
            }
        }
    }
    $notes = @()
    if ($personal -gt 0) { $notes += "$personal privé-apparaat/apparaten buiten gebruik gesteld in plaats van gewist." }
    if ($pending -gt 0) { $notes += "$pending apparaat/apparaten had(den) al een actie in behandeling." }
    if ($notes) { $notes -join ' ' }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Synchroniseren met Entra ID' -SkipReason $(if (-not $tenantProfile.isHybrid) { 'Niet hybride.' } elseif (-not $synced -and -not $adChanged) { 'Geen wijzigingen in AD.' }) -ScriptBlock {
    $template = (Get-JorRoleTemplate -Tenant $tenantProfile.id).Defaults
    if (-not $template.onPrem.syncServer) {
        return @{ Status = 'Skipped'; Detail = 'Geen defaults.onPrem.syncServer in config/roletemplates.json: de wijzigingen komen mee met de volgende geplande synchronisatie (standaard binnen 30 min).' }
    }
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Synchronisatie starten op $($template.onPrem.syncServer)" -ScriptBlock {
        Start-JorAdSync -JorContext $JorContext -Server $template.onPrem.syncServer
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Offboardingrapport' -ScriptBlock {
    if ($preview) {
        return @{ Status = 'Planned'; Detail = 'Na het uitvoeren: rapport (HTML, printbaar als PDF) en snapshot in data/<tenant>/offboarding/, en als download bij de run.' }
    }
    $identity = Get-JorIdentity
    $header = [ordered]@{
        displayName = $account.displayName
        user        = $upn
        tenant      = "$($tenantProfile.displayName) ($($tenantProfile.primaryDomain))"
        date        = (Get-Date).ToString('d MMMM yyyy HH:mm', [cultureinfo]'nl-NL')
        by          = $(if ($JorContext.Account) { "$($JorContext.Account) op $($identity.Computer)" } else { "$($identity.User) op $($identity.Computer)" })
        version     = (Get-JorConfig).Version
    }
    $null = New-Item -ItemType Directory -Path $folder -Force
    $path = Join-Path $folder 'rapport.html'
    $html = ConvertTo-OffboardingHtml -Snapshot $snapshot -Steps @($workflow.Steps) -Header $header
    [System.IO.File]::WriteAllText($path, $html, [System.Text.UTF8Encoding]::new($false))
    $baseName = "offboarding-$(ConvertTo-WorkflowNamePart -Text $upn.Split('@')[0])"
    Publish-JorRunFile -Path $path -Name "$baseName.html"
    Publish-JorRunFile -Path (Join-Path $folder 'snapshot.json') -Name "$baseName-snapshot.json"
    @{ Status = 'Done'; Detail = "Rapport en snapshot in $folder; ook te downloaden bij deze run." }
}

Complete-JorWorkflow -Workflow $workflow
