Set-StrictMode -Version 3.0

# The server builds on JorShell.Core; load it when the caller has not done so yet.
if (-not (Get-Module -Name 'JorShell.Core')) {
    Import-Module -Name (Join-Path $PSScriptRoot '..' 'JorShell.Core' 'JorShell.Core.psd1') -Global
}

$privateFiles = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Private') -Filter '*.ps1' -File -ErrorAction SilentlyContinue)
$publicFiles = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Public') -Filter '*.ps1' -File -ErrorAction SilentlyContinue)

foreach ($file in @($privateFiles + $publicFiles)) {
    . $file.FullName
}

Export-ModuleMember -Function $publicFiles.BaseName
