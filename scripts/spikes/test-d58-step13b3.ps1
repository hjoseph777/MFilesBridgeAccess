$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
$script:checks = 0

function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

function Get-ErrorCode([scriptblock]$Action) {
    try { & $Action; return '' } catch { return [string]$_.Exception.Data['Code'] }
}

function New-Pair([int]$Id, [bool]$Required) {
    return [pscustomobject]@{ propertyId = $Id; required = $Required }
}

$applyPath = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$tokens = $null
$parseErrors = $null
$applyAst = [System.Management.Automation.Language.Parser]::ParseFile($applyPath, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw 'bridge-apply.ps1 has syntax errors.' }
foreach ($name in @(
        'New-BridgeError', 'ConvertTo-PlanGuid', 'Test-ClassAssociationListsEqual', 'Test-ClassAssociationListShape', 'Get-JournalAssociationList',
        'Get-CurrentRecord', 'Get-RollbackTargets', 'Test-ImplicitClassAssociationGoesWithParentObjectType',
        'Invoke-Remove', 'Invoke-RollbackPlan', 'Add-RollbackSummary',
        'Get-GroupsOnlySpikeNames', 'Test-GroupsOnlyJournalScope'
    )) {
    $node = @($applyAst.FindAll({
        param($item)
        $item -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $item.Name -ceq $name
    }, $true))
    if ($node.Count -ne 1) { throw "Expected one production function named $name." }
    . ([scriptblock]::Create($node[0].Extent.Text))
}

$script:SystemPropertyIds = @(0, 20, 21, 22, 23, 24, 25, 30, 31, 32, 89, 101)
$script:ExpectedVaultName = 'testVault'
$script:ExpectedVaultGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'
$script:rollbackJournal = $null
$script:journal = $null
$script:state = $null
$script:vault = $null
$script:result = $null
$script:operations = $null
$script:confirmCalls = 0

function New-BuiltInAssociations {
    return @(
        (New-Pair 0 $true), (New-Pair 20 $true), (New-Pair 25 $true),
        (New-Pair 21 $true), (New-Pair 23 $true), (New-Pair 24 $true),
        (New-Pair 89 $true), (New-Pair 22 $true), (New-Pair 101 $false),
        (New-Pair 30 $true), (New-Pair 31 $true), (New-Pair 32 $true)
    )
}

function New-JournalFixture {
    $builtIns = @(New-BuiltInAssociations)
    return [ordered]@{
        planId = '5f2a8c31-7062-4e21-9809-73ec301b1e73'
        status = 'complete'
        vaultName = 'testVault'
        vaultGuid = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
        countsBefore = [ordered]@{ valueLists = 18; objectTypes = 7; properties = 95; classes = 7; workflows = 0 }
        entries = @(
            [ordered]@{
                seq = 1; kind = 'objectType'; key = 'ZZ_SPIKE_ImplicitClassType'; name = 'ZZ_SPIKE_ImplicitClassType'
                vaultId = 141; rollback = $true
            },
            [ordered]@{
                seq = 2; kind = 'implicitClass'; key = 'ZZ_SPIKE_ImplicitClassType'; name = 'ZZ_SPIKE_ImplicitClassType'
                vaultId = 51; rollback = $false; parentKind = 'objectType'; parentId = 141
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
            [ordered]@{
                seq = 5; kind = 'propertyDef'; key = 'ZZ_SPIKE_ImplicitClassProperty'
                name = 'ZZ_SPIKE_ImplicitClassProperty'; vaultId = 1197; rollback = $true
            },
            [ordered]@{
                seq = 6; kind = 'implicitClassAssociation'; key = 'ZZ_SPIKE_ImplicitClassType/ZZ_SPIKE_ImplicitClassProperty'
                name = 'ZZ_SPIKE_ImplicitClassProperty'; vaultId = 51; rollback = $true
                parentKind = 'objectType'; parentId = 141
                associationsAdded = @([ordered]@{ propertyId = 1197; required = $false })
                associationsBefore = @($builtIns | ForEach-Object {
                    [ordered]@{ propertyId = $_.propertyId; required = $_.required }
                })
            }
        )
    }
}

function Reset-FakeState {
    $script:journal = New-JournalFixture
    $script:state = @{
        typePresent = $true
        classPresent = $true
        classObjectType = 141
        associations = @(New-BuiltInAssociations) + @(New-Pair 1197 $false)
        properties = [System.Collections.Generic.Dictionary[int, object]]::new()
        counts = [ordered]@{ valueLists = 19; objectTypes = 8; properties = 98; classes = 8; workflows = 0 }
    }
    $script:state.properties[1195] = [pscustomobject]@{
        ID = 1195; Name = 'Owner (ZZ_SPIKE_ImplicitClassType)'; DataType = 9; ValueList = 141
    }
    $script:state.properties[1196] = [pscustomobject]@{
        ID = 1196; Name = 'ZZ_SPIKE_ImplicitClassType'; DataType = 10; ValueList = 141
    }
    $script:state.properties[1197] = [pscustomobject]@{
        ID = 1197; Name = 'ZZ_SPIKE_ImplicitClassProperty'; DataType = 1; ValueList = 0
    }
    $script:operations = [System.Collections.Generic.List[string]]::new()
    $script:confirmCalls = 0
    $script:rollbackJournal = $null
    $script:result = [ordered]@{
        command = 'rollback'; dryRun = $false; planId = ''; vault = ''
        startedAt = '2026-11-18T21:00:00.0000000Z'
        counts = [ordered]@{}; countsCheck = $null
        errors = [System.Collections.Generic.List[object]]::new()
        warnings = [System.Collections.Generic.List[object]]::new()
        items = [System.Collections.Generic.List[object]]::new()
        observations = [System.Collections.Generic.List[object]]::new()
        rollbackRemoved = [System.Collections.Generic.List[object]]::new()
        rollbackRemaining = [System.Collections.Generic.List[object]]::new()
        auditFolder = ''
    }
    $classOperations = [pscustomobject]@{}
    $classOperations | Add-Member -MemberType ScriptMethod -Name GetAllObjectClasses -Value {
        if ($script:state.classPresent) { return ,@([pscustomobject]@{ ID = 51; Name = 'ZZ_SPIKE_ImplicitClassType' }) }
        return ,@()
    }
    $classOperations | Add-Member -MemberType ScriptMethod -Name GetObjectClassesAdmin -Value {
        param($typeId)
        if ($script:state.classPresent -and $typeId -eq 141) {
            return ,@([pscustomobject]@{ ID = 51; Name = 'ZZ_SPIKE_ImplicitClassType' })
        }
        return ,@()
    }
    $propertyOperations = [pscustomobject]@{}
    $propertyOperations | Add-Member -MemberType ScriptMethod -Name GetPropertyDefsAdmin -Value {
        return ,@($script:state.properties.Values | Sort-Object ID | ForEach-Object {
            [pscustomobject]@{ PropertyDef = $_ }
        })
    }
    $propertyOperations | Add-Member -MemberType ScriptMethod -Name RemovePropertyDefAdmin -Value {
        param($id, $force, $updateType, $cascade, $other)
        if ($script:state.classPresent -and
            @($script:state.associations | Where-Object { [int]$_.propertyId -eq [int]$id }).Count -gt 0) {
            throw (New-BridgeError 'E_IN_USE' "Fake server refuses property $id while its class exists.")
        }
        if (-not $script:state.properties.Remove([int]$id)) { throw (New-BridgeError 'E_NOT_FOUND' "Property $id is absent.") }
        $script:state.counts.properties--
        $script:operations.Add("property:$id")
    }
    $objectTypeOperations = [pscustomobject]@{}
    $objectTypeOperations | Add-Member -MemberType ScriptMethod -Name GetObjectTypesAdmin -Value {
        if ($script:state.typePresent) {
            return ,@([pscustomobject]@{
                ObjectType = [pscustomobject]@{ ID = 141; NameSingular = 'ZZ_SPIKE_ImplicitClassType'; RealObjectType = $true }
            })
        }
        return ,@()
    }
    $objectTypeOperations | Add-Member -MemberType ScriptMethod -Name RemoveObjectTypeAdmin -Value {
        param($id)
        if ($id -ne 141 -or -not $script:state.typePresent) { throw (New-BridgeError 'E_NOT_FOUND' "Object type $id is absent.") }
        $script:state.typePresent = $false
        $script:state.classPresent = $false
        $script:state.associations = @()
        [void]$script:state.properties.Remove(1195)
        [void]$script:state.properties.Remove(1196)
        $script:state.counts.valueLists--
        $script:state.counts.objectTypes--
        $script:state.counts.classes--
        $script:state.counts.properties -= 2
        $script:operations.Add("objectType:$id")
    }
    $script:vault = [pscustomobject]@{
        ClassOperations = $classOperations
        PropertyDefOperations = $propertyOperations
        ObjectTypeOperations = $objectTypeOperations
    }
}

function Get-ClassSnapshot($Vault, [int]$Id) {
    if ($Id -ne 51 -or -not $script:state.classPresent) { return $null }
    return [pscustomobject]@{
        id = 51; name = 'ZZ_SPIKE_ImplicitClassType'; objectType = $script:state.classObjectType
        associations = @($script:state.associations)
    }
}

function Get-Journal($Id) { return $script:journal }
function Get-ProvisioningJournalEntries($Journal) { return @() }
function Assert-UserGroupRollbackGuard($Journal) {}
function Connect-BridgeVault { return @{ Vault = $script:vault } }
function Test-ConnectedVault($Vault, [string]$Target) { return $true }
function Get-Counts($Vault) { return [ordered]@{} + $script:state.counts }
function Get-JournalSha256($PlanId) { return 'fake-journal-hash' }
function Confirm-Write($Action, $PlanId, $Hash) { $script:confirmCalls++; return @{ approved = $true } }
function Save-Journal($Journal) { return 'offline-fake-journal' }
function Test-InUse($Vault, $Entry, $Journal) { return '' }

function Add-Error([string]$Code, [string]$Message, [string]$Where) {
    $script:result.errors.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}
function Add-Warning([string]$Code, [string]$Message, [string]$Where) {
    $script:result.warnings.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}
function Add-Item([string]$Kind, [string]$Key, [string]$Name, [string]$Action, [string]$Reason, $VaultId = $null) {
    $item = [ordered]@{ kind = $Kind; key = $Key; name = $Name; action = $Action; reason = $Reason }
    if ($null -ne $VaultId) { $item.vaultId = [int]$VaultId }
    $script:result.items.Add($item)
}

Reset-FakeState
$association = $script:journal.entries | Where-Object { $_.kind -ceq 'implicitClassAssociation' }
$targets = @(Get-RollbackTargets $script:journal)
Assert-Test '5f2a8c31 journal shape is a journal-owned implicit class association on a rollback-owned object type' (
    (Test-ImplicitClassAssociationGoesWithParentObjectType $script:vault $script:journal $association) -and
    @($script:journal.entries | Where-Object { $_.kind -ceq 'objectType' -and $_.rollback }).Count -eq 1 -and
    @($script:journal.entries | Where-Object { $_.kind -ceq 'propertyDef' -and $_.vaultId -eq 1197 -and $_.rollback }).Count -eq 1)

Reset-FakeState
$script:state.classObjectType = 999
$association = $script:journal.entries | Where-Object { $_.kind -ceq 'implicitClassAssociation' }
Assert-Test 'foreign class is refused' (
    (Get-ErrorCode { Test-ImplicitClassAssociationGoesWithParentObjectType $script:vault $script:journal $association }) -ceq 'E_NAME_CHECK')

Reset-FakeState
($script:journal.entries | Where-Object { $_.kind -ceq 'objectType' }).kind = 'unownedObjectType'
$association = $script:journal.entries | Where-Object { $_.kind -ceq 'implicitClassAssociation' }
Assert-Test 'object type not journal-owned is refused' (
    (Get-ErrorCode { Test-ImplicitClassAssociationGoesWithParentObjectType $script:vault $script:journal $association }) -ceq 'E_NOT_OURS')

Reset-FakeState
$typeEntry = $script:journal.entries | Where-Object { $_.kind -ceq 'objectType' }
$typeEntry.rollback = $false
$association = $script:journal.entries | Where-Object { $_.kind -ceq 'implicitClassAssociation' }
$staysCode = Get-ErrorCode { Test-ImplicitClassAssociationGoesWithParentObjectType $script:vault $script:journal $association }
$typeEntry.rollback = $true
$typeEntry.removedAt = '2026-11-18T20:00:00.0000000Z'
$markedRemovedCode = Get-ErrorCode { Test-ImplicitClassAssociationGoesWithParentObjectType $script:vault $script:journal $association }
Assert-Test 'class whose object type stays is refused' (
    $staysCode -ceq 'E_NOT_OURS' -and $markedRemovedCode -ceq 'E_PLAN_STALE')

Reset-FakeState
$script:state.associations = @(New-BuiltInAssociations) + @(New-Pair 1197 $true)
$association = $script:journal.entries | Where-Object { $_.kind -ceq 'implicitClassAssociation' }
Assert-Test 'required-flag mismatch is refused' (
    (Get-ErrorCode { Test-ImplicitClassAssociationGoesWithParentObjectType $script:vault $script:journal $association }) -ceq 'E_PLAN_STALE')

Reset-FakeState
$association = $script:journal.entries | Where-Object { $_.kind -ceq 'implicitClassAssociation' }
$association.associationsAdded = @([ordered]@{ propertyId = 25; required = $true })
Assert-Test 'built-in property is refused' (
    (Get-ErrorCode { Test-ImplicitClassAssociationGoesWithParentObjectType $script:vault $script:journal $association }) -ceq 'E_UNSUPPORTED')

Reset-FakeState
$targets = @(Get-RollbackTargets $script:journal)
$objectTypeIndex = [Array]::IndexOf([object[]]@($targets | ForEach-Object { $_.kind }), 'objectType')
$propertyIndex = [Array]::IndexOf([object[]]@($targets | ForEach-Object { $_.kind }), 'propertyDef')
Assert-Test 'parent object type target precedes its journaled property target' (
    $objectTypeIndex -ge 0 -and $propertyIndex -ge 0 -and $objectTypeIndex -lt $propertyIndex)

Reset-FakeState
Invoke-RollbackPlan $script:journal.planId $true
$associationItem = @($script:result.items | Where-Object {
    $_.kind -ceq 'implicitClassAssociation' -and $_.reason -ceq 'goes with parent object type'
})
$associationSummary = @($script:result.rollbackRemoved | Where-Object {
    $_.kind -ceq 'implicitClassAssociation' -and $_.reason -ceq 'goes with parent object type'
})
Assert-Test 'rollback returns all tracked counts to countsBefore' (
    $script:journal.status -ceq 'rolledBack' -and
    $script:result.errors.Count -eq 0 -and
    $script:result.countsCheck.match -and
    $associationItem.Count -eq 1 -and $associationSummary.Count -eq 1 -and
    $script:state.counts.valueLists -eq 18 -and $script:state.counts.objectTypes -eq 7 -and
    $script:state.counts.properties -eq 95 -and $script:state.counts.classes -eq 7)

Reset-FakeState
$propertyEntry = $script:journal.entries | Where-Object { $_.kind -ceq 'propertyDef' }
$directDeleteFailed = $false
try { Invoke-Remove $script:vault $propertyEntry } catch { $directDeleteFailed = $true }
Invoke-RollbackPlan $script:journal.planId $true
Assert-Test 'property delete fails while class exists and rollback avoids it by removing the object type first' (
    $directDeleteFailed -and
    ($script:operations -join ',') -ceq 'objectType:141,property:1197' -and
    $script:result.errors.Count -eq 0)

$operationsBeforeRerun = $script:operations.Count
$confirmationsBeforeRerun = $script:confirmCalls
$countsBeforeRerun = [ordered]@{
    valueLists = $script:state.counts.valueLists
    objectTypes = $script:state.counts.objectTypes
    properties = $script:state.counts.properties
    classes = $script:state.counts.classes
}
$script:result = [ordered]@{
    command = 'rollback'; dryRun = $false; planId = ''; vault = ''
    startedAt = '2026-11-18T21:01:00.0000000Z'
    counts = [ordered]@{}; countsCheck = $null
    errors = [System.Collections.Generic.List[object]]::new()
    warnings = [System.Collections.Generic.List[object]]::new()
    items = [System.Collections.Generic.List[object]]::new()
    observations = [System.Collections.Generic.List[object]]::new()
    rollbackRemoved = [System.Collections.Generic.List[object]]::new()
    rollbackRemaining = [System.Collections.Generic.List[object]]::new()
    auditFolder = ''
}
Invoke-RollbackPlan $script:journal.planId $true
Assert-Test 're-running the rolled-back journal performs no write' (
    $script:journal.status -ceq 'rolledBack' -and $script:operations.Count -eq $operationsBeforeRerun -and
    $script:confirmCalls -eq $confirmationsBeforeRerun -and
    $script:state.counts.valueLists -eq $countsBeforeRerun.valueLists -and
    $script:state.counts.objectTypes -eq $countsBeforeRerun.objectTypes -and
    $script:state.counts.properties -eq $countsBeforeRerun.properties -and
    $script:state.counts.classes -eq $countsBeforeRerun.classes)

Write-Output "PASS: D58 Step 13b3 completed ($script:checks checks)."
