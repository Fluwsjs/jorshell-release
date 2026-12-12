function ConvertTo-JorPackageApiItem {
    <#
    .SYNOPSIS
        The fields of a library package that the web interface shows (no local paths of the data folder).
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]
        $Package
    )

    [ordered]@{
        id               = $Package.id
        displayName      = $Package.displayName
        version          = $Package.version
        publisher        = $Package.publisher
        description      = $Package.description
        setupFile        = $Package.setupFile
        installCommand   = $Package.installCommand
        uninstallCommand = $Package.uninstallCommand
        detection        = $Package.detection
        architecture     = $Package.architecture
        runAs            = $Package.runAs
        sourceFolder     = $Package.sourceFolder
        fileSize         = $Package.fileSize
        createdAt        = $Package.createdAt
        createdBy        = $Package.createdBy
    }
}

function Invoke-JorPackageListHandler {
    <#
    .SYNOPSIS
        GET /api/packages: the packages in the package library.
    #>
    [CmdletBinding()]
    param()

    $warnings = $null
    $packages = @(Get-JorIntunePackage -WarningVariable warnings -WarningAction SilentlyContinue)
    New-JorApiResult -Body ([ordered]@{
            packages = @($packages | ForEach-Object { ConvertTo-JorPackageApiItem -Package $_ })
            problems = @($warnings | ForEach-Object { [string]$_ })
        })
}

function Invoke-JorPackageRemoveHandler {
    <#
    .SYNOPSIS
        DELETE /api/tenants/:id/packages/:packageId: removes a package from the library; the audit
        record goes to the tenant you were working in.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $PackageId
    )

    if (-not (Find-JorTenantProfile -Id $Id)) {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Tenant '$Id' bestaat niet." }
    }
    if ($PackageId -cnotmatch '^[a-z0-9][a-z0-9.-]{0,63}$') {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Ongeldig pakket-id.' }
    }
    try {
        $null = Get-JorIntunePackage -Id $PackageId -WarningAction SilentlyContinue
    }
    catch {
        return New-JorApiResult -StatusCode 404 -Body @{ error = "Pakket '$PackageId' staat niet in de bibliotheek." }
    }
    Remove-JorIntunePackage -Id $PackageId -Tenant $Id.ToLowerInvariant() -Confirm:$false
    New-JorApiResult -Body @{ removed = $PackageId }
}

function Invoke-JorPackagePickHandler {
    <#
    .SYNOPSIS
        POST /api/packages/pick: shows the Windows 'Open' dialog for an installer; returns the path
        and what JorShell reads from it, or path null when nothing was chosen.
    #>
    [CmdletBinding()]
    param()

    $path = Show-JorOpenFileDialog -Title 'Installatiebestand kiezen' -Filter 'Installatiebestanden (*.msi;*.exe;*.cmd;*.bat;*.ps1)|*.msi;*.exe;*.cmd;*.bat;*.ps1|Alle bestanden (*.*)|*.*'
    if (-not $path) {
        return New-JorApiResult -Body ([ordered]@{ path = $null; info = $null })
    }
    New-JorApiResult -Body ([ordered]@{ path = $path; info = (Get-JorInstallerInfo -Path $path) })
}

function Invoke-JorPackageInspectHandler {
    <#
    .SYNOPSIS
        POST /api/packages/inspect: what JorShell reads from an installer before it builds a
        package (body: { path }).
    #>
    [CmdletBinding()]
    param(
        $Body
    )

    $path = [string](Get-JorApiBodyValue -Body $Body -Name 'path')
    if (-not $path.Trim() -or $path.Length -gt 1024) {
        return New-JorApiResult -StatusCode 400 -Body @{ error = 'Geef het volledige pad van het installatiebestand.' }
    }
    try {
        New-JorApiResult -Body (Get-JorInstallerInfo -Path $path)
    }
    catch {
        New-JorApiResult -StatusCode 400 -Body @{ error = $_.Exception.Message }
    }
}
