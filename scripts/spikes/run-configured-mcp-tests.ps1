$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required.'
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$python = Join-Path $env:LOCALAPPDATA 'MFilesBridge\venv\Scripts\python.exe'
$testFile = Join-Path $repoRoot 'mcp\test_server.py'
if (-not [System.IO.File]::Exists($python)) {
    throw "Configured MCP interpreter does not exist: $python"
}
if (-not [System.IO.File]::Exists($testFile)) {
    throw 'MCP test file does not exist.'
}

$temporaryLocalAppData = Join-Path ([System.IO.Path]::GetTempPath()) (
    'mfilesbridge-mcp-baseline-' + [guid]::NewGuid().ToString('N')
)
[void](New-Item -ItemType Directory -Path $temporaryLocalAppData)
$hadLocalAppData = Test-Path Env:LOCALAPPDATA
$previousLocalAppData = $env:LOCALAPPDATA

try {
    $env:LOCALAPPDATA = $temporaryLocalAppData
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($python)
    $startInfo.WorkingDirectory = $repoRoot
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    foreach ($argument in @('-B', '-I', $testFile)) {
        [void]$startInfo.ArgumentList.Add($argument)
    }

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    if (-not $process.Start()) { throw 'Could not start the configured MCP interpreter.' }
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    $stdout = $stdoutTask.GetAwaiter().GetResult()
    $stderr = $stderrTask.GetAwaiter().GetResult()
    $exitCode = $process.ExitCode
    $process.Dispose()

    $output = $stdout + $stderr
    foreach ($line in ($output -split "`r?`n")) {
        if ($line) { Write-Output $line }
    }
    $lines = @($output -split "`r?`n")
    $ranLine = @($lines | Where-Object { $_ -match '^Ran 21 tests in ' }).Count -gt 0
    $okLine = @($lines | Where-Object { $_ -ceq 'OK (skipped=1)' }).Count -gt 0
    Write-Output ("Process exit code: {0}" -f $exitCode)
    if ($exitCode -ne 0 -or -not $ranLine -or -not $okLine) {
        throw 'MCP test summary did not match the authorized baseline.'
    }
} finally {
    if ($hadLocalAppData) {
        $env:LOCALAPPDATA = $previousLocalAppData
    } else {
        Remove-Item Env:LOCALAPPDATA -ErrorAction SilentlyContinue
    }
    if ([System.IO.Directory]::Exists($temporaryLocalAppData)) {
        Remove-Item -LiteralPath $temporaryLocalAppData -Recurse -Force
    }
}
