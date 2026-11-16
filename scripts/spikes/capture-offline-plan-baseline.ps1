param(
    [Parameter(Mandatory = $true)]
    [string]$RunDirectory
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required.'
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$baselineRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'baselines'))
$runPath = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $RunDirectory))
$baselinePrefix = $baselineRoot.TrimEnd(
    [System.IO.Path]::DirectorySeparatorChar,
    [System.IO.Path]::AltDirectorySeparatorChar
) + [System.IO.Path]::DirectorySeparatorChar

if (-not $runPath.StartsWith($baselinePrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Run directory must be under $baselineRoot."
}
if (-not [System.IO.Directory]::Exists($runPath)) {
    throw "Run directory does not exist: $runPath"
}

$checkerCanonicalDirectory = Join-Path $runPath 'canonical'
$planRawDirectory = Join-Path $runPath 'plan-raw'
$planCanonicalDirectory = Join-Path $runPath 'plan-canonical'
$manifestPath = Join-Path $runPath 'offline-plan-manifest.json'
foreach ($path in @($planRawDirectory, $planCanonicalDirectory, $manifestPath)) {
    if ([System.IO.Directory]::Exists($path) -or [System.IO.File]::Exists($path)) {
        throw "Offline plan output already exists: $path"
    }
}
if (-not [System.IO.Directory]::Exists($checkerCanonicalDirectory)) {
    throw "Checker canonical directory does not exist: $checkerCanonicalDirectory"
}

New-Item -ItemType Directory -Path $planRawDirectory | Out-Null
New-Item -ItemType Directory -Path $planCanonicalDirectory | Out-Null

$blueprintRoot = Join-Path $repoRoot 'blueprints\demo-acme'
$planner = Join-Path $repoRoot 'scripts\bridge-plan.ps1'
$canonicalizer = Join-Path $PSScriptRoot 'canonicalize-check-output.ps1'
$pwsh = (Get-Command pwsh -ErrorAction Stop).Source
$blueprints = Get-ChildItem -LiteralPath $blueprintRoot -Filter '*.json' -File -Recurse |
    Sort-Object FullName
$manifest = [System.Collections.Generic.List[object]]::new()
$capturedCount = 0
$notComparableCount = 0

foreach ($blueprint in $blueprints) {
    $relative = $blueprint.FullName.Substring($blueprintRoot.Length + 1)
    $safeName = $relative.Replace('\', '__').Replace('.json', '')
    $checkPath = Join-Path $checkerCanonicalDirectory "$safeName.json"
    if (-not [System.IO.File]::Exists($checkPath)) {
        throw "Saved checker baseline is missing for ${relative}."
    }
    $check = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($checkPath)) `
        -AsHashtable -Depth 100 -ErrorAction Stop
    if ($check -isnot [System.Collections.IDictionary] -or -not $check.ContainsKey('ok')) {
        throw "Saved checker baseline is invalid for ${relative}."
    }

    if ([bool]$check['ok']) {
        $manifest.Add([ordered]@{
            source = $relative
            outcome = 'not comparable offline'
            reason = "Valid blueprint; a full plan requires a vault inventory. Harry's regression plan needed."
        })
        $notComparableCount++
        continue
    }

    $rawPath = Join-Path $planRawDirectory "$safeName.json"
    $canonicalPath = Join-Path $planCanonicalDirectory "$safeName.json"
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($pwsh)
    $startInfo.WorkingDirectory = $repoRoot
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    foreach ($argument in @(
        '-NoProfile',
        '-File',
        $planner,
        '-BlueprintPath',
        $blueprint.FullName,
        '-Json'
    )) {
        [void]$startInfo.ArgumentList.Add($argument)
    }

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    if (-not $process.Start()) {
        throw "Could not start offline bridge-plan for ${relative}."
    }

    $stdoutBuffer = [System.IO.MemoryStream]::new()
    $stdoutTask = $process.StandardOutput.BaseStream.CopyToAsync($stdoutBuffer)
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    $null = $stdoutTask.GetAwaiter().GetResult()
    $stderr = $stderrTask.GetAwaiter().GetResult()
    if ($stderr.Length -gt 0) {
        throw "Unexpected bridge-plan stderr for ${relative} (exit $($process.ExitCode)): $stderr"
    }

    $stdoutBytes = $stdoutBuffer.ToArray()
    [System.IO.File]::WriteAllBytes($rawPath, $stdoutBytes)
    $result = ConvertFrom-Json -InputObject ([System.Text.Encoding]::UTF8.GetString($stdoutBytes)) `
        -AsHashtable -Depth 100 -ErrorAction Stop
    if ($result -isnot [System.Collections.IDictionary] -or $result['command'] -cne 'plan' -or
        -not $result.ContainsKey('ok')) {
        throw "Invalid offline bridge-plan JSON result for ${relative}."
    }
    if ([bool]$result['ok'] -or $process.ExitCode -ne 1 -or @($result['errors']).Count -eq 0) {
        throw "Unexpected offline bridge-plan result for ${relative}: exit=$($process.ExitCode), ok=$($result['ok'])."
    }
    if ($result.ContainsKey('fingerprint') -or $result.ContainsKey('planId')) {
        throw "Unexpected fingerprint or plan ID in offline error result for ${relative}."
    }

    & $canonicalizer -InputPath $rawPath -OutputPath $canonicalPath
    $manifest.Add([ordered]@{
        source = $relative
        outcome = 'captured offline validation result'
        exitCode = $process.ExitCode
        errorCodes = @($result.errors | ForEach-Object { $_.code })
        rawFile = "plan-raw\$safeName.json"
        canonicalFile = "plan-canonical\$safeName.json"
    })
    $capturedCount++
    $stdoutBuffer.Dispose()
    $process.Dispose()
}

[System.IO.File]::WriteAllText(
    $manifestPath,
    ($manifest | ConvertTo-Json -Depth 100),
    [System.Text.UTF8Encoding]::new($false)
)
Write-Output "Captured $capturedCount offline planner validation results; $notComparableCount valid blueprints were not planned without a vault."
