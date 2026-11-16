param(
    [Parameter(Mandatory = $true)]
    [string]$Baseline,
    [Parameter(Mandatory = $true)]
    [string]$Current
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required.'
}

$baselineRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'baselines'))
$rootPrefix = $baselineRoot.TrimEnd(
    [System.IO.Path]::DirectorySeparatorChar,
    [System.IO.Path]::AltDirectorySeparatorChar
) + [System.IO.Path]::DirectorySeparatorChar

function Resolve-RunPath([string]$Path) {
    $fullPath = if ([System.IO.Path]::IsPathRooted($Path)) {
        [System.IO.Path]::GetFullPath($Path)
    } else {
        [System.IO.Path]::GetFullPath((Join-Path $baselineRoot $Path))
    }
    if (-not $fullPath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw 'Run directories must be under the baseline root.'
    }
    if (-not [System.IO.Directory]::Exists($fullPath)) {
        throw "Run directory does not exist: $fullPath"
    }
    return $fullPath
}

function Get-RelativeFiles([string]$Directory) {
    $prefix = $Directory.TrimEnd(
        [System.IO.Path]::DirectorySeparatorChar,
        [System.IO.Path]::AltDirectorySeparatorChar
    ) + [System.IO.Path]::DirectorySeparatorChar
    return @(Get-ChildItem -LiteralPath $Directory -File -Recurse | ForEach-Object {
        [pscustomobject]@{
            relative = $_.FullName.Substring($prefix.Length)
            path = $_.FullName
        }
    } | Sort-Object relative)
}

function Test-ByteIdentical([string]$Left, [string]$Right) {
    $leftBytes = [System.IO.File]::ReadAllBytes($Left)
    $rightBytes = [System.IO.File]::ReadAllBytes($Right)
    if ($leftBytes.Length -ne $rightBytes.Length) { return $false }
    for ($index = 0; $index -lt $leftBytes.Length; $index++) {
        if ($leftBytes[$index] -ne $rightBytes[$index]) { return $false }
    }
    return $true
}

$baselinePath = Resolve-RunPath $Baseline
$currentPath = Resolve-RunPath $Current
$hasDifference = $false

foreach ($folder in @('canonical', 'plan-canonical')) {
    $baselineDirectory = Join-Path $baselinePath $folder
    $currentDirectory = Join-Path $currentPath $folder
    if (-not [System.IO.Directory]::Exists($baselineDirectory) -or
        -not [System.IO.Directory]::Exists($currentDirectory)) {
        throw "Required comparison folder is missing: $folder"
    }

    $baselineFiles = @(Get-RelativeFiles $baselineDirectory)
    $currentFiles = @(Get-RelativeFiles $currentDirectory)
    $baselineMap = @{}
    $currentMap = @{}
    foreach ($file in $baselineFiles) { $baselineMap[$file.relative] = $file.path }
    foreach ($file in $currentFiles) { $currentMap[$file.relative] = $file.path }

    $identical = 0
    $different = 0
    foreach ($file in $baselineFiles) {
        if (-not $currentMap.ContainsKey($file.relative)) {
            $different++
            Write-Output ("  different: {0} (missing from current)" -f $file.relative)
        } elseif (Test-ByteIdentical $file.path $currentMap[$file.relative]) {
            $identical++
        } else {
            $different++
            Write-Output ("  different: {0} (bytes differ)" -f $file.relative)
        }
    }
    foreach ($file in $currentFiles) {
        if (-not $baselineMap.ContainsKey($file.relative)) {
            $different++
            Write-Output ("  different: {0} (missing from baseline)" -f $file.relative)
        }
    }

    Write-Output ("{0}: baseline={1}; current={2}; identical={3}; different={4}" -f
        $folder, $baselineFiles.Count, $currentFiles.Count, $identical, $different)
    if ($different -gt 0 -or $baselineFiles.Count -ne $currentFiles.Count) { $hasDifference = $true }
}

if ($hasDifference) { exit 1 }
exit 0
