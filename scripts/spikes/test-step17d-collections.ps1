$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $root 'scripts\_mfiles-common.ps1')

function Import-Functions([string]$Path, [string[]]$Names) {
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    if ($errors.Count -ne 0) { throw "Parse errors in $Path." }
    foreach ($name in $Names) {
        $found = @($ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($found.Count -ne 1) { throw "Function $name not found exactly once." }
        . ([scriptblock]::Create($found[0].Extent.Text.Replace("function $name", "function script:$name")))
    }
}

function Assert-Test([string]$Name, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Name" }
    Write-Output "PASS: $Name"
}

Import-Functions (Join-Path $root 'scripts\bridge-plan.ps1') @('Assert-FailedCheckerErrors')
Import-Functions (Join-Path $root 'scripts\bridge-apply.ps1') @(
    'Test-ClassAssociationListShape', 'Test-ClassAssociationListsEqual', 'Test-ClassReadback'
)

foreach ($case in @(
    @{ name = 'absent'; value = @{ ok = $false } },
    @{ name = 'null'; value = @{ ok = $false; errors = $null } },
    @{ name = 'empty'; value = @{ ok = $false; errors = @() } },
    @{ name = 'null item'; value = @{ ok = $false; errors = @($null) } },
    @{ name = 'malformed item'; value = @{ ok = $false; errors = @(@{ code = 'E' }) } }
)) {
    $threw = $false
    try { Assert-FailedCheckerErrors $case.value } catch { $threw = $true }
    Assert-Test "checker error list $($case.name) fails explicitly" $threw
}
$validError = @{ code = 'E_SCHEMA'; message = 'invalid'; where = 'blueprint' }
Assert-FailedCheckerErrors @{ ok = $false; errors = @($validError) }
Assert-Test 'checker valid error accepted' $true

$one = @([pscustomobject]@{ propertyId = 42; required = $true })
Assert-Test 'equal empty associations' (Test-ClassAssociationListsEqual @() @())
Assert-Test 'equal singleton associations' (Test-ClassAssociationListsEqual $one $one)
Assert-Test 'null association array refused' (-not (Test-ClassAssociationListsEqual $null $null))
Assert-Test 'null association element refused' (-not (Test-ClassAssociationListsEqual @($null) @($null)))
Assert-Test 'missing association property refused' (-not (Test-ClassAssociationListsEqual @(@{ required = $true }) @(@{ required = $true })))

$script:snapshot = [pscustomobject]@{
    name = 'ZZ_SPIKE_Class'; aliases = @(); objectType = 1; workflow = 0
    forceWorkflow = $false; namePropertyDef = 0; associations = @()
}
function Get-ClassSnapshot($Vault, [int]$Id) { return $script:snapshot }
function Get-EntryAlias($Entry) { return '' }
function Add-Warning($Code, $Message, $Where) { throw "Unexpected warning: $Message" }
$script:SystemPropertyIds = @(0)
$entry = @{ vaultId = 1; name = 'ZZ_SPIKE_Class'; objectTypeId = 1; workflowId = 0
    forceWorkflow = $false; namePropertyDef = 0; associations = @() }
$work = @{ entry = @{ properties = @() } }
Assert-Test 'empty class association readback accepted' ((Test-ClassReadback $null $entry $work) -ceq '')
$nullListEntry = $entry.Clone()
$nullListEntry.associations = $null
$nullItemEntry = $entry.Clone()
$nullItemEntry.associations = @($null)
foreach ($case in @(
    @{ name = 'absent'; value = @{ vaultId = 1; name = 'ZZ_SPIKE_Class'; objectTypeId = 1; workflowId = 0; forceWorkflow = $false; namePropertyDef = 0 } },
    @{ name = 'null'; value = $nullListEntry },
    @{ name = 'null item'; value = $nullItemEntry }
)) {
    Assert-Test "class journal $($case.name) refused" ((Test-ClassReadback $null $case.value $work) -ceq 'journal associations are malformed')
}
$entry.associations = @(@{ name = 'ZZ_SPIKE_Property'; propertyId = 42; required = $true })
$work.entry.properties = @(@{ name = 'ZZ_SPIKE_Property'; required = $true })
$script:snapshot.associations = $one
Assert-Test 'singleton class association readback accepted' ((Test-ClassReadback $null $entry $work) -ceq '')
$script:snapshot.associations = @($null)
Assert-Test 'null snapshot association refused' ((Test-ClassReadback $null $entry $work) -ceq 'class associations are malformed')
Write-Output 'PASS: Step 17d collection fixes'
