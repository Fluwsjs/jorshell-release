<#
.SYNOPSIS
    Onboarding of a new employee: account, attributes, manager, groups, Teams, mail.
.DESCRIPTION
    Numbered, idempotent steps (see New-JorWorkflow). Running it again for the same person
    skips what is already in place: an account with the same UPN and the same name that was
    created in the last 30 days is taken as this person's account.

    Cloud tenants create the account in Entra ID. Hybrid tenants (isHybrid) create it in
    on-premises AD, enable the remote mailbox when the tenant has Exchange hybrid, start a
    delta synchronization and wait until the account is in Entra ID.

    Sign-in: a temporary password, or a Temporary Access Pass (TAP) that works from 07:00 on the
    start date, so nobody knows a password before day 1 and the employee registers MFA at the
    first sign-in. Either is shown once in JorShell (Write-JorSecret) and never logged. With a
    TAP the account still gets a random password that nobody sees.

    Licences come from groups of the profile, or are assigned directly (profile 'licenses') in
    tenants without licences via groups. When the mailbox is not there after the waiting time,
    the Exchange steps are skipped: run 'Onboarding afronden' later.

    The run ends with a printable welcome letter (without the password or pass) for the manager.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Parameters are used inside the workflow step script blocks, which run in this scope.')]
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [PSTypeName('JorShell.Context')]
    $JorContext,

    [Parameter(Mandatory)]
    [string]
    $FirstName,

    [Parameter(Mandatory)]
    [string]
    $LastName,

    [Parameter(Mandatory)]
    [string]
    $RoleTemplate,

    [string]
    $Domain,

    [string]
    $Department,

    [string]
    $JobTitle,

    [string]
    $Manager,

    [string]
    $StartDate,

    [string]
    $MobilePhone,

    [string]
    $OfficeLocation,

    [string]
    $EmployeeId,

    [ValidateSet('password', 'tap')]
    [string]
    $SignInMethod = 'password',

    [string]
    $Ticket,

    [string]
    $RequestedBy,

    [string]
    $UserPrincipalName
)

. (Join-Path $PSScriptRoot '..' '_workflows' 'WorkflowHelpers.ps1')
. (Join-Path $PSScriptRoot '..' '_workflows' 'WelcomeLetter.ps1')

$tenantProfile = $JorContext.Tenant
$preview = [bool]$JorContext.WhatIf
$hybrid = [bool]$tenantProfile.isHybrid
$exchangeHybrid = $hybrid -and [bool]$tenantProfile.exchangeHybrid
$FirstName = $FirstName.Trim()
$LastName = $LastName.Trim()
$displayName = "$FirstName $LastName"
$template = Get-JorRoleTemplate -Tenant $tenantProfile.id -Id $RoleTemplate
$defaults = $template.defaults
$workflow = New-JorWorkflow -JorContext $JorContext -Name 'Onboarding' -Subject $displayName

# Values set by the steps (the steps are dot-sourced, so they share this scope).
$upn = $null
$user = $null
$created = $false
$managerUser = $null
$objects = $null
$adUser = $null
$password = $null
$mailbox = $null
$mailboxMissing = $false
$tapFrom = $null

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Gegevens en UPN controleren' -ScriptBlock {
    $domains = @(Invoke-JorGraph -JorContext $JorContext -Uri 'domains?$select=id,isVerified' -All | Where-Object { $_.isVerified })
    $chosenDomain = if ($Domain) { $Domain.Trim().ToLowerInvariant() } else { [string]$tenantProfile.primaryDomain }
    if (-not ($domains | Where-Object { $_.id -eq $chosenDomain })) {
        throw "Domein '$chosenDomain' is geen geverifieerd domein van de tenant. Kies uit: $(($domains.id | Sort-Object) -join ', ')."
    }
    if ($Manager) {
        $script:managerUser = Get-WorkflowUser -JorContext $JorContext -Identity $Manager -Select 'id,displayName,userPrincipalName'
        if (-not $managerUser) { throw "Manager '$Manager' niet gevonden." }
    }
    if ($hybrid) {
        if (-not $defaults.onPrem.ou) { throw "Deze tenant is hybride: zet defaults.onPrem.ou (de OU voor nieuwe accounts) in config/roletemplates.json." }
        if (-not $defaults.onPrem.syncServer) { throw 'Deze tenant is hybride: zet defaults.onPrem.syncServer (de Entra Connect-server) in config/roletemplates.json.' }
        if ($exchangeHybrid -and -not $defaults.onPrem.remoteRoutingDomain) { throw 'Exchange hybride: zet defaults.onPrem.remoteRoutingDomain (zoals contoso.mail.onmicrosoft.com) in config/roletemplates.json.' }
    }

    # The address: the one given, or the first free one of the format. An account with this
    # name created in the last 30 days counts as an earlier run of this onboarding.
    $candidates = if ($UserPrincipalName) {
        if ($UserPrincipalName.Trim() -notmatch '^[A-Za-z0-9._''-]+@[A-Za-z0-9.-]+$') { throw "'$UserPrincipalName' is geen geldige UPN." }
        @($UserPrincipalName.Trim().ToLowerInvariant())
    }
    else {
        @(Get-WorkflowUpnCandidate -FirstName $FirstName -LastName $LastName -Format $defaults.upnFormat -Domain $chosenDomain)
    }
    $notes = [System.Collections.Generic.List[string]]::new()
    foreach ($candidate in $candidates) {
        $existing = Get-WorkflowUser -JorContext $JorContext -Identity $candidate
        if ($existing) {
            $created = if ($existing.createdDateTime) { [datetime]::Parse([string]$existing.createdDateTime, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind) } else { [datetime]::MinValue }
            $sameName = $existing.givenName -eq $FirstName -and $existing.surname -eq $LastName
            if ($sameName -and $created -gt [datetime]::UtcNow.AddDays(-30)) {
                $script:upn = $existing.userPrincipalName
                $script:user = $existing
                $notes.Add("Bestaande account van $($created.ToLocalTime().ToString('d MMM yyyy', [cultureinfo]'nl-NL')) wordt gebruikt (zelfde naam). Geef een eigen UPN op als dit iemand anders is.")
                break
            }
            $notes.Add("$candidate is al in gebruik.")
            continue
        }
        if (Test-WorkflowAddressTaken -JorContext $JorContext -Address $candidate) {
            $notes.Add("$candidate is al in gebruik als e-mailadres.")
            continue
        }
        if ($hybrid) {
            $ad = Get-JorAdParameter -JorContext $JorContext
            $local = $candidate.Split('@')[0]
            $sam = if ($local.Length -gt 20) { $local.Substring(0, 20) } else { $local }
            $onPrem = @(Get-ADUser -Filter "UserPrincipalName -eq '$candidate' -or SamAccountName -eq '$sam'" -Properties GivenName, Surname, whenCreated @ad)
            if ($onPrem.Count -gt 0) {
                $match = $onPrem | Where-Object { $_.UserPrincipalName -eq $candidate -and $_.GivenName -eq $FirstName -and $_.Surname -eq $LastName -and $_.whenCreated -gt (Get-Date).AddDays(-30) } | Select-Object -First 1
                if ($match) {
                    $script:upn = $candidate
                    $script:adUser = $match
                    $notes.Add('Bestaande AD-account van deze persoon wordt gebruikt (nog niet gesynchroniseerd).')
                    break
                }
                $notes.Add("$candidate of $sam bestaat al in on-prem AD.")
                continue
            }
        }
        $script:upn = $candidate
        break
    }
    if (-not $upn) {
        throw "Geen vrij adres gevonden: $($notes -join ' ') Geef een eigen UPN op."
    }
    $script:objects = Resolve-WorkflowProfileObject -JorContext $JorContext -Template $template
    $summary = "UPN $upn, profiel $($template.name)"
    if ($managerUser) { $summary += ", manager $($managerUser.displayName)" }
    @{ Status = 'Done'; Detail = (@("$summary.") + $notes) -join ' ' }
}

# The attributes the account should have; empty values are left out.
$wantedDepartment = if ($Department) { $Department.Trim() } else { $template.department }
$wantedJobTitle = if ($JobTitle) { $JobTitle.Trim() } else { $template.jobTitle }
$attributes = [ordered]@{}
foreach ($pair in @(@('department', $wantedDepartment), @('jobTitle', $wantedJobTitle), @('companyName', $defaults.companyName), @('mobilePhone', $MobilePhone), @('officeLocation', $OfficeLocation), @('employeeId', $EmployeeId))) {
    if ($pair[1]) { $attributes[$pair[0]] = ([string]$pair[1]).Trim() }
}
if ($StartDate) {
    $attributes['employeeHireDate'] = "$($StartDate)T00:00:00Z"
}

if ($hybrid) {
    $ad = if ($workflow.Failed) { @{} } else { Get-JorAdParameter -JorContext $JorContext }

    Invoke-JorWorkflowStep -Workflow $workflow -Name 'Account aanmaken in on-prem AD' -ScriptBlock {
        if (-not $adUser) {
            $script:adUser = @(Get-ADUser -Filter "UserPrincipalName -eq '$upn'" -Properties GivenName, Surname @ad) | Select-Object -First 1
        }
        if ($adUser) {
            return @{ Status = 'Skipped'; Detail = "Bestaat al in AD ($($adUser.DistinguishedName)); wachtwoord niet gewijzigd." }
        }
        $local = $upn.Split('@')[0]
        $sam = if ($local.Length -gt 20) { $local.Substring(0, 20) } else { $local }
        $managerDn = $null
        if ($managerUser) {
            $managerDn = (@(Get-ADUser -Filter "UserPrincipalName -eq '$($managerUser.userPrincipalName)'" @ad) | Select-Object -First 1).DistinguishedName
        }
        if (-not $preview) {
            $script:password = New-JorPassword -Length $defaults.passwordLength
        }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Account aanmaken in AD ($($defaults.onPrem.ou))" -ScriptBlock {
            $new = @{
                Name                  = $displayName
                DisplayName           = $displayName
                GivenName             = $FirstName
                Surname               = $LastName
                UserPrincipalName     = $upn
                SamAccountName        = $sam
                EmailAddress          = $upn
                Path                  = $defaults.onPrem.ou
                AccountPassword       = [System.Net.NetworkCredential]::new('', $password).SecurePassword
                Enabled               = $true
                ChangePasswordAtLogon = $true
            }
            if ($attributes['department']) { $new['Department'] = $attributes['department'] }
            if ($attributes['jobTitle']) { $new['Title'] = $attributes['jobTitle'] }
            if ($attributes['companyName']) { $new['Company'] = $attributes['companyName'] }
            if ($attributes['mobilePhone']) { $new['MobilePhone'] = $attributes['mobilePhone'] }
            if ($attributes['officeLocation']) { $new['Office'] = $attributes['officeLocation'] }
            if ($attributes['employeeId']) { $new['EmployeeID'] = $attributes['employeeId'] }
            if ($managerDn) { $new['Manager'] = $managerDn }
            New-ADUser @new @ad -ErrorAction Stop
        }
        if ($managerUser -and -not $managerDn) {
            'De manager staat niet in on-prem AD en is niet ingesteld.'
        }
    }

    Invoke-JorWorkflowStep -Workflow $workflow -Name 'AD-groepen' -ScriptBlock {
        if (@($template.adGroups).Count -eq 0) {
            return @{ Status = 'Skipped'; Detail = 'Geen in het functieprofiel.' }
        }
        $current = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $existing = @(Get-ADUser -Filter "UserPrincipalName -eq '$upn'" -Properties MemberOf @ad) | Select-Object -First 1
        if ($existing) {
            foreach ($dn in @($existing.MemberOf)) { $null = $current.Add([string]$dn) }
        }
        $already = 0
        foreach ($name in $template.adGroups) {
            $group = @(Get-ADGroup -Filter "Name -eq '$($name.Replace("'", "''"))' -or SamAccountName -eq '$($name.Replace("'", "''"))'" @ad) | Select-Object -First 1
            if (-not $group) { throw "AD-groep '$name' niet gevonden." }
            if ($current.Contains([string]$group.DistinguishedName)) { $already++; continue }
            $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Toevoegen aan AD-groep '$($group.Name)'" -ScriptBlock {
                $member = @(Get-ADUser -Filter "UserPrincipalName -eq '$upn'" @ad) | Select-Object -First 1
                Add-ADGroupMember -Identity $group.DistinguishedName -Members $member.DistinguishedName @ad -ErrorAction Stop
            }
        }
        if ($already -gt 0) { "$already al lid." }
    }

    Invoke-JorWorkflowStep -Workflow $workflow -Name 'Mailbox inschakelen (Exchange hybride)' -SkipReason $(if (-not $exchangeHybrid) { 'Geen Exchange hybride: de mailbox komt in Exchange Online met de licentie.' }) -ScriptBlock {
        $existing = @(Get-ADUser -Filter "UserPrincipalName -eq '$upn'" -Properties msExchRecipientTypeDetails, msExchRemoteRecipientType @ad) | Select-Object -First 1
        if ($existing -and ($existing.msExchRecipientTypeDetails -or $existing.msExchRemoteRecipientType)) {
            return @{ Status = 'Skipped'; Detail = 'Heeft al een mailbox.' }
        }
        $routing = "$($upn.Split('@')[0])@$($defaults.onPrem.remoteRoutingDomain)"
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Externe mailbox inschakelen ($routing)" -ScriptBlock {
            Invoke-JorExchangeOnPrem -JorContext $JorContext -ArgumentList $upn, $routing -ScriptBlock {
                param($Identity, $Routing)
                Enable-RemoteMailbox -Identity $Identity -RemoteRoutingAddress $Routing
            }
        }
    }

    Invoke-JorWorkflowStep -Workflow $workflow -Name 'Synchroniseren naar Entra ID' -ScriptBlock {
        if (-not $user) {
            $script:user = Get-WorkflowUser -JorContext $JorContext -Identity $upn
        }
        if ($user) {
            return @{ Status = 'Skipped'; Detail = 'Staat al in Entra ID.' }
        }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Synchronisatie starten op $($defaults.onPrem.syncServer)" -ScriptBlock {
            Start-JorAdSync -JorContext $JorContext -Server $defaults.onPrem.syncServer
        }
        if ($preview) {
            return
        }
        $deadline = [datetime]::UtcNow.AddMinutes([Math]::Max(1, $defaults.mailboxWaitMinutes))
        while (-not $user -and [datetime]::UtcNow -lt $deadline) {
            Start-Sleep -Seconds 20
            $script:user = Get-WorkflowUser -JorContext $JorContext -Identity $upn
        }
        if (-not $user) {
            throw 'Het account staat nog niet in Entra ID. Controleer de synchronisatie en start de workflow later opnieuw: wat al gedaan is, wordt overgeslagen.'
        }
        'Account staat in Entra ID.'
    }

    Invoke-JorWorkflowStep -Workflow $workflow -Name 'Gebruikslocatie (voor licenties)' -ScriptBlock {
        if ($user -and $user.usageLocation -eq $defaults.usageLocation) {
            return @{ Status = 'Skipped'; Detail = "Al $($defaults.usageLocation)." }
        }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Gebruikslocatie instellen op $($defaults.usageLocation)" -ScriptBlock {
            $id = if ($user) { $user.id } else { (Get-WorkflowUser -JorContext $JorContext -Identity $upn -Select 'id').id }
            Invoke-JorGraph -JorContext $JorContext -Method PATCH -Uri "users/$id" -Body @{ usageLocation = $defaults.usageLocation }
        }
    }
}
else {
    Invoke-JorWorkflowStep -Workflow $workflow -Name 'Account aanmaken' -ScriptBlock {
        if ($user) {
            return @{ Status = 'Skipped'; Detail = 'Bestaat al; wachtwoord niet gewijzigd.' }
        }
        if (-not $preview) {
            $script:password = New-JorPassword -Length $defaults.passwordLength
        }
        $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation 'Account aanmaken' -PassThru -ScriptBlock {
            $body = [ordered]@{
                accountEnabled    = $true
                displayName       = $displayName
                givenName         = $FirstName
                surname           = $LastName
                userPrincipalName = $upn
                mailNickname      = ($upn.Split('@')[0] -replace '[^A-Za-z0-9._-]', '')
                usageLocation     = $defaults.usageLocation
                passwordProfile   = @{ forceChangePasswordNextSignIn = $true; password = $password }
            }
            foreach ($key in $attributes.Keys) { $body[$key] = $attributes[$key] }
            Invoke-JorGraph -JorContext $JorContext -Method POST -Uri 'users' -Body $body
        }
        if ($change.Status -eq 'done') {
            $script:user = $change.Output
            $script:created = $true
        }
        else {
            # Not created (preview, or not in the preview): no password to show.
            $script:password = $null
        }
    }

    Invoke-JorWorkflowStep -Workflow $workflow -Name 'Attributen' -ScriptBlock {
        # Graph returns a new user without department, usageLocation and the like: comparing would plan a change the preview never had.
        if (-not $user -or $created) {
            return @{ Status = 'Skipped'; Detail = 'Gezet bij het aanmaken.' }
        }
        $different = @($attributes.Keys | Where-Object {
                $current = $user.$_
                if ($_ -eq 'employeeHireDate' -and $current) { $current = ([datetime]::Parse([string]$current, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime().ToString('yyyy-MM-ddT00:00:00Z') }
                [string]$current -ne [string]$attributes[$_]
            })
        if ($user.usageLocation -ne $defaults.usageLocation) { $different += 'usageLocation' }
        if ($different.Count -eq 0) {
            return @{ Status = 'Skipped'; Detail = 'Al in orde.' }
        }
        $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Attributen bijwerken: $($different -join ', ')" -ScriptBlock {
            $body = @{}
            foreach ($key in $different) { $body[$key] = if ($key -eq 'usageLocation') { $defaults.usageLocation } else { $attributes[$key] } }
            Invoke-JorGraph -JorContext $JorContext -Method PATCH -Uri "users/$($user.id)" -Body $body
        }
    }
}

$managerSkip = if (-not $Manager) { 'Geen manager opgegeven.' } elseif ($hybrid) { 'Hybride: de manager staat in on-prem AD (gezet bij het aanmaken).' } else { $null }
Invoke-JorWorkflowStep -Workflow $workflow -Name 'Manager' -SkipReason $managerSkip -ScriptBlock {
    if ($user) {
        $current = $null
        try {
            $current = Invoke-JorGraph -JorContext $JorContext -Uri "users/$($user.id)/manager?`$select=id"
        }
        catch {
            if ($_.Exception.Message -notmatch '^Graph-fout 404') { throw }
        }
        if ($current -and $current.id -eq $managerUser.id) {
            return @{ Status = 'Skipped'; Detail = "Al $($managerUser.displayName)." }
        }
    }
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Manager instellen: $($managerUser.userPrincipalName)" -ScriptBlock {
        $id = if ($user) { $user.id } else { (Get-WorkflowUser -JorContext $JorContext -Identity $upn -Select 'id').id }
        Invoke-JorGraph -JorContext $JorContext -Method PUT -Uri "users/$id/manager/`$ref" -Body @{ '@odata.id' = "https://graph.microsoft.com/v1.0/users/$($managerUser.id)" }
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Licenties (direct)' -SkipReason $(if (@($template.licenses).Count -eq 0) { 'Geen in het functieprofiel.' }) -ScriptBlock {
    $current = @()
    if ($user) {
        $current = @((Invoke-JorGraph -JorContext $JorContext -Uri "users/$($user.id)?`$select=assignedLicenses").assignedLicenses | ForEach-Object { [string]$_.skuId })
    }
    $missing = @($objects.Licenses | Where-Object { $current -notcontains $_.SkuId })
    if ($missing.Count -eq 0) {
        return @{ Status = 'Skipped'; Detail = 'Heeft ze al.' }
    }
    $full = @($missing | Where-Object { $_.Free -lt 1 })
    if ($full.Count -gt 0) {
        throw "Geen vrije licentie $(($full.Name) -join ', '). Koop er een bij of maak er een vrij en start de workflow opnieuw."
    }
    $null = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Licenties toewijzen: $(($missing.Name | Sort-Object) -join ', ')" -ScriptBlock {
        $id = if ($user) { $user.id } else { (Get-WorkflowUser -JorContext $JorContext -Identity $upn -Select 'id').id }
        Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "users/$id/assignLicense" -Body @{ addLicenses = @($missing | ForEach-Object { @{ skuId = $_.SkuId; disabledPlans = @() } }); removeLicenses = @() }
    }
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Groepslidmaatschappen (licenties via groepen)' -ScriptBlock {
    Add-WorkflowGroupMember -JorContext $JorContext -Cmdlet $PSCmdlet -User $user -Upn $upn -Groups $objects.Groups -Kind groep
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Teams' -ScriptBlock {
    Add-WorkflowGroupMember -JorContext $JorContext -Cmdlet $PSCmdlet -User $user -Upn $upn -Groups $objects.Teams -Kind team
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Tijdelijke toegangspas' -SkipReason $(if ($SignInMethod -ne 'tap') { 'Niet gekozen: tijdelijk wachtwoord.' }) -ScriptBlock {
    $policy = Invoke-JorGraph -JorContext $JorContext -Uri 'policies/authenticationMethodsPolicy/authenticationMethodConfigurations/TemporaryAccessPass'
    if ([string]$policy.state -ne 'enabled') {
        throw 'Tijdelijke toegangspassen staan uit in deze tenant. Zet ze aan in Entra (Beveiliging > Verificatiemethoden > Tijdelijke toegangspas) of kies een tijdelijk wachtwoord.'
    }
    if ($user) {
        $existing = @(Invoke-JorGraph -JorContext $JorContext -Uri "users/$($user.id)/authentication/temporaryAccessPassMethods" -All)
        if ($existing.Count -gt 0) {
            return @{ Status = 'Skipped'; Detail = "Heeft al een tijdelijke toegangspas ($($existing[0].methodUsabilityReason)): geen nieuwe gemaakt." }
        }
    }
    # The pass works from 07:00 on the start date (local time), for the hours of the defaults within the limits of the tenant policy.
    $minutes = [Math]::Max([int]$policy.minimumLifetimeInMinutes, [Math]::Min($defaults.tapLifetimeHours * 60, [int]$policy.maximumLifetimeInMinutes))
    $body = [ordered]@{ lifetimeInMinutes = $minutes; isUsableOnce = [bool]$policy.isUsableOnce }
    $script:tapFrom = 'direct'
    if ($StartDate) {
        $start = [datetime]::ParseExact($StartDate, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture).AddHours(7)
        if ($start -gt (Get-Date)) {
            $body['startDateTime'] = $start.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
            $script:tapFrom = $start.ToString('d MMMM yyyy HH:mm', [cultureinfo]'nl-NL')
        }
    }
    $hours = [Math]::Round($minutes / 60, 1).ToString([cultureinfo]'nl-NL')
    $change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $upn -Operation "Tijdelijke toegangspas maken (geldig vanaf $tapFrom, $hours uur$(if ($body.isUsableOnce) { ', eenmalig' }))" -PassThru -ScriptBlock {
        $id = if ($user) { $user.id } else { (Get-WorkflowUser -JorContext $JorContext -Identity $upn -Select 'id').id }
        Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "users/$id/authentication/temporaryAccessPassMethods" -Body $body
    }
    if ($change.Status -eq 'done') {
        Write-JorSecret -Target $upn -Name 'Tijdelijke toegangspas' -Value ([string]$change.Output.temporaryAccessPass)
    }
    if (@($policy.includeTargets | Where-Object { [string]$_.id -ne 'all_users' }).Count -gt 0) {
        'Het TAP-beleid geldt voor bepaalde groepen: lukt aanmelden niet, controleer of de medewerker erin zit.'
    }
}

$needsMailbox = @($template.distributionLists).Count + @($template.sharedMailboxes).Count -gt 0
Invoke-JorWorkflowStep -Workflow $workflow -Name 'Wachten op mailbox' -SkipReason $(if (-not $needsMailbox) { 'Niet nodig: geen distributielijsten of gedeelde mailboxen in het profiel.' }) -ScriptBlock {
    if ($preview) {
        $script:mailbox = if ($user) { @(Get-EXOMailbox -Identity $upn -ErrorAction SilentlyContinue) | Select-Object -First 1 } else { $null }
        if ($mailbox) { return @{ Status = 'Skipped'; Detail = 'Mailbox bestaat al.' } }
        return @{ Status = 'Planned'; Detail = "Wacht bij het uitvoeren tot de mailbox er is (maximaal $($defaults.mailboxWaitMinutes) min)." }
    }
    $started = [datetime]::UtcNow
    $script:mailbox = Wait-WorkflowMailbox -Upn $upn -Minutes $defaults.mailboxWaitMinutes
    if (-not $mailbox) {
        $script:mailboxMissing = $true
        return @{ Status = 'Skipped'; Detail = "De mailbox bestaat na $($defaults.mailboxWaitMinutes) min nog niet (licentie via groep?). Start later 'Onboarding afronden' voor de Exchange-stappen." }
    }
    $waited = ([datetime]::UtcNow - $started).TotalSeconds
    if ($waited -lt 5) {
        return @{ Status = 'Skipped'; Detail = 'Mailbox bestaat al.' }
    }
    @{ Status = 'Done'; Detail = "Mailbox is er na $([Math]::Ceiling($waited / 60)) min." }
}

$waitReason = if ($mailboxMissing) { "Mailbox bestaat nog niet: start later 'Onboarding afronden'." } else { $null }
Invoke-JorWorkflowStep -Workflow $workflow -Name 'Distributielijsten' -SkipReason $waitReason -ScriptBlock {
    Add-WorkflowDistributionListMember -JorContext $JorContext -Cmdlet $PSCmdlet -User $user -Upn $upn -Lists $objects.DistributionLists
}

Invoke-JorWorkflowStep -Workflow $workflow -Name 'Gedeelde mailboxen' -SkipReason $waitReason -ScriptBlock {
    Add-WorkflowSharedMailboxAccess -JorContext $JorContext -Cmdlet $PSCmdlet -Upn $upn -Exists ([bool]$mailbox) -Mailboxes $objects.SharedMailboxes
}

$request = @(
    $(if ($Ticket.Trim()) { "Ticket $($Ticket.Trim())." })
    $(if ($RequestedBy.Trim()) { "Aangevraagd door $($RequestedBy.Trim())." })
) -join ' '
Invoke-JorWorkflowStep -Workflow $workflow -Name 'Samenvatting, inloggegevens en welkomstbrief' -ScriptBlock {
    $secretName = if ($SignInMethod -eq 'tap') { 'de tijdelijke toegangspas' } else { 'het tijdelijke wachtwoord' }
    if ($preview) {
        return @{ Status = 'Planned'; Detail = "Account $upn. Na het uitvoeren toont JorShell $secretName eenmalig en maakt een welkomstbrief." }
    }
    $detail = "Account $upn ($displayName)."
    if ($SignInMethod -eq 'tap') {
        # The random password of a TAP onboarding is never shown.
        $detail += if ($tapFrom) { " De tijdelijke toegangspas (geldig vanaf $tapFrom) is eenmalig getoond." } else { ' Geen nieuwe tijdelijke toegangspas.' }
    }
    elseif ($password) {
        Write-JorSecret -Target $upn -Name 'Tijdelijk wachtwoord' -Value $password
        $detail += ' Het tijdelijke wachtwoord is eenmalig getoond; de medewerker kiest bij de eerste aanmelding een eigen wachtwoord.'
    }
    else {
        $detail += ' Bestond al: geen nieuw wachtwoord.'
    }
    $script:password = $null

    $folder = Join-Path (Get-JorTenantDataPath -Tenant $tenantProfile.id -ChildPath 'onboarding') "$(Get-Date -Format 'yyyy-MM-dd_HHmmss')-$(ConvertTo-WorkflowNamePart -Text $upn.Split('@')[0])"
    $null = New-Item -ItemType Directory -Path $folder -Force
    $path = Join-Path $folder 'welkom.html'
    $letter = [ordered]@{
        displayName = $displayName; firstName = $FirstName; upn = $upn; mail = $(if ($user -and $user.mail) { [string]$user.mail } else { $upn })
        company = $defaults.companyName; startDate = $StartDate; manager = $(if ($managerUser) { [string]$managerUser.displayName })
        jobTitle = $wantedJobTitle; department = $wantedDepartment; signInMethod = $SignInMethod
        teams = @($objects.Teams.displayName); sharedMailboxes = @($objects.SharedMailboxes.Address); distributionLists = @($objects.DistributionLists.mail)
    }
    [System.IO.File]::WriteAllText($path, (ConvertTo-WelcomeHtml -Letter $letter), [System.Text.UTF8Encoding]::new($false))
    Publish-JorRunFile -Path $path -Name "welkom-$(ConvertTo-WorkflowNamePart -Text $upn.Split('@')[0]).html"
    @{ Status = 'Done'; Detail = "$detail Welkomstbrief (zonder inloggegevens) bij deze run. $request".TrimEnd() }
}

Complete-JorWorkflow -Workflow $workflow
