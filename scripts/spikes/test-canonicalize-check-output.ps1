$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required.'
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$canonicalizer = Join-Path $PSScriptRoot 'canonicalize-check-output.ps1'
$testDirectory = Join-Path ([System.IO.Path]::GetTempPath()) (
    'bridge-check-canonicalizer-' + [guid]::NewGuid().ToString('N')
)
New-Item -ItemType Directory -Path $testDirectory | Out-Null

$cases = @(
    [ordered]@{
        name = 'first'
        input = '{"startedAt":"2026-11-15T23:54:14.6391629Z","command":"check","ok":true}'
        expected = '{"command":"check","ok":true}'
    },
    [ordered]@{
        name = 'middle'
        input = '{"command":"check","ok":true,"startedAt":"2026-11-15T23:54:14.6391629Z","items":[{"kind":"classes","name":"A","count":7}],"errors":[]}'
        expected = '{"command":"check","ok":true,"items":[{"kind":"classes","name":"A","count":7}],"errors":[]}'
    },
    [ordered]@{
        name = 'last'
        input = '{"command":"check","ok":true,"startedAt":"2026-11-15T23:54:14.6391629Z"}'
        expected = '{"command":"check","ok":true}'
    }
)

foreach ($case in $cases) {
    $inputPath = Join-Path $testDirectory "$($case.name)-input.json"
    $outputPath = Join-Path $testDirectory "$($case.name)-canonical.json"
    [System.IO.File]::WriteAllText(
        $inputPath,
        $case.input,
        [System.Text.UTF8Encoding]::new($false)
    )
    & $canonicalizer -InputPath $inputPath -OutputPath $outputPath
    $actual = [System.IO.File]::ReadAllText($outputPath, [System.Text.Encoding]::UTF8)
    if ($actual -cne $case.expected) {
        throw "Canonical output changed bytes other than the startedAt property for $($case.name)."
    }
}

Remove-Item -LiteralPath $testDirectory -Recurse -Force
'PASS: canonicalization removes only startedAt and preserves all other bytes.'
