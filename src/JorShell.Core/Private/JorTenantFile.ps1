function Read-JorTenantFile {
    <#
    .SYNOPSIS
        Reads config/tenants.json and outputs the raw profile objects one by one (not yet
        validated). Outputs nothing when the file does not exist or is empty.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $file = (Get-JorConfig).TenantsFile
    if (-not (Test-Path -LiteralPath $file)) {
        return
    }
    try {
        $content = Get-Content -LiteralPath $file -Raw
        if ([string]::IsNullOrWhiteSpace($content)) {
            return
        }
        $document = $content | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "Tenantbestand '$file' bevat geen geldige JSON: $($_.Exception.Message)"
    }
    foreach ($tenant in @(Get-JorMemberValue -InputObject $document -Name 'tenants')) {
        if ($null -ne $tenant) {
            $tenant
        }
    }
}

function Save-JorTenantFile {
    <#
    .SYNOPSIS
        Writes all profiles to config/tenants.json atomically (temp file + replace).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Profiles
    )

    $file = (Get-JorConfig).TenantsFile
    $directory = Split-Path -Parent $file
    if (-not (Test-Path -LiteralPath $directory)) {
        $null = New-Item -ItemType Directory -Path $directory -Force
    }

    $sorted = @($Profiles | Sort-Object { [string](Get-JorMemberValue -InputObject $_ -Name 'displayName') })
    $json = [ordered]@{ tenants = $sorted } | ConvertTo-Json -Depth 10
    if ($PSCmdlet.ShouldProcess($file, 'Tenantprofielen opslaan')) {
        $temp = "$file.tmp"
        [System.IO.File]::WriteAllText($temp, $json + "`n", [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::Move($temp, $file, $true)
    }
}

function Invoke-JorTenantFileLock {
    <#
    .SYNOPSIS
        Runs a read-modify-write on tenants.json under a cross-process lock.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [scriptblock]
        $ScriptBlock
    )

    $mutex = [System.Threading.Mutex]::new($false, 'Local\JorShell.Tenants')
    $acquired = $false
    try {
        try {
            $acquired = $mutex.WaitOne([timespan]::FromSeconds(15))
        }
        catch [System.Threading.AbandonedMutexException] {
            $acquired = $true
        }
        if (-not $acquired) {
            throw 'Het tenantbestand is bezet door een ander proces. Probeer het opnieuw.'
        }
        & $ScriptBlock
    }
    finally {
        if ($acquired) {
            $mutex.ReleaseMutex()
        }
        $mutex.Dispose()
    }
}

function ConvertTo-JorTenantObject {
    <#
    .SYNOPSIS
        Turns a normalized profile (ordered dictionary) into a typed, read-only-style object.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $TenantProfile
    )

    $object = $TenantProfile | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    $object.PSObject.TypeNames.Insert(0, 'JorShell.TenantProfile')
    $object
}
