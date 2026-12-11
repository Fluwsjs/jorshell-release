#Requires -Version 7.4
<#
.SYNOPSIS
    Runs every action that changes a tenant for real against a TEST tenant, and cleans up.
.DESCRIPTION
    The tenant test before a release. Never run it against a customer tenant.
    1. Signs in with your own admin account (Connect-JorTenantSession -Access Change).
    2. Creates a test group and a job profile 'jorshell-test' (config/roletemplates.json is
       restored afterwards), then onboards a test user jorshell-test-<time>@<domain>.
    3. Runs each change action the way the web app does: a preview first, then exactly that
       preview (-PreviewRunId). An action whose preview plans nothing is reported, not run.
    4. Exchange actions run once the test user has a mailbox (a free license is needed).
    5. Offboards the test user, deletes and restores it, deletes it again and removes the test
       group. The test user stays in Deleted users (30 days); nothing is deleted permanently.
    Intune device actions and package publishing are not tested: they need a device or package.
    One-time passwords of the test user are never shown. Exit code 1 when a step failed. Results go to the pipeline and to
    data/<tenant>/tenant-tests/<time>.json.
.PARAMETER Tenant
    Id of the test tenant profile.
.PARAMETER License
    SkuPartNumber for the test user's mailbox. Default: the first license with a free unit.
.PARAMETER MailboxWaitMinutes
    How long to wait for the mailbox after the license. Default 20.
.EXAMPLE
    .\tests\Invoke-JorTenantTest.ps1 -Tenant jorshell-test
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Progress for the operator; results go to the pipeline.')]
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    [string]
    $Tenant,

    [string]
    $License,

    [ValidateRange(1, 60)]
    [int]
    $MailboxWaitMinutes = 20
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'src' 'JorShell.Core' 'JorShell.Core.psd1') -Force

$tenantProfile = Get-JorTenant -Id $Tenant
if (-not $PSCmdlet.ShouldProcess("$($tenantProfile.displayName) ($($tenantProfile.primaryDomain))", 'Testgebruiker en testgroep maken, alle wijzigacties echt uitvoeren en opruimen')) {
    return
}

$stamp = Get-Date -Format 'yyMMdd-HHmm'
$upn = "jorshell-test-$stamp@$($tenantProfile.primaryDomain)".ToLowerInvariant()
$results = [System.Collections.Generic.List[object]]::new()

function Add-Result([string]$Step, [string]$Status, [string]$Note = '', $Run = $null) {
    $changes = @(if ($Run) { $Run.ChangeList })
    $results.Add([pscustomobject]@{
            Step    = $Step
            Status  = $Status
            Done    = @($changes | Where-Object status -EQ 'done').Count
            Failed  = @($changes | Where-Object status -EQ 'failed').Count
            Skipped = @($changes | Where-Object status -EQ 'skipped').Count
            RunId   = if ($Run) { $Run.runId } else { '' }
            Note    = $Note
        })
    $color = @{ ok = 'Green'; 'niets te doen' = 'DarkYellow'; overgeslagen = 'DarkYellow' }[$Status]
    Write-Host ('  {0,-38} {1}{2}' -f $Step, $Status, $(if ($Note) { " - $Note" })) -ForegroundColor $(if ($color) { $color } else { 'Red' })
}

# The way the web app runs a change: preview, then exactly that preview. 6>$null keeps
# one-time passwords (Write-JorSecret writes them to the host) out of the output.
function Invoke-TestAction([string]$Action, [hashtable]$Parameters, [string]$Step = $Action) {
    # Every step here changes something, but Exchange and Graph show a change only after a while:
    # a preview right after the previous step can read the old state and plan nothing. Ask again.
    for ($try = 1; $try -le 4; $try++) {
        if ($try -gt 1) { Start-Sleep -Seconds 30 }
        $preview = Invoke-JorAction -Tenant $Tenant -Action $Action -Parameters $Parameters -WhatIf -ErrorAction SilentlyContinue -ErrorVariable failure 6>$null
        if (-not $preview -or $preview.status -ne 'success') {
            Add-Result $Step 'preview mislukt' $(if ($preview -and $preview.error) { $preview.error } else { "$failure" }) $preview
            return
        }
        if (@($preview.ChangeList | Where-Object status -EQ 'planned').Count -gt 0) { break }
    }
    if (@($preview.ChangeList | Where-Object status -EQ 'planned').Count -eq 0) {
        Add-Result $Step 'niets te doen' 'De preview plant ook na 4 pogingen (1,5 min) geen wijzigingen.' $preview
        return
    }
    $run = Invoke-JorAction -Tenant $Tenant -Action $Action -Parameters $Parameters -PreviewRunId $preview.runId -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable failure 6>$null
    if (-not $run) {
        Add-Result $Step 'mislukt' "$failure"
    }
    elseif ($run.status -ne 'success' -or @($run.ChangeList | Where-Object status -In 'failed', 'skipped').Count -gt 0) {
        Add-Result $Step 'mislukt' $(if ($run.error) { $run.error } else { 'Niet alle geplande wijzigingen zijn gedaan.' }) $run
    }
    else {
        Add-Result $Step 'ok' '' $run
    }
    $run
}

# Test objects are made with Graph directly, with the same sign-in as the actions.
function Invoke-TestGraph([string]$Method, [string]$Uri, $Body) {
    $session = & (Get-Module JorShell.Core) { param($Id) Get-JorSessionAccessToken -Tenant $Id } $Tenant
    $tokens = @{}
    foreach ($name in $session.Tokens.Keys) {
        $tokens[$name] = [System.Net.NetworkCredential]::new('', [string]$session.Tokens[$name]).SecurePassword
    }
    $context = Connect-JorTenant -Tenant $Tenant -Role Operator -Service Graph -AccessToken $tokens -Account $session.Account
    try {
        $graph = @{ JorContext = $context; Method = $Method; Uri = $Uri }
        if ($null -ne $Body) { $graph['Body'] = $Body }
        Invoke-JorGraph @graph
    }
    finally {
        Disconnect-JorTenant -JorContext $context
    }
}

Write-Host ''
Write-Host "  Tenanttest voor $($tenantProfile.displayName): meld je aan in de browser (Graph, daarna Exchange)." -ForegroundColor Cyan
$session = Connect-JorTenantSession -Tenant $Tenant -Access Change
$admin = [string]$session.account
Write-Host "  Aangemeld als $admin. Testgebruiker: $upn" -ForegroundColor Cyan

$config = Get-JorConfig
$templatesBefore = if (Test-Path -LiteralPath $config.RoleTemplatesFile) { Get-Content -LiteralPath $config.RoleTemplatesFile -Raw } else { $null }
$group = $null
$userId = $null
try {
    # Set-up -------------------------------------------------------------------------------------
    $group = Invoke-TestGraph POST 'groups' @{
        displayName = "JorShell-test $stamp"; mailNickname = "jorshell-test-$stamp"; mailEnabled = $false; securityEnabled = $true
        description = 'Tijdelijk: tenanttest van JorShell. Wordt aan het eind verwijderd.'
    }
    Add-Result 'testgroep maken' 'ok' $group.displayName
    $defaults = @{ usageLocation = 'NL'; companyName = 'JorShell-test'; mailboxWaitMinutes = 1; passwordLength = 16 }
    $testProfile = @{ id = 'jorshell-test'; name = 'JorShell-test'; department = 'Test'; jobTitle = 'Testgebruiker'; groups = @($group.id) }
    $null = Set-JorRoleTemplate -Tenant $Tenant -Defaults $defaults -Profiles @($testProfile)

    # Entra ID -----------------------------------------------------------------------------------
    $null = Invoke-TestAction workflow.onboarding @{
        FirstName = 'JorShell'; LastName = "Test $stamp"; UserPrincipalName = $upn; RoleTemplate = 'jorshell-test'; Manager = $admin
    }
    $userId = (Invoke-TestGraph GET "users/$upn`?`$select=id").id
    $null = Invoke-TestAction entra.users.update @{ Users = $upn; Department = 'JorShell-test'; JobTitle = 'Tester'; OfficeLocation = 'Lab'; UsageLocation = 'NL' }
    $null = Invoke-TestAction entra.groups.members.remove @{ Group = $group.id; Users = $upn }
    $null = Invoke-TestAction workflow.onboarding.complete @{ User = $upn; RoleTemplate = 'jorshell-test' } 'workflow.onboarding.complete (groep terug)'
    $null = Invoke-TestAction entra.groups.members.remove @{ Group = $group.id; Users = $upn } 'entra.groups.members.remove (2e keer)'
    $null = Invoke-TestAction entra.groups.members.add @{ Group = $group.id; Users = $upn }
    $null = Invoke-TestAction entra.users.password.reset @{ Users = $upn }
    $null = Invoke-TestAction entra.users.sessions.revoke @{ Users = $upn }
    $null = Invoke-TestAction entra.users.signin.set @{ Users = $upn; Mode = 'Block' } 'entra.users.signin.set (blokkeren)'
    $null = Invoke-TestAction entra.users.signin.set @{ Users = $upn; Mode = 'Allow' } 'entra.users.signin.set (toestaan)'
    # Something for the reset to remove; a failure here must not stop the rest of the test.
    try {
        $null = Invoke-TestGraph POST "users/$userId/authentication/phoneMethods" @{ phoneNumber = '+31 612345678'; phoneType = 'mobile' }
        # Graph lists a new method only after a while (seen: not after 1 s, but after 7 min).
        $deadline = (Get-Date).AddMinutes(10)
        while (-not @(Invoke-TestGraph GET "users/$userId/authentication/phoneMethods") -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 20 }
    }
    catch { Add-Result 'MFA-testmethode toevoegen' 'fout' $_.Exception.Message }
    $null = Invoke-TestAction entra.users.authmethods.reset @{ Users = $upn }

    # Exchange Online (needs a license with a mailbox) ------------------------------------------
    if (-not $License) {
        $licenses = Invoke-JorAction -Tenant $Tenant -Action entra.licenses.summary -ErrorAction SilentlyContinue 6>$null
        $License = @($licenses.Rows | Where-Object { $_.Available -gt 0 -and $_.Status -eq 'Enabled' } | Sort-Object { $_.SkuPartNumber -notmatch 'E5|E3|BUSINESS' }) |
            Select-Object -First 1 -ExpandProperty SkuPartNumber
    }
    $mailbox = $false
    if (-not $License) {
        Add-Result 'Exchange-acties' 'overgeslagen' 'Geen licentie met een vrije plek.'
    }
    else {
        $null = Invoke-TestAction entra.users.licenses.set @{ Users = $upn; License = $License; Mode = 'Add' } "entra.users.licenses.set ($License)"
        Write-Host "  Wachten op de mailbox (maximaal $MailboxWaitMinutes min)..." -ForegroundColor Cyan
        $deadline = (Get-Date).AddMinutes($MailboxWaitMinutes)
        while ((Get-Date) -lt $deadline) {
            # Asked through Exchange itself: the Operator Graph permissions cannot read someone else's mailbox.
            $found = Invoke-JorAction -Tenant $Tenant -Action exo.mailboxes.list -Parameters @{ Search = $upn } -ErrorAction SilentlyContinue 6>$null
            if (@($found.Rows).Count -gt 0) { $mailbox = $true; break }
            Start-Sleep -Seconds 30
        }
        if (-not $mailbox) {
            Add-Result 'Exchange-acties' 'overgeslagen' "Geen mailbox na $MailboxWaitMinutes min."
        }
        else {
            $null = Invoke-TestAction exo.mailboxes.autoreply.set @{ Mailbox = $upn; Mode = 'Enabled'; InternalMessage = 'Test'; ExternalMessage = 'Test' } 'exo.mailboxes.autoreply.set (aan)'
            $null = Invoke-TestAction exo.mailboxes.autoreply.set @{ Mailbox = $upn; Mode = 'Disabled' } 'exo.mailboxes.autoreply.set (uit)'
            $null = Invoke-TestAction exo.mailboxes.forwarding.set @{ Mailbox = $upn; Mode = 'Set'; ForwardTo = $admin } 'exo.mailboxes.forwarding.set (aan)'
            $null = Invoke-TestAction exo.mailboxes.forwarding.set @{ Mailbox = $upn; Mode = 'Remove' } 'exo.mailboxes.forwarding.set (uit)'
            $null = Invoke-TestAction exo.mailboxes.permissions.add @{ Mailbox = $upn; Users = $admin; Rights = 'FullAccess'; AutoMapping = $false }
            $null = Invoke-TestAction exo.mailboxes.permissions.remove @{ Mailbox = $upn; Users = $admin }
            $null = Invoke-TestAction exo.mailboxes.convert @{ Mailboxes = $upn; To = 'Shared' } 'exo.mailboxes.convert (gedeeld)'
            $null = Invoke-TestAction exo.mailboxes.convert @{ Mailboxes = $upn; To = 'Regular' } 'exo.mailboxes.convert (gebruiker)'
        }
    }

    # Offboarding, delete and restore -------------------------------------------------------------
    $null = Invoke-TestAction workflow.offboarding @{
        User = $upn; Successor = $admin; ConvertMailbox = $mailbox; RemoveMfa = $true; AutoReply = 'Test: uit dienst.'; ForwardMail = $mailbox; ShareOneDrive = $true
    }
    $null = Invoke-TestAction entra.users.delete @{ Users = $upn }
    $null = Invoke-TestAction entra.users.restore @{ Users = $upn }
    $null = Invoke-TestAction entra.users.delete @{ Users = $upn } 'entra.users.delete (opruimen)'
}
catch {
    Add-Result 'testscript' 'fout' $_.Exception.Message
}
finally {
    # Clean up whatever the test left behind; nothing is deleted permanently.
    if ($userId) {
        try { $null = Invoke-TestGraph DELETE "users/$userId"; Add-Result 'opruimen: testgebruiker' 'ok' 'Naar Verwijderde gebruikers.' } catch { Write-Verbose 'Testgebruiker is al verwijderd.' }
    }
    if ($group) {
        try { $null = Invoke-TestGraph DELETE "groups/$($group.id)"; Add-Result 'opruimen: testgroep' 'ok' } catch { Add-Result 'opruimen: testgroep' 'fout' $_.Exception.Message }
    }
    if ($null -eq $templatesBefore) { Remove-Item -LiteralPath $config.RoleTemplatesFile -Force -ErrorAction SilentlyContinue }
    else { Set-Content -LiteralPath $config.RoleTemplatesFile -Value $templatesBefore -NoNewline -Encoding utf8 }
    Disconnect-JorTenantSession -Tenant $Tenant
}

$report = Get-JorTenantDataPath -Tenant $Tenant -ChildPath (Join-Path 'tenant-tests' "$stamp.json")
$null = New-Item -ItemType Directory -Path (Split-Path -Parent $report) -Force
@{ tenant = $Tenant; user = $upn; license = $License; finished = (Get-Date).ToString('o'); results = $results } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $report -Encoding utf8
Write-Host "  Rapport: $report" -ForegroundColor Cyan
$results
if (@($results | Where-Object Status -NotIn 'ok', 'niets te doen', 'overgeslagen').Count -gt 0) { exit 1 }
