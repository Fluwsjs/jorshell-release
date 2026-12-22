#Requires -Version 7.4
<#
.SYNOPSIS
    Shows the JorShell loading screen while JorShell starts without a console.
.DESCRIPTION
    JorShell.ps1 calls this when it starts from the Start menu or the desktop. The screen runs on
    its own thread, so the start does not wait for it, and returns at once with a synchronized
    hashtable:
      Close   set to $true to close the screen.
      Error   set to a message to show that the start failed, with the buttons Opnieuw proberen,
              Logbestand openen and Sluiten; the screen then stays until one is chosen.
      LogFile the file Logbestand openen opens (else the folder of -StatusFile).
      Choice  set by the screen: 'retry' (the screen starts over at the first step) or 'close'.
    The screen shows four steps: Modules controleren, Server starten, Interface laden and Klaar. The
    current one stands large, and the progress bar has a part for each.
    It follows the text in -StatusFile (Start-JorShell.ps1 and the server write their steps
    there). A line '<percent> <text>' moves the progress bar towards that percentage; below 40 it
    is the first step, from 40 the second. 'ready <process id>' means the JorShell window opens
    (the third step): the bar fills, all steps are done and the screen closes as soon as that
    window shows, so there is never a moment without a window.
.PARAMETER StatusFile
    File with the current step.
.PARAMETER Version
    Version shown at the top right.
.PARAMETER Icon
    Icon for the taskbar button.
.PARAMETER TimeoutSeconds
    Close after this long in any case, unless it shows an error.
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

# The logo of this version: app\<version>\src\assets\branding, next to this install folder.
$logo = Join-Path (Split-Path -Parent $PSScriptRoot) 'src' 'assets' 'branding' 'jorshell-icon.png'
$state = [hashtable]::Synchronized(@{ Close = $false; Error = $null; LogFile = $null; Choice = $null; Logo = $logo })

$window = {
    param($State, $StatusFile, $Version, $Icon, $TimeoutSeconds)
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    # The colors of the app (frontend/src/index.css); like the app, follow the Windows light or dark setting.
    $light = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction SilentlyContinue).AppsUseLightTheme -eq 1
    $colors = if ($light) {
        @{
            Bg = '#FFFFFF'; Line = '#DFE1E5'; Fg = '#14161A'; Fg2 = '#2A2E35'; Fg3 = '#414751'; Muted = '#565D68'; Track = '#E7E9ED'
            Accent = '#1F5FD6'; Solid = '#1F5FD6'; Shadow = '0.16'; Bad = '#B4292F'; OnAccent = '#FFFFFF'
        }
    }
    else {
        @{
            Bg = '#0B0C0F'; Line = '#282C34'; Fg = '#EEF0F3'; Fg2 = '#D3D7DD'; Fg3 = '#B0B6C0'; Muted = '#9BA2AD'; Track = '#272B33'
            Accent = '#6BA3FF'; Solid = '#2F6BEA'; Shadow = '0.6'; Bad = '#F4727A'; OnAccent = '#FFFFFF'
        }
    }
    $steps = 'Modules controleren', 'Server starten', 'Interface laden', 'Klaar'
    # One part of the progress bar for every step; the name of the current step stands above it.
    $parts = for ($i = 0; $i -lt $steps.Count; $i++) {
        "        <Grid x:Name=`"Part$i`" Grid.Column=`"$($i * 2)`"><Border CornerRadius=`"1.5`" Background=`"{Track}`"/><Border x:Name=`"Fill$i`" Width=`"0`" HorizontalAlignment=`"Left`" CornerRadius=`"1.5`" Background=`"{Accent}`"/></Grid>"
    }
    $xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="JorShell" Width="480" SizeToContent="Height" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" ResizeMode="NoResize" WindowStartupLocation="CenterScreen"
        ShowInTaskbar="True" FontFamily="Segoe UI Variable Text, Segoe UI" UseLayoutRounding="True">
  <Window.Resources>
    <Style x:Key="Button" TargetType="Button">
      <Setter Property="Foreground" Value="{Fg2}"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="{Line}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Padding" Value="12,7"/>
      <Setter Property="Margin" Value="8,0,0,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Box" CornerRadius="6" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Box" Property="Opacity" Value="0.85"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Box" Property="BorderBrush" Value="{Accent}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource Button}">
      <Setter Property="Foreground" Value="{OnAccent}"/>
      <Setter Property="Background" Value="{Solid}"/>
      <Setter Property="BorderBrush" Value="{Solid}"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
  </Window.Resources>
  <Grid Margin="20">
    <Grid.RenderTransform><TranslateTransform x:Name="Lift"/></Grid.RenderTransform>
    <Border CornerRadius="10" Background="{Bg}" BorderBrush="{Line}" BorderThickness="1">
      <Border.Effect>
        <DropShadowEffect BlurRadius="28" ShadowDepth="6" Direction="270" Opacity="{Shadow}" Color="#000000"/>
      </Border.Effect>
    </Border>
    <Grid Margin="32,28,32,32">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <StackPanel Orientation="Horizontal">
        <Image x:Name="Logo" Width="32" Height="32" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality"/>
        <TextBlock Text="JorShell" FontSize="16" FontWeight="SemiBold" Foreground="{Fg}" Margin="12,0,0,0" VerticalAlignment="Center"/>
      </StackPanel>
      <TextBlock x:Name="Version" FontSize="12" Foreground="{Muted}" HorizontalAlignment="Right" VerticalAlignment="Center"/>
      <TextBlock x:Name="StageLabel" Grid.Row="1" FontSize="28" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Foreground="{Fg}" Margin="0,56,0,0" TextWrapping="Wrap"/>
      <Grid x:Name="DetailRow" Grid.Row="2" Margin="0,6,0,0">
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <TextBlock x:Name="Detail" FontSize="13" Foreground="{Muted}" TextTrimming="CharacterEllipsis"/>
        <TextBlock x:Name="StepCount" Grid.Column="1" FontSize="13" Foreground="{Muted}" Margin="16,0,0,0"/>
      </Grid>
      <StackPanel x:Name="ErrorPanel" Grid.Row="3" Margin="0,8,0,0" Visibility="Collapsed">
        <TextBlock x:Name="ErrorText" FontSize="13" Foreground="{Fg3}" TextWrapping="Wrap" TextTrimming="CharacterEllipsis" MaxHeight="72"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,24,0,0">
          <Button x:Name="CloseButton" Content="Sluiten" Style="{StaticResource Button}"/>
          <Button x:Name="LogButton" Content="Logbestand openen" Style="{StaticResource Button}"/>
          <Button x:Name="RetryButton" Content="Opnieuw proberen" Style="{StaticResource Primary}" IsDefault="True"/>
        </StackPanel>
      </StackPanel>
      <Grid x:Name="Track" Grid.Row="4" Height="3" Margin="0,24,0,0">
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="4"/><ColumnDefinition Width="*"/><ColumnDefinition Width="4"/><ColumnDefinition Width="*"/><ColumnDefinition Width="4"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
{Parts}
      </Grid>
    </Grid>
  </Grid>
</Window>
'@
    $xaml = $xaml.Replace('{Parts}', ($parts -join "`n"))
    foreach ($name in $colors.Keys) { $xaml = $xaml.Replace("{$name}", $colors[$name]) }
    $form = [System.Windows.Markup.XamlReader]::Parse($xaml)
    $track = $form.FindName('Track')
    $detailRow = $form.FindName('DetailRow')
    $filled = [double[]]::new($steps.Count)
    $errorPanel = $form.FindName('ErrorPanel')
    $detail = $form.FindName('Detail')
    if ($Version) { $form.FindName('Version').Text = "Versie $Version" }
    if ($Icon -and (Test-Path -LiteralPath $Icon)) {
        $form.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([uri]::new($Icon))
    }
    if ($State.Logo -and (Test-Path -LiteralPath $State.Logo)) {
        # Decoded at 3x the shown size: sharp on high-DPI screens without holding the full 1024 px image.
        $logo = [System.Windows.Media.Imaging.BitmapImage]::new()
        $logo.BeginInit()
        $logo.UriSource = [uri]::new($State.Logo)
        $logo.DecodePixelWidth = 96
        $logo.CacheOption = 'OnLoad'
        $logo.EndInit()
        $form.FindName('Logo').Source = $logo
    }
    $form.Add_MouseLeftButtonDown({ $form.DragMove() })
    $converter = [System.Windows.Media.BrushConverter]::new()
    $brush = @{}
    foreach ($name in 'Bad', 'Fg') { $brush[$name] = $converter.ConvertFromString($colors[$name]) }

    # No movement when Windows is set to show fewer animations; the bar still fills.
    $motion = [System.Windows.SystemParameters]::ClientAreaAnimation
    function Invoke-Animation($Target, $Property, [double]$From, [double]$To, [double]$Seconds) {
        $animation = [System.Windows.Media.Animation.DoubleAnimation]::new($From, $To, [System.Windows.Duration]::new([timespan]::FromSeconds($Seconds)))
        $ease = [System.Windows.Media.Animation.CubicEase]::new()
        $ease.EasingMode = 'EaseOut'
        $animation.EasingFunction = $ease
        $Target.BeginAnimation($Property, $animation)
    }
    $opacity = [System.Windows.UIElement]::OpacityProperty
    if ($motion) {
        $form.Opacity = 0
        $form.Add_Loaded({
                Invoke-Animation $form $opacity 0 1 0.3
                Invoke-Animation $form.FindName('Lift') ([System.Windows.Media.TranslateTransform]::YProperty) 10 0 0.4
            })
    }

    # $Active is the step that is busy (or failed); 4 = all done.
    $script:shownStep = -1
    $stageLabel = $form.FindName('StageLabel')
    function Show-Step([int]$Active, [switch]$Failed) {
        $current = [math]::Min($Active, $steps.Count - 1)
        $stageLabel.Text = if ($Failed) { "$($steps[$current]) is mislukt" } else { $steps[$current] }
        $stageLabel.Foreground = if ($Failed) { $brush.Bad } else { $brush.Fg }
        $form.FindName('StepCount').Text = "Stap $($current + 1) van $($steps.Count)"
        $script:shownStep = if ($Failed) { -1 } else { $Active }
    }

    # The bar eases towards the target of the current step, fast at first and slower near it, so
    # it keeps moving during a long step and never runs ahead of the start.
    $reset = {
        $script:progress = 0.0
        [array]::Clear($filled)
        $script:target = 0.08
        $script:step = 0
        $script:failed = $false
        $script:readyAt = $null
        $script:lastRead = [datetime]::MinValue
        $script:started = [datetime]::UtcNow
        $detail.Text = 'Starten…'
        Show-Step 0
    }
    & $reset
    $script:closingAt = $null
    $script:lastFrame = [datetime]::UtcNow
    $fadeSeconds = if ($motion) { 0.22 } else { 0 }
    # Fades out, and the timer closes the window once the fade is over. (Not the Completed event:
    # BeginAnimation runs a frozen copy, so a handler added to the original never fires.)
    $close = {
        if ($script:closingAt) { return }
        $script:closingAt = [datetime]::UtcNow
        if ($motion) { Invoke-Animation $form $opacity $form.Opacity 0 0.2 }
    }

    $form.FindName('RetryButton').Add_Click({
            $errorPanel.Visibility = 'Collapsed'
            $detailRow.Visibility = 'Visible'
            $track.Visibility = 'Visible'
            $State.Error = $null
            & $reset
            $State.Choice = 'retry' # last: JorShell.ps1 starts again once it reads this
        })
    $form.FindName('LogButton').Add_Click({
            $path = if ($State.LogFile -and (Test-Path -LiteralPath $State.LogFile)) { $State.LogFile } else { Split-Path -Parent $StatusFile }
            Start-Process -FilePath $path
        })
    $form.FindName('CloseButton').Add_Click({
            $State.Choice = 'close'
            & $close
        })

    $timer = [System.Windows.Threading.DispatcherTimer]::new()
    $timer.Interval = [timespan]::FromMilliseconds(16)
    $timer.Add_Tick({
            $now = [datetime]::UtcNow
            if ($script:closingAt -and ($now - $script:closingAt).TotalSeconds -ge $fadeSeconds) {
                $form.Close()
                return
            }
            if ($State.Close) { & $close }
            if ($State.Error -and -not $script:failed) {
                # The start failed: show why, and wait for a choice (no time limit).
                $script:failed = $true
                Show-Step $script:step -Failed
                $form.FindName('ErrorText').Text = [string]$State.Error
                $form.FindName('ErrorText').ToolTip = [string]$State.Error
                $track.Visibility = 'Collapsed'
                $detailRow.Visibility = 'Collapsed'
                $errorPanel.Visibility = 'Visible'
                $null = $form.FindName('RetryButton').Focus()
            }
            if ($script:failed) { return }
            if (($now - $script:started).TotalSeconds -gt $TimeoutSeconds) {
                $form.Close()
                return
            }

            $elapsed = [math]::Min(($now - $script:lastFrame).TotalSeconds, 0.1)
            $script:lastFrame = $now
            $tau = if ($script:readyAt) { 0.12 } else { 5.0 }
            $script:progress += ($script:target - $script:progress) * (1 - [math]::Exp(-$elapsed / $tau))
            # Below 40% is the first part, from there the second; the third fills while the window opens.
            $inStep = switch ($script:step) {
                0 { $script:progress / 0.4 }
                1 { ($script:progress - 0.4) / 0.6 }
                default { $script:progress }
            }
            for ($i = 0; $i -lt $steps.Count; $i++) {
                $goal = if ($i -lt $script:step) { 1 } elseif ($i -eq $script:step) { [math]::Clamp($inStep, 0, 1) } else { 0 }
                $filled[$i] += ($goal - $filled[$i]) * (1 - [math]::Exp(-$elapsed / 0.12))
                $form.FindName("Fill$i").Width = $form.FindName("Part$i").ActualWidth * $filled[$i]
            }

            if (($now - $script:lastRead).TotalMilliseconds -lt 150 -or $script:closingAt) { return }
            $script:lastRead = $now
            $text = $null
            try {
                $file = Get-Item -LiteralPath $StatusFile -ErrorAction Stop
                if ($file.LastWriteTimeUtc -ge $script:started.AddSeconds(-2)) { $text = "$(Get-Content -LiteralPath $StatusFile -Raw)".Trim() }
            }
            catch {
                return # not written yet, or being written
            }
            if ($text -match '^ready(?:\s+(\d+))?$') {
                # The JorShell window is opening: close once it shows (at most a few seconds).
                if (-not $script:readyAt) { $script:readyAt = $now }
                $detail.Text = 'Venster openen…'
                $script:target = 1.0
                $script:step = 2
                $shown = $Matches[1] -and (Get-Process -Id ([int]$Matches[1]) -ErrorAction SilentlyContinue).MainWindowHandle -ne 0
                if (-not $Matches[1] -or $shown -or ($now - $script:readyAt).TotalSeconds -gt 8) {
                    $script:step = 4
                    & $close
                }
            }
            elseif ($text -match '^(\d{1,3})\s+(.+)$') {
                $percent = [math]::Min([int]$Matches[1], 99)
                $script:target = [math]::Max($script:target, $percent / 100)
                $script:step = [math]::Max($script:step, $(if ($percent -lt 40) { 0 } else { 1 }))
                $detail.Text = $Matches[2] -replace '\.\.\.$', '…'
            }
            if ($script:step -ne $script:shownStep) { Show-Step $script:step }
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
