#Requires -Version 7.4
<#
.SYNOPSIS
    Shows the JorShell loading screen while JorShell starts without a console.
.DESCRIPTION
    JorShell.ps1 calls this when it starts from the Start menu or the desktop. The screen runs on
    its own thread, so the start does not wait for it, and returns at once with a synchronized
    hashtable: set its Close key to $true to close the screen.
    The screen shows the text in -StatusFile (Start-JorShell.ps1 and the server write their steps
    there). 'ready <process id>' means the JorShell window opens: the screen closes as soon as
    that window shows, so there is never a moment without a window.
.PARAMETER StatusFile
    File with the current step.
.PARAMETER Version
    Version shown at the bottom.
.PARAMETER Icon
    Icon for the taskbar button.
.PARAMETER TimeoutSeconds
    Close after this long in any case.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The window thread uses its parameters in timer and window event handlers.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]
    $StatusFile,

    [string]
    $Version,

    [string]
    $Icon,

    [int]
    $TimeoutSeconds = 90
)

$state = [hashtable]::Synchronized(@{ Close = $false })

$window = {
    param($State, $StatusFile, $Version, $Icon, $TimeoutSeconds)
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    # The colors of the app; like the app, follow the Windows light or dark setting.
    $light = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction SilentlyContinue).AppsUseLightTheme -eq 1
    $colors = if ($light) {
        @{ Card = '#FFFFFF'; Line = '#DFE3E8'; Fg = '#0F1419'; Fg3 = '#3A434E'; Muted = '#545E6A'; Accent = '#1F5FD1'; Track = '#E3E7EC' }
    }
    else {
        @{ Card = '#15191E'; Line = '#262C34'; Fg = '#E7E9EC'; Fg3 = '#A9B0BA'; Muted = '#8D95A0'; Accent = '#6EA8FE'; Track = '#252A32' }
    }
    $xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="JorShell" Width="440" Height="236" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" ResizeMode="NoResize" WindowStartupLocation="CenterScreen"
        ShowInTaskbar="True" FontFamily="Segoe UI" UseLayoutRounding="True">
  <Border Margin="16" CornerRadius="12" Background="{Card}" BorderBrush="{Line}" BorderThickness="1">
    <Border.Effect>
      <DropShadowEffect BlurRadius="18" ShadowDepth="3" Opacity="0.35" Color="#000000"/>
    </Border.Effect>
    <Grid Margin="28,26,28,22">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <StackPanel Orientation="Horizontal">
        <Viewbox Width="44" Height="44">
          <Canvas Width="32" Height="32">
            <Rectangle Width="32" Height="32" RadiusX="7" RadiusY="7" Fill="#0E1E38"/>
            <Rectangle Canvas.Left="0.75" Canvas.Top="0.75" Width="30.5" Height="30.5" RadiusX="6.25" RadiusY="6.25" Stroke="#59F0A830" StrokeThickness="1.5"/>
            <Path Data="M9,10.5 L14.5,16 L9,21.5" Stroke="#F0A830" StrokeThickness="2.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"/>
            <Path Data="M17,21.5 L23.5,21.5" Stroke="#F0A830" StrokeThickness="2.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
          </Canvas>
        </Viewbox>
        <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
          <TextBlock FontSize="22"><Run Text="Jor" FontWeight="SemiBold" Foreground="{Fg}"/><Run Text="Shell" Foreground="{Fg3}"/></TextBlock>
          <TextBlock Text="Beheer van Microsoft 365-tenants" FontSize="13" Foreground="{Muted}" Margin="0,1,0,0"/>
        </StackPanel>
      </StackPanel>
      <TextBlock x:Name="Status" Grid.Row="2" Text="JorShell starten..." FontSize="13" Foreground="{Fg}" TextTrimming="CharacterEllipsis"/>
      <Border Grid.Row="3" Height="3" CornerRadius="1.5" Background="{Track}" Margin="0,10,0,0" ClipToBounds="True">
        <Canvas>
          <Rectangle Width="110" Height="3" RadiusX="1.5" RadiusY="1.5" Fill="{Accent}" Canvas.Left="-110">
            <Rectangle.Triggers>
              <EventTrigger RoutedEvent="Loaded">
                <BeginStoryboard>
                  <Storyboard RepeatBehavior="Forever">
                    <DoubleAnimation Storyboard.TargetProperty="(Canvas.Left)" From="-110" To="352" Duration="0:0:1.4">
                      <DoubleAnimation.EasingFunction><SineEase EasingMode="EaseInOut"/></DoubleAnimation.EasingFunction>
                    </DoubleAnimation>
                  </Storyboard>
                </BeginStoryboard>
              </EventTrigger>
            </Rectangle.Triggers>
          </Rectangle>
        </Canvas>
      </Border>
      <TextBlock x:Name="Version" Grid.Row="4" FontSize="11" Foreground="{Muted}" Margin="0,10,0,0"/>
    </Grid>
  </Border>
</Window>
'@
    foreach ($name in $colors.Keys) { $xaml = $xaml.Replace("{$name}", $colors[$name]) }
    $form = [System.Windows.Markup.XamlReader]::Parse($xaml)
    $status = $form.FindName('Status')
    if ($Version) { $form.FindName('Version').Text = "Versie $Version" }
    if ($Icon -and (Test-Path -LiteralPath $Icon)) {
        $form.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([uri]::new($Icon))
    }
    $form.Add_MouseLeftButtonDown({ $form.DragMove() })

    $started = [datetime]::UtcNow
    $readyAt = $null
    $timer = [System.Windows.Threading.DispatcherTimer]::new()
    $timer.Interval = [timespan]::FromMilliseconds(150)
    $timer.Add_Tick({
            if ($State.Close -or ([datetime]::UtcNow - $started).TotalSeconds -gt $TimeoutSeconds) {
                $form.Close()
                return
            }
            $text = $null
            try {
                $file = Get-Item -LiteralPath $StatusFile -ErrorAction Stop
                if ($file.LastWriteTimeUtc -ge $started.AddSeconds(-2)) { $text = "$(Get-Content -LiteralPath $StatusFile -Raw)".Trim() }
            }
            catch {
                return # not written yet, or being written
            }
            if ($text -match '^ready(?:\s+(\d+))?$') {
                # The JorShell window is opening: close once it shows (at most a few seconds).
                if (-not $readyAt) { $script:readyAt = [datetime]::UtcNow }
                $status.Text = 'Venster openen...'
                $shown = $Matches[1] -and (Get-Process -Id ([int]$Matches[1]) -ErrorAction SilentlyContinue).MainWindowHandle -ne 0
                if (-not $Matches[1] -or $shown -or ([datetime]::UtcNow - $readyAt).TotalSeconds -gt 8) { $form.Close() }
            }
            elseif ($text) {
                $status.Text = $text
            }
        })
    $form.Add_Closed({ $timer.Stop() })
    $timer.Start()
    $null = $form.ShowDialog()
}

# Its own thread: WPF needs a single-threaded apartment, and the start goes on meanwhile.
$runspace = [runspacefactory]::CreateRunspace()
$runspace.ApartmentState = 'STA'
$runspace.ThreadOptions = 'ReuseThread'
$runspace.Open()
$shell = [powershell]::Create()
$shell.Runspace = $runspace
$null = $shell.AddScript($window).AddArgument($state).AddArgument($StatusFile).AddArgument($Version).AddArgument($Icon).AddArgument($TimeoutSeconds)
$state['Handle'] = $shell.BeginInvoke()
$state['Shell'] = $shell
$state
