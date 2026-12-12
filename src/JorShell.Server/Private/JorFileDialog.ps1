function Show-JorOpenFileDialog {
    <#
    .SYNOPSIS
        Shows the Windows 'Open' dialog on this computer and returns the chosen file, or $null.
    .DESCRIPTION
        JorShell runs on the computer of the person using it, so the server can show the dialog; a
        browser never hands out the full path of a file. The dialog runs on its own STA thread,
        stays on top of the JorShell window and closes by itself after TimeoutSeconds, before the
        web request gives up.
    .PARAMETER Title
        Title of the dialog.
    .PARAMETER Filter
        File types, in the Windows form 'Label|*.msi;*.exe|Alle bestanden|*.*'.
    .PARAMETER TimeoutSeconds
        Closes the dialog after this long without a choice.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]
        $Title = 'Bestand kiezen',

        [string]
        $Filter = 'Alle bestanden (*.*)|*.*',

        [int]
        $TimeoutSeconds = 300
    )

    $icon = Join-Path $PSScriptRoot '..' '..' '..' 'install' 'JorShell.ico'
    $dialog = {
        param($Title, $Filter, $TimeoutSeconds, $Icon)
        Add-Type -AssemblyName System.Windows.Forms, System.Drawing
        [System.Windows.Forms.Application]::EnableVisualStyles()
        # An invisible owner on top of everything, on the screen of the pointer: the dialog opens in
        # front of the JorShell window instead of behind it. Its taskbar button finds the dialog again.
        $area = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position).WorkingArea
        $owner = [System.Windows.Forms.Form]::new()
        $owner.TopMost = $true
        $owner.ShowInTaskbar = $true
        $owner.Text = "JorShell - $Title"
        if (Test-Path -LiteralPath $Icon) { $owner.Icon = [System.Drawing.Icon]::new($Icon) }
        $owner.FormBorderStyle = 'None'
        $owner.Opacity = 0
        $owner.StartPosition = 'Manual'
        $owner.Size = [System.Drawing.Size]::new(1, 1)
        $owner.Location = [System.Drawing.Point]::new($area.X + [int]($area.Width / 2), $area.Y + [int]($area.Height / 3))
        $picker = [System.Windows.Forms.OpenFileDialog]::new()
        $picker.Title = $Title
        $picker.Filter = $Filter
        $picker.CheckFileExists = $true
        $picker.Multiselect = $false
        $picker.RestoreDirectory = $true
        if (-not ('JorShell.DialogWindow2' -as [type])) {
            Add-Type -Namespace JorShell -Name DialogWindow2 -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string title);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern bool AttachThreadInput(uint from, uint to, bool attach);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
[DllImport("user32.dll")] public static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
[DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
'@
        }
        $native = [JorShell.DialogWindow2]
        $thread = $native::GetCurrentThreadId()
        # Once the dialog shows: always on top, and in front with the keyboard focus. Windows only lets
        # the app in front hand over the focus, so this thread borrows its input queue for a moment;
        # when Windows still says no, a tap of Alt (input of this app) lifts that lock.
        $raise = [System.Windows.Forms.Timer]::new()
        $raise.Interval = 100
        $script:raiseTries = 0
        $raise.Add_Tick({
                $script:raiseTries++
                $window = $native::FindWindow('#32770', $Title)
                if ($window -ne [IntPtr]::Zero -and $native::GetWindowThreadProcessId($window, [IntPtr]::Zero) -eq $thread) {
                    $raise.Stop()
                    $null = $native::SetWindowPos($window, [IntPtr]::new(-1), 0, 0, 0, 0, 0x43)
                    $front = $native::GetWindowThreadProcessId($native::GetForegroundWindow(), [IntPtr]::Zero)
                    $attached = $front -ne 0 -and $front -ne $thread -and $native::AttachThreadInput($thread, $front, $true)
                    try { $null = $native::SetForegroundWindow($window) }
                    finally { if ($attached) { $null = $native::AttachThreadInput($thread, $front, $false) } }
                    if ($native::GetForegroundWindow() -ne $window) {
                        $native::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
                        $null = $native::SetForegroundWindow($window)
                        $native::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
                    }
                }
                elseif ($script:raiseTries -gt 50) { $raise.Stop() }
            })
        # Closing the owner also closes the dialog it owns; both timers run inside the dialog's loop.
        $timer = [System.Windows.Forms.Timer]::new()
        $timer.Interval = $TimeoutSeconds * 1000
        $timer.Add_Tick({ $timer.Stop(); $owner.Close() })
        try {
            $owner.Show()
            $raise.Start()
            $timer.Start()
            if ($picker.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) { $picker.FileName }
        }
        finally {
            $raise.Dispose()
            $timer.Dispose()
            $picker.Dispose()
            $owner.Dispose()
        }
    }

    $runspace = [runspacefactory]::CreateRunspace()
    $runspace.ApartmentState = 'STA'
    $runspace.ThreadOptions = 'ReuseThread'
    $shell = [powershell]::Create()
    try {
        $runspace.Open()
        $shell.Runspace = $runspace
        $null = $shell.AddScript($dialog).AddArgument($Title).AddArgument($Filter).AddArgument($TimeoutSeconds).AddArgument($icon)
        $chosen = @($shell.Invoke()) | Where-Object { $_ } | Select-Object -First 1
        if ($shell.Streams.Error.Count -gt 0) {
            throw "Het venster om een bestand te kiezen kon niet openen: $($shell.Streams.Error[0])"
        }
        if ($chosen) { [string]$chosen } else { $null }
    }
    finally {
        $shell.Dispose()
        $runspace.Dispose()
    }
}
