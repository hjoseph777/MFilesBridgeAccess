param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('wp2', 'wp3', 'wp4')]
    [string]$Package
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required.'
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$pwsh = (Get-Command pwsh -ErrorAction Stop).Source

function Invoke-CheckedScript([string]$RelativePath, [string[]]$Arguments = @()) {
    $scriptPath = Join-Path $repoRoot $RelativePath
    $output = & $pwsh -NoProfile -File $scriptPath @Arguments 2>&1
    $exitCode = $LASTEXITCODE
    if ($output) {
        $output | ForEach-Object { Write-Output $_ }
    }
    if ($exitCode -ne 0) {
        throw ("{0} exited with code {1}." -f $RelativePath, $exitCode)
    }
}

Invoke-CheckedScript 'scripts\check-ascii.ps1'

$parseTargets = @(
    (Join-Path $repoRoot 'scripts\_mfiles-common.ps1'),
    (Join-Path $repoRoot 'scripts\bridge-check.ps1'),
    (Join-Path $repoRoot 'scripts\bridge-plan.ps1'),
    (Join-Path $repoRoot 'scripts\bridge-apply.ps1')
) + @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'scripts\spikes') -Filter '*.ps1' -File)

foreach ($target in $parseTargets) {
    $path = if ($target -is [System.IO.FileInfo]) { $target.FullName } else { [string]$target }
    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) {
        foreach ($parseError in $parseErrors) {
            Write-Output ("FAIL: {0}: {1}" -f $path, $parseError.Message)
        }
        throw ("Parse errors found in {0}." -f $path)
    }
    Write-Output ("PASS: parsed {0}" -f $path)
}

$runName = "${Package}-gate"
$runDirectory = "scripts\spikes\baselines\$runName"
$runPath = Join-Path $repoRoot $runDirectory
$runNumber = 2
while ([System.IO.Directory]::Exists($runPath) -or [System.IO.File]::Exists($runPath)) {
    $runName = "{0}-gate-{1}" -f $Package, $runNumber
    $runDirectory = "scripts\spikes\baselines\$runName"
    $runPath = Join-Path $repoRoot $runDirectory
    $runNumber++
}
Invoke-CheckedScript 'scripts\spikes\capture-check-baseline.ps1' @('-OutputDirectory', $runDirectory)
Invoke-CheckedScript 'scripts\spikes\capture-offline-plan-baseline.ps1' @('-RunDirectory', $runDirectory)
Invoke-CheckedScript 'scripts\spikes\compare-baseline.ps1' @('-Baseline', 'wp0-run-2', '-Current', $runName)

$testPaths = @(
    'scripts\spikes\test-built-in-list-plan.ps1',
    'scripts\spikes\test-approval-file-link.ps1',
    'scripts\spikes\test-apply.ps1',
    'scripts\spikes\test-encoding.ps1',
    'scripts\spikes\test-cycle6.ps1',
    'scripts\spikes\test-plan-matching.ps1',
    'scripts\spikes\test-canonicalize-check-output.ps1'
)
if ($Package -ceq 'wp3') {
    $testPaths += 'scripts\spikes\test-entry-transition.ps1'
}
if ($Package -ceq 'wp4') {
    $testPaths += 'scripts\spikes\test-user-groups.ps1'
}
foreach ($testPath in $testPaths) {
    Invoke-CheckedScript $testPath
}

$mcpPath = Join-Path $repoRoot 'scripts\spikes\run-configured-mcp-tests.ps1'
$mcpOutput = & $pwsh -NoProfile -File $mcpPath 2>&1 | Out-String
$mcpExitCode = $LASTEXITCODE
Write-Output $mcpOutput
$normalizedMcpOutput = $mcpOutput -replace "`r`n", "`n"
if ($mcpExitCode -ne 0 -or $normalizedMcpOutput -notmatch '(?m)^Ran 21 tests in ' -or
    $normalizedMcpOutput -notmatch '(?m)^OK \(skipped=1\)$') {
    throw ("MCP gate failed with exit code {0} or unexpected unittest summary." -f $mcpExitCode)
}

Write-Output ("PASS: {0} gate completed." -f $Package.ToUpperInvariant())
