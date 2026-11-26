# BI1945Trainer v2.0 Native WPF Chinese Floating Control Panel
# Saved as UTF-8 with BOM for full Windows PowerShell 5.1 compatibility.

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$ScriptDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$TrainerRoot = Split-Path -Parent $ScriptDir
$RuntimeDir  = Join-Path $TrainerRoot "runtime"
$StatePath   = Join-Path $RuntimeDir "state.json"
$CmdPath     = Join-Path $RuntimeDir "cmd.txt"

if (-not (Test-Path $RuntimeDir)) {
    New-Item -ItemType Directory -Path $RuntimeDir -Force | Out-Null
}

[xml]$Xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="BI1945 战地修改器面板"
        Width="398"
        SizeToContent="Height"
        MaxHeight="720"
        WindowStyle="None"
        AllowsTransparency="True"
        Background="Transparent"
        Topmost="True"
        ShowInTaskbar="True"
        ResizeMode="NoResize"
        WindowStartupLocation="Manual"
        Left="36"
        Top="36"
        FontFamily="Microsoft YaHei UI">

    <Window.Resources>
        <Style x:Key="KeyBadgeStyle" TargetType="Border">
            <Setter Property="Background" Value="#1E2733"/>
            <Setter Property="BorderBrush" Value="#344254"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="4"/>
            <Setter Property="Padding" Value="6,2"/>
            <Setter Property="Margin" Value="0,0,8,0"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
        </Style>

        <Style x:Key="ActionButtonStyle" TargetType="Button">
            <Setter Property="Foreground" Value="#E6EDF3"/>
            <Setter Property="Background" Value="#21262D"/>
            <Setter Property="BorderBrush" Value="#3B4554"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,4"/>
            <Setter Property="MinWidth" Value="74"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="BtnBorder"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="5"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="BtnBorder" Property="Opacity" Value="0.88"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="BtnBorder" Property="Opacity" Value="0.72"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="HeaderButtonStyle" TargetType="Button">
            <Setter Property="Foreground" Value="#C9D1D9"/>
            <Setter Property="Background" Value="#1F2937"/>
            <Setter Property="BorderBrush" Value="#374151"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="7,2"/>
            <Setter Property="Margin" Value="4,0,0,0"/>
            <Setter Property="FontSize" Value="11"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="4"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Border x:Name="RootBorder"
            Background="#EB121820"
            BorderBrush="#364659"
            BorderThickness="1"
            CornerRadius="10"
            Padding="12,10">
        <StackPanel>
            <!-- Draggable Header Bar -->
            <Grid x:Name="HeaderBar" Background="Transparent" Margin="0,0,0,8">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock Text="BI1945 战地修改器" Foreground="#F0B941" FontSize="14" FontWeight="Bold" VerticalAlignment="Center"/>
                    <Border x:Name="ConnBadge" Background="#1D242E" BorderBrush="#344050" BorderThickness="1" CornerRadius="9" Padding="7,2" Margin="8,0,0,0" VerticalAlignment="Center">
                        <TextBlock x:Name="ConnText" Text="○ 等待游戏" Foreground="#8B949E" FontSize="10.5" FontWeight="SemiBold"/>
                    </Border>
                </StackPanel>
                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <Button x:Name="BtnPin" Content="置顶:开" Style="{StaticResource HeaderButtonStyle}" ToolTip="切换窗口置顶"/>
                    <Button x:Name="BtnCollapse" Content="收起" Style="{StaticResource HeaderButtonStyle}" ToolTip="折叠/展开功能区"/>
                    <Button x:Name="BtnClose" Content="×" Width="24" Style="{StaticResource HeaderButtonStyle}" Background="#3B1D22" BorderBrush="#6E3038" Foreground="#FFA198" ToolTip="关闭悬浮面板"/>
                </StackPanel>
            </Grid>

            <!-- Collapsible Body -->
            <StackPanel x:Name="BodyPanel">
                <!-- Opacity Control & Live Telemetry -->
                <Border Background="#18202B" BorderBrush="#283546" BorderThickness="1" CornerRadius="6" Padding="8,6" Margin="0,0,0,8">
                    <StackPanel>
                        <Grid Margin="0,0,0,5">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="90"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock x:Name="TelemetryLine1" Text="地图: -  |  武器: -" Foreground="#C9D1D9" FontSize="11" TextTrimming="CharacterEllipsis"/>
                            <TextBlock Grid.Column="1" Text="透明度" Foreground="#8B949E" FontSize="10.5" Margin="6,0,5,0" VerticalAlignment="Center"/>
                            <Slider x:Name="OpacitySlider" Grid.Column="2" Minimum="0.55" Maximum="1.0" Value="0.96" VerticalAlignment="Center"/>
                        </Grid>
                        <TextBlock x:Name="TelemetryLine2" Text="点数: -  |  炮击: -  |  剩余敌人: -" Foreground="#79C0FF" FontSize="11" FontWeight="SemiBold"/>
                    </StackPanel>
                </Border>

                <!-- Feature Rows -->
                <ScrollViewer MaxHeight="470" VerticalScrollBarVisibility="Auto">
                    <StackPanel>
                        <TextBlock Text="核心生存火力 (P0)" Foreground="#93A3B8" FontSize="11" FontWeight="Bold" Margin="2,0,0,4"/>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num 1" Foreground="#79C0FF" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="无限弹药 / 免装填" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnAmmo" Grid.Column="2" Content="关闭" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num 2" Foreground="#79C0FF" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="武器无过热" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnNoHeat" Grid.Column="2" Content="关闭" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num 3" Foreground="#79C0FF" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="无限耐久 / 阵地无敌" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnGod" Grid.Column="2" Content="关闭" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num 4" Foreground="#D2A8FF" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="一键回满全部武器耐久" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnHeal" Grid.Column="2" Content="立即回满" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Separator Background="#263241" Margin="0,6"/>
                        <TextBlock Text="进阶爽感改造 (P1 / v2.0)" Foreground="#93A3B8" FontSize="11" FontWeight="Bold" Margin="2,0,0,4"/>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num 5" Foreground="#D2A8FF" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="渐进商店点数 +5000" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnPoints" Grid.Column="2" Content="+5000" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num 6" Foreground="#79C0FF" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="伤害倍率提升 (10x)" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnDamage" Grid.Column="2" Content="关闭" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num /" Foreground="#F0B941" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="射速倍率循环" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnFireRate" Grid.Column="2" Content="1.0x" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num +" Foreground="#79C0FF" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="零散布 &amp; 无后坐力" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnNoRecoil" Grid.Column="2" Content="关闭" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num -" Foreground="#79C0FF" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="特效弹锁定 &amp; 高弹速" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnPowerUp" Grid.Column="2" Content="关闭" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num ." Foreground="#D2A8FF" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="解锁本图全部 1~9 号武器" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnUnlock" Grid.Column="2" Content="解锁全部" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Separator Background="#263241" Margin="0,6"/>
                        <TextBlock Text="战场节奏控制" Foreground="#93A3B8" FontSize="11" FontWeight="Bold" Margin="2,0,0,4"/>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num 7" Foreground="#F0B941" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="游戏时间流速循环" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnSpeed" Grid.Column="2" Content="1.00x" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num 0" Foreground="#D2A8FF" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="增加炮击支援次数 +5" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnArty" Grid.Column="2" Content="+5" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Ctrl+Num1" Foreground="#D2A8FF" FontSize="10" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="召唤空投补给箱" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnSupply" Grid.Column="2" Content="空投补给" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Ctrl+Num2" Foreground="#79C0FF" FontSize="10" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="狂潮模式 (同屏大军)" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnHorde" Grid.Column="2" Content="关闭" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Ctrl+Num3" Foreground="#D2A8FF" FontSize="10" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="快速清波 (剩余敌数=1)" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnQuickWave" Grid.Column="2" Content="立即清波" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Separator Background="#263241" Margin="0,6"/>
                        <TextBlock Text="工具与界面" Foreground="#93A3B8" FontSize="11" FontWeight="Bold" Margin="2,0,0,4"/>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num *" Foreground="#79C0FF" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="游戏内 HUD 提示小窗" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnHud" Grid.Column="2" Content="已开启" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num 9" Foreground="#D2A8FF" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="导出运行时字段探针" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnProbe" Grid.Column="2" Content="导出探针" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>

                        <Grid Margin="0,2">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Style="{StaticResource KeyBadgeStyle}"><TextBlock Text="Num 8" Foreground="#FFA198" FontSize="10.5" FontWeight="Bold"/></Border>
                            <TextBlock Grid.Column="1" Text="一键重置全部状态 (1.0x)" Foreground="#E6EDF3" FontSize="12" VerticalAlignment="Center"/>
                            <Button x:Name="BtnReset" Grid.Column="2" Content="全部重置" Background="#3B1D22" BorderBrush="#6E3038" Foreground="#FFA198" Style="{StaticResource ActionButtonStyle}"/>
                        </Grid>
                    </StackPanel>
                </ScrollViewer>

                <!-- Footer Status & Hints -->
                <Border Background="#161C24" BorderBrush="#263241" BorderThickness="1" CornerRadius="6" Padding="8,5" Margin="0,8,0,0">
                    <StackPanel>
                        <TextBlock x:Name="LastMsgText" Text="状态: 等待游戏写入 state.json..." Foreground="#A5D6FF" FontSize="10.5" TextTrimming="CharacterEllipsis"/>
                        <TextBlock Text="提示: 热重载 Ctrl+R | 游戏内小窗 NumPad * | 需开启 NumLock" Foreground="#8B949E" FontSize="10" Margin="0,2,0,0"/>
                    </StackPanel>
                </Border>
            </StackPanel>
        </StackPanel>
    </Border>
</Window>
"@

$Reader = New-Object System.Xml.XmlNodeReader $Xaml
$Window = [Windows.Markup.XamlReader]::Load($Reader)

# Named controls
$HeaderBar      = $Window.FindName("HeaderBar")
$BodyPanel      = $Window.FindName("BodyPanel")
$ConnBadge      = $Window.FindName("ConnBadge")
$ConnText       = $Window.FindName("ConnText")
$BtnPin         = $Window.FindName("BtnPin")
$BtnCollapse    = $Window.FindName("BtnCollapse")
$BtnClose       = $Window.FindName("BtnClose")
$TelemetryLine1 = $Window.FindName("TelemetryLine1")
$TelemetryLine2 = $Window.FindName("TelemetryLine2")
$OpacitySlider  = $Window.FindName("OpacitySlider")
$LastMsgText    = $Window.FindName("LastMsgText")

$BtnAmmo      = $Window.FindName("BtnAmmo")
$BtnNoHeat    = $Window.FindName("BtnNoHeat")
$BtnGod       = $Window.FindName("BtnGod")
$BtnHeal      = $Window.FindName("BtnHeal")
$BtnPoints    = $Window.FindName("BtnPoints")
$BtnDamage    = $Window.FindName("BtnDamage")
$BtnFireRate  = $Window.FindName("BtnFireRate")
$BtnNoRecoil  = $Window.FindName("BtnNoRecoil")
$BtnPowerUp   = $Window.FindName("BtnPowerUp")
$BtnUnlock    = $Window.FindName("BtnUnlock")
$BtnSpeed     = $Window.FindName("BtnSpeed")
$BtnArty      = $Window.FindName("BtnArty")
$BtnSupply    = $Window.FindName("BtnSupply")
$BtnHorde     = $Window.FindName("BtnHorde")
$BtnQuickWave = $Window.FindName("BtnQuickWave")
$BtnHud       = $Window.FindName("BtnHud")
$BtnProbe     = $Window.FindName("BtnProbe")
$BtnReset     = $Window.FindName("BtnReset")

# Dragging
$HeaderBar.Add_MouseLeftButtonDown({
    try { $Window.DragMove() } catch {}
})

# Header buttons
$script:IsPinned = $true
$BtnPin.Add_Click({
    $script:IsPinned = -not $script:IsPinned
    $Window.Topmost = $script:IsPinned
    $BtnPin.Content = if ($script:IsPinned) { "置顶:开" } else { "置顶:关" }
})

$script:IsCollapsed = $false
$BtnCollapse.Add_Click({
    $script:IsCollapsed = -not $script:IsCollapsed
    $BodyPanel.Visibility = if ($script:IsCollapsed) { [Windows.Visibility]::Collapsed } else { [Windows.Visibility]::Visible }
    $BtnCollapse.Content = if ($script:IsCollapsed) { "展开" } else { "收起" }
})

$BtnClose.Add_Click({
    $Window.Close()
})

$OpacitySlider.Add_ValueChanged({
    $Window.Opacity = [Math]::Max(0.55, [Math]::Min(1.0, $OpacitySlider.Value))
})
$Window.Opacity = 0.96

function Send-TrainerCommand {
    param([string]$CommandToken)
    try {
        [System.IO.File]::AppendAllText($CmdPath, ($CommandToken + "`r`n"), [System.Text.UTF8Encoding]::new($false))
        $LastMsgText.Text = "已发送指令: $CommandToken"
    } catch {
        $LastMsgText.Text = "写入指令失败: $($_.Exception.Message)"
    }
}

$CommandBindings = @{
    $BtnAmmo      = "toggle_ammo"
    $BtnNoHeat    = "toggle_noheat"
    $BtnGod       = "toggle_god"
    $BtnHeal      = "heal_full"
    $BtnPoints    = "add_points"
    $BtnDamage    = "toggle_damage"
    $BtnFireRate  = "cycle_firerate"
    $BtnNoRecoil  = "toggle_norecoil"
    $BtnPowerUp   = "toggle_powerup"
    $BtnUnlock    = "unlock_weapons"
    $BtnSpeed     = "cycle_speed"
    $BtnArty      = "add_artillery"
    $BtnSupply    = "spawn_supply"
    $BtnHorde     = "toggle_horde"
    $BtnQuickWave = "quick_wave"
    $BtnHud       = "toggle_hud"
    $BtnProbe     = "probe"
    $BtnReset     = "reset_all"
}

foreach ($pair in $CommandBindings.GetEnumerator()) {
    $btn = $pair.Key
    $tok = $pair.Value
    $btn.Tag = $tok
    $btn.Add_Click({
        param($sender, $e)
        Send-TrainerCommand -CommandToken $sender.Tag
    })
}

# Colors
$BrushConverter = New-Object System.Windows.Media.BrushConverter
$OnBgBrush    = $BrushConverter.ConvertFromString("#1D5B32")
$OnBdBrush    = $BrushConverter.ConvertFromString("#3FB950")
$OnFgBrush    = $BrushConverter.ConvertFromString("#E6FFED")
$OffBgBrush   = $BrushConverter.ConvertFromString("#21262D")
$OffBdBrush   = $BrushConverter.ConvertFromString("#3B4554")
$OffFgBrush   = $BrushConverter.ConvertFromString("#C9D1D9")
$AccBgBrush   = $BrushConverter.ConvertFromString("#1D426E")
$AccBdBrush   = $BrushConverter.ConvertFromString("#58A6FF")
$ConnOnFg     = $BrushConverter.ConvertFromString("#3FB950")
$ConnOnBd     = $BrushConverter.ConvertFromString("#2EA043")
$ConnOffFg    = $BrushConverter.ConvertFromString("#8B949E")
$ConnOffBd    = $BrushConverter.ConvertFromString("#344050")

function Set-ToggleButtonVisual {
    param($Button, [bool]$IsOn)
    if ($IsOn) {
        $Button.Content = "已开启"
        $Button.Background = $OnBgBrush
        $Button.BorderBrush = $OnBdBrush
        $Button.Foreground = $OnFgBrush
    } else {
        $Button.Content = "关闭"
        $Button.Background = $OffBgBrush
        $Button.BorderBrush = $OffBdBrush
        $Button.Foreground = $OffFgBrush
    }
}

function Set-ScaleButtonVisual {
    param($Button, [double]$Scale, [string]$Fmt)
    $Button.Content = [string]::Format($Fmt, $Scale)
    if ([Math]::Abs($Scale - 1.0) -gt 0.01) {
        $Button.Background = $AccBgBrush
        $Button.BorderBrush = $AccBdBrush
        $Button.Foreground = $OnFgBrush
    } else {
        $Button.Background = $OffBgBrush
        $Button.BorderBrush = $OffBdBrush
        $Button.Foreground = $OffFgBrush
    }
}

$Timer = New-Object System.Windows.Threading.DispatcherTimer
$Timer.Interval = [TimeSpan]::FromMilliseconds(250)
$Timer.Add_Tick({
    $procAlive = $null -ne (Get-Process -Name "BeachInvasion1945P-Win64-Shipping" -ErrorAction SilentlyContinue)
    $state = $null
    if (Test-Path $StatePath) {
        try {
            $raw = [System.IO.File]::ReadAllText($StatePath, [System.Text.Encoding]::UTF8)
            if ($raw) { $state = $raw | ConvertFrom-Json }
        } catch {
            $state = $null
        }
    }

    $isConnected = ($null -ne $state) -and ($state.connected -eq $true) -and $procAlive
    if ($isConnected) {
        $ConnText.Text = "● 游戏已连接"
        $ConnText.Foreground = $ConnOnFg
        $ConnBadge.BorderBrush = $ConnOnBd
    } else {
        $ConnText.Text = if ($procAlive) { "○ 等待热重载" } else { "○ 等待游戏" }
        $ConnText.Foreground = $ConnOffFg
        $ConnBadge.BorderBrush = $ConnOffBd
    }

    if ($null -ne $state) {
        $wName = if ($state.world) { $state.world } else { "-" }
        $wpName = if ($state.weapon) { $state.weapon } else { "-" }
        $TelemetryLine1.Text = "地图: $wName  |  武器: $wpName"

        $pts  = if ($state.points -ge 0) { $state.points } else { "-" }
        $arty = if ($state.artillery -ge 0) { $state.artillery } else { "-" }
        $rem  = if ($state.remaining_enemies -ge 0) { $state.remaining_enemies } else { "-" }
        $TelemetryLine2.Text = "点数: $pts  |  炮击: $arty  |  剩余敌人: $rem"

        Set-ToggleButtonVisual -Button $BtnAmmo     -IsOn ([bool]$state.infinite_ammo)
        Set-ToggleButtonVisual -Button $BtnNoHeat   -IsOn ([bool]$state.no_overheat)
        Set-ToggleButtonVisual -Button $BtnGod      -IsOn ([bool]$state.god_mode)
        Set-ToggleButtonVisual -Button $BtnDamage   -IsOn ([bool]$state.damage_boost)
        Set-ToggleButtonVisual -Button $BtnNoRecoil -IsOn ([bool]$state.no_recoil)
        Set-ToggleButtonVisual -Button $BtnPowerUp  -IsOn ([bool]$state.powerup_lock)
        Set-ToggleButtonVisual -Button $BtnHorde    -IsOn ([bool]$state.horde_mode)
        Set-ToggleButtonVisual -Button $BtnHud      -IsOn ([bool]$state.hud_visible)

        Set-ScaleButtonVisual -Button $BtnSpeed    -Scale ([double]$state.time_scale)      -Fmt "{0:0.00}x"
        Set-ScaleButtonVisual -Button $BtnFireRate -Scale ([double]$state.fire_rate_scale) -Fmt "{0:0.0}x"

        if ($state.last_message) {
            $LastMsgText.Text = "反馈: $($state.last_message)"
        }
    }
})
$Timer.Start()

$Window.Add_Closed({
    $Timer.Stop()
})

$null = $Window.ShowDialog()
