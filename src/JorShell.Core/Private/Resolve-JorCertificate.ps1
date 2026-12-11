function Resolve-JorCertificate {
    <#
    .SYNOPSIS
        Returns the X509 certificate (with private key) for app-only sign-in, or throws a
        clear Dutch error when it is missing, expired or has no private key.
    #>
    [CmdletBinding()]
    [OutputType([System.Security.Cryptography.X509Certificates.X509Certificate2])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9A-Fa-f]{40}$')]
        [string]
        $Thumbprint
    )

    $Thumbprint = $Thumbprint.ToUpperInvariant()
    $store = [System.Security.Cryptography.X509Certificates.X509Store]::new(
        [System.Security.Cryptography.X509Certificates.StoreName]::My,
        [System.Security.Cryptography.X509Certificates.StoreLocation]::CurrentUser)
    $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadOnly)
    try {
        $found = $store.Certificates.Find(
            [System.Security.Cryptography.X509Certificates.X509FindType]::FindByThumbprint, $Thumbprint, $false)
    }
    finally {
        $store.Close()
    }

    if ($found.Count -eq 0) {
        throw "Certificaat $Thumbprint staat niet in Cert:\CurrentUser\My op $([System.Environment]::MachineName). Maak het opnieuw aan met setup/New-JorShellTenantApp.ps1."
    }
    $certificate = $found[0]
    if (-not $certificate.HasPrivateKey) {
        throw "Certificaat $Thumbprint heeft geen private key op deze computer; aanmelden is daarmee niet mogelijk."
    }
    $now = [datetime]::Now
    if ($certificate.NotAfter -le $now) {
        throw "Certificaat $Thumbprint is verlopen op $($certificate.NotAfter.ToString('d-M-yyyy')). Vernieuw het met setup/New-JorShellTenantApp.ps1 -RenewCertificate."
    }
    if ($certificate.NotBefore -gt $now) {
        throw "Certificaat $Thumbprint is pas geldig vanaf $($certificate.NotBefore.ToString('d-M-yyyy HH:mm'))."
    }
    if (($certificate.NotAfter - $now).TotalDays -lt 30) {
        Write-JorLog -Level Warn -Message "Certificaat $Thumbprint verloopt op $($certificate.NotAfter.ToString('d-M-yyyy')). Vernieuw het op tijd."
    }
    $certificate
}
