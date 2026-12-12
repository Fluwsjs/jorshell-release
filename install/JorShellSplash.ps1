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
            Card = '#FFFFFF'; Line = '#E4E7EB'; Fg = '#0F1419'; Fg2 = '#232A33'; Fg3 = '#3A434E'; Muted = '#545E6A'; Track = '#E5E8EC'; Ring = '#9AA1AA'
            BarFrom = '#C2620A'; BarTo = '#F0A830'; Glow = '#14F0A830'; Shadow = '0.18'; BarGlow = '0.35'
            Active = '#9C4A08'; Ok = '#036B4E'; Bad = '#B42D2D'; Accent = '#9C4A08'; OnAccent = '#FFFFFF'
        }
    }
    else {
        @{
            Card = '#15181E'; Line = '#262A31'; Fg = '#E6E8EB'; Fg2 = '#CDD1D6'; Fg3 = '#B0B6BE'; Muted = '#9BA1AA'; Track = '#242931'; Ring = '#5A616B'
            BarFrom = '#D98A1C'; BarTo = '#F5C46A'; Glow = '#26F0A830'; Shadow = '0.55'; BarGlow = '0.7'
            Active = '#F0A830'; Ok = '#34D399'; Bad = '#F87171'; Accent = '#F0A830'; OnAccent = '#0E1E38'
        }
    }
    $steps = 'Modules controleren', 'Server starten', 'Interface laden', 'Klaar'
    $stepRows = for ($i = 0; $i -lt $steps.Count; $i++) {
        @"
        <Grid Margin="0,0,0,9">
          <Grid.ColumnDefinitions><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <Grid Width="18" Height="18" HorizontalAlignment="Left">
            <Ellipse x:Name="Ring$i" Stroke="{Ring}" StrokeThickness="1.5"/>
            <Ellipse x:Name="Done$i" Fill="{Ok}" Visibility="Collapsed"/>
            <Path x:Name="Check$i" Data="M5,9.3 L7.8,12 L13,6.4" Stroke="{Card}" StrokeThickness="1.9" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Visibility="Collapsed"/>
            <Ellipse x:Name="Dot$i" Width="7" Height="7" Fill="{Active}" Visibility="Collapsed"/>
          </Grid>
          <TextBlock x:Name="Label$i" Grid.Column="1" Text="$($steps[$i])" FontSize="13" Foreground="{Muted}" VerticalAlignment="Center"/>
        </Grid>
"@
    }
    $xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="JorShell" Width="520" SizeToContent="Height" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" ResizeMode="NoResize" WindowStartupLocation="CenterScreen"
        ShowInTaskbar="True" FontFamily="Segoe UI Variable Text, Segoe UI" UseLayoutRounding="True">
  <Window.Resources>
    <Style x:Key="Button" TargetType="Button">
      <Setter Property="Foreground" Value="{Fg2}"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="{Line}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Padding" Value="14,7"/>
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
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Box" Property="Opacity" Value="0.82"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Box" Property="BorderBrush" Value="{Active}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource Button}">
      <Setter Property="Foreground" Value="{OnAccent}"/>
      <Setter Property="Background" Value="{Accent}"/>
      <Setter Property="BorderBrush" Value="{Accent}"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
  </Window.Resources>
  <Grid Margin="20">
    <Grid.RenderTransform><TranslateTransform x:Name="Lift"/></Grid.RenderTransform>
    <Border CornerRadius="14" Background="{Card}" BorderBrush="{Line}" BorderThickness="1">
      <Border.Effect>
        <DropShadowEffect BlurRadius="24" ShadowDepth="4" Direction="270" Opacity="{Shadow}" Color="#000000"/>
      </Border.Effect>
    </Border>
    <!-- A soft amber light from the top left corner. -->
    <Border CornerRadius="14" Margin="1">
      <Border.Background>
        <RadialGradientBrush Center="0.1,0" GradientOrigin="0.1,0" RadiusX="0.8" RadiusY="1.15">
          <GradientStop Color="{Glow}" Offset="0"/>
          <GradientStop Color="#00F0A830" Offset="1"/>
        </RadialGradientBrush>
      </Border.Background>
    </Border>
    <Grid Margin="32,30,32,24">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <StackPanel Orientation="Horizontal">
        <Grid Width="56" Height="56">
          <Ellipse x:Name="Halo" Width="104" Height="104" Margin="-24" Opacity="0.6" IsHitTestVisible="False">
            <Ellipse.Fill>
              <RadialGradientBrush>
                <GradientStop Color="#66F0A830" Offset="0"/>
                <GradientStop Color="#00F0A830" Offset="1"/>
              </RadialGradientBrush>
            </Ellipse.Fill>
          </Ellipse>
          <Viewbox>
            <Canvas Width="32" Height="32">
              <Rectangle Width="32" Height="32" RadiusX="8" RadiusY="8" Fill="#F0A830"/>
              <Path Data="M9,10.5 L14.5,16 L9,21.5" Stroke="#0E1E38" StrokeThickness="2.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"/>
              <Path x:Name="Cursor" Data="M17,21.5 L23.5,21.5" Stroke="#0E1E38" StrokeThickness="2.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
            </Canvas>
          </Viewbox>
        </Grid>
        <StackPanel Margin="16,0,0,0" VerticalAlignment="Center">
          <TextBlock FontSize="26" FontFamily="Segoe UI Variable Display, Segoe UI"><Run Text="Jor" FontWeight="SemiBold" Foreground="{Fg}"/><Run Text="Shell" Foreground="{Fg3}"/></TextBlock>
          <TextBlock Text="Beheer van Microsoft 365-tenants" FontSize="13" Foreground="{Muted}" Margin="1,1,0,0"/>
        </StackPanel>
      </StackPanel>
      <StackPanel Grid.Row="1" Margin="0,26,0,0">
{StepRows}
      </StackPanel>
      <StackPanel x:Name="ErrorPanel" Grid.Row="2" Margin="0,6,0,0" Visibility="Collapsed">
        <TextBlock Text="JorShell kon niet starten." FontSize="14" FontWeight="SemiBold" Foreground="{Fg}"/>
        <TextBlock x:Name="ErrorText" FontSize="13" Foreground="{Fg3}" TextWrapping="Wrap" TextTrimming="CharacterEllipsis" MaxHeight="72" Margin="0,4,0,0"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0">
          <Button x:Name="CloseButton" Content="Sluiten" Style="{StaticResource Button}"/>
          <Button x:Name="LogButton" Content="Logbestand openen" Style="{StaticResource Button}"/>
          <Button x:Name="RetryButton" Content="Opnieuw proberen" Style="{StaticResource Primary}" IsDefault="True"/>
        </StackPanel>
      </StackPanel>
      <Grid x:Name="Track" Grid.Row="3" Height="4" Margin="0,8,0,0">
        <Border CornerRadius="2" Background="{Track}"/>
        <Border x:Name="Fill" Width="0" HorizontalAlignment="Left" CornerRadius="2">
          <Border.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
              <GradientStop Color="{BarFrom}" Offset="0"/>
              <GradientStop Color="{BarTo}" Offset="1"/>
            </LinearGradientBrush>
          </Border.Background>
          <Border.Effect>
            <DropShadowEffect BlurRadius="10" ShadowDepth="0" Opacity="{BarGlow}" Color="#F0A830"/>
          </Border.Effect>
          <Canvas ClipToBounds="True">
            <Rectangle x:Name="Shimmer" Width="90" Height="4" Canvas.Left="-90">
              <Rectangle.Fill>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                  <GradientStop Color="#00FFFFFF" Offset="0"/>
                  <GradientStop Color="#80FFFFFF" Offset="0.5"/>
                  <GradientStop Color="#00FFFFFF" Offset="1"/>
                </LinearGradientBrush>
              </Rectangle.Fill>
            </Rectangle>
          </Canvas>
        </Border>
      </Grid>
      <TextBlock x:Name="Version" Grid.Row="4" FontSize="11" Foreground="{Muted}" Margin="0,14,0,0"/>
    </Grid>
  </Grid>
</Window>
'@
    $xaml = $xaml.Replace('{StepRows}', ($stepRows -join "`n"))
    foreach ($name in $colors.Keys) { $xaml = $xaml.Replace("{$name}", $colors[$name]) }
    $form = [System.Windows.Markup.XamlReader]::Parse($xaml)
    $track = $form.FindName('Track')
    $fill = $form.FindName('Fill')
    $errorPanel = $form.FindName('ErrorPanel')
    if ($Version) { $form.FindName('Version').Text = "Versie $Version" }
    if ($Icon -and (Test-Path -LiteralPath $Icon)) {
        $form.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([uri]::new($Icon))
    }
    $form.Add_MouseLeftButtonDown({ $form.DragMove() })
    $converter = [System.Windows.Media.BrushConverter]::new()
    $brush = @{}
    foreach ($name in 'Ring', 'Active', 'Bad', 'Muted', 'Fg', 'Fg2') { $brush[$name] = $converter.ConvertFromString($colors[$name]) }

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
                $null = Invoke-Animation $form.FindName('Halo') $opacity 0.35 0.9 1.6 -Forever -Reverse
                $null = Invoke-Animation $form.FindName('Cursor') $opacity 1 0.15 0.55 -Forever -Reverse
                # The sweep runs past the end of the bar, which gives it a pause before the next one.
                $null = Invoke-Animation $form.FindName('Shimmer') ([System.Windows.Controls.Canvas]::LeftProperty) -90 640 2.2 -Forever
            })
    }

    # Steps before $Active are done, $Active is busy (or failed), the rest waits; 4 = all done.
    $script:shownStep = -1
    function Show-Step([int]$Active, [switch]$Failed) {
        for ($i = 0; $i -lt $steps.Count; $i++) {
            $done = $i -lt $Active
            $busy = $i -eq $Active
            $dot = $form.FindName("Dot$i")
            $form.FindName("Done$i").Visibility = if ($done) { 'Visible' } else { 'Collapsed' }
            $form.FindName("Check$i").Visibility = if ($done) { 'Visible' } else { 'Collapsed' }
            $form.FindName("Ring$i").Stroke = if ($busy -and $Failed) { $brush.Bad } elseif ($busy) { $brush.Active } else { $brush.Ring }
            $dot.Visibility = if ($busy) { 'Visible' } else { 'Collapsed' }
            $dot.Fill = if ($Failed) { $brush.Bad } else { $brush.Active }
            $label = $form.FindName("Label$i")
            $label.Foreground = if ($busy -and $Failed) { $brush.Bad } elseif ($busy) { $brush.Fg } elseif ($done) { $brush.Fg2 } else { $brush.Muted }
            $label.FontWeight = if ($busy) { 'SemiBold' } else { 'Normal' }
            if ($motion -and $busy -and -not $Failed -and $i -ne $script:shownStep) { $null = Invoke-Animation $dot $opacity 1 0.3 0.7 -Forever -Reverse }
            elseif (-not $busy -or $Failed) { $dot.BeginAnimation($opacity, $null) }
        }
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
