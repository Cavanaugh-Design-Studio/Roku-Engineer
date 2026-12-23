# Windows PowerShell 5.1 compatible. No application dependencies are required.
Set-StrictMode -Version 2

function Get-LauncherRoot {
    param([string]$Root = (Join-Path $PSScriptRoot '../..'))
    $resolved = [IO.Path]::GetFullPath($Root)
    foreach ($required in @('package.json', 'package-lock.json', 'requirements.txt', 'roku_engineer.py')) {
        if (-not (Test-Path -LiteralPath (Join-Path $resolved $required))) { throw "Choose the Roku Engineer checkout; missing $required." }
    }
    return $resolved
}

function ConvertTo-LauncherArgument {
    param([AllowEmptyString()][string]$Value)
    # Windows CRT quoting; arguments go directly to an executable, never a shell.
    return '"' + [regex]::Replace([regex]::Replace($Value, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1') + '"'
}

function Protect-LauncherLog {
    param([string]$Text)
    $Text = [regex]::Replace($Text, '(?i)(sk-ant-|gh[pousr]_)[A-Za-z0-9_\-]+', '[redacted-key]')
    $Text = [regex]::Replace($Text, '(?i)(https?://)[^\s/@]+:[^\s/@]+@', '$1[redacted]@')
    return [regex]::Replace($Text, '(?i)((?:api[_-]?key|authorization|password|token)\s*[=:]\s*)[^\s,;]+', '$1[redacted]')
}

function Save-LauncherPreferenceFile {
    param([string]$Path, [hashtable]$Preferences)
    $temporary = $Path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    [IO.File]::WriteAllText($temporary, ($Preferences | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
    if (Test-Path -LiteralPath $Path) {
        # An explicit backup avoids PowerShell 5.1 converting a null string
        # argument to an invalid empty backup path in File.Replace.
        [IO.File]::Replace($temporary, $Path, ($Path + '.previous'))
    } else { [IO.File]::Move($temporary, $Path) }
}

function Write-LauncherLog {
    param([string]$Path, [string]$Text)
    if (-not $Path) { return }
    if ((Test-Path -LiteralPath $Path) -and (Get-Item -LiteralPath $Path).Length -gt 1048576) {
        Move-Item -LiteralPath $Path -Destination ($Path + '.previous') -Force
    }
    $stream = [IO.FileStream]::new($Path, [IO.FileMode]::Append, [IO.FileAccess]::Write, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
    try { $writer.WriteLine(('[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), (Protect-LauncherLog $Text))) } finally { $writer.Dispose() }
}

function Stop-LauncherChild {
    param([Diagnostics.Process]$Child)
    try { if (-not $Child -or $Child.HasExited) { return } } catch { return }
    if ($Child -and -not $Child.HasExited) {
        $kill = [Diagnostics.ProcessStartInfo]::new()
        $kill.FileName = Join-Path $env:SystemRoot 'System32/taskkill.exe'
        $kill.Arguments = '/PID ' + $Child.Id + ' /T /F'
        $kill.UseShellExecute = $false; $kill.CreateNoWindow = $true
        $killer = [Diagnostics.Process]::Start($kill)
        $null = $killer.WaitForExit(5000); $killer.Dispose()
        # taskkill can return while the target is completing termination.
        $null = $Child.WaitForExit(5000)
    }
}

function Invoke-LauncherProcess {
    param([string]$File, [string[]]$Arguments = @(), [string]$WorkingDirectory,
          [int]$TimeoutSeconds = 120, [string]$CancelFile, [string]$LogPath)
    if ($CancelFile -and (Test-Path -LiteralPath $CancelFile)) { throw 'Operation cancelled.' }
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $File
    $info.Arguments = (@($Arguments | ForEach-Object { ConvertTo-LauncherArgument $_ }) -join ' ')
    $info.WorkingDirectory = $WorkingDirectory
    $info.UseShellExecute = $false; $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true; $info.RedirectStandardError = $true
    $info.RedirectStandardInput = $true
    $info.EnvironmentVariables.Remove('ELECTRON_RUN_AS_NODE')
    $info.EnvironmentVariables.Remove('PYTHONINSPECT')
    $info.EnvironmentVariables['PYTHONUTF8'] = '1'
    $info.EnvironmentVariables['PYTHONIOENCODING'] = 'utf-8'
    $child = [Diagnostics.Process]::new(); $child.StartInfo = $info
    $stdout = [Text.StringBuilder]::new(); $stderr = [Text.StringBuilder]::new()
    try {
        $null = $child.Start()
        $child.StandardInput.Close()
        $outRead = $child.StandardOutput.ReadLineAsync(); $errRead = $child.StandardError.ReadLineAsync()
        $outDone = $false; $errDone = $false; $watch = [Diagnostics.Stopwatch]::StartNew()
        while (-not ($child.HasExited -and $outDone -and $errDone)) {
            if ($CancelFile -and (Test-Path -LiteralPath $CancelFile)) { Stop-LauncherChild $child; throw 'Operation cancelled. Completed steps remain installed; run setup again to continue.' }
            if ($watch.Elapsed.TotalSeconds -gt $TimeoutSeconds) { Stop-LauncherChild $child; throw "Operation timed out after $TimeoutSeconds seconds." }
            if (-not $outDone -and $outRead.IsCompleted) {
                $line = $outRead.GetAwaiter().GetResult()
                if ($null -eq $line) { $outDone = $true } else {
                    if ($stdout.Length -lt 524288) { $null = $stdout.AppendLine($line) }
                    Write-LauncherLog $LogPath $line; $outRead = $child.StandardOutput.ReadLineAsync()
                }
            }
            if (-not $errDone -and $errRead.IsCompleted) {
                $line = $errRead.GetAwaiter().GetResult()
                if ($null -eq $line) { $errDone = $true } else {
                    if ($stderr.Length -lt 524288) { $null = $stderr.AppendLine($line) }
                    Write-LauncherLog $LogPath $line; $errRead = $child.StandardError.ReadLineAsync()
                }
            }
            Start-Sleep -Milliseconds 25
        }
        $child.WaitForExit()
        return [pscustomobject]@{ ExitCode = $child.ExitCode; Stdout = $stdout.ToString(); Stderr = $stderr.ToString() }
    } finally { Stop-LauncherChild $child; $child.Dispose() }
}

function Find-LauncherExecutable {
    param([string]$Name, [string[]]$Candidates = @())
    $command = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command -and $command.Source -notlike '*\Microsoft\WindowsApps\python.exe') { return $command.Source }
    foreach ($candidate in $Candidates) { if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) { return $candidate } }
    return $null
}

function Get-LauncherToolchain {
    param([string]$Root)
    $node = Find-LauncherExecutable 'node.exe' @("$env:ProgramFiles/nodejs/node.exe", "$env:LOCALAPPDATA/Programs/nodejs/node.exe")
    $pythonCandidates = @("$env:LOCALAPPDATA/Programs/Python/Python313/python.exe", "$env:SystemDrive/Python313/python.exe")
    foreach ($hive in @([Microsoft.Win32.Registry]::CurrentUser, [Microsoft.Win32.Registry]::LocalMachine)) {
        $key = $hive.OpenSubKey('Software\Python\PythonCore')
        if ($key) {
            foreach ($version in $key.GetSubKeyNames()) {
                $install = $key.OpenSubKey($version + '\InstallPath')
                if ($install) { $directory = $install.GetValue(''); if ($directory) { $pythonCandidates += Join-Path $directory 'python.exe' }; $install.Dispose() }
            }
            $key.Dispose()
        }
    }
    $python = Find-LauncherExecutable 'python.exe' $pythonCandidates
    $npm = $null
    if ($node) {
        $npmCandidates = @((Join-Path (Split-Path $node) 'node_modules/npm/bin/npm-cli.js'))
        $npmCommand = Get-Command npm.cmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($npmCommand) { $npmCandidates += Join-Path (Split-Path $npmCommand.Source) 'node_modules/npm/bin/npm-cli.js' }
        $npm = $npmCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    }
    return [pscustomobject]@{ Node = $node; Npm = $npm; Python = $python; Venv = Join-Path $Root '.venv/Scripts/python.exe' }
}

function Test-LauncherPython {
    param([string]$Python, [string]$Root, [string]$LogPath, [string]$CancelFile)
    if (-not $Python -or -not (Test-Path -LiteralPath $Python)) { return $false }
    try {
        $code = 'import importlib.util,sys; names=["anthropic","dotenv","inquirer","sqlalchemy","tavily","PIL","rich","prompt_toolkit","speech_recognition","pyaudio","websockets","pydub"]; sys.exit(0 if sys.version_info >= (3,10) and all(importlib.util.find_spec(n) for n in names) else 1)'
        return (Invoke-LauncherProcess $Python @('-c', $code) $Root -TimeoutSeconds 15 -LogPath $LogPath -CancelFile $CancelFile).ExitCode -eq 0
    } catch { Write-LauncherLog $LogPath $_.Exception.Message; return $false }
}

function Get-LauncherStatus {
    param([string]$Root, [string]$LogPath, [string]$CancelFile)
    $Root = Get-LauncherRoot $Root; $tools = Get-LauncherToolchain $Root
    $nodeVersion = ''; $pythonVersion = ''; $nodeReady = $false; $pythonReady = $false
    if ($tools.Node) {
        try {
            Write-LauncherLog $LogPath 'Checking Node.js version.'
            $nodeVersion = (Invoke-LauncherProcess $tools.Node @('--version') $Root -TimeoutSeconds 8 -LogPath $LogPath -CancelFile $CancelFile).Stdout.Trim()
            $v = [version]($nodeVersion.TrimStart('v'))
            $nodeReady = $v.Major -gt 24 -or ($v.Major -eq 24 -and $v.Minor -ge 17)
        } catch { Write-LauncherLog $LogPath $_.Exception.Message }
    }
    if ($tools.Python) {
        try {
            Write-LauncherLog $LogPath ('Checking Python: ' + $tools.Python)
            $pythonVersion = (Invoke-LauncherProcess $tools.Python @('-c', 'import platform; print(platform.python_version())') $Root -TimeoutSeconds 8 -LogPath $LogPath -CancelFile $CancelFile).Stdout.Trim()
            $pythonReady = [version]$pythonVersion -ge [version]'3.10'
        } catch { Write-LauncherLog $LogPath $_.Exception.Message }
    }
    Write-LauncherLog $LogPath 'Checking Python engine dependencies.'
    $managedPython = Test-LauncherPython $tools.Venv $Root $LogPath $CancelFile
    $enginePython = $tools.Python
    if ($managedPython) { $enginePython = $tools.Venv }
    $pythonDeps = $managedPython -or (Test-LauncherPython $tools.Python $Root $LogPath $CancelFile)
    $nodeDeps = Test-Path -LiteralPath (Join-Path $Root 'node_modules/.package-lock.json')
    $electron = Join-Path $Root 'node_modules/electron/dist/electron.exe'
    $studio = $nodeReady -and $nodeDeps -and (Test-Path -LiteralPath $electron) -and (Test-Path -LiteralPath (Join-Path $Root 'apps/roku-engineer-studio/main.bundled.cjs'))
    $deviceCli = $nodeReady -and $nodeDeps -and (Test-Path -LiteralPath (Join-Path $Root 'packages/roku-engineer-studio-api/dist/cli.js'))
    $mcp = $nodeReady -and $nodeDeps -and (Test-Path -LiteralPath (Join-Path $Root 'packages/roku-engineer-studio-mcp/dist/index.cjs'))
    return [pscustomobject]@{
        NodeVersion = $nodeVersion; PythonVersion = $pythonVersion; NodeReady = $nodeReady; PythonReady = $pythonReady
        NpmReady = [bool]$tools.Npm; NodeDeps = $nodeDeps; ManagedPython = $managedPython; PythonDeps = $pythonDeps
        Studio = $studio; Yuki = $pythonDeps; DeviceCli = $deviceCli; Mcp = $mcp; EnginePython = $enginePython
        Winget = [bool](Find-LauncherExecutable 'winget.exe'); Tools = $tools; Root = $Root
    }
}

function Get-LauncherSetupPlan {
    param([ValidateSet('all','studio','yuki','device-cli','mcp')][string]$Profile)
    $steps = @()
    if ($Profile -in @('all','studio','device-cli','mcp')) { $steps += 'npm' }
    if ($Profile -in @('all','studio','yuki')) { $steps += 'python' }
    if ($Profile -in @('all','studio')) { $steps += 'studio' }
    return $steps
}

function Invoke-LauncherSetupSteps {
    param([string]$Root, [ValidateSet('all','studio','yuki','device-cli','mcp')][string]$Profile,
          [string]$LogPath, [string]$CancelFile, [switch]$Repair)
    $Root = Get-LauncherRoot $Root; $tools = Get-LauncherToolchain $Root; $plan = @(Get-LauncherSetupPlan $Profile)
    function Step([string]$File, [string[]]$Arguments, [int]$Seconds) {
        $result = Invoke-LauncherProcess $File $Arguments $Root -TimeoutSeconds $Seconds -CancelFile $CancelFile -LogPath $LogPath
        if ($result.ExitCode -ne 0) { throw "Setup step exited with code $($result.ExitCode). See the installation log, resolve the issue, and retry." }
    }
    Write-LauncherLog $LogPath "Setup profile: $Profile. Checkout: $Root"
    if ('npm' -in $plan) {
        $status = Get-LauncherStatus $Root
        if (-not $status.NodeReady -or -not $tools.Npm) { throw 'Install Node.js 24.17+ with npm, then refresh checks.' }
        if ($Repair) {
            $descriptor = Join-Path $env:APPDATA 'Roku Engineer Studio/mcp-bridge.json'
            if (Test-Path -LiteralPath $descriptor) {
                try { $bridge = Get-Content -LiteralPath $descriptor -Raw | ConvertFrom-Json; if (Get-Process -Id $bridge.pid -ErrorAction SilentlyContinue) { throw 'Studio is running. Close Studio before repairing shared dependencies.' } } catch { if ($_.Exception.Message -like 'Studio is running*') { throw } }
            }
        }
        if ($Repair -or -not $status.NodeDeps) {
            Write-LauncherLog $LogPath 'Installing locked workspace dependencies (npm ci). This runs dependency build scripts.'
            Step $tools.Node @($tools.Npm, 'ci', '--no-fund', '--no-audit') 900
        } else { Write-LauncherLog $LogPath 'Workspace dependencies found; retaining the installed packages.' }
        Write-LauncherLog $LogPath 'Building device CLI and MCP libraries.'
        Step $tools.Node @($tools.Npm, 'run', 'build:libs') 180
    }
    if ('python' -in $plan) {
        if (-not $tools.Python) { throw 'Install Python 3.10+ first, then refresh checks.' }
        if (-not (Test-Path -LiteralPath $tools.Venv)) {
            Write-LauncherLog $LogPath 'Creating an isolated .venv in this checkout.'
            Step $tools.Python @('-m', 'venv', (Join-Path $Root '.venv')) 120
        }
        Write-LauncherLog $LogPath 'Installing requirements into the checkout .venv (no global pip changes).'
        Step $tools.Venv @('-m', 'pip', 'install', '-r', (Join-Path $Root 'requirements.txt')) 900
    }
    if ('studio' -in $plan) {
        Write-LauncherLog $LogPath 'Building Roku Engineer Studio.'
        Step $tools.Node @($tools.Npm, 'run', 'studio:build') 180
    }
    Write-LauncherLog $LogPath 'Selected setup completed. Refreshing readiness checks.'
    return Get-LauncherStatus $Root
}

function Invoke-LauncherSetup {
    param([string]$Root, [ValidateSet('all','studio','yuki','device-cli','mcp')][string]$Profile,
          [string]$LogPath, [string]$CancelFile, [switch]$Repair)
    $Root = Get-LauncherRoot $Root
    $hasher = [Security.Cryptography.SHA256]::Create()
    try { $key = [BitConverter]::ToString($hasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($Root.ToLowerInvariant()))).Replace('-','') } finally { $hasher.Dispose() }
    $mutex = [Threading.Mutex]::new($false, ('Local\RokuEngineerSetup_' + $key))
    $held = $false
    try {
        try { $held = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held = $true }
        if (-not $held) { throw 'Another launcher is setting up this checkout. Wait for it to finish before retrying.' }
        return Invoke-LauncherSetupSteps -Root $Root -Profile $Profile -LogPath $LogPath -CancelFile $CancelFile -Repair:$Repair
    } finally { if ($held) { $mutex.ReleaseMutex() }; $mutex.Dispose() }
}

function Install-LauncherRuntime {
    param([ValidateSet('node','python')][string]$Runtime, [string]$Root, [string]$LogPath, [string]$CancelFile)
    $winget = Find-LauncherExecutable 'winget.exe'
    if (-not $winget) { throw 'WinGet is unavailable. Use the official download buttons, install the runtime, and refresh checks.' }
    $package = 'OpenJS.NodeJS.LTS'; if ($Runtime -eq 'python') { $package = 'Python.Python.3.13' }
    Write-LauncherLog $LogPath "Installing $package through WinGet. Windows may request installer permission."
    $result = Invoke-LauncherProcess $winget @('install','--id',$package,'--exact','--source','winget','--accept-package-agreements','--accept-source-agreements','--disable-interactivity') $Root -TimeoutSeconds 900 -LogPath $LogPath -CancelFile $CancelFile
    if ($result.ExitCode -ne 0) { throw 'WinGet did not complete successfully. Review the log or use the official runtime download.' }
    return 'Runtime installation completed. Refresh checks; a launcher restart may be needed for PATH changes.'
}

function Get-LauncherMcpConfig {
    param([string]$Root)
    $Root = Get-LauncherRoot $Root; $tools = Get-LauncherToolchain $Root
    $command = 'node'; if ($tools.Node) { $command = $tools.Node.Replace('\','/') }
    return (@{ mcpServers = @{ 'roku-engineer-studio' = @{ command = $command; args = @((Join-Path $Root 'packages/roku-engineer-studio-mcp/dist/index.cjs').Replace('\','/')) } } } | ConvertTo-Json -Depth 6)
}

function Start-LauncherTool {
    param([string]$Root, [ValidateSet('studio','yuki','device-cli','mcp')][string]$Tool, $Status)
    $status = $Status; if (-not $status) { $status = Get-LauncherStatus $Root }; $Root = $status.Root
    $desktop = $Tool -in @('studio','mcp')
    if ($desktop) {
        if (-not $status.Studio) { throw 'Set up Studio first. MCP host setup uses Studio and its live bridge.' }
        $info = [Diagnostics.ProcessStartInfo]::new()
        $info.FileName = Join-Path $Root 'node_modules/electron/dist/electron.exe'
        $argsList = @((Join-Path $Root 'apps/roku-engineer-studio'))
        if ($Tool -eq 'mcp') { $argsList += '--open-mcp-settings' }
        $info.Arguments = (@($argsList | ForEach-Object { ConvertTo-LauncherArgument $_ }) -join ' ')
        $info.WorkingDirectory = $Root; $info.UseShellExecute = $false
        $info.EnvironmentVariables.Remove('ELECTRON_RUN_AS_NODE')
        # Match the checked Python environment without overriding an explicit
        # Studio/environment selection. Existing Studio instances keep theirs.
        if ($status.PythonDeps -and -not $info.EnvironmentVariables['ROKU_ENGINEER_PYTHON']) {
            $info.EnvironmentVariables['ROKU_ENGINEER_PYTHON'] = $status.EnginePython
        }
        $null = [Diagnostics.Process]::Start($info)
        return
    }
    $quote = { param($Value) "'" + $Value.Replace("'", "''") + "'" }
    $script = 'Set-Location -LiteralPath ' + (& $quote $Root) + '; '
    if ($Tool -eq 'yuki') {
        if (-not $status.Yuki) { throw 'Set up Yuki CLI first; Python dependencies are missing.' }
        $script += '$env:PYTHONUTF8="1"; & ' + (& $quote $status.EnginePython) + ' ' + (& $quote (Join-Path $Root 'roku_engineer.py'))
    } else {
        if (-not $status.DeviceCli) { throw 'Set up the device CLI first.' }
        $cli = Join-Path $Root 'packages/roku-engineer-studio-api/dist/cli.js'
        $script += 'function global:roku-engineer { & ' + (& $quote $status.Tools.Node) + ' ' + (& $quote $cli) + ' @args }; Write-Host "Roku Engineer | Device CLI" -ForegroundColor Magenta; Write-Host "Run roku-engineer --help, discover, or script validate <file>."; roku-engineer --help'
    }
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
    Start-Process -FilePath (Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe') -ArgumentList @('-NoLogo','-NoProfile','-NoExit','-EncodedCommand',$encoded) -WorkingDirectory $Root -WindowStyle Normal | Out-Null
}
