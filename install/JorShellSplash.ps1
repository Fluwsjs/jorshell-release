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
    The screen shows four steps: Modules controleren, Server starten, Interface laden and Klaar.
    It follows the text in -StatusFile (Start-JorShell.ps1 and the server write their steps
    there). A line '<percent> <text>' moves the progress bar towards that percentage; below 40 it
    is the first step, from 40 the second. 'ready <process id>' means the JorShell window opens
    (the third step): the bar fills, all steps are done and the screen closes as soon as that
    window shows, so there is never a moment without a window.
.PARAMETER StatusFile
    File with the current step.
.PARAMETER Version
    Version shown at the bottom.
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

$state = [hashtable]::Synchronized(@{ Close = $false; Error = $null; LogFile = $null; Choice = $null })

$window = {
    param($State, $StatusFile, $Version, $Icon, $TimeoutSeconds)
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    # The colors of the app (frontend/src/index.css); like the app, follow the Windows light or dark setting.
    $light = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction SilentlyContinue).AppsUseLightTheme -eq 1
    $colors = if ($light) {
        @{
            Bg = '#FFFFFF'; Line = '#E9EAEC'; Fg = '#0F1419'; Fg2 = '#232A33'; Fg3 = '#3A434E'; Muted = '#545E6A'; Subtle = '#5A636F'; Track = '#E5E8EC'
            Accent = '#2563EB'; Solid = '#2563EB'; Glow = '#162563EB'; Halo = '#402563EB'; Shadow = '0.16'; Ok = '#036B4E'; Bad = '#B42D2D'; OnAccent = '#FFFFFF'
        }
    }
    else {
        @{
            Bg = '#0A0E15'; Line = '#222B3B'; Fg = '#F3F6FC'; Fg2 = '#D5DCE8'; Fg3 = '#B8C1D0'; Muted = '#A1AABB'; Subtle = '#8693A7'; Track = '#1D2739'
            Accent = '#3478F6'; Solid = '#2B66D9'; Glow = '#263478F6'; Halo = '#593478F6'; Shadow = '0.6'; Ok = '#20C997'; Bad = '#F06475'; OnAccent = '#FFFFFF'
        }
    }
    $steps = 'Modules controleren', 'Server starten', 'Interface laden', 'Klaar'
    # Every step with its own state: a dot and the name (done, busy, waiting or failed).
    $pips = for ($i = 0; $i -lt $steps.Count; $i++) {
        "        <StackPanel Grid.Column=`"$($i * 2)`" Orientation=`"Horizontal`"><Ellipse x:Name=`"Pip$i`" Width=`"6`" Height=`"6`" Fill=`"{Line}`" VerticalAlignment=`"Center`"/><TextBlock x:Name=`"PipLabel$i`" Text=`"$($steps[$i])`" FontSize=`"11`" Foreground=`"{Subtle}`" Margin=`"6,0,0,0`" TextTrimming=`"CharacterEllipsis`" VerticalAlignment=`"Center`"/></StackPanel>"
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
            <Border x:Name="Box" CornerRadius="8" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" Padding="{TemplateBinding Padding}">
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
    <Border CornerRadius="16" Background="{Bg}" BorderBrush="{Line}" BorderThickness="1">
      <Border.Effect>
        <DropShadowEffect BlurRadius="28" ShadowDepth="6" Direction="270" Opacity="{Shadow}" Color="#000000"/>
      </Border.Effect>
    </Border>
    <!-- A soft blue light from above, behind the logo. -->
    <Border CornerRadius="16" Margin="1">
      <Border.Background>
        <RadialGradientBrush Center="0.5,0" GradientOrigin="0.5,0" RadiusX="0.75" RadiusY="0.8">
          <GradientStop Color="{Glow}" Offset="0"/>
          <GradientStop Color="#003478F6" Offset="1"/>
        </RadialGradientBrush>
      </Border.Background>
    </Border>
    <Grid Margin="36,44,36,24">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <Grid Width="72" Height="72" HorizontalAlignment="Center">
        <Ellipse x:Name="Halo" Width="160" Height="160" Margin="-44" Opacity="0.7" IsHitTestVisible="False">
          <Ellipse.Fill>
            <RadialGradientBrush>
              <GradientStop Color="{Halo}" Offset="0"/>
              <GradientStop Color="#003478F6" Offset="1"/>
            </RadialGradientBrush>
          </Ellipse.Fill>
        </Ellipse>
        <Viewbox>
          <Canvas Width="32" Height="32">
            <Rectangle Width="32" Height="32" RadiusX="8" RadiusY="8" Fill="#3478F6"/>
            <Path Data="M9,10.5 L14.5,16 L9,21.5" Stroke="#FFFFFF" StrokeThickness="2.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"/>
            <Path x:Name="Cursor" Data="M17,21.5 L23.5,21.5" Stroke="#FFFFFF" StrokeThickness="2.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
          </Canvas>
        </Viewbox>
      </Grid>
      <TextBlock Grid.Row="1" Text="JorShell" FontSize="30" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Foreground="{Fg}" HorizontalAlignment="Center" Margin="0,20,0,0"/>
      <TextBlock Grid.Row="2" Text="Beheerplatform voor Microsoft 365" FontSize="13" Foreground="{Muted}" HorizontalAlignment="Center" Margin="0,2,0,0"/>
      <StackPanel Grid.Row="3" Margin="0,40,0,0" Orientation="Horizontal">
        <Ellipse x:Name="StageDot" Width="8" Height="8" Fill="{Accent}" VerticalAlignment="Center"/>
        <TextBlock x:Name="StageLabel" FontSize="13" FontWeight="SemiBold" Foreground="{Fg}" Margin="10,0,0,0" VerticalAlignment="Center"/>
      </StackPanel>
      <TextBlock x:Name="Detail" Grid.Row="4" FontSize="12" Foreground="{Muted}" Margin="18,3,0,0" TextTrimming="CharacterEllipsis"/>
      <StackPanel x:Name="ErrorPanel" Grid.Row="5" Margin="0,4,0,0" Visibility="Collapsed">
        <TextBlock x:Name="ErrorText" FontSize="12" Foreground="{Fg3}" TextWrapping="Wrap" TextTrimming="CharacterEllipsis" MaxHeight="72" Margin="18,0,0,0"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0">
          <Button x:Name="CloseButton" Content="Sluiten" Style="{StaticResource Button}"/>
          <Button x:Name="LogButton" Content="Logbestand openen" Style="{StaticResource Button}"/>
          <Button x:Name="RetryButton" Content="Opnieuw proberen" Style="{StaticResource Primary}" IsDefault="True"/>
        </StackPanel>
      </StackPanel>
      <Grid x:Name="Track" Grid.Row="6" Height="3" Margin="0,16,0,0">
        <Border CornerRadius="1.5" Background="{Track}"/>
        <Border x:Name="Fill" Width="0" HorizontalAlignment="Left" CornerRadius="1.5" Background="{Accent}">
          <Border.Effect>
            <DropShadowEffect BlurRadius="8" ShadowDepth="0" Opacity="0.5" Color="{Accent}"/>
          </Border.Effect>
        </Border>
      </Grid>
      <Grid Grid.Row="7" Margin="0,14,0,0">
        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
{Pips}
      </Grid>
      <Grid Grid.Row="8" Margin="0,18,0,0">
        <TextBlock x:Name="Version" FontSize="11" Foreground="{Subtle}"/>
        <TextBlock x:Name="StepCount" FontSize="11" Foreground="{Subtle}" HorizontalAlignment="Right"/>
      </Grid>
    </Grid>
  </Grid>
</Window>
'@
    $xaml = $xaml.Replace('{Pips}', ($pips -join "`n"))
    foreach ($name in $colors.Keys) { $xaml = $xaml.Replace("{$name}", $colors[$name]) }
    $form = [System.Windows.Markup.XamlReader]::Parse($xaml)
    $track = $form.FindName('Track')
    $fill = $form.FindName('Fill')
    $errorPanel = $form.FindName('ErrorPanel')
    $detail = $form.FindName('Detail')
    if ($Version) { $form.FindName('Version').Text = "Versie $Version" }
    if ($Icon -and (Test-Path -LiteralPath $Icon)) {
        $form.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([uri]::new($Icon))
    }
    $form.Add_MouseLeftButtonDown({ $form.DragMove() })
    $converter = [System.Windows.Media.BrushConverter]::new()
    $brush = @{}
    foreach ($name in 'Accent', 'Bad', 'Ok', 'Fg', 'Muted', 'Subtle', 'Line') { $brush[$name] = $converter.ConvertFromString($colors[$name]) }

    # No movement when Windows is set to show fewer animations; the bar still fills.
    $motion = [System.Windows.SystemParameters]::ClientAreaAnimation
    function Invoke-Animation($Target, $Property, [double]$From, [double]$To, [double]$Seconds, [switch]$Forever, [switch]$Reverse) {
        $animation = [System.Windows.Media.Animation.DoubleAnimation]::new($From, $To, [System.Windows.Duration]::new([timespan]::FromSeconds($Seconds)))
        $ease = [System.Windows.Media.Animation.CubicEase]::new()
        $ease.EasingMode = if ($Forever) { 'EaseInOut' } else { 'EaseOut' }
        $animation.EasingFunction = $ease
        if ($Forever) { $animation.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever }
        $animation.AutoReverse = [bool]$Reverse
        $Target.BeginAnimation($Property, $animation)
        $animation
    }
    $opacity = [System.Windows.UIElement]::OpacityProperty
    if ($motion) {
        $form.Opacity = 0
        $form.Add_Loaded({
                $null = Invoke-Animation $form $opacity 0 1 0.3
                $null = Invoke-Animation $form.FindName('Lift') ([System.Windows.Media.TranslateTransform]::YProperty) 10 0 0.4
                $null = Invoke-Animation $form.FindName('Halo') $opacity 0.45 0.9 2.4 -Forever -Reverse
                $null = Invoke-Animation $form.FindName('Cursor') $opacity 1 0.15 0.55 -Forever -Reverse
            })
    }

    # Steps before $Active are done, $Active is busy (or failed), the rest waits; 4 = all done.
    # The current step shows above the bar; the row below the bar shows all four with their state.
    $script:shownStep = -1
    $stageDot = $form.FindName('StageDot')
    $stageLabel = $form.FindName('StageLabel')
    function Show-Step([int]$Active, [switch]$Failed) {
        $current = [math]::Min($Active, $steps.Count - 1)
        $finished = $Active -ge $steps.Count
        $stageLabel.Text = if ($Failed) { "$($steps[$current]) is mislukt" } else { $steps[$current] }
        $stageLabel.Foreground = if ($Failed) { $brush.Bad } else { $brush.Fg }
        $stageDot.Fill = if ($Failed) { $brush.Bad } elseif ($finished) { $brush.Ok } else { $brush.Accent }
        for ($i = 0; $i -lt $steps.Count; $i++) {
            $done = $i -lt $Active -or $finished
            $busy = $i -eq $Active
            $form.FindName("Pip$i").Fill = if ($done) { $brush.Ok } elseif ($busy) { if ($Failed) { $brush.Bad } else { $brush.Accent } } else { $brush.Line }
            $form.FindName("PipLabel$i").Foreground = if ($done) { $brush.Muted } elseif ($busy) { if ($Failed) { $brush.Bad } else { $brush.Fg } } else { $brush.Subtle }
        }
        $form.FindName('StepCount').Text = "Stap $($current + 1) van $($steps.Count)"
        if ($motion -and -not $Failed -and -not $finished -and $Active -ne $script:shownStep) { $null = Invoke-Animation $stageDot $opacity 1 0.35 0.8 -Forever -Reverse }
        elseif ($Failed -or $finished) { $stageDot.BeginAnimation($opacity, $null) }
        $script:shownStep = if ($Failed) { -1 } else { $Active }
    }

    # The bar eases towards the target of the current step, fast at first and slower near it, so
    # it keeps moving during a long step and never runs ahead of the start.
    $reset = {
        $script:progress = 0.0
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
        if ($motion) { $null = Invoke-Animation $form $opacity $form.Opacity 0 0.2 }
    }

    $form.FindName('RetryButton').Add_Click({
            $errorPanel.Visibility = 'Collapsed'
            $detail.Visibility = 'Visible'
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
                $detail.Visibility = 'Collapsed'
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
            $fill.Width = [math]::Max(0, $track.ActualWidth * $script:progress)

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
