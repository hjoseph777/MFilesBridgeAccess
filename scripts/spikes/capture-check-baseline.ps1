param(
    [Parameter(Mandatory = $true)]
    [string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required.'
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$baselineRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'baselines'))
$outputFullPath = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDirectory))
$baselinePrefix = $baselineRoot.TrimEnd(
    [System.IO.Path]::DirectorySeparatorChar,
    [System.IO.Path]::AltDirectorySeparatorChar
) + [System.IO.Path]::DirectorySeparatorChar

if (-not $outputFullPath.StartsWith(
        $baselinePrefix,
        [System.StringComparison]::OrdinalIgnoreCase
    )) {
    throw "Output directory must be under $baselineRoot."
}
if ([System.IO.Directory]::Exists($outputFullPath) -or [System.IO.File]::Exists($outputFullPath)) {
    throw "Output directory already exists: $outputFullPath"
}

$rawDirectory = Join-Path $outputFullPath 'raw'
$canonicalDirectory = Join-Path $outputFullPath 'canonical'
New-Item -ItemType Directory -Path $rawDirectory -Force | Out-Null
New-Item -ItemType Directory -Path $canonicalDirectory -Force | Out-Null

$blueprintRoot = Join-Path $repoRoot 'blueprints\demo-acme'
$checker = Join-Path $repoRoot 'scripts\bridge-check.ps1'
$canonicalizer = Join-Path $PSScriptRoot 'canonicalize-check-output.ps1'
$pwsh = (Get-Command pwsh -ErrorAction Stop).Source
$blueprints = Get-ChildItem -LiteralPath $blueprintRoot -Filter '*.json' -File -Recurse |
    Sort-Object FullName
if ($blueprints.Count -eq 0) {
    throw "No blueprint or fixture JSON files found under $blueprintRoot."
}

$utf8 = [System.Text.UTF8Encoding]::new($false)
foreach ($blueprint in $blueprints) {
    $relative = $blueprint.FullName.Substring($blueprintRoot.Length + 1)
    $safeName = $relative.Replace('\', '__').Replace('.json', '')
    $rawPath = Join-Path $rawDirectory "$safeName.json"
    $canonicalPath = Join-Path $canonicalDirectory "$safeName.json"

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($pwsh)
    $startInfo.WorkingDirectory = $repoRoot
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    foreach ($argument in @(
        '-NoProfile',
        '-File',
        $checker,
        '-BlueprintPath',
        $blueprint.FullName
    )) {
        [void]$startInfo.ArgumentList.Add($argument)
    }

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    if (-not $process.Start()) {
        throw "Could not start bridge-check for ${relative}."
    }

    $stdoutBuffer = [System.IO.MemoryStream]::new()
    $stdoutTask = $process.StandardOutput.BaseStream.CopyToAsync($stdoutBuffer)
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    $null = $stdoutTask.GetAwaiter().GetResult()
    $stderr = $stderrTask.GetAwaiter().GetResult()
    if ($stderr.Length -gt 0) {
        throw "Unexpected stderr for ${relative} (exit $($process.ExitCode)): $stderr"
    }

    $stdoutBytes = $stdoutBuffer.ToArray()
    [System.IO.File]::WriteAllBytes($rawPath, $stdoutBytes)
    $result = ConvertFrom-Json -InputObject ([System.Text.Encoding]::UTF8.GetString($stdoutBytes)) `
        -AsHashtable -Depth 100 -ErrorAction Stop
    if ($result -isnot [System.Collections.IDictionary] -or -not $result.ContainsKey('ok')) {
        throw "Invalid bridge-check JSON result for ${relative}."
    }

    $isNegative = $relative.StartsWith('negative\', [System.StringComparison]::OrdinalIgnoreCase)
    $expectedOk = -not $isNegative
    $expectedExitCode = if ($expectedOk) { 0 } else { 1 }
    if ([bool]$result['ok'] -ne $expectedOk -or $process.ExitCode -ne $expectedExitCode) {
        throw "Unexpected bridge-check result for ${relative}: exit=$($process.ExitCode), ok=$($result['ok'])."
    }

    & $canonicalizer -InputPath $rawPath -OutputPath $canonicalPath
    $stdoutBuffer.Dispose()
    $process.Dispose()
}

Write-Output "Captured $($blueprints.Count) raw and canonical bridge-check results in $outputFullPath."
