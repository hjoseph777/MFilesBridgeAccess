param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,

    [Parameter(Mandatory = $true)]
    [string]$OutputPath
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required.'
}

$inputFullPath = [System.IO.Path]::GetFullPath($InputPath)
$outputFullPath = [System.IO.Path]::GetFullPath($OutputPath)
if (-not [System.IO.File]::Exists($inputFullPath)) {
    throw "Input file does not exist: $inputFullPath"
}
if ([System.IO.File]::Exists($outputFullPath)) {
    throw "Output file already exists: $outputFullPath"
}

$rawBytes = [System.IO.File]::ReadAllBytes($inputFullPath)
$raw = [System.Text.UTF8Encoding]::new($false, $true).GetString($rawBytes)
$document = ConvertFrom-Json -InputObject $raw -AsHashtable -Depth 100 -ErrorAction Stop
if ($document -isnot [System.Collections.IDictionary]) {
    throw 'Checker output must be a JSON object.'
}

$startedAtKeys = @($document.Keys | Where-Object { $_ -ceq 'startedAt' })
if ($startedAtKeys.Count -ne 1 -or
    ($document['startedAt'] -isnot [string] -and $document['startedAt'] -isnot [datetime])) {
    throw 'Checker output must contain exactly one top-level string or DateTime startedAt field.'
}

$propertyPattern = '"startedAt"\s*:\s*"(?:\\.|[^"\\])*"'
$matches = [System.Text.RegularExpressions.Regex]::Matches($raw, $propertyPattern)
if ($matches.Count -ne 1) {
    throw 'Checker output must contain exactly one startedAt property in its JSON text.'
}

$property = $matches[0]
$propertyEnd = $property.Index + $property.Length
$nextComma = $raw.IndexOf(',', $propertyEnd)
$previousComma = $raw.LastIndexOf(',', $property.Index)
if ($nextComma -ge 0) {
    $canonical = $raw.Remove($property.Index, $nextComma - $property.Index + 1)
} elseif ($previousComma -ge 0) {
    $canonical = $raw.Remove($previousComma, $propertyEnd - $previousComma)
} else {
    $canonical = $raw.Remove($property.Index, $property.Length)
}

$outputDirectory = [System.IO.Path]::GetDirectoryName($outputFullPath)
if (-not [System.IO.Directory]::Exists($outputDirectory)) {
    throw "Output directory does not exist: $outputDirectory"
}
[System.IO.File]::WriteAllBytes(
    $outputFullPath,
    [System.Text.UTF8Encoding]::new($false).GetBytes($canonical)
)
