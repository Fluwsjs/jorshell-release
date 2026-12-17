#Requires -Version 7.4
<#
.SYNOPSIS
    Relay for one elevated run: started through UAC, it runs JorShell.Runner.ps1 with admin rights
    and passes its protocol lines over a named pipe to the JorShell server.
.DESCRIPTION
    A process started through UAC cannot write to the redirected stdout of the server, which runs
    without admin rights, and the server may not stop it. So the server creates a named pipe
    (only for this user and Administrators) and starts this script elevated with its name. Then:
    1. The server checks that the process on the other end is the one it started, and sends one
       line: { env: { JORSHELL_* paths }, timeoutSeconds, request: { operation, parameters } }.
       An elevated process does not inherit the environment of the server, and with another
       admin account its %LOCALAPPDATA% differs, so the paths come along.
    2. This script starts the normal runner (elevated as well) with the request on stdin and
       passes every stdout line to the pipe, then '##JOR:EXIT <code>'.
    3. A 'CANCEL' line from the server, a closed pipe or the time limit stops the runner.
    The request never holds access tokens: elevated runs are only for tools on this computer
    (docs/adr/0005-elevation.md).
.PARAMETER Pipe
    Name of the named pipe of the server.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^JorShell-[0-9a-f]{32}$')]
    [string]
    $Pipe
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)

$client = [System.IO.Pipes.NamedPipeClientStream]::new('.', $Pipe, [System.IO.Pipes.PipeDirection]::InOut, [System.IO.Pipes.PipeOptions]::Asynchronous)
$client.Connect(30000)
$reader = [System.IO.StreamReader]::new($client, $utf8)
$writer = [System.IO.StreamWriter]::new($client, $utf8)
$writer.AutoFlush = $true
$exitCode = 1
$process = $null
try {
    $envelope = $reader.ReadLine() | ConvertFrom-Json -AsHashtable
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new([System.Environment]::ProcessPath)
    foreach ($argument in '-NoLogo', '-NoProfile', '-NonInteractive', '-File', (Join-Path $PSScriptRoot 'JorShell.Runner.ps1')) { $startInfo.ArgumentList.Add($argument) }
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.StandardOutputEncoding = $utf8
    $startInfo.StandardInputEncoding = $utf8
    $startInfo.Environment['JORSHELL_CHILD'] = '1'
    foreach ($name in @($envelope['env'].Keys)) {
        if ($name -match '^JORSHELL_(CONFIG_PATH|DATA_PATH|ACTIONS_PATH|COLLECTORS_PATH|HOME|ELEVATION_TEST)$') {
            $startInfo.Environment[$name] = [string]$envelope['env'][$name]
        }
    }
    $deadline = [datetime]::UtcNow.AddSeconds([Math]::Min(3600, [Math]::Max(5, [int]$envelope['timeoutSeconds'])))
    $process = [System.Diagnostics.Process]::Start($startInfo)
    $process.StandardInput.WriteLine((ConvertTo-Json -InputObject $envelope['request'] -Depth 20 -Compress))
    $process.StandardInput.Close()
    $envelope = $null
    $out = $process.StandardOutput.ReadLineAsync()
    $in = $reader.ReadLineAsync()
    $stopped = $false
    while ($true) {
        $null = [System.Threading.Tasks.Task]::WaitAny([System.Threading.Tasks.Task[]]@($out, $in), 250)
        if ($out.IsCompleted) {
            $line = $out.Result
            if ($null -eq $line) { break }
            $writer.WriteLine($line)
            $out = $process.StandardOutput.ReadLineAsync()
            continue
        }
        if ($in.IsCompleted -or [datetime]::UtcNow -gt $deadline) {
            # CANCEL, a closed pipe or the time limit: the server cannot stop an elevated process itself.
            $stopped = $true
            try { $process.Kill($true) } catch { Write-Verbose "Stoppen mislukt: $($_.Exception.Message)" }
            break
        }
    }
    $null = $process.WaitForExit(10000)
    $exitCode = if ($stopped) { 2 } elseif ($process.HasExited) { $process.ExitCode } else { 1 }
}
catch {
    try { $writer.WriteLine('##JOR:ERROR ' + (ConvertTo-Json -InputObject @{ message = "Verhoogde run: $($_.Exception.Message)" } -Compress)) } catch { Write-Verbose 'Pipe gesloten.' }
}
finally {
    try { $writer.WriteLine("##JOR:EXIT $exitCode") } catch { Write-Verbose 'Pipe gesloten.' }
    if ($process) { $process.Dispose() }
    $client.Dispose()
}
exit $exitCode
