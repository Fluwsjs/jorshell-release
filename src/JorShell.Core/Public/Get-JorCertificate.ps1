function Get-JorCertificate {
    <#
    .SYNOPSIS
        Lists certificates in Cert:\CurrentUser\My with the details JorShell needs.
    .DESCRIPTION
        Returns information only (thumbprint, subject, validity, private key present), never
        key material. Used by the web UI to pick the certificate of an app registration and by
        the connection test to explain certificate problems.
    .PARAMETER Thumbprint
        Return only this certificate.
    .PARAMETER JorShellOnly
        Return only certificates created by JorShell (subject starts with CN=JorShell).
    .EXAMPLE
        Get-JorCertificate -JorShellOnly
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidatePattern('^[0-9A-Fa-f]{40}$')]
        [string]
        $Thumbprint,

        [switch]
        $JorShellOnly
    )

    $store = [System.Security.Cryptography.X509Certificates.X509Store]::new(
        [System.Security.Cryptography.X509Certificates.StoreName]::My,
        [System.Security.Cryptography.X509Certificates.StoreLocation]::CurrentUser)
    try {
        $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]'ReadOnly, OpenExistingOnly')
    }
    catch {
        return
    }

    try {
        $now = [datetime]::Now
        foreach ($certificate in $store.Certificates) {
            if ($Thumbprint -and $certificate.Thumbprint -ne $Thumbprint.ToUpperInvariant()) {
                continue
            }
            if ($JorShellOnly -and -not $certificate.Subject.StartsWith('CN=JorShell', [System.StringComparison]::OrdinalIgnoreCase)) {
                continue
            }
            [pscustomobject]@{
                PSTypeName    = 'JorShell.CertificateInfo'
                thumbprint    = $certificate.Thumbprint
                subject       = $certificate.Subject
                friendlyName  = $certificate.FriendlyName
                notBefore     = $certificate.NotBefore.ToUniversalTime().ToString('o')
                notAfter      = $certificate.NotAfter.ToUniversalTime().ToString('o')
                daysRemaining = [int][Math]::Floor(($certificate.NotAfter - $now).TotalDays)
                hasPrivateKey = $certificate.HasPrivateKey
                isValid       = $certificate.NotBefore -le $now -and $certificate.NotAfter -gt $now
                isJorShell    = $certificate.Subject.StartsWith('CN=JorShell', [System.StringComparison]::OrdinalIgnoreCase)
            }
        }
    }
    finally {
        $store.Close()
    }
}
