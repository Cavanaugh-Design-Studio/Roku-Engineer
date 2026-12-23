$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../scripts/launcher/Launcher.Core.ps1')
$checkout = Get-LauncherRoot (Join-Path $PSScriptRoot '..')
$temp = Join-Path ([IO.Path]::GetTempPath()) ('roku-launcher-test-' + [guid]::NewGuid().ToString('N'))
$null = [IO.Directory]::CreateDirectory($temp)
$node = (Get-LauncherToolchain $checkout).Node
if (-not $node) { throw 'Node is required for launcher process integration tests.' }
$results = [Collections.Generic.List[string]]::new()
function Assert($Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function Test([string]$Name, [scriptblock]$Run) { & $Run; $results.Add($Name); Write-Output ('PASS ' + $Name) }

Test 'Native argument quoting preserves spaces, quotes, shell characters and trailing slashes' {
    $values = @('', 'a b', 'a"b', 'C:\path with spaces\', 'x&y|z%q!', 'hello;world', ('Unicode: caf' + [char]0xe9))
    $echoScript = Join-Path $temp 'echo.cjs'
    [IO.File]::WriteAllText($echoScript,'console.log(JSON.stringify(process.argv.slice(2)))')
    $result = Invoke-LauncherProcess $node (@($echoScript) + $values) $temp
    Assert ($result.ExitCode -eq 0) 'Echo failed'
    $actual = $result.Stdout | ConvertFrom-Json
    Assert ($actual.Count -eq $values.Count) ("Argument count changed: expected $($values.Count), got $($actual.Count). Output: $($result.Stdout)")
    for ($i=0; $i -lt $values.Count; $i++) { Assert ($actual[$i] -ceq $values[$i]) ('Argument changed: ' + $i) }
}

Test 'Processes receive closed stdin, and nonzero exit codes are retained' {
    $eof = Invoke-LauncherProcess $node @('-e','process.stdin.resume();process.stdin.on("end",()=>{console.log("eof");process.exit(7)})') $temp
    Assert ($eof.ExitCode -eq 7 -and $eof.Stdout.Trim() -eq 'eof') 'EOF or exit status lost'
}

Test 'Timeout stops the owned process tree' {
    $pidFile = Join-Path $temp 'timeout-pid.txt'
    try {
        Invoke-LauncherProcess $node @('-e','require("fs").writeFileSync(process.argv[1],String(process.pid));setInterval(()=>{},1000)',$pidFile) $temp -TimeoutSeconds 1 | Out-Null
        throw 'Expected timeout'
    } catch { Assert ($_.Exception.Message -like '*timed out*') 'Wrong timeout failure' }
    $ownedId = [int]([IO.File]::ReadAllText($pidFile))
    Assert (-not (Get-Process -Id $ownedId -ErrorAction SilentlyContinue)) 'Timed-out process survived'
}

Test 'Cancellation never starts a process when already requested' {
    $cancel = Join-Path $temp 'cancel'; [IO.File]::WriteAllText($cancel,'cancel')
    $marker = Join-Path $temp 'must-not-exist'
    try {
        Invoke-LauncherProcess $node @('-e','require("fs").writeFileSync(process.argv[1],"bad")',$marker) $temp -CancelFile $cancel | Out-Null
        throw 'Expected cancellation'
    } catch { Assert ($_.Exception.Message -like '*cancelled*') 'Wrong cancellation failure' }
    Assert (-not (Test-Path -LiteralPath $marker)) 'Cancelled action ran'
}

Test 'Active cancellation stops the owned parent and descendant' {
    $activeCancel = Join-Path $temp 'active-cancel'
    $parentFile = Join-Path $temp 'parent-pid.txt'
    $descendantFile = Join-Path $temp 'descendant-pid.txt'
    $fixture = Join-Path $temp 'cancel-tree.cjs'
    [IO.File]::WriteAllText($fixture, 'const fs=require("fs");const [parent,child,cancel]=process.argv.slice(2);fs.writeFileSync(parent,String(process.pid));require("child_process").spawn(process.execPath,["-e","require(\"fs\").writeFileSync(process.argv[1],String(process.pid));setInterval(()=>{},1000)",child],{stdio:"ignore",windowsHide:true});setInterval(()=>{if(fs.existsSync(child))fs.writeFileSync(cancel,"cancel")},100)')
    try {
        Invoke-LauncherProcess $node @($fixture,$parentFile,$descendantFile,$activeCancel) $temp -TimeoutSeconds 10 -CancelFile $activeCancel | Out-Null
        throw 'Expected active cancellation'
    } catch { Assert ($_.Exception.Message -like '*cancelled*') 'Wrong active cancellation failure' }
    foreach ($pidFile in @($parentFile,$descendantFile)) {
        $ownedId = [int]([IO.File]::ReadAllText($pidFile))
        Assert (-not (Get-Process -Id $ownedId -ErrorAction SilentlyContinue)) 'Cancelled process survived'
    }
}

Test 'Logs redact keys, credentials in URLs and password fields' {
    $log = Join-Path $temp 'redacted.log'
    Write-LauncherLog $log 'password=private-value https://user:secret@example.com sk-ant-test-secret-value token=private-token'
    $content = [IO.File]::ReadAllText($log)
    Assert ($content -notmatch 'private-value|user:secret|test-secret-value|private-token') 'Credential reached the log'
    Assert ($content -match 'redacted') 'Redaction marker missing'
}

Test 'Manual MCP configuration uses absolute paths and never rewrites host files' {
    $config = Get-LauncherMcpConfig $checkout | ConvertFrom-Json
    $entry = $config.mcpServers.'roku-engineer-studio'
    Assert ([IO.Path]::IsPathRooted($entry.command)) 'Node path is not absolute'
    Assert ([IO.Path]::IsPathRooted($entry.args[0])) 'Server path is not absolute'
    Assert ($entry.args[0] -match '/dist/index.cjs$') 'Wrong MCP server entry'
    Assert (@($config.mcpServers.PSObject.Properties).Count -eq 1) 'Unexpected server mutation'
}

Test 'Setup profiles preserve per-tool scope without global pip or shell commands' {
    $originalToolchain = ${function:Get-LauncherToolchain}; $originalStatus = ${function:Get-LauncherStatus}; $originalProcess = ${function:Invoke-LauncherProcess}
    $script:setupCalls = [Collections.Generic.List[object]]::new()
    try {
        function Get-LauncherToolchain { param($Root) [pscustomobject]@{Node='node.exe'; Npm='npm-cli.js'; Python='python.exe'; Venv=(Join-Path $Root '.venv/Scripts/python.exe')} }
        function Get-LauncherStatus { param($Root) [pscustomobject]@{NodeReady=$true; NodeDeps=$false} }
        function Invoke-LauncherProcess { param($File,$Arguments,$WorkingDirectory,$TimeoutSeconds,$CancelFile,$LogPath) $script:setupCalls.Add(@{File=$File;Arguments=@($Arguments)}); [pscustomobject]@{ExitCode=0;Stdout='';Stderr=''} }
        Invoke-LauncherSetup $checkout 'mcp' (Join-Path $temp 'setup.log') '' | Out-Null
        Assert ($setupCalls.Count -eq 2) 'MCP setup did extra work'
        Assert (($setupCalls[0].Arguments -join ' ') -match '^npm-cli.js ci') 'Lockfile install missing'
        Assert (($setupCalls[1].Arguments -join ' ') -eq 'npm-cli.js run build:libs') 'Libraries not built'
        $setupCalls.Clear()
        Invoke-LauncherSetup $checkout 'yuki' (Join-Path $temp 'setup.log') '' | Out-Null
        Assert (-not (@($setupCalls | Where-Object {$_.File -eq 'node.exe'}).Count)) 'Python setup invoked npm'
        $pip = @($setupCalls | Where-Object {($_.Arguments -join ' ') -like '-m pip install*'})
        Assert ($pip.Count -eq 1 -and $pip[0].File -like '*\.venv\Scripts\python.exe') 'pip was not scoped to the checkout venv'
    } finally {
        Set-Item function:Get-LauncherToolchain $originalToolchain
        Set-Item function:Get-LauncherStatus $originalStatus
        Set-Item function:Invoke-LauncherProcess $originalProcess
    }
}

Test 'Invalid checkouts and unsupported setup profiles are rejected' {
    try { Get-LauncherRoot $temp | Out-Null; throw 'Expected invalid root' } catch { Assert ($_.Exception.Message -like '*missing package.json*') 'Wrong root failure' }
    try { Get-LauncherSetupPlan 'arbitrary-command' | Out-Null; throw 'Expected profile validation' } catch { Assert ($_.Exception.Message -like '*ValidateSet*' -or $_.Exception.Message -like '*does not belong to the set*') 'Profile was not validated' }
}

Test 'Theme and profile preferences update atomically with a recoverable prior file' {
    $preferences = Join-Path $temp 'preferences.json'
    Save-LauncherPreferenceFile $preferences @{theme='dark';profile='all'}
    Save-LauncherPreferenceFile $preferences @{theme='light';profile='yuki'}
    $current=Get-Content -LiteralPath $preferences -Raw | ConvertFrom-Json
    $prior=Get-Content -LiteralPath ($preferences+'.previous') -Raw | ConvertFrom-Json
    Assert ($current.theme -eq 'light' -and $current.profile -eq 'yuki') 'Preference update failed'
    Assert ($prior.theme -eq 'dark') 'Previous preferences were not retained'
}

Write-Output ($results.Count.ToString() + ' launcher checks passed. Fixtures: ' + $temp)
