Set-StrictMode -Version 3.0

# Dossiers (code name 'case', so it does not clash with the on-/offboarding 'dossier'): one case per
# ticket in data/_cases/<id>.json, with notes and links to what was done for it. Links live in the
# case only; runs and the rest stay as they are. Behind feature flag 'cases'
# (docs/plans/FASE_1_PLAN.md, part E). A separate module, loaded on first use, so starting JorShell
# does not import it in every server thread.
if (-not (Get-Command Get-JorConfig -ErrorAction SilentlyContinue)) {
    throw 'JorShell.Cases heeft JorShell.Core nodig: importeer die eerst.'
}

$script:JorCaseIdPattern = '^\d{8}-\d{6}-[0-9a-f]{6}$'
$script:JorCaseLinkKinds = @('run', 'toolRun', 'assessment', 'dossier')

function Assert-JorCasesOn {
    if (-not (Test-JorFeature -Name cases)) {
        throw [System.InvalidOperationException]::new('De werkruimte Dossiers staat uit (feature flag cases).')
    }
}

function Get-JorCaseFolder {
    $folder = Join-Path (Get-JorConfig).DataPath '_cases'
    if (-not (Test-Path -LiteralPath $folder)) { $null = New-Item -ItemType Directory -Path $folder -Force }
    $folder
}

function Test-JorCaseText([AllowNull()][string]$Value, [int]$Max) {
    $null -ne $Value -and $Value.Trim().Length -ge 1 -and $Value.Length -le $Max -and $Value -notmatch '[\p{Cc}-[\r\n\t]]'
}

function Read-JorCaseFile([string]$Id) {
    if ($Id -notmatch $script:JorCaseIdPattern) { throw [System.ArgumentException]::new("Ongeldig dossier-id '$Id'.") }
    $file = Join-Path (Get-JorCaseFolder) "$Id.json"
    if (-not (Test-Path -LiteralPath $file)) { throw [System.Management.Automation.ItemNotFoundException]::new("Dossier $Id bestaat niet.") }
    Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable -DateKind String
}

function Write-JorCaseFile([System.Collections.IDictionary]$Case) {
    $file = Join-Path (Get-JorCaseFolder) "$($Case['id']).json"
    $temp = '{0}.{1}.tmp' -f $file, [guid]::NewGuid().ToString('N')
    [System.IO.File]::WriteAllText($temp, (ConvertTo-Json -InputObject $Case -Depth 10), [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::Move($temp, $file, $true)
}

function Update-JorCaseFile {
    # Read, change and write one case under a mutex, so parallel requests never lose a change.
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Id, [scriptblock]$Change, [string]$What)

    $mutex = [System.Threading.Mutex]::new($false, 'Local\JorShell.Cases')
    $acquired = $false
    try {
        try { $acquired = $mutex.WaitOne([timespan]::FromSeconds(15)) } catch [System.Threading.AbandonedMutexException] { $acquired = $true }
        if (-not $acquired) { throw 'Het dossier is bezet; probeer het opnieuw.' }
        $case = Read-JorCaseFile -Id $Id
        if (-not $PSCmdlet.ShouldProcess("Dossier $Id", $What)) { return }
        & $Change $case
        $case['updatedAt'] = [datetime]::UtcNow.ToString('o')
        Write-JorCaseFile -Case $case
        [pscustomobject]$case
    }
    finally {
        if ($acquired) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

function ConvertTo-JorCaseField {
    # Checks the optional fields of a case; returns the values to store.
    param([System.Collections.IDictionary]$Given)

    $out = [ordered]@{}
    if ($Given.Keys -contains 'Ticket') {
        $ticket = [string]$Given['Ticket']
        if ($ticket -and $ticket -notmatch '^[\p{L}\p{N} ._#/-]{1,64}$') { throw [System.ArgumentException]::new('Het ticketnummer mag letters, cijfers, spaties en . _ # / - bevatten (max. 64 tekens).') }
        $out['ticket'] = if ($ticket) { $ticket.Trim() } else { $null }
    }
    if ($Given.Keys -contains 'Tenant') {
        $tenant = [string]$Given['Tenant']
        if ($tenant) { $tenant = (Get-JorTenant -Id $tenant).id }
        $out['tenant'] = if ($tenant) { $tenant } else { $null }
    }
    if ($Given.Keys -contains 'User') {
        $user = [string]$Given['User']
        if ($user -and -not (Test-JorCaseText $user 256)) { throw [System.ArgumentException]::new('De gebruiker is te lang of bevat ongeldige tekens.') }
        $out['user'] = if ($user) { $user.Trim() } else { $null }
    }
    if ($Given.Keys -contains 'Device') {
        $device = [string]$Given['Device']
        if ($device -and $device -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,62}$') { throw [System.ArgumentException]::new('De apparaatnaam mag letters, cijfers en . _ - bevatten (max. 63 tekens).') }
        $out['device'] = if ($device) { $device } else { $null }
    }
    $out
}

function New-JorCase {
    <#
    .SYNOPSIS
        Opens a case for one ticket: title, ticket number and optionally the tenant, user and device.
    .PARAMETER Title
        What the ticket is about, in plain words.
    .PARAMETER Ticket
        Ticket number in the ticket system, for example INC-12345.
    .PARAMETER Tenant
        Tenant profile id of the customer.
    .PARAMETER User
        The user the ticket is about.
    .PARAMETER Device
        The computer the ticket is about.
    .OUTPUTS
        The case.
    .EXAMPLE
        New-JorCase -Title 'Outlook start niet' -Ticket 'INC-12345' -Tenant contoso-test -User anna@contoso.example
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Title,

        [string]
        $Ticket,

        [string]
        $Tenant,

        [string]
        $User,

        [string]
        $Device
    )

    Assert-JorCasesOn
    if (-not (Test-JorCaseText $Title 200)) { throw [System.ArgumentException]::new('Geef een titel van 1 tot 200 tekens.') }
    $fields = ConvertTo-JorCaseField -Given $PSBoundParameters
    $identity = Get-JorIdentity
    $now = [datetime]::UtcNow
    $case = [ordered]@{
        schema    = 1
        id        = '{0}-{1}' -f $now.ToString('yyyyMMdd-HHmmss'), [System.Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(3)).ToLowerInvariant()
        title     = $Title.Trim()
        ticket    = $fields['ticket']
        tenant    = $fields['tenant']
        user      = $fields['user']
        device    = $fields['device']
        status    = 'open'
        notes     = @()
        links     = @()
        createdAt = $now.ToString('o')
        createdBy = $identity.User
        updatedAt = $now.ToString('o')
    }
    if (-not $PSCmdlet.ShouldProcess($case.title, 'Dossier aanmaken')) { return }
    Write-JorCaseFile -Case $case
    $null = Write-JorAudit -Tenant $(if ($case.tenant) { $case.tenant } else { '-' }) -Action 'jorshell.case.create' -Result Success -Parameters @{ case = $case.id; ticket = $case.ticket } -Detail "Dossier '$($case.title)' aangemaakt."
    [pscustomobject]$case
}

function Get-JorCase {
    <#
    .SYNOPSIS
        One case, or all cases, newest first.
    .PARAMETER Id
        Id of one case.
    .PARAMETER Status
        Only open or only closed cases.
    .OUTPUTS
        Cases.
    .EXAMPLE
        Get-JorCase -Status open
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]
        $Id,

        [ValidateSet('open', 'closed')]
        [string]
        $Status
    )

    Assert-JorCasesOn
    if ($Id) { return [pscustomobject](Read-JorCaseFile -Id $Id) }
    foreach ($file in Get-ChildItem -LiteralPath (Get-JorCaseFolder) -Filter '*.json' -File | Sort-Object Name -Descending) {
        if ($file.BaseName -notmatch $script:JorCaseIdPattern) { continue }
        try {
            $case = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable -DateKind String
        }
        catch {
            Write-Warning "Dossier $($file.BaseName) is onleesbaar en wordt overgeslagen."
            continue
        }
        if ($Status -and $case['status'] -ne $Status) { continue }
        [pscustomobject]$case
    }
}

function Set-JorCase {
    <#
    .SYNOPSIS
        Changes the title, ticket, tenant, user, device or status of a case.
    .PARAMETER Id
        Id of the case.
    .PARAMETER Title
        New title.
    .PARAMETER Ticket
        New ticket number; empty removes it.
    .PARAMETER Tenant
        New tenant profile id; empty removes it.
    .PARAMETER User
        New user; empty removes it.
    .PARAMETER Device
        New device; empty removes it.
    .PARAMETER Status
        open or closed.
    .OUTPUTS
        The case.
    .EXAMPLE
        Set-JorCase -Id 20261217-101500-a1b2c3 -Status closed
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [string]
        $Title,

        [AllowEmptyString()]
        [string]
        $Ticket,

        [AllowEmptyString()]
        [string]
        $Tenant,

        [AllowEmptyString()]
        [string]
        $User,

        [AllowEmptyString()]
        [string]
        $Device,

        [ValidateSet('open', 'closed')]
        [string]
        $Status
    )

    Assert-JorCasesOn
    if ($PSBoundParameters.ContainsKey('Title') -and -not (Test-JorCaseText $Title 200)) { throw [System.ArgumentException]::new('Geef een titel van 1 tot 200 tekens.') }
    $fields = ConvertTo-JorCaseField -Given $PSBoundParameters
    if ($PSBoundParameters.ContainsKey('Title')) { $fields['title'] = $Title.Trim() }
    if ($Status) { $fields['status'] = $Status }
    $case = Update-JorCaseFile -Id $Id -What 'Dossier wijzigen' -Change { param($Case) foreach ($key in $fields.Keys) { $Case[$key] = $fields[$key] } }
    if ($case) {
        $null = Write-JorAudit -Tenant $(if ($case.tenant) { $case.tenant } else { '-' }) -Action 'jorshell.case.update' -Result Success -Parameters @{ case = $Id; fields = @($fields.Keys) } -Detail "Dossier '$($case.title)' gewijzigd."
    }
    $case
}

function Add-JorCaseNote {
    <#
    .SYNOPSIS
        Adds a note to a case. The audit log records that a note was added, not its text.
    .PARAMETER Id
        Id of the case.
    .PARAMETER Text
        The note.
    .OUTPUTS
        The case.
    .EXAMPLE
        Add-JorCaseNote -Id 20261217-101500-a1b2c3 -Text 'Gebruiker gebeld, probleem bestaat nog.'
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Text
    )

    Assert-JorCasesOn
    if (-not (Test-JorCaseText $Text 5000)) { throw [System.ArgumentException]::new('Een notitie heeft 1 tot 5000 tekens.') }
    $note = [ordered]@{
        id   = [System.Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(4)).ToLowerInvariant()
        text = $Text.Trim()
        at   = [datetime]::UtcNow.ToString('o')
        by   = (Get-JorIdentity).User
    }
    $case = Update-JorCaseFile -Id $Id -What 'Notitie toevoegen' -Change { param($Case) $Case['notes'] = @($Case['notes']) + $note }
    if ($case) {
        $null = Write-JorAudit -Tenant $(if ($case.tenant) { $case.tenant } else { '-' }) -Action 'jorshell.case.note' -Result Success -Parameters @{ case = $Id; note = $note.id } -Detail 'Notitie toegevoegd.'
    }
    $case
}

function Add-JorCaseLink {
    <#
    .SYNOPSIS
        Links a run, tool run, assessment or on-/offboarding dossier to a case. A link that exists already is kept once.
    .PARAMETER Id
        Id of the case.
    .PARAMETER Kind
        run, toolRun, assessment or dossier.
    .PARAMETER Tenant
        Tenant profile id of the item (not for toolRun).
    .PARAMETER TargetId
        Id of the run, assessment or dossier.
    .OUTPUTS
        The case.
    .EXAMPLE
        Add-JorCaseLink -Id 20261217-101500-a1b2c3 -Kind run -Tenant contoso-test -TargetId 20261217-101700-d4e5f6
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [ValidateSet('run', 'toolRun', 'assessment', 'dossier')]
        [string]
        $Kind,

        [string]
        $Tenant,

        [Parameter(Mandatory)]
        [string]
        $TargetId
    )

    Assert-JorCasesOn
    $tenantId = if ($Kind -eq 'toolRun') { '_local' } elseif ($Tenant) { (Get-JorTenant -Id $Tenant).id } else { throw [System.ArgumentException]::new('Geef de tenant van het item.') }
    $exists = switch ($Kind) {
        { $_ -in 'run', 'toolRun' } { $TargetId -match '^\d{8}-\d{6}-[0-9a-f]{6}$' -and $null -ne (Get-JorRun -Tenant $tenantId -RunId $TargetId) }
        'assessment' { $TargetId -match '^\d{4}-\d{2}-\d{2}_\d{6}(-\d{1,2})?$' -and @(Get-JorAssessment -Tenant $tenantId | Where-Object { $_.id -eq $TargetId }).Count -gt 0 }
        'dossier' { $TargetId -match '^\d{8}-\d{6}-[0-9a-f]{6}$' -and @(Get-JorDossier -Tenant $tenantId | Where-Object { $_.id -eq $TargetId }).Count -gt 0 }
    }
    if (-not $exists) { throw [System.Management.Automation.ItemNotFoundException]::new("Er is geen $Kind '$TargetId' in $tenantId.") }
    $link = [ordered]@{ kind = $Kind; tenant = $tenantId; id = $TargetId; addedAt = [datetime]::UtcNow.ToString('o') }
    $case = Update-JorCaseFile -Id $Id -What "Koppelen: $Kind $TargetId" -Change {
        param($Case)
        if (@($Case['links'] | Where-Object { $_.kind -eq $link.kind -and $_.tenant -eq $link.tenant -and $_.id -eq $link.id }).Count -eq 0) {
            $Case['links'] = @($Case['links']) + $link
        }
    }
    if ($case) {
        $null = Write-JorAudit -Tenant $(if ($case.tenant) { $case.tenant } else { '-' }) -Action 'jorshell.case.link' -Result Success -Parameters @{ case = $Id; kind = $Kind; tenant = $tenantId; target = $TargetId } -Detail "Gekoppeld aan dossier '$($case.title)'."
    }
    $case
}

Export-ModuleMember -Function New-JorCase, Get-JorCase, Set-JorCase, Add-JorCaseNote, Add-JorCaseLink
