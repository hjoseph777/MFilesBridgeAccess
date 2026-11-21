$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
# Offline tests for the Step 13b live-apply fix: implicit-class associations are written through the
# explicit admin list, not the effective list. Uses the real production functions from bridge-apply.ps1;
# only Get-ClassSnapshot and the COM collection factory are replaced. No vault access.
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
$script:checks = 0

function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

$tokens = $null
$parseErrors = $null
$applyAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'scripts\bridge-apply.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw 'bridge-apply.ps1 has syntax errors.' }
foreach ($name in @('New-BridgeError', 'Get-ClassAdminAssociationTarget', 'Set-ImplicitClassAssociations',
        'Test-ClassAssociationListsEqual', 'Test-ClassAssociationListShape', 'Get-JournalAssociationList', 'Get-CurrentRecord')) {
    $node = @($applyAst.FindAll({
        param($n)
        $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name
    }, $true))
    if ($node.Count -ne 1) { throw "Expected one production function named $name." }
    . ([scriptblock]::Create($node[0].Extent.Text))
}

function Get-ErrorCode([scriptblock]$Action) {
    try { & $Action; return '' } catch { return [string]$_.Exception.Data['Code'] }
}
function New-Pair([int]$Id, [bool]$Required) { return [pscustomobject]@{ propertyId = $Id; required = $Required } }

# Effective list of the live implicit class 50 before the apply (from the failed apply journal, IDs only).
$builtIn = @(@(0, 20, 25, 21, 23, 24, 89, 22) | ForEach-Object { New-Pair $_ $true }) + @(New-Pair 101 $false) +
    @(@(30, 31, 32) | ForEach-Object { New-Pair $_ $true })
$adminBefore = @(New-Pair 0 $true)
$added = New-Pair 1194 $false

# 1-5. Pure target computation.
$target = Get-ClassAdminAssociationTarget $adminBefore $builtIn (@($builtIn) + @($added))
Assert-Test 'apply target is the admin list plus the new property only' (
    $target.Count -eq 2 -and [int]$target[0].propertyId -eq 0 -and [bool]$target[0].required -and
    [int]$target[1].propertyId -eq 1194 -and -not [bool]$target[1].required)
Assert-Test 'apply target never contains a built-in effective-only property' (
    @($target | Where-Object { [int]$_.propertyId -in @(20, 21, 22, 23, 24, 25, 30, 31, 32, 89, 101) }).Count -eq 0)

$adminAfter = @(New-Pair 0 $true) + @($added)
$target = Get-ClassAdminAssociationTarget $adminAfter (@($builtIn) + @($added)) $builtIn
Assert-Test 'rollback target removes only the added property from the admin list' (
    $target.Count -eq 1 -and [int]$target[0].propertyId -eq 0)

Assert-Test 'removing a built-in property that is not an explicit association is refused' (
    (Get-ErrorCode { Get-ClassAdminAssociationTarget $adminBefore $builtIn @($builtIn | Where-Object { $_.propertyId -ne 25 }) }) -ceq 'E_UNSUPPORTED')
$flipped = @($builtIn | ForEach-Object { if ($_.propertyId -eq 101) { New-Pair 101 $true } else { $_ } })
Assert-Test 'changing a required flag is refused' (
    (Get-ErrorCode { Get-ClassAdminAssociationTarget $adminBefore $builtIn $flipped }) -ceq 'E_UNSUPPORTED')
Assert-Test 'adding a property already in the admin list but not effective is refused as stale' (
    (Get-ErrorCode { Get-ClassAdminAssociationTarget $adminAfter $builtIn (@($builtIn) + @($added)) }) -ceq 'E_PLAN_STALE')

# 6-7. Real Set-ImplicitClassAssociations against a fake vault: the written admin list is checked.
$script:effective = @($builtIn)
$script:adminObject = [pscustomobject]@{ ID = 50; AssociatedPropertyDefs = @([pscustomobject]@{ PropertyDef = 0; Required = $true }) }
$script:updates = [System.Collections.Generic.List[object]]::new()
function Get-ClassSnapshot($Vault, [int]$Id) {
    if ($Id -ne 50) { return $null }
    return [pscustomobject]@{ id = 50; name = 'ZZ_SPIKE_ImplicitClassType'; objectType = 140; associations = @($script:effective) }
}
function New-AssociatedPropertyDefsFromPairs($Pairs) {
    return ,@($Pairs | ForEach-Object { [pscustomobject]@{ PropertyDef = [int]$_.propertyId; Required = [bool]$_.required } })
}
$classOps = [pscustomobject]@{}
$classOps | Add-Member -MemberType ScriptMethod -Name GetObjectClassesAdmin -Value { param($typeId) if ($typeId -eq 140) { return , @($script:adminObject) } return , @() }
$classOps | Add-Member -MemberType ScriptMethod -Name UpdateObjectClassAdmin -Value {
    param($admin)
    $script:updates.Add(@($admin.AssociatedPropertyDefs | ForEach-Object { [int]$_.PropertyDef }))
}
$vault = [pscustomobject]@{ ClassOperations = $classOps }

Set-ImplicitClassAssociations $vault 140 50 (@($builtIn) + @($added))
Assert-Test 'apply writes exactly properties 0 and 1194 to the admin class' (
    $script:updates.Count -eq 1 -and (@($script:updates[0]) -join ',') -ceq '0,1194')

$script:effective = @($builtIn) + @($added)
$script:adminObject.AssociatedPropertyDefs = @([pscustomobject]@{ PropertyDef = 0; Required = $true }, [pscustomobject]@{ PropertyDef = 1194; Required = $false })
Set-ImplicitClassAssociations $vault 140 50 $builtIn
Assert-Test 'rollback restore writes only property 0 back to the admin class' (
    $script:updates.Count -eq 2 -and (@($script:updates[1]) -join ',') -ceq '0')

# 8. The failed live journal shape: the association was journaled but never added.
#    Rollback must see it as already absent so it can go on to the property and the type.
$script:effective = @($builtIn)
$partialEntry = [ordered]@{
    seq = 6; kind = 'implicitClassAssociation'; key = 'ZZ_SPIKE_ImplicitClassType/ZZ_SPIKE_ImplicitClassProperty'
    name = 'ZZ_SPIKE_ImplicitClassProperty'; vaultId = 50; rollback = $true; parentKind = 'objectType'; parentId = 140
    propertyId = 1194; required = $false
    associationsAdded = @([ordered]@{ propertyId = 1194; required = $false })
    associationsBefore = @($builtIn | ForEach-Object { [ordered]@{ propertyId = $_.propertyId; required = $_.required } })
}
Assert-Test 'a journaled association that was never added reads as absent (rollback reports W_ALREADY_ABSENT)' (
    $null -eq (Get-CurrentRecord $vault $partialEntry))

# 9. Production call sites still pass the effective target list (readback compares effective lists).
$setter = @($applyAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Set-ImplicitClassAssociations' }, $true))[0].Extent.Text
Assert-Test 'the setter edits the admin list through the target computation' (
    $setter -match 'Get-ClassAdminAssociationTarget' -and $setter -match 'AssociatedPropertyDefs\s*\|\s*ForEach-Object')

Write-Output "PASS: D58 Step 13b2 checks completed ($script:checks checks)."
