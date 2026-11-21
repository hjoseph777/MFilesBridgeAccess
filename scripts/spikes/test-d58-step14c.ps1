$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:testScriptRoot = Join-Path $repoRoot 'scripts'
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
$script:checks = 0
$script:WorkflowKinds = @('workflow', 'state', 'transition', 'automaticState', 'automaticTransition')
$script:DataTypes = @{ Text = 1; Integer = 2; Floating = 3; Date = 5; Timestamp = 7; Boolean = 8; Lookup = 9; MultiSelectLookup = 10; MultiLineText = 13 }

function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

function Import-ProductionFunctions([string]$Path, [string[]]$Names) {
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) { throw "Syntax errors in $Path." }
    $functions = [System.Collections.Generic.List[scriptblock]]::new()
    foreach ($name in $Names) {
        $found = @($ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($found.Count -ne 1) { throw "Expected one production function named $name in $Path." }
        $source = $found[0].Extent.Text.Replace('$PSScriptRoot', '$script:testScriptRoot')
        $functions.Add([scriptblock]::Create($source))
    }
    return [pscustomobject]@{ ast = $ast; functions = $functions }
}

$applyPath = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$importedFunctions = Import-ProductionFunctions $applyPath @(
    'Get-Aliases', 'Get-EntryAlias', 'Test-AliasReadback', 'Test-Readback', 'Get-ClassSnapshot',
    'Test-ClassAssociationListsEqual', 'Test-ClassAssociationListShape', 'Get-JournalAssociationList', 'Get-CurrentRecord',
    'Test-ReadbackEntryRemovedWithParent', 'Invoke-Readback'
)
$applyAst = $importedFunctions.ast
foreach ($function in $importedFunctions.functions) { . $function }
$finishFunction = @($applyAst.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Finish-Result'
}, $true))
if ($finishFunction.Count -ne 1) { throw 'Expected one production function named Finish-Result.' }
$finishSource = $finishFunction[0].Extent.Text

function Add-Error([string]$Code, [string]$Message, [string]$Where) {
    $script:result.errors.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

function New-Pair([int]$Id, [bool]$Required) {
    return [pscustomobject]@{ propertyId = $Id; required = $Required }
}

function New-BuiltInAssociations {
    return @(
        (New-Pair 0 $true), (New-Pair 20 $true), (New-Pair 25 $true),
        (New-Pair 21 $true), (New-Pair 23 $true), (New-Pair 24 $true),
        (New-Pair 89 $true), (New-Pair 22 $true), (New-Pair 101 $false),
        (New-Pair 30 $true), (New-Pair 31 $true), (New-Pair 32 $true)
    )
}

function New-JournalFixture([string]$Status) {
    $builtIns = @(New-BuiltInAssociations)
    $objectType = [ordered]@{
        seq = 1; kind = 'objectType'; key = 'ZZ_SPIKE_ImplicitClassType'; name = 'ZZ_SPIKE_ImplicitClassType'
        vaultId = 141; rollback = $true
    }
    $property = [ordered]@{
        seq = 5; kind = 'propertyDef'; key = 'ZZ_SPIKE_ImplicitClassProperty'
        name = 'ZZ_SPIKE_ImplicitClassProperty'; vaultId = 1197; rollback = $true
    }
    $association = [ordered]@{
        seq = 6; kind = 'implicitClassAssociation'; key = 'ZZ_SPIKE_ImplicitClassType/ZZ_SPIKE_ImplicitClassProperty'
        name = 'ZZ_SPIKE_ImplicitClassProperty'; vaultId = 51; rollback = $true
        parentKind = 'objectType'; parentId = 141
        associationsAdded = @([ordered]@{ propertyId = 1197; required = $false })
        associationsBefore = @($builtIns | ForEach-Object {
            [ordered]@{ propertyId = [int]$_.propertyId; required = [bool]$_.required }
        })
    }
    if ($Status -ceq 'rolledBack') {
        $objectType.removedAt = '2026-11-19T14:00:00.0000000Z'
        $property.removedAt = '2026-11-19T14:00:00.0000000Z'
        $association.removedAt = '2026-11-19T14:00:00.0000000Z'
    }
    return [ordered]@{
        planId = '5f2a8c31-7062-4e21-9809-73ec301b1e73'
        status = $Status
        entries = @(
            $objectType,
            [ordered]@{
                seq = 2; kind = 'implicitClass'; key = 'ZZ_SPIKE_ImplicitClassType'
                name = 'ZZ_SPIKE_ImplicitClassType'; vaultId = 51; rollback = $false
                parentKind = 'objectType'; parentId = 141
            },
            [ordered]@{
                seq = 3; kind = 'ownerPropertyDef'; key = 'Owner (ZZ_SPIKE_ImplicitClassType)'
                name = 'Owner (ZZ_SPIKE_ImplicitClassType)'; vaultId = 1195; rollback = $false
                parentKind = 'objectType'; parentId = 141
            },
            [ordered]@{
                seq = 4; kind = 'implicitPropertyDef'; key = 'ZZ_SPIKE_ImplicitClassType'
                name = 'ZZ_SPIKE_ImplicitClassType'; vaultId = 1196; rollback = $false
                parentKind = 'objectType'; parentId = 141
            },
            $property,
            $association
        )
    }
}

function Add-FakeProperty([int]$Id, [string]$Name, [int]$DataType, [int]$ValueList) {
    $script:state.properties[$Id] = [pscustomobject]@{
        ID = $Id; Name = $Name; DataType = $DataType; ValueList = $ValueList
    }
}

function Reset-FakeVault {
    $script:state = @{
        typePresent = $true
        classPresent = $true
        properties = [System.Collections.Generic.Dictionary[int, object]]::new()
        associations = @(New-BuiltInAssociations) + @(New-Pair 1197 $false)
    }
    Add-FakeProperty 1195 'Owner (ZZ_SPIKE_ImplicitClassType)' 9 141
    Add-FakeProperty 1196 'ZZ_SPIKE_ImplicitClassType' 10 141
    Add-FakeProperty 1197 'ZZ_SPIKE_ImplicitClassProperty' 1 0
    $classOperations = [pscustomobject]@{}
    $classOperations | Add-Member ScriptMethod GetAllObjectClasses {
        if ($script:state.classPresent) {
            return ,@([pscustomobject]@{ ID = 51; Name = 'ZZ_SPIKE_ImplicitClassType'; ObjectType = 141 })
        }
        return ,@()
    }
    $classOperations | Add-Member ScriptMethod GetObjectClass {
        param($Id)
        if ($Id -ne 51 -or -not $script:state.classPresent) { return $null }
        $pairs = @($script:state.associations | ForEach-Object {
            [pscustomobject]@{ PropertyDef = [int]$_.propertyId; Required = [bool]$_.required }
        })
        return [pscustomobject]@{
            Name = 'ZZ_SPIKE_ImplicitClassType'; ObjectType = 141; Workflow = 0
            ForceWorkflow = $false; NamePropertyDef = 0; AssociatedPropertyDefs = $pairs
        }
    }
    $classOperations | Add-Member ScriptMethod GetObjectClassAdmin {
        param($Id)
        return [pscustomobject]@{ SemanticAliases = [pscustomobject]@{ Value = '' } }
    }
    $propertyOperations = [pscustomobject]@{}
    $propertyOperations | Add-Member ScriptMethod GetPropertyDefsAdmin {
        return ,@($script:state.properties.Values | Sort-Object ID | ForEach-Object {
            [pscustomobject]@{ PropertyDef = $_ }
        })
    }
    $propertyOperations | Add-Member ScriptMethod GetPropertyDefAdmin {
        param($Id)
        if (-not $script:state.properties.ContainsKey([int]$Id)) { return $null }
        return [pscustomobject]@{ PropertyDef = $script:state.properties[[int]$Id] }
    }
    $objectTypeOperations = [pscustomobject]@{}
    $objectTypeOperations | Add-Member ScriptMethod GetObjectTypesAdmin {
        if ($script:state.typePresent) {
            $type = [pscustomobject]@{
                ID = 141; NameSingular = 'ZZ_SPIKE_ImplicitClassType'; NamePlural = 'ZZ_SPIKE_ImplicitClassTypes'
                RealObjectType = $true; External = $false; DefaultPropertyDef = 1196; OwnerPropertyDef = 1195
            }
            return ,@([pscustomobject]@{ ObjectType = $type })
        }
        return ,@()
    }
    $objectTypeOperations | Add-Member ScriptMethod GetObjectTypeAdmin {
        param($Id)
        if ($Id -ne 141 -or -not $script:state.typePresent) { return $null }
        return [pscustomobject]@{
            ObjectType = [pscustomobject]@{
                ID = 141; NameSingular = 'ZZ_SPIKE_ImplicitClassType'; NamePlural = 'ZZ_SPIKE_ImplicitClassTypes'
                RealObjectType = $true; External = $false; DefaultPropertyDef = 1196; OwnerPropertyDef = 1195
            }
            SemanticAliases = [pscustomobject]@{ Value = '' }
        }
    }
    $script:vault = [pscustomobject]@{
        ClassOperations = $classOperations
        PropertyDefOperations = $propertyOperations
        ObjectTypeOperations = $objectTypeOperations
    }
    $script:work = @(
        [pscustomobject]@{
            kind = 'objectType'; key = 'ZZ_SPIKE_ImplicitClassType'
            entry = [ordered]@{ plural = 'ZZ_SPIKE_ImplicitClassTypes'; alias = '' }
        },
        [pscustomobject]@{
            kind = 'propertyDef'; key = 'ZZ_SPIKE_ImplicitClassProperty'
            entry = [ordered]@{ dataType = 'Text' }
        }
    )
}

function Set-FullyRemovedState {
    $script:state.typePresent = $false
    $script:state.classPresent = $false
    $script:state.properties.Clear()
    $script:state.associations = @()
}

function Reset-ReadbackResult([string]$Status) {
    $script:journal = New-JournalFixture $Status
    $script:result = [ordered]@{
        errors = [System.Collections.Generic.List[object]]::new()
        readback = [System.Collections.Generic.List[object]]::new()
    }
}

function Invoke-FakeReadback {
    Invoke-Readback $script:vault $script:journal $script:work @{}
    $script:result.ok = $script:result.errors.Count -eq 0
}

function Get-FinishResultExitCode([int]$ErrorCount) {
    $directory = Join-Path ([IO.Path]::GetTempPath()) ("d58-step14c-finish-" + [guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $directory -Force)
    try {
        $scriptPath = Join-Path $directory 'finish-result.ps1'
        $finishTest = @(
            '$ErrorActionPreference = ''Stop'''
            '$result = [ordered]@{ command = ''readback''; ok = $false; errors = [System.Collections.Generic.List[object]]::new() }'
            "for (`$i = 0; `$i -lt $ErrorCount; `$i++) { `$result.errors.Add([ordered]@{ code = 'E_READBACK' }) }"
            '$Json = $true'
            $finishSource
            'Finish-Result'
        ) -join "`r`n"
        Set-Content -LiteralPath $scriptPath -Value $finishTest -Encoding utf8NoBOM
        $output = & (Get-Command pwsh).Source -NoProfile -File $scriptPath 2>&1
        $exitCode = $LASTEXITCODE
        $payload = (($output -join "`n") | ConvertFrom-Json -AsHashtable)
        return [pscustomobject]@{ exitCode = $exitCode; ok = [bool]$payload.ok }
    } finally {
        Remove-Item -LiteralPath $directory -Recurse -Force
    }
}

Reset-FakeVault
Set-FullyRemovedState
Reset-ReadbackResult 'rolledBack'
Invoke-FakeReadback
$withParent = @($script:result.readback | Where-Object { $_.status -ceq 'removed with parent' })
$finish = Get-FinishResultExitCode 0
Assert-Test 'rolledBack journal with all items gone succeeds and reports three automatic items removed with parent' (
    $script:result.ok -and $script:result.errors.Count -eq 0 -and
    $withParent.Count -eq 3 -and $finish.ok -and $finish.exitCode -eq 0)

Reset-FakeVault
Set-FullyRemovedState
Add-FakeProperty 1196 'ZZ_SPIKE_ImplicitClassType' 10 141
Reset-ReadbackResult 'rolledBack'
Invoke-FakeReadback
$automaticMismatch = @($script:result.readback | Where-Object {
    $_.kind -ceq 'implicitPropertyDef' -and $_.status -ceq 'mismatch'
})
Assert-Test 'rolledBack journal with an automatic item still present reports mismatch' (
    -not $script:result.ok -and $automaticMismatch.Count -eq 1 -and $script:result.errors.Count -eq 1)

Reset-FakeVault
Set-FullyRemovedState
Add-FakeProperty 1197 'ZZ_SPIKE_ImplicitClassProperty' 1 0
Reset-ReadbackResult 'rolledBack'
Invoke-FakeReadback
$ordinaryMismatch = @($script:result.readback | Where-Object {
    $_.kind -ceq 'propertyDef' -and $_.status -ceq 'mismatch'
})
Assert-Test 'rolledBack journal with an ordinary item still present reports mismatch' (
    -not $script:result.ok -and $ordinaryMismatch.Count -eq 1 -and $script:result.errors.Count -eq 1)

Reset-FakeVault
[void]$script:state.properties.Remove(1196)
Reset-ReadbackResult 'complete'
Invoke-FakeReadback
$completeMismatch = @($script:result.readback | Where-Object {
    $_.kind -ceq 'implicitPropertyDef' -and $_.status -ceq 'mismatch'
})
Assert-Test 'complete journal with a missing automatic item remains a mismatch' (
    -not $script:result.ok -and $completeMismatch.Count -eq 1 -and $script:result.errors.Count -eq 1)

Write-Output "D58 Step 14c: $script:checks checks passed. Offline only."
