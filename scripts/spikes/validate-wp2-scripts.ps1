$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required.'
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$paths = @(
    'scripts\_mfiles-common.ps1',
    'scripts\bridge-check.ps1',
    'scripts\bridge-plan.ps1',
    'scripts\bridge-apply.ps1',
    'scripts\check-ascii.ps1',
    'scripts\spikes\compare-baseline.ps1',
    'scripts\spikes\test-built-in-list-plan.ps1',
    'scripts\spikes\test-approval-file-link.ps1',
    'scripts\spikes\test-apply.ps1',
    'scripts\spikes\test-encoding.ps1',
    'scripts\spikes\test-cycle6.ps1',
    'scripts\spikes\test-plan-matching.ps1',
    'scripts\spikes\test-canonicalize-check-output.ps1',
    'scripts\spikes\run-configured-mcp-tests.ps1',
    'scripts\spikes\reflect-acme-capabilities.ps1',
    'scripts\spikes\run-gate.ps1',
    'scripts\spikes\validate-wp2-scripts.ps1'
)
$failed = $false

foreach ($relativePath in $paths) {
    $path = Join-Path $repoRoot $relativePath
    if (-not [System.IO.File]::Exists($path)) {
        Write-Output ("FAIL: missing script {0}" -f $relativePath)
        $failed = $true
        continue
    }
    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) {
        Write-Output ("FAIL: {0} has {1} parse error(s)" -f $relativePath, $parseErrors.Count)
        foreach ($parseError in $parseErrors) {
            Write-Output ("  {0}" -f $parseError.Message)
        }
        $failed = $true
    } else {
        Write-Output ("PASS: {0} (0 parse errors)" -f $relativePath)
    }
}

if ($failed) { exit 1 }
Write-Output 'All requested PowerShell files parsed with zero errors.'
exit 0
