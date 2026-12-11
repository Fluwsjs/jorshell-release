function Get-JorIntunePackage {
    <#
    .SYNOPSIS
        Lists the packages in the package library (data/packages), or returns one.
    .DESCRIPTION
        Reads package.json of every package folder. A folder without a readable package.json or
        without its .intunewin file is skipped with a warning. Sorted by name, then version.
    .PARAMETER Id
        Return only this package; throws when it does not exist.
    .EXAMPLE
        Get-JorIntunePackage | Format-Table id, displayName, version
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidatePattern('^[a-z0-9][a-z0-9.-]{0,63}$')]
        [string]
        $Id
    )

    $library = Get-JorPackageLibraryPath
    if ($Id) {
        $folders = @(Join-Path $library $Id | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'package.json') })
        if ($folders.Count -eq 0) {
            throw "Pakket '$Id' staat niet in de bibliotheek."
        }
    }
    elseif (Test-Path -LiteralPath $library) {
        $folders = @(Get-ChildItem -LiteralPath $library -Directory | ForEach-Object FullName)
    }
    else {
        $folders = @()
    }

    $packages = foreach ($folder in $folders) {
        try {
            $package = Get-Content -LiteralPath (Join-Path $folder 'package.json') -Raw -ErrorAction Stop | ConvertFrom-Json
            $file = Join-Path $folder $package.fileName
            if ($package.id -ne (Split-Path -Leaf $folder) -or -not (Test-Path -LiteralPath $file -PathType Leaf)) {
                throw 'id of .intunewin-bestand klopt niet'
            }
            $package | Add-Member -NotePropertyName path -NotePropertyValue $file -Force -PassThru
        }
        catch {
            Write-Warning "Pakketmap '$folder' overgeslagen: $($_.Exception.Message)"
            if ($Id) { throw }
        }
    }
    @($packages) | Sort-Object displayName, version
}
