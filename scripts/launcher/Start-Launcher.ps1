param([string]$Root = (Join-Path $PSScriptRoot '../..'), [string]$StateDirectory, [switch]$BuildOnly)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Launcher.Core.ps1')
try {
    $Root = Get-LauncherRoot $Root
    $source = Join-Path $PSScriptRoot 'Launcher.Host.cs'
    $icon = Join-Path $Root 'apps/roku-engineer-studio/assets/icon.ico'
    $hash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.Substring(0,8) + (Get-FileHash -LiteralPath $icon -Algorithm SHA256).Hash.Substring(0,8)
    $binaryDirectory = Join-Path $env:LOCALAPPDATA ('RokuEngineerLauncher/bin/' + $hash)
    $null = [IO.Directory]::CreateDirectory($binaryDirectory)
    $binary = Join-Path $binaryDirectory 'RokuEngineerLauncher.exe'
    $buildLock = [Threading.Mutex]::new($false, ('Local\RokuEngineerLauncherBuild_' + $hash))
    $held = $false
    try {
      try { $held = $buildLock.WaitOne(120000) } catch [Threading.AbandonedMutexException] { $held = $true }
      if (-not $held) { throw 'Another launcher build is still running. Retry shortly.' }
      if (-not (Test-Path -LiteralPath $binary)) {
        $assembly = [System.Management.Automation.PowerShell].Assembly.Location
        $parameters = [CodeDom.Compiler.CompilerParameters]::new()
        $temporaryBinary = Join-Path $binaryDirectory ([guid]::NewGuid().ToString('N') + '.exe')
        $parameters.GenerateExecutable = $true; $parameters.GenerateInMemory = $false; $parameters.OutputAssembly = $temporaryBinary
        $parameters.CompilerOptions = '/target:winexe /win32icon:' + (ConvertTo-LauncherArgument $icon)
        foreach ($reference in @('System.dll','System.Core.dll','System.Windows.Forms.dll',$assembly)) { $null = $parameters.ReferencedAssemblies.Add($reference) }
        Add-Type -Path $source -CompilerParameters $parameters -WarningAction SilentlyContinue
        [IO.File]::Move($temporaryBinary, $binary)
      }
    } finally { if ($held) { $buildLock.ReleaseMutex() }; $buildLock.Dispose() }
    if ($BuildOnly) { Write-Output $binary; exit 0 }
    $arguments = ConvertTo-LauncherArgument $Root
    if ($StateDirectory) { $arguments += ' ' + (ConvertTo-LauncherArgument ([IO.Path]::GetFullPath($StateDirectory))) }
    # This is the interactive native window the user explicitly launched.
    Start-Process -FilePath $binary -ArgumentList $arguments -WorkingDirectory $Root -WindowStyle Normal | Out-Null
} catch {
    Add-Type -AssemblyName PresentationFramework
    [Windows.MessageBox]::Show($_.Exception.Message,'Roku Engineer launcher setup') | Out-Null
    exit 1
}
