param([string]$Root = (Join-Path $PSScriptRoot '../..'), [string]$StateDirectory)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
. (Join-Path $PSScriptRoot 'Launcher.Core.ps1')
try { $Root = Get-LauncherRoot $Root } catch { [Windows.MessageBox]::Show($_.Exception.Message, 'Roku Engineer setup') | Out-Null; exit 1 }
if (-not $StateDirectory) { $StateDirectory = Join-Path $env:LOCALAPPDATA 'RokuEngineerLauncher' }
$null = [IO.Directory]::CreateDirectory($StateDirectory)
$settingsFile = Join-Path $StateDirectory 'preferences.json'
$preferences = @{ theme = 'dark'; profile = 'all' }
try { $saved = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json; if ($saved.theme -in @('dark','light','system')) { $preferences.theme = $saved.theme }; if ($saved.profile -in @('all','studio','yuki','device-cli','mcp')) { $preferences.profile = $saved.profile } } catch {}
[xml]$markup = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Launcher.xaml'))
$window = [Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($markup))
$controls = @{}
foreach ($element in $markup.SelectNodes('//*[@Name]')) { $controls[$element.Name] = $window.FindName($element.Name) }
$chrome = [Windows.Shell.WindowChrome]::new(); $chrome.CaptionHeight = 0; $chrome.ResizeBorderThickness = [Windows.Thickness]::new(6); $chrome.GlassFrameThickness = [Windows.Thickness]::new(0)
[Windows.Shell.WindowChrome]::SetWindowChrome($window, $chrome)
$icon = Join-Path $Root 'apps/roku-engineer-studio/assets/icon.ico'
if (Test-Path -LiteralPath $icon) { $window.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([uri]$icon) }
foreach ($name in @('TitleLogo','BrandLogo','HeroLogo')) { $controls[$name].Source = [Windows.Media.Imaging.BitmapImage]::new([uri](Join-Path $Root 'apps/roku-engineer-studio/assets/engineer-mark.png')) }
$controls.CheckoutLabel.ToolTip = $Root
$controls.AppVersion.Text = 'ROKU ENGINEER / ' + ((Get-Content -LiteralPath (Join-Path $Root 'package.json') -Raw | ConvertFrom-Json).version)
$script:Status = $null; $script:ActiveJob = $null; $script:Action = ''; $script:CancelFile = ''; $script:LogPath = ''; $script:CloseAfterStop = $false; $script:Page = 'Home'
$script:Initializing = $true

function Save-LauncherPreferences {
    try { Save-LauncherPreferenceFile $settingsFile $preferences }
    catch { Set-LauncherMessage ('Appearance/profile changed for this session; preferences could not be saved. ' + $_.Exception.Message) }
}

function Set-LauncherTheme([string]$Theme) {
    $effective = $Theme
    if ($Theme -eq 'system') { $light = [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize','AppsUseLightTheme',1); $effective = 'dark'; if ($light -eq 1) { $effective = 'light' } }
    $palette = @{ Canvas='#14161E'; Surface='#1D202B'; Sidebar='#10121A'; Border='#333645'; Text='#F1EFF8'; Muted='#A7AEC3'; Accent='#C4B0F5'; AccentInk='#211A35'; Gold='#DFBD86'; Hover='#2B2E3D' }
    if ($effective -eq 'light') { $palette = @{ Canvas='#F5F4F8'; Surface='#FFFFFF'; Sidebar='#ECEBF2'; Border='#D9D6E3'; Text='#222231'; Muted='#60637A'; Accent='#7151AD'; AccentInk='#FFFFFF'; Gold='#856126'; Hover='#E5E1ED' } }
    foreach ($key in $palette.Keys) { $window.Resources[$key] = [Windows.Media.SolidColorBrush]::new([Windows.Media.ColorConverter]::ConvertFromString($palette[$key])) }
    $preferences.theme = $Theme
    if (-not $script:Initializing) { Save-LauncherPreferences }
    Show-LauncherPage $script:Page
}

function Show-LauncherPage([string]$Page) {
    $script:Page = $Page
    foreach ($name in @('Home','Setup','Mcp','Logs')) {
        $controls[$name + 'Page'].Visibility = 'Collapsed'
        $controls['Nav' + $name].Background = [Windows.Media.Brushes]::Transparent
        $controls['Nav' + $name].Foreground = $window.Resources['Muted']
    }
    $controls[$Page + 'Page'].Visibility = 'Visible'
    $controls['Nav' + $Page].Background = $window.Resources['Surface']; $controls['Nav' + $Page].Foreground = $window.Resources['Accent']
    $title = @{ Home='Launch center'; Setup='Environment setup'; Mcp='MCP connections'; Logs='Activity log' }
    $controls.PageBreadcrumb.Text = 'Workspace  /  ' + $title[$Page]
}

function Set-LauncherMessage([string]$Message) { $controls.OperationStatus.Text = Protect-LauncherLog $Message }

function Update-LauncherPlan {
    $profile = [string]$controls.ProfileChoice.SelectedItem.Tag
    $plan = @(Get-LauncherSetupPlan $profile)
    $details = @()
    if ('npm' -in $plan) { $details += 'Install missing workspace npm packages and build the device CLI / MCP server.' }
    if ('python' -in $plan) { $details += 'Create or reuse this checkout''s .venv and install Python / voice requirements there.' }
    if ('studio' -in $plan) { $details += 'Build the desktop application.' }
    if ($profile -eq 'mcp') { $details += 'Then connect your host. Studio is required for its live device bridge.' }
    $controls.PlanDetails.Text = $details -join [Environment]::NewLine
    $preferences.profile = $profile
    if (-not $script:Initializing) { Save-LauncherPreferences }
    Update-LauncherControls
}

function Update-LauncherControls {
    $idle = $null -eq $script:ActiveJob
    foreach ($name in @('RefreshChecks','ProfileChoice','RepairPackages','SetupStudio','SetupYuki','SetupCli','SetupMcp','BuildMcp')) { $controls[$name].IsEnabled = $idle }
    $controls.CancelOperation.Visibility = 'Collapsed'; if (-not $idle) { $controls.CancelOperation.Visibility = 'Visible' }
    $controls.RunSetup.IsEnabled = $false
    foreach ($name in @('LaunchStudio','LaunchYuki','LaunchCli','OpenMcpSettings','TestMcp','InstallNode','InstallPython')) { $controls[$name].IsEnabled = $false }
    if (-not $script:Status) { return }
    $s = $script:Status
    $controls.LaunchStudio.IsEnabled = $idle -and $s.Studio
    $controls.LaunchYuki.IsEnabled = $idle -and $s.Yuki
    $controls.LaunchCli.IsEnabled = $idle -and $s.DeviceCli
    $controls.OpenMcpSettings.IsEnabled = $idle -and $s.Studio
    $controls.TestMcp.IsEnabled = $idle -and $s.Mcp
    $controls.InstallNode.IsEnabled = $idle -and $s.Winget -and -not $s.NodeReady
    $controls.InstallPython.IsEnabled = $idle -and $s.Winget -and -not $s.PythonReady
    $controls.InstallNode.ToolTip = 'Requires WinGet. If unavailable, use the official download.'
    $controls.InstallPython.ToolTip = $controls.InstallNode.ToolTip
    $plan = @(Get-LauncherSetupPlan ([string]$controls.ProfileChoice.SelectedItem.Tag))
    $canSetup = $true
    if ('npm' -in $plan -and (-not $s.NodeReady -or -not $s.NpmReady)) { $canSetup = $false }
    if ('python' -in $plan -and -not $s.PythonReady) { $canSetup = $false }
    $controls.RunSetup.IsEnabled = $idle -and $canSetup
}

function Show-LauncherStatus($Status) {
    $script:Status = $Status; $s = $Status
    $controls.StudioState.Text = 'Setup required'; if ($s.Studio) { $controls.StudioState.Text = 'Ready to launch / local desktop build' }
    $controls.YukiState.Text = 'Setup required'; if ($s.Yuki) { $controls.YukiState.Text = 'Ready / Python dependencies found' }
    $controls.CliState.Text = 'Setup required'; if ($s.DeviceCli) { $controls.CliState.Text = 'Ready / device commands available' }
    $controls.McpState.Text = 'Build server to connect'; if ($s.Mcp) { $controls.McpState.Text = 'Server built / connect your AI host' }
    $ready = @($s.Studio,$s.Yuki,$s.DeviceCli,$s.Mcp) | Where-Object { $_ }
    $controls.ReadySummary.Text = "$(@($ready).Count) of 4 tools ready. Refresh checks after changing your environment."
    $controls.NodeState.Text = 'Node.js 24.17+ with npm required'
    if ($s.NodeReady) { $controls.NodeState.Text = $s.NodeVersion + ' / npm ' + $(if ($s.NpmReady) { 'available' } else { 'missing' }) }
    $controls.PythonState.Text = 'Python 3.10+ required'
    if ($s.PythonReady) { $controls.PythonState.Text = $s.PythonVersion + $(if ($s.ManagedPython) { ' / managed .venv ready' } else { ' / system interpreter available' }) }
    $rows = @(
        @{ Name='Node.js and npm'; Detail=$controls.NodeState.Text; Ready=($s.NodeReady -and $s.NpmReady) },
        @{ Name='Python runtime'; Detail=$controls.PythonState.Text; Ready=$s.PythonReady },
        @{ Name='Workspace dependencies'; Detail='Locked npm packages for Studio, device CLI, and MCP'; Ready=$s.NodeDeps },
        @{ Name='Managed Python environment'; Detail='Checkout .venv with engine and speech dependencies'; Ready=$s.ManagedPython },
        @{ Name='Studio'; Detail='Electron runtime and desktop bundle'; Ready=$s.Studio },
        @{ Name='Yuki CLI'; Detail='Uses .venv when ready, otherwise a usable system Python'; Ready=$s.Yuki },
        @{ Name='Device CLI'; Detail='Compiled device automation commands'; Ready=$s.DeviceCli },
        @{ Name='MCP server'; Detail='Static stdio server; live tools additionally need Studio'; Ready=$s.Mcp }
    )
    $controls.ReadinessRows.ItemsSource = @($rows | ForEach-Object { [pscustomobject]@{ Name=$_.Name; Detail=$_.Detail; State=$(if ($_.Ready) {'Ready'} else {'Setup needed'}) } })
    $controls.McpConfig.Text = Get-LauncherMcpConfig $Root
    Update-LauncherControls
}

function Start-LauncherOperation([string]$Action, [string]$Profile = 'all') {
    if ($script:ActiveJob) { return }
    $script:Action = $Action
    $operation = Join-Path $StateDirectory ('operations/' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N'))
    $null = [IO.Directory]::CreateDirectory($operation)
    $script:LogPath = Join-Path $operation 'activity.log'; $script:CancelFile = Join-Path $operation 'cancel'
    $repair = [bool]$controls.RepairPackages.IsChecked
    $script:ActiveJob = Start-Job -ArgumentList (Join-Path $PSScriptRoot 'Launcher.Core.ps1'),$Root,$Action,$Profile,$script:LogPath,$script:CancelFile,$repair -ScriptBlock {
        param($Core,$Checkout,$Action,$Profile,$LogPath,$CancelFile,$Repair)
        $ErrorActionPreference = 'Stop'; . $Core
        try {
            Write-LauncherLog $LogPath "Starting $Action."
            $message = 'Environment checks completed.'; $status = $null
            switch ($Action) {
                'Probe' { $status = Get-LauncherStatus $Checkout $LogPath $CancelFile }
                'Setup' { $status = Invoke-LauncherSetup $Checkout $Profile $LogPath $CancelFile -Repair:$Repair; $message = 'Selected tools are set up. Choose a launch button to begin.' }
                'InstallNode' { $message = Install-LauncherRuntime 'node' $Checkout $LogPath $CancelFile; $status = Get-LauncherStatus $Checkout }
                'InstallPython' { $message = Install-LauncherRuntime 'python' $Checkout $LogPath $CancelFile; $status = Get-LauncherStatus $Checkout }
                'TestMcp' {
                    $tools = Get-LauncherToolchain $Checkout
                    $result = Invoke-LauncherProcess $tools.Node @((Join-Path $Checkout 'scripts/launcher/probe-mcp.mjs'),$Checkout) $Checkout -TimeoutSeconds 45 -CancelFile $CancelFile -LogPath $LogPath
                    if ($result.ExitCode -ne 0) { throw 'MCP server test failed. Review the activity log and rebuild the server.' }
                    $catalog = $result.Stdout | ConvertFrom-Json
                    $message = "$($catalog.tools) tools / $($catalog.resources) resources / $($catalog.prompts) prompts. No device commands sent."
                }
                default { throw 'Unsupported launcher action.' }
            }
            Write-LauncherLog $LogPath $message
            [pscustomobject]@{ Success=$true; Message=$message; Status=$status }
        } catch {
            $message = Protect-LauncherLog $_.Exception.Message
            Write-LauncherLog $LogPath ('Stopped: ' + $message)
            [pscustomobject]@{ Success=$false; Message=$message; Status=$null }
        }
    }
    Set-LauncherMessage $(if ($Action -eq 'Probe') { 'Checking runtimes and installed tools...' } else { 'Working - follow progress in Activity log.' })
    if ($Action -ne 'Probe') { Show-LauncherPage 'Logs' }
    Update-LauncherControls
}

function Select-LauncherProfile([string]$Profile) {
    foreach ($item in $controls.ProfileChoice.Items) { if ($item.Tag -eq $Profile) { $controls.ProfileChoice.SelectedItem = $item; break } }
    Show-LauncherPage 'Setup'
}

function Open-LauncherTool([string]$Tool) {
    try { Start-LauncherTool $Root $Tool -Status $script:Status; Set-LauncherMessage 'Opening your tool. Existing Studio windows are reused.' }
    catch { Set-LauncherMessage $_.Exception.Message; Show-LauncherPage 'Setup' }
}

$controls.NavHome.Add_Click({ Show-LauncherPage 'Home' }); $controls.NavSetup.Add_Click({ Show-LauncherPage 'Setup' }); $controls.NavMcp.Add_Click({ Show-LauncherPage 'Mcp' }); $controls.NavLogs.Add_Click({ Show-LauncherPage 'Logs' })
$controls.GuidedSetup.Add_Click({ Select-LauncherProfile 'all' })
$controls.SetupStudio.Add_Click({ Select-LauncherProfile 'studio' }); $controls.SetupYuki.Add_Click({ Select-LauncherProfile 'yuki' }); $controls.SetupCli.Add_Click({ Select-LauncherProfile 'device-cli' }); $controls.SetupMcp.Add_Click({ Select-LauncherProfile 'mcp' })
$controls.LaunchStudio.Add_Click({ Open-LauncherTool 'studio' }); $controls.LaunchYuki.Add_Click({ Open-LauncherTool 'yuki' }); $controls.LaunchCli.Add_Click({ Open-LauncherTool 'device-cli' }); $controls.LaunchMcp.Add_Click({ Show-LauncherPage 'Mcp' })
$controls.OpenMcpSettings.Add_Click({ Open-LauncherTool 'mcp' })
$controls.RunSetup.Add_Click({ Start-LauncherOperation 'Setup' ([string]$controls.ProfileChoice.SelectedItem.Tag) })
$controls.BuildMcp.Add_Click({ Select-LauncherProfile 'mcp' })
$controls.TestMcp.Add_Click({ Start-LauncherOperation 'TestMcp' })
$controls.RefreshChecks.Add_Click({ Start-LauncherOperation 'Probe' })
$controls.InstallNode.Add_Click({ Start-LauncherOperation 'InstallNode' }); $controls.InstallPython.Add_Click({ Start-LauncherOperation 'InstallPython' })
$controls.DownloadNode.Add_Click({ Start-Process 'https://nodejs.org/en/download' }); $controls.DownloadPython.Add_Click({ Start-Process 'https://www.python.org/downloads/windows/' })
$controls.CancelOperation.Add_Click({ if ($script:CancelFile) { [IO.File]::WriteAllText($script:CancelFile, 'cancel'); Set-LauncherMessage 'Cancelling the current operation. Completed setup steps will be retained.' } })
$controls.CopyMcp.Add_Click({ [Windows.Clipboard]::SetText($controls.McpConfig.Text); Set-LauncherMessage 'MCP configuration copied. Merge it with your host settings, then reconnect.' })
$controls.SaveMcp.Add_Click({ $save = [Microsoft.Win32.SaveFileDialog]::new(); $save.Filter='JSON configuration (*.json)|*.json'; $save.FileName='roku-engineer-mcp.json'; if ($save.ShowDialog($window)) { [IO.File]::WriteAllText($save.FileName,$controls.McpConfig.Text,[Text.UTF8Encoding]::new($false)); Set-LauncherMessage 'Configuration exported. Existing host settings were not modified.' } })
$controls.OpenLogs.Add_Click({ Start-Process explorer.exe -ArgumentList (ConvertTo-LauncherArgument $StateDirectory) })
$controls.CopyLog.Add_Click({ [Windows.Clipboard]::SetText($controls.ActivityLog.Text); Set-LauncherMessage 'Recent activity copied.' })
$controls.OpenGuide.Add_Click({ Start-Process -FilePath (Join-Path $env:SystemRoot 'System32/notepad.exe') -ArgumentList (ConvertTo-LauncherArgument (Join-Path $Root 'userguide.md')) -WindowStyle Normal })
$controls.CreateShortcut.Add_Click({
    try {
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Roku Engineer.lnk'))
        $shortcut.TargetPath = Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
        $shortcut.Arguments = '-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File ' + (ConvertTo-LauncherArgument (Join-Path $PSScriptRoot 'Start-Launcher.ps1'))
        $shortcut.WorkingDirectory = $Root; $shortcut.IconLocation = $icon; $shortcut.Description = 'Roku Engineer Launch Center'; $shortcut.Save()
        Set-LauncherMessage 'Desktop shortcut created. Keep this checkout at its current location.'
    } catch { Set-LauncherMessage $_.Exception.Message }
})
$controls.ThemeChoice.Add_SelectionChanged({ if ($controls.ThemeChoice.SelectedItem) { Set-LauncherTheme ([string]$controls.ThemeChoice.SelectedItem.Tag) } })
$controls.ProfileChoice.Add_SelectionChanged({ if ($controls.ProfileChoice.SelectedItem) { Update-LauncherPlan } })
$controls.MinimizeWindow.Add_Click({ $window.WindowState='Minimized' })
$controls.MaximizeWindow.Add_Click({ if ($window.WindowState -eq 'Maximized') { $window.WindowState='Normal' } else { $window.WindowState='Maximized' } })
$controls.CloseWindow.Add_Click({ $window.Close() })
$controls.TitleDrag.Add_MouseLeftButtonDown({ if ($_.ClickCount -eq 2) { if ($window.WindowState -eq 'Maximized') { $window.WindowState='Normal' } else { $window.WindowState='Maximized' } } else { $window.DragMove() } })
$window.Add_Closing({
    if ($script:ActiveJob) {
        if ($script:Action -ne 'Probe' -and -not $script:CloseAfterStop) {
            $answer = [Windows.MessageBox]::Show($window,'An operation is running. Cancel it and close? Completed steps remain installed.','Roku Engineer','YesNo','Question','No')
            if ($answer -ne 'Yes') { $_.Cancel=$true; return }
        }
        [IO.File]::WriteAllText($script:CancelFile,'cancel'); $script:CloseAfterStop=$true; $_.Cancel=$true
        Set-LauncherMessage 'Waiting for the current operation to stop safely...'
    }
})
$timer = [Windows.Threading.DispatcherTimer]::new(); $timer.Interval=[TimeSpan]::FromMilliseconds(300)
$timer.Add_Tick({
    try {
        if ($script:LogPath -and (Test-Path -LiteralPath $script:LogPath)) {
            $stream = [IO.FileStream]::new($script:LogPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
            $reader = [IO.StreamReader]::new($stream)
            try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
            if ($text.Length -gt 60000) { $text = '[Earlier output is retained in the log folder.]' + [Environment]::NewLine + $text.Substring($text.Length-60000) }
            if ($controls.ActivityLog.Text -ne $text) { $controls.ActivityLog.Text=$text; $controls.ActivityLog.ScrollToEnd() }
        }
        if ($script:ActiveJob -and $script:ActiveJob.State -notin @('Running','NotStarted')) {
            $result = Receive-Job -Job $script:ActiveJob -ErrorAction SilentlyContinue | Select-Object -Last 1
            Remove-Job -Job $script:ActiveJob -Force; $script:ActiveJob=$null
            if ($result -and $result.PSObject.Properties['Message']) {
                Set-LauncherMessage $result.Message
                if ($result.Status) { Show-LauncherStatus $result.Status }
                if ($script:Action -eq 'TestMcp') { $controls.McpTestResult.Text=$result.Message; Show-LauncherPage 'Mcp' }
            } else { Set-LauncherMessage 'Operation stopped unexpectedly. Review the activity log.' }
            Update-LauncherControls
            if ($script:CloseAfterStop) { $window.Close() }
        }
    } catch { Set-LauncherMessage $_.Exception.Message }
})
foreach ($item in $controls.ThemeChoice.Items) { if ($item.Tag -eq $preferences.theme) { $controls.ThemeChoice.SelectedItem=$item; break } }
foreach ($item in $controls.ProfileChoice.Items) { if ($item.Tag -eq $preferences.profile) { $controls.ProfileChoice.SelectedItem=$item; break } }
Set-LauncherTheme $preferences.theme; Update-LauncherPlan; $script:Initializing=$false
$window.Add_ContentRendered({ Start-LauncherOperation 'Probe' })
$timer.Start()
try { $null = $window.ShowDialog() } finally { $timer.Stop(); if ($script:ActiveJob) { Stop-Job $script:ActiveJob; Remove-Job $script:ActiveJob -Force } }
