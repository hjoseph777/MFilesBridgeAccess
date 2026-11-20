param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('wp2', 'wp3', 'wp4', 'd58-step1', 'd58-step2', 'd58-step3', 'd58-step4', 'd58-step5', 'd58-step7', 'd58-step8', 'd58-step8b', 'd58-step8b2', 'd58-step9a', 'd58-step9b', 'd58-step9c', 'd58-step9d', 'd58-step9e', 'd58-step9f', 'd58-step9g', 'd58-step9h', 'd58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e', 'd58-step11a', 'd58-step11b', 'd58-step12a', 'd58-step13a', 'd58-step13b', 'd58-step13b2', 'd58-step13b3', 'd58-step14c', 'd58-step15a', 'd58-step16a', 'd58-step16b2')]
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
    (Join-Path $repoRoot 'scripts\bridge-apply.ps1'),
    (Join-Path $repoRoot 'scripts\lib\provisioning-apply.ps1'),
    (Join-Path $repoRoot 'scripts\lib\provisioning-recovery.ps1'),
    (Join-Path $repoRoot 'scripts\lib\provisioning-disable.ps1'),
    (Join-Path $repoRoot 'scripts\lib\provisioning-live.ps1'),
    (Join-Path $repoRoot 'scripts\lib\provisioning-person-group.ps1'),
    (Join-Path $repoRoot 'scripts\lib\user-association.ps1'),
    (Join-Path $repoRoot 'scripts\bridge-discover.ps1'),
    (Join-Path $repoRoot 'scripts\lib\discovery.ps1'),
    (Join-Path $repoRoot 'scripts\lib\provisioning-real-adapter.ps1')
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

$requestedPackage = $Package
$runName = "${requestedPackage}-gate"
$runDirectory = "scripts\spikes\baselines\$runName"
$runPath = Join-Path $repoRoot $runDirectory
$runNumber = 2
while ([System.IO.Directory]::Exists($runPath) -or [System.IO.File]::Exists($runPath)) {
    $runName = "{0}-gate-{1}" -f $requestedPackage, $runNumber
    $runDirectory = "scripts\spikes\baselines\$runName"
    $runPath = Join-Path $repoRoot $runDirectory
    $runNumber++
}
Invoke-CheckedScript 'scripts\spikes\capture-check-baseline.ps1' @('-OutputDirectory', $runDirectory)
Invoke-CheckedScript 'scripts\spikes\capture-offline-plan-baseline.ps1' @('-RunDirectory', $runDirectory)
Invoke-CheckedScript 'scripts\spikes\compare-baseline.ps1' @('-Baseline', 'wp0-run-2', '-Current', $runName)

if ($Package -in @('d58-step11a', 'd58-step11b', 'd58-step12a', 'd58-step13a', 'd58-step13b', 'd58-step13b2', 'd58-step13b3', 'd58-step14c', 'd58-step15a', 'd58-step16a', 'd58-step16b2')) { $Package = 'd58-step10e' }
$testPaths = @()
if ($Package -ceq 'd58-step4') {
    # Avoid existing suites that create mock approval files; step 4 is offline and adapter-injected only.
    $testPaths = @('scripts\spikes\test-d58-step4.ps1')
} elseif ($Package -ceq 'd58-step5') {
    # Step 5 exercises recovery only through its injected offline mock adapter.
    $testPaths = @('scripts\spikes\test-d58-step5.ps1')
} elseif ($Package -ceq 'd58-step7') {
    # Step 7 exercises the guard and preflight helpers without loading the real adapter.
    $testPaths = @('scripts\spikes\test-d58-step7.ps1')
} elseif ($Package -ceq 'd58-step8') {
    # Step 8a checks approved first-pass values without invoking a real adapter.
    $testPaths = @('scripts\spikes\test-d58-step8.ps1')
} elseif ($Package -in @('d58-step8b', 'd58-step8b2', 'd58-step9a', 'd58-step9b', 'd58-step9c', 'd58-step9d', 'd58-step9e', 'd58-step9f', 'd58-step9g', 'd58-step9h', 'd58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
    $testPaths = @(
        'scripts\spikes\test-d58-step4.ps1',
        'scripts\spikes\test-d58-step5.ps1',
        'scripts\spikes\test-d58-step7.ps1',
        'scripts\spikes\test-d58-step8.ps1',
        'scripts\spikes\test-d58-step8b.ps1'
    )
    if ($Package -in @('d58-step8b2', 'd58-step9a', 'd58-step9b', 'd58-step9c', 'd58-step9d', 'd58-step9e', 'd58-step9f', 'd58-step9g', 'd58-step9h', 'd58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step8b2.ps1'
    }
    if ($Package -in @('d58-step9a', 'd58-step9b', 'd58-step9c', 'd58-step9d', 'd58-step9e', 'd58-step9f', 'd58-step9g', 'd58-step9h', 'd58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step9a.ps1'
    }
    if ($Package -in @('d58-step9b', 'd58-step9c', 'd58-step9d', 'd58-step9e', 'd58-step9f', 'd58-step9g', 'd58-step9h', 'd58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step9b.ps1'
    }
    if ($Package -in @('d58-step9c', 'd58-step9d', 'd58-step9e', 'd58-step9f', 'd58-step9g', 'd58-step9h', 'd58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step9c.ps1'
    }
    if ($Package -in @('d58-step9d', 'd58-step9e', 'd58-step9f', 'd58-step9g', 'd58-step9h', 'd58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step9d.ps1'
    }
    if ($Package -in @('d58-step9e', 'd58-step9f', 'd58-step9g', 'd58-step9h', 'd58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step9e.ps1'
    }
    if ($Package -in @('d58-step9f', 'd58-step9g', 'd58-step9h', 'd58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step9f.ps1'
    }
    if ($Package -in @('d58-step9g', 'd58-step9h', 'd58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step9g.ps1'
    }
    if ($Package -in @('d58-step9h', 'd58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step9h.ps1'
    }
    if ($Package -in @('d58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step9i.ps1'
    }
    if ($Package -in @('d58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step10a.ps1'
    }
    if ($Package -in @('d58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step10b.ps1'
    }
    if ($Package -in @('d58-step10c', 'd58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step10c.ps1'
    }
    if ($Package -in @('d58-step10d', 'd58-step10e')) {
        $testPaths += 'scripts\spikes\test-d58-step10d.ps1'
    }
    if ($Package -ceq 'd58-step10e') {
        $testPaths += 'scripts\spikes\test-d58-step10e.ps1'
    }
} else {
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
    if ($Package -ceq 'd58-step1') {
        $testPaths += 'scripts\spikes\test-user-groups.ps1'
        $testPaths += 'scripts\spikes\test-d58-step1.ps1'
    }
    if ($Package -ceq 'd58-step2') {
        $testPaths += 'scripts\spikes\test-user-groups.ps1'
        $testPaths += 'scripts\spikes\test-d58-step1.ps1'
        $testPaths += 'scripts\spikes\test-d58-step2.ps1'
    }
    # Step 3 supersedes the older step 2 test's E_LOGIN_NOT_FOUND expectation.
    if ($Package -ceq 'd58-step3') {
        $testPaths += 'scripts\spikes\test-user-groups.ps1'
        $testPaths += 'scripts\spikes\test-d58-step1.ps1'
        $testPaths += 'scripts\spikes\test-d58-step3.ps1'
    }
}
if ($requestedPackage -in @('d58-step11a', 'd58-step11b', 'd58-step12a', 'd58-step13a', 'd58-step13b', 'd58-step13b2', 'd58-step13b3', 'd58-step14c', 'd58-step15a', 'd58-step16a', 'd58-step16b2')) { $testPaths += 'scripts\spikes\test-d58-step11a.ps1' }
if ($requestedPackage -in @('d58-step11b', 'd58-step12a', 'd58-step13a', 'd58-step13b', 'd58-step13b2', 'd58-step13b3', 'd58-step14c', 'd58-step15a', 'd58-step16a', 'd58-step16b2')) { $testPaths += 'scripts\spikes\test-d58-step11b.ps1' }
if ($requestedPackage -in @('d58-step12a', 'd58-step13a', 'd58-step13b', 'd58-step13b2', 'd58-step13b3', 'd58-step14c', 'd58-step15a', 'd58-step16a', 'd58-step16b2')) { $testPaths += 'scripts\spikes\test-d58-step12a.ps1' }
if ($requestedPackage -in @('d58-step13a', 'd58-step13b', 'd58-step13b2', 'd58-step13b3', 'd58-step14c', 'd58-step15a', 'd58-step16a', 'd58-step16b2')) { $testPaths += 'scripts\spikes\test-d58-step13a.ps1' }
if ($requestedPackage -in @('d58-step13b', 'd58-step13b2', 'd58-step13b3', 'd58-step14c', 'd58-step15a', 'd58-step16a', 'd58-step16b2')) { $testPaths += 'scripts\spikes\test-d58-step13b.ps1' }
if ($requestedPackage -ceq 'd58-step13b2') { $testPaths += 'scripts\spikes\test-d58-step13b2.ps1' }
if ($requestedPackage -ceq 'd58-step13b3') { $testPaths += 'scripts\spikes\test-d58-step13b3.ps1' }
if ($requestedPackage -ceq 'd58-step14c') {
    $testPaths += 'scripts\spikes\test-d58-step13b3.ps1'
    $testPaths += 'scripts\spikes\test-d58-step15a.ps1'
    $testPaths += 'scripts\spikes\test-d58-step14c.ps1'
}
if ($requestedPackage -ceq 'd58-step15a') {
    $testPaths += 'scripts\spikes\test-d58-step15a.ps1'
    $testPaths += 'scripts\spikes\test-d58-step15a3.ps1'
}
if ($requestedPackage -in @('d58-step16a', 'd58-step16b2')) {
    # D62 delete-first rollback reuses the disable engine and the PersonGroup rollback.
    $testPaths += 'scripts\spikes\test-d58-step9e.ps1'
    $testPaths += 'scripts\spikes\test-d58-step9h.ps1'
    $testPaths += 'scripts\spikes\test-d58-step9i.ps1'
    $testPaths += 'scripts\spikes\test-d58-step14c.ps1'
    $testPaths += 'scripts\spikes\test-d58-step15a.ps1'
    $testPaths += 'scripts\spikes\test-d58-step16a.ps1'
}
if ($requestedPackage -ceq 'd58-step16b2') { $testPaths += 'scripts\spikes\test-d58-step16b2.ps1' }
foreach ($testPath in $testPaths) {
    Invoke-CheckedScript $testPath
}

if ($Package -notin @('d58-step4', 'd58-step5', 'd58-step7', 'd58-step8', 'd58-step8b', 'd58-step8b2', 'd58-step9a', 'd58-step9b', 'd58-step9c', 'd58-step9d', 'd58-step9e', 'd58-step9f', 'd58-step9g', 'd58-step9h', 'd58-step9i', 'd58-step10a', 'd58-step10b', 'd58-step10c', 'd58-step10d', 'd58-step10e')) {
    $mcpPath = Join-Path $repoRoot 'scripts\spikes\run-configured-mcp-tests.ps1'
    $mcpOutput = & $pwsh -NoProfile -File $mcpPath 2>&1 | Out-String
    $mcpExitCode = $LASTEXITCODE
    Write-Output $mcpOutput
    $normalizedMcpOutput = $mcpOutput -replace "`r`n", "`n"
    if ($mcpExitCode -ne 0 -or $normalizedMcpOutput -notmatch '(?m)^Ran 21 tests in ' -or
        $normalizedMcpOutput -notmatch '(?m)^OK \(skipped=1\)$') {
        throw ("MCP gate failed with exit code {0} or unexpected unittest summary." -f $mcpExitCode)
    }
}

Write-Output ("PASS: {0} gate completed." -f $requestedPackage.ToUpperInvariant())
