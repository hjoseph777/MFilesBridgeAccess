$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\_mfiles-common.ps1"
$planner = Join-Path $PSScriptRoot '..\bridge-plan.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($planner, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw 'Planner has syntax errors.' }
foreach ($name in @('Add-Error', 'Add-Warning', 'Add-ImplicitItems', 'Add-ImplicitClassAssociationDecisions', 'Find-Records', 'Get-Mode', 'Get-ValueRecords', 'Get-ValueCandidates', 'Add-Decision', 'Get-RecordDefinition', 'Get-ComparisonReason', 'Test-NameSet', 'Get-GeneratedNames', 'Get-GeneratedId', 'Test-GeneratedName')) {
    $functions = @($ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
    }, $true))
    if ($functions.Count -ne 1) { throw "Expected one function named '$name'." }
    . ([scriptblock]::Create($functions[0].Extent.Text))
}

$result = @{
    items = [System.Collections.Generic.List[object]]::new()
    errors = [System.Collections.Generic.List[object]]::new()
    warnings = [System.Collections.Generic.List[object]]::new()
}
$failures = [System.Collections.Generic.List[string]]::new()
function Assert-Decision([string]$Label, $Decision, [string]$Action, [string]$Reason) {
    if ($Decision.item.action -cne $Action -or ($Reason -and $Decision.item.reason -cne $Reason)) {
        $failures.Add("$Label expected $Action/$Reason, got $($Decision.item.action)/$($Decision.item.reason)")
    } else {
        Write-Output "PASS: $Label -> $($Decision.item.action) ($($Decision.item.reason))"
    }
}

# Regression: values of a value list that the plan creates (no vault record).
$parent = [ordered]@{ kind = 'valueList'; key = 'Region'; action = 'create' }
$resolved = @{ 'valueList:Region' = $parent }
$values = Get-ValueCandidates $null $null
try {
    $decision = Add-Decision 'value' @{ name = 'APAC'; source = 'Extracted' } $values $null $resolved 'Region' 'create'
    Assert-Decision 'value of a created list' $decision 'create' 'No name or alias match.'
} catch {
    $failures.Add("value of a created list threw: $($_.Exception.Message)")
}
try {
    $decision = Add-Decision 'value' @{ name = 'EMEA'; source = 'Extracted' } $null $null $resolved 'Region' 'create'
    Assert-Decision 'null record set' $decision 'create' 'No name or alias match.'
} catch {
    $failures.Add("null record set threw: $($_.Exception.Message)")
}

# Matching: case-insensitive and trimmed; a case-only difference is a conflict, never a create.
$typeRecord = [pscustomobject]@{ kind = 'objectType'; id = 5; name = 'Contact person'; aliases = @(); builtIn = $false; admin = $null }
Assert-Decision 'case-only, reuse' (Add-Decision 'objectType' @{ name = 'Contact Person'; mode = 'reuse' } @($typeRecord) $null @{}) 'refuse' 'differs only in case'
Assert-Decision 'case-only, create' (Add-Decision 'objectType' @{ name = 'CONTACT PERSON'; mode = 'create'; alias = 'Example.ContactPerson' } @($typeRecord) $null @{}) 'refuse' 'differs only in case'
Assert-Decision 'case-only, reuse-or-create' (Add-Decision 'objectType' @{ name = ' contact person '; alias = 'Example.ContactPerson' } @($typeRecord) $null @{}) 'refuse' 'differs only in case'
Assert-Decision 'exact name, create' (Add-Decision 'objectType' @{ name = ' Contact person '; mode = 'create'; alias = 'X.Y' } @($typeRecord) $null @{}) 'refuse' ''
Assert-Decision 'no match, create' (Add-Decision 'objectType' @{ name = 'Vendor'; mode = 'create'; alias = 'Example.Vendor' } @($typeRecord) $null @{}) 'create' 'No name or alias match.'

# Class comparison on the effective associations (GetObjectClass): blueprint-owned associations only,
# explicit system list ignored, extra non-system association is warning W_EXTRA_PROPERTY in every mode (decision G).
function New-MockAssociation([int]$Id, [bool]$Required) { [pscustomobject]@{ PropertyDef = $Id; Required = $Required } }
$systemAssociations = @(0, 20, 21, 22, 23, 24, 25, 89, 30, 31, 32 | ForEach-Object { New-MockAssociation $_ $true }) + @(New-MockAssociation 101 $false)
$script:effective = @()
$classOps = [pscustomobject]@{}
$classOps | Add-Member ScriptMethod GetObjectClass { param($id) [pscustomobject]@{ ObjectType = 0; Workflow = 0; ForceWorkflow = $false; AssociatedPropertyDefs = $script:effective } }
$classOps | Add-Member ScriptMethod GetObjectClassAdmin { param($id) throw 'GetObjectClassAdmin must not be used for class comparison.' }
$mockVault = [pscustomobject]@{ ClassOperations = $classOps }
$classRecord = [pscustomobject]@{ kind = 'class'; id = 7; name = 'Vendor'; aliases = @(); builtIn = $false; admin = $null }
$classResolved = @{
    'objectType:Document' = [ordered]@{ action = 'reuse'; vaultId = 0 }
    'propertyDef:Vendor Number' = [ordered]@{ action = 'reuse'; vaultId = 1050 }
}
function Test-Class([string]$Label, $Effective, $Properties, [string]$Action, [string]$Reason, [string]$Mode = 'reuse', [string]$Warning = '') {
    $script:effective = @($systemAssociations) + @($Effective)
    $entry = [ordered]@{ name = 'Vendor'; mode = $Mode; objectType = 'Document'; properties = @($Properties); workflow = $null; workflowMode = 'default' }
    $result.warnings.Clear()
    try {
        Assert-Decision $Label (Add-Decision 'class' $entry @($classRecord) $mockVault $classResolved) $Action $Reason
    } catch { $failures.Add("$Label threw: $($_.Exception.Message)") }
    $codes = (@($result.warnings | ForEach-Object { "$($_.code): $($_.message)" })) -join '; '
    if ($codes -cne $Warning) { $failures.Add("$Label expected warnings '$Warning', got '$codes'") }
}
$vendorNumberRequired = [ordered]@{ name = 'Vendor Number'; required = $true }
Test-Class 'class association present, same flag' @(New-MockAssociation 1050 $true) @($vendorNumberRequired) 'reuse' 'Name and definition are compatible.'
Test-Class 'class association wrong required flag' @(New-MockAssociation 1050 $false) @($vendorNumberRequired) 'refuse' "Class property 'Vendor Number' required flag differs."
Test-Class 'class association missing' @() @($vendorNumberRequired) 'refuse' "Class property 'Vendor Number' is missing on the class."
Test-Class 'class extra user-defined association, reuse' @((New-MockAssociation 1050 $true), (New-MockAssociation 1051 $false)) @($vendorNumberRequired) 'reuse' 'Name and definition are compatible.' 'reuse' 'W_EXTRA_PROPERTY: extra property on class (1051)'
Test-Class 'class extra user-defined association, reuse-or-create' @((New-MockAssociation 1050 $true), (New-MockAssociation 1051 $false)) @($vendorNumberRequired) 'reuse' 'Name and definition are compatible.' 'reuse-or-create' 'W_EXTRA_PROPERTY: extra property on class (1051)'
Test-Class 'class with system properties only' @() @() 'reuse' 'Name and definition are compatible.'

# Decision F: implicit class and property of an object type.
$implicitInventory = @{
    class = @([pscustomobject]@{ kind = 'class'; id = 12; name = 'Partner'; aliases = @(); admin = [pscustomobject]@{ ObjectType = 107 } })
    propertyDef = @(
        [pscustomobject]@{ kind = 'propertyDef'; id = 1100; name = 'Partner'; aliases = @(); admin = [pscustomobject]@{ PropertyDef = [pscustomobject]@{ ValueList = 107 } } },
        [pscustomobject]@{ kind = 'propertyDef'; id = 1101; name = 'Partner'; aliases = @(); admin = [pscustomobject]@{ PropertyDef = [pscustomobject]@{ ValueList = 5 } } },
        [pscustomobject]@{ kind = 'propertyDef'; id = 1103; name = 'Partner'; aliases = @(); admin = [pscustomobject]@{ PropertyDef = [pscustomobject]@{ ValueList = 107 } } })
}
function New-TypeRecord($TypeId, [int]$DefaultId = 0, [int]$OwnerId = 0) {
    if ($null -eq $TypeId) { return $null }
    return [pscustomobject]@{ id = $TypeId; admin = [pscustomobject]@{ ObjectType = [pscustomobject]@{ DefaultPropertyDef = $DefaultId; OwnerPropertyDef = $OwnerId } } }
}
function Test-Implicit([string]$Label, [string]$TypeName, [string]$TypeAction, $TypeId, [string]$Expected, [string]$Warning = '', [int]$DefaultId = 0) {
    $result.warnings.Clear()
    $typeDecision = [pscustomobject]@{ item = [ordered]@{ action = $TypeAction }; record = (New-TypeRecord $TypeId $DefaultId) }
    $implicitResolved = @{}
    try {
        $items = @(Add-ImplicitItems @{ name = $TypeName } $typeDecision $implicitInventory $implicitResolved)
        $got = (@($items | ForEach-Object { "$($_.item.kind)=$($_.item.action)/$($_.item.vaultId)" })) -join ', '
        $resolvedKeys = (@($implicitResolved.Keys | Sort-Object)) -join ', '
        $codes = (@($result.warnings | ForEach-Object { $_.code })) -join ', '
        if ($got -cne $Expected -or $codes -cne $Warning -or $items.Count -ne $implicitResolved.Count) {
            $failures.Add("$Label expected '$Expected' warnings '$Warning', got '$got' warnings '$codes' resolved '$resolvedKeys'")
        } else { Write-Output "PASS: $Label -> $got $codes" }
    } catch { $failures.Add("$Label threw: $($_.Exception.Message)") }
}
Test-Implicit 'implicit items of a created type' 'Vendor' 'create' $null 'propertyDef=implicit/, class=implicit/'
Test-Implicit 'implicit items of a reused type (DefaultPropertyDef by ID)' 'partner' 'reuse' 107 'propertyDef=reuse/1100, class=reuse/12' '' 1100
Test-Implicit 'reused type: property chosen by DefaultPropertyDef ID, not by name' 'partner' 'reuse' 107 'propertyDef=reuse/1103, class=reuse/12' '' 1103
Test-Implicit 'implicit items missing on a reused type' 'Other' 'reuse' 108 '' 'W_IMPLICIT_MISSING, W_IMPLICIT_MISSING'
Test-Implicit 'no implicit items for a refused type' 'Vendor' 'refuse' $null ''
$declaredItems = @(Add-ImplicitItems @{ name = 'Partner' } ([pscustomobject]@{ item = [ordered]@{ action = 'reuse' }; record = (New-TypeRecord 107 1100) }) $implicitInventory @{} @{ 'class:Partner' = $true })
if (($declaredItems | ForEach-Object { $_.item.kind }) -join ',' -cne 'propertyDef') { $failures.Add('explicit class declaration did not take precedence over the implicit class') }
else { Write-Output 'PASS: explicit declaration takes precedence -> propertyDef only' }
$omittedAssociations = @(Add-ImplicitClassAssociationDecisions @{ name = 'Vendor' } ([pscustomobject]@{ item = [ordered]@{ action = 'create' } }) @{})
if ($omittedAssociations.Count -ne 0) { $failures.Add('omitted implicitClassProperties field produced plan decisions') }
else { Write-Output 'PASS: omitted implicitClassProperties field produces no plan decisions' }

# Implicit-class properties can be planned only for a newly created type and a resolved declared property.
$associationResults = @(Add-ImplicitClassAssociationDecisions @{ name = 'Vendor'; implicitClassProperties = @(
    @{ name = 'Invoice Number'; required = $true }, @{ name = 'Region' }
) } ([pscustomobject]@{ item = [ordered]@{ action = 'create' } }) @{
    'propertyDef:Invoice Number' = [ordered]@{ action = 'create' }
    'propertyDef:Region' = [ordered]@{ action = 'reuse' }
})
if ($associationResults.Count -ne 2 -or @($associationResults | Where-Object { $_.item.action -cne 'create' }).Count -ne 0 -or
    -not $associationResults[0].item.required -or $associationResults[1].item.required) {
    $failures.Add('created type associations were not planned with required defaults')
} else { Write-Output 'PASS: created type associations use resolved properties and default required=false' }
$result.errors.Clear()
$reusedAssociation = @(Add-ImplicitClassAssociationDecisions @{ name = 'Vendor'; implicitClassProperties = @(@{ name = 'Invoice Number' }) } `
    ([pscustomobject]@{ item = [ordered]@{ action = 'reuse' } }) @{ 'propertyDef:Invoice Number' = [ordered]@{ action = 'reuse' } })
if ($reusedAssociation.Count -ne 1 -or $reusedAssociation[0].item.action -cne 'refuse' -or
    @($result.errors | Where-Object { $_.code -ceq 'E_UNSUPPORTED' }).Count -ne 1) {
    $failures.Add('reused object type association was not refused')
} else { Write-Output 'PASS: reused type association is refused' }
$result.errors.Clear()
$missingAssociation = @(Add-ImplicitClassAssociationDecisions @{ name = 'Vendor'; implicitClassProperties = @(@{ name = 'Missing Property' }) } `
    ([pscustomobject]@{ item = [ordered]@{ action = 'create' } }) @{})
if ($missingAssociation.Count -ne 1 -or $missingAssociation[0].item.action -cne 'refuse' -or
    @($result.errors | Where-Object { $_.code -ceq 'E_MISSING_DEPENDENCY' }).Count -ne 1) {
    $failures.Add('unresolved implicit-class property was not refused')
} else { Write-Output 'PASS: unresolved implicit-class property is refused' }

# Decision H: generated names. Created parent -> E_IMPLICIT_DUPLICATE; reused parent -> only the verified generated item.
$generatedBlueprint = @{ valueLists = @(@{ name = 'Region' }); objectTypes = @(@{ name = 'Vendor' }, @{ name = 'Customer' }) }
$generatedNames = Get-GeneratedNames $generatedBlueprint
$generatedInventory = @{
    valueList = @([pscustomobject]@{ kind = 'valueList'; id = 112; name = 'Region'; admin = [pscustomobject]@{ ObjectType = [pscustomobject]@{ OwnerPropertyDef = 1070; DefaultPropertyDef = 0 } } })
    objectType = @([pscustomobject]@{ kind = 'objectType'; id = 117; name = 'Vendor'; admin = [pscustomobject]@{ ObjectType = [pscustomobject]@{ OwnerPropertyDef = 1078; DefaultPropertyDef = 1079 } } })
    class = @([pscustomobject]@{ kind = 'class'; id = 24; name = 'Vendor'; admin = [pscustomobject]@{ ObjectType = 117 } })
}
function Test-Generated([string]$Label, [string]$Kind, [string]$Name, $Record, $Resolved, [string]$Action, [string]$Code) {
    $result.errors.Clear()
    $decision = [pscustomobject]@{ item = [ordered]@{ kind = $Kind; key = $Name; name = $Name; action = 'reuse'; reason = 'Name and definition are compatible.' }; record = $Record }
    if ($null -eq $Record) { $decision.item.action = 'create' }
    $before = $decision.item.action
    try { Test-GeneratedName $Kind $decision $Resolved $generatedInventory $generatedNames } catch { $failures.Add("$Label threw: $($_.Exception.Message)"); return }
    $codes = (@($result.errors | ForEach-Object { $_.code })) -join ','
    $expectedAction = if ($Action) { $Action } else { $before }
    if ($decision.item.action -cne $expectedAction -or $codes -cne $Code) { $failures.Add("$Label expected $expectedAction/$Code, got $($decision.item.action)/$codes ($($decision.item.reason))") }
    else { Write-Output "PASS: $Label -> $($decision.item.action) $codes" }
}
$createdParents = @{ 'valueList:Region' = [ordered]@{ action = 'create' }; 'objectType:Vendor' = [ordered]@{ action = 'create' }; 'objectType:Customer' = [ordered]@{ action = 'create' } }
$reusedParents = @{ 'valueList:Region' = [ordered]@{ action = 'reuse'; vaultId = 112 }; 'objectType:Vendor' = [ordered]@{ action = 'reuse'; vaultId = 117 } }
$foreignOwner = [pscustomobject]@{ kind = 'propertyDef'; id = 1090; name = 'Owner (Vendor)' }
$realOwner = [pscustomobject]@{ kind = 'propertyDef'; id = 1078; name = 'Owner (Vendor)' }
Test-Generated 'Owner (<list>) of a created list' 'propertyDef' 'Owner (Region)' $null $createdParents 'refuse' 'E_IMPLICIT_DUPLICATE'
Test-Generated 'owner (<type>) with case and space, created type' 'propertyDef' 'owner (Customer) ' $null $createdParents 'refuse' 'E_IMPLICIT_DUPLICATE'
Test-Generated 'declared Region next to a created list passes' 'propertyDef' 'Region' $null $createdParents '' ''
Test-Generated 'foreign Owner (Vendor) on a reused type is a collision' 'propertyDef' 'Owner (Vendor)' $foreignOwner $reusedParents 'refuse' 'E_DIFFERS'
Test-Generated 'verified OwnerPropertyDef of a reused type may be reused' 'propertyDef' 'Owner (Vendor)' $realOwner $reusedParents '' ''
Test-Generated 'foreign Owner (Region) on a reused list is a collision' 'propertyDef' 'Owner (Region)' ([pscustomobject]@{ id = 1091; name = 'Owner (Region)' }) $reusedParents 'refuse' 'E_DIFFERS'
Test-Generated 'class named like a reused type, not its class' 'class' 'Vendor' ([pscustomobject]@{ id = 30; name = 'Vendor' }) $reusedParents 'refuse' 'E_DIFFERS'
Test-Generated 'same-named class of a reused type may be reused' 'class' 'Vendor' ([pscustomobject]@{ id = 24; name = 'Vendor' }) $reusedParents '' ''

# Step 8c: workflow comparison covers transition from/to (by state name) and manual or automatic mode.
function Get-Aliases($Admin) { return @() }
function Get-WorkflowDetail($Vault, $Record) { return $script:workflowDetail }
function New-MockWorkflow([int]$From1 = 11, [int]$To1 = 12, [int]$Trigger1 = 0) {
    $script:workflowDetail = [pscustomobject]@{
        States = @([pscustomobject]@{ ID = 11; Name = 'Draft' }, [pscustomobject]@{ ID = 12; Name = 'Review' }, [pscustomobject]@{ ID = 13; Name = 'Done' })
        StateTransitions = @([pscustomobject]@{ ID = 21; Name = 'Submit'; FromState = $From1; ToState = $To1; TriggerMode = $Trigger1 },
            [pscustomobject]@{ ID = 22; Name = 'Complete'; FromState = 12; ToState = 13; TriggerMode = 0 })
    }
}
$workflowEntry = [ordered]@{
    name = 'Flow'; mode = 'reuse'
    states = @([ordered]@{ id = 'd'; name = 'Draft' }, [ordered]@{ id = 'r'; name = 'Review' }, [ordered]@{ id = 'c'; name = 'Done' })
    transitions = @([ordered]@{ name = 'Submit'; from = 'd'; to = 'r'; automatic = $false }, [ordered]@{ name = 'Complete'; from = 'r'; to = 'c' })
}
$workflowRecord = [pscustomobject]@{ kind = 'workflow'; id = 105; name = 'Flow'; aliases = @(); builtIn = $false; admin = $null }
New-MockWorkflow
Assert-Decision 'workflow same states and transitions' (Add-Decision 'workflow' $workflowEntry @($workflowRecord) $null @{}) 'reuse' 'Name and definition are compatible.'
New-MockWorkflow -From1 11 -To1 13
Assert-Decision 'workflow transition to a different state' (Add-Decision 'workflow' $workflowEntry @($workflowRecord) $null @{}) 'refuse' "Workflow transition 'Submit' differs (from or to state)."
New-MockWorkflow -Trigger1 4
Assert-Decision 'workflow transition automatic in the vault' (Add-Decision 'workflow' $workflowEntry @($workflowRecord) $null @{}) 'refuse' "Workflow transition 'Submit' differs (manual or automatic)."

function Test-BridgeCheckCase([string]$Label, $Blueprint, [int]$ExpectedExit, [string]$ExpectedCode = '') {
    $path = Join-Path $script:checkTempRoot "$([guid]::NewGuid().ToString('N')).json"
    $Blueprint | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $path -Encoding utf8NoBOM
    try {
        $output = & $script:pwshPath -NoProfile -File $script:checkerPath -BlueprintPath $path
        $exitCode = $LASTEXITCODE
        $parsed = ($output -join "`n") | ConvertFrom-Json -AsHashtable
        $codes = @($parsed.errors | ForEach-Object { $_.code })
        if ($exitCode -ne $ExpectedExit -or ($ExpectedCode -and $codes -cnotcontains $ExpectedCode)) {
            $failures.Add("$Label expected exit=$ExpectedExit code=$ExpectedCode, got exit=$exitCode codes=$($codes -join ',')")
        } else { Write-Output "PASS: $Label -> exit=$exitCode codes=$($codes -join ',')" }
    } finally {
        Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    }
}

$checkTempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-implicit-class-check-" + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $checkTempRoot)
$pwshPath = (Get-Command pwsh -ErrorAction Stop).Source
$checkerPath = Join-Path $PSScriptRoot '..\bridge-check.ps1'
$sampleText = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\..\blueprints\demo-acme\acme-demo-1.0.json') -Raw -Encoding utf8
$sampleBlueprint = ConvertFrom-Json -InputObject $sampleText -AsHashtable
$samplePropertyName = [string]$sampleBlueprint.propertyDefs[0].name
try {
    $plain = ConvertFrom-Json -InputObject $sampleText -AsHashtable
    Test-BridgeCheckCase 'object type without implicitClassProperties remains valid' $plain 0

    $valid = ConvertFrom-Json -InputObject $sampleText -AsHashtable
    $valid.objectTypes[0].implicitClassProperties = @([ordered]@{ name = $samplePropertyName; required = $true })
    Test-BridgeCheckCase 'valid declared implicit-class property' $valid 0

    $duplicate = ConvertFrom-Json -InputObject $sampleText -AsHashtable
    $duplicate.objectTypes[0].implicitClassProperties = @(
        [ordered]@{ name = $samplePropertyName }, [ordered]@{ name = $samplePropertyName }
    )
    Test-BridgeCheckCase 'duplicate implicit-class property' $duplicate 1 'E_DUPLICATE'

    $missing = ConvertFrom-Json -InputObject $sampleText -AsHashtable
    $missing.objectTypes[0].implicitClassProperties = @([ordered]@{ name = 'Missing Property' })
    Test-BridgeCheckCase 'undeclared implicit-class property' $missing 1 'E_MISSING_DEPENDENCY'

    $nullList = ConvertFrom-Json -InputObject $sampleText -AsHashtable
    $nullList.objectTypes[0].implicitClassProperties = $null
    Test-BridgeCheckCase 'null implicit-class property list is E_SCHEMA' $nullList 1 'E_SCHEMA'

    $nullEntry = ConvertFrom-Json -InputObject $sampleText -AsHashtable
    $nullEntry.objectTypes[0].implicitClassProperties = @($null)
    Test-BridgeCheckCase 'null implicit-class property entry is E_SCHEMA' $nullEntry 1 'E_SCHEMA'
} finally {
    Remove-Item -LiteralPath $checkTempRoot -Recurse -Force
}

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Output "FAIL: $_" }
    exit 1
}
Write-Output 'OK: null record sets, case-insensitive matching, class associations, implicit items'
