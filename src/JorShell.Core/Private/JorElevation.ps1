# Elevated runs (docs/adr/0005-elevation.md): one run with admin rights through UAC, never the app.

function Test-JorElevated {
    <#
    .SYNOPSIS
        True when this process runs with admin rights (or JORSHELL_ELEVATION_TEST=1 in the tests).
    .DESCRIPTION
        Only a check for a clear message: Windows itself refuses what needs admin rights. The test
        switch lets the tests run the elevated path without UAC.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if ($env:JORSHELL_ELEVATION_TEST -eq '1') { return $true }
    [System.Security.Principal.WindowsPrincipal]::new([System.Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-JorPipeClient {
    <#
    .SYNOPSIS
        True when the process on the other end of a connected pipe is the given process.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [System.IO.Pipes.NamedPipeServerStream]
        $Pipe,

        [Parameter(Mandatory)]
        [int]
        $ProcessId
    )

    if (-not ('JorShell.JorPipe' -as [type])) {
        Add-Type -Namespace JorShell -Name JorPipe -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("kernel32.dll", SetLastError = true)]
public static extern bool GetNamedPipeClientProcessId(Microsoft.Win32.SafeHandles.SafePipeHandle pipe, out uint clientProcessId);
'@
    }
    $clientId = [uint32]0
    [JorShell.JorPipe]::GetNamedPipeClientProcessId($Pipe.SafePipeHandle, [ref]$clientId) -and $clientId -eq [uint32]$ProcessId
}

function Open-JorElevatedRelay {
    <#
    .SYNOPSIS
        Starts JorShell.Elevated.ps1 through UAC and connects it over a named pipe.
    .DESCRIPTION
        The pipe has a random name, one instance, and access for this user and Administrators only
        (with UAC another admin account may run it). The request goes over the pipe only after the
        process on the other end proves to be the one started here (GetNamedPipeClientProcessId).
        With JORSHELL_ELEVATION_TEST=1 the relay starts without UAC, for the tests.
    .OUTPUTS
        PSCustomObject with Process, Pipe, Reader, Writer, or Error and Declined.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Request,

        [Parameter(Mandatory)]
        [int]
        $TimeoutSeconds
    )

    $fail = { param($Message, [bool]$Declined) [pscustomobject]@{ Error = $Message; Declined = $Declined; Process = $null; Pipe = $null; Reader = $null; Writer = $null } }
    $name = 'JorShell-' + [guid]::NewGuid().ToString('N')
    $security = [System.IO.Pipes.PipeSecurity]::new()
    $allow = [System.Security.AccessControl.AccessControlType]::Allow
    $security.AddAccessRule([System.IO.Pipes.PipeAccessRule]::new([System.Security.Principal.WindowsIdentity]::GetCurrent().User, [System.IO.Pipes.PipeAccessRights]::FullControl, $allow))
    $admins = [System.Security.Principal.SecurityIdentifier]::new([System.Security.Principal.WellKnownSidType]::BuiltinAdministratorsSid, $null)
    $security.AddAccessRule([System.IO.Pipes.PipeAccessRule]::new($admins, [System.IO.Pipes.PipeAccessRights]::ReadWrite, $allow))
    $pipe = [System.IO.Pipes.NamedPipeServerStreamAcl]::Create($name, [System.IO.Pipes.PipeDirection]::InOut, 1,
        [System.IO.Pipes.PipeTransmissionMode]::Byte, [System.IO.Pipes.PipeOptions]::Asynchronous, 0, 0, $security)

    $relay = Join-Path $script:JorModuleRoot 'Runner' 'JorShell.Elevated.ps1'
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new([System.Environment]::ProcessPath)
    $startInfo.Arguments = '-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -File "{0}" -Pipe {1}' -f $relay, $name
    $startInfo.UseShellExecute = $true
    $startInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
    if ($env:JORSHELL_ELEVATION_TEST -ne '1') { $startInfo.Verb = 'runas' }
    try {
        $process = [System.Diagnostics.Process]::Start($startInfo)
    }
    catch [System.ComponentModel.Win32Exception] {
        $pipe.Dispose()
        if ($_.Exception.NativeErrorCode -eq 1223) {
            return & $fail 'Geen toestemming gegeven: Windows vroeg om adminrechten en dat is geweigerd.' $true
        }
        return & $fail "De verhoogde run kon niet starten: $($_.Exception.Message)" $false
    }

    $connected = $pipe.WaitForConnectionAsync()
    if (-not $connected.Wait(120000)) {
        $pipe.Dispose()
        return & $fail 'De verhoogde run maakte geen verbinding binnen 2 minuten.' $false
    }
    if (-not (Test-JorPipeClient -Pipe $pipe -ProcessId $process.Id)) {
        $pipe.Dispose()
        return & $fail 'Een ander proces maakte verbinding met de verhoogde run; de run is gestopt.' $false
    }

    $utf8 = [System.Text.UTF8Encoding]::new($false)
    $reader = [System.IO.StreamReader]::new($pipe, $utf8)
    $writer = [System.IO.StreamWriter]::new($pipe, $utf8)
    $writer.AutoFlush = $true
    $config = Get-JorConfig
    $paths = [ordered]@{
        JORSHELL_CONFIG_PATH     = $config.ConfigPath
        JORSHELL_DATA_PATH       = $config.DataPath
        JORSHELL_ACTIONS_PATH    = $config.ActionsPath
        JORSHELL_COLLECTORS_PATH = $config.CollectorsPath
    }
    if ($config.InstallHome) { $paths['JORSHELL_HOME'] = $config.InstallHome }
    if ($env:JORSHELL_ELEVATION_TEST -eq '1') { $paths['JORSHELL_ELEVATION_TEST'] = '1' }
    $writer.WriteLine((ConvertTo-Json -InputObject ([ordered]@{ env = $paths; timeoutSeconds = $TimeoutSeconds; request = $Request }) -Depth 20 -Compress))
    [pscustomobject]@{ Error = $null; Declined = $false; Process = $process; Pipe = $pipe; Reader = $reader; Writer = $writer }
}
