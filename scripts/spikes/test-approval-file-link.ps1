$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'Run this test with PowerShell 7.' }

$applyScript = Join-Path $PSScriptRoot '..\bridge-apply.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($applyScript, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw 'bridge-apply.ps1 has syntax errors.' }
$function = @($ast.EndBlock.Statements | Where-Object {
    $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Test-ApprovalFileLink'
})
if ($function.Count -ne 1) { throw 'Test-ApprovalFileLink was not found exactly once.' }
. ([scriptblock]::Create($function[0].Extent.Text))

function Assert-LinkDecision([string]$Label, [bool]$Expected, $Item) {
    $actual = Test-ApprovalFileLink $Item
    if ($actual -ne $Expected) { throw "$Label failed: expected $Expected, got $actual." }
    Write-Output "PASS: $Label"
}

$repoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..')).TrimEnd('\')
$repoPrefix = "$repoRoot\"
$localPrefix = [IO.Path]::GetFullPath((Join-Path $repoRoot 'local')).TrimEnd('\') + '\'
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-approval-link-test-" + [guid]::NewGuid().ToString('N'))
if ($tempRoot.StartsWith($repoPrefix, [StringComparison]::OrdinalIgnoreCase)) { throw 'The test directory must be outside the repository.' }
if ($tempRoot.StartsWith($localPrefix, [StringComparison]::OrdinalIgnoreCase)) { throw 'The test directory must be outside local\.' }

[void](New-Item -ItemType Directory -Path $tempRoot)
try {
    $normalFile = Join-Path $tempRoot 'normal.json'
    [IO.File]::WriteAllText($normalFile, '{}')
    Assert-LinkDecision 'normal file accepted' $false (Get-Item -LiteralPath $normalFile -Force)

    $cloudItem = [pscustomobject]@{
        Attributes = ([IO.FileAttributes]::Archive -bor [IO.FileAttributes]::ReparsePoint)
        LinkType = ''
        LinkTarget = ''
    }
    Assert-LinkDecision 'cloud-style reparse point without link metadata accepted' $false $cloudItem
    Assert-LinkDecision 'non-empty LinkTarget refused' $true ([pscustomobject]@{ LinkType = ''; LinkTarget = 'target' })
    Assert-LinkDecision 'SymbolicLink LinkType refused' $true ([pscustomobject]@{ LinkType = 'SymbolicLink'; LinkTarget = '' })
    Assert-LinkDecision 'Junction LinkType refused' $true ([pscustomobject]@{ LinkType = 'Junction'; LinkTarget = '' })

    $symbolicLink = Join-Path $tempRoot 'symbolic-link.json'
    try {
        New-Item -ItemType SymbolicLink -Path $symbolicLink -Target $normalFile -ErrorAction Stop | Out-Null
        Assert-LinkDecision 'symbolic link refused' $true (Get-Item -LiteralPath $symbolicLink -Force)
    } catch {
        if ($_.Exception.Message -match '(?i)privilege|access is denied|administrator|elevation') {
            Write-Output "SKIP: symbolic-link creation unavailable: $($_.Exception.Message)"
        } else {
            throw
        }
    }

    $junctionTarget = Join-Path $tempRoot 'junction-target'
    [void](New-Item -ItemType Directory -Path $junctionTarget)
    $junction = Join-Path $tempRoot 'junction'
    try {
        New-Item -ItemType Junction -Path $junction -Target $junctionTarget -ErrorAction Stop | Out-Null
        Assert-LinkDecision 'junction refused' $true (Get-Item -LiteralPath $junction -Force)
    } catch {
        if ($_.Exception.Message -match '(?i)privilege|access is denied|administrator|elevation') {
            Write-Output "SKIP: junction creation unavailable: $($_.Exception.Message)"
        } else {
            throw
        }
    }
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}
