# Step 17l (PRD D52, 2026-11-22): offline tests for automatic property values (auto-number, placeholder title) and a
# class name property (ACME 1.3.4). Real checker (subprocess), real planner function, real bridge-apply functions
# against fakes that behave like the live COM objects. No vault or server connection.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:commandRoot = Join-Path $root 'scripts'
. (Join-Path $script:commandRoot '_mfiles-common.ps1')
. (Join-Path $script:commandRoot 'lib\provisioning-apply.ps1')

Add-Type -TypeDefinition @'
public class FakeAliases17l { public string Value = ""; }
public class FakeObjectType17l {
    public int ID; public string NameSingular = ""; public string NamePlural = ""; public bool RealObjectType; public bool External;
    public bool CanHaveFiles; public bool Hierarchical; public int OwnerPropertyDef; public int DefaultPropertyDef;
}
public class FakeObjTypeAdmin17l { public FakeObjectType17l ObjectType = new FakeObjectType17l(); public FakeAliases17l SemanticAliases = new FakeAliases17l(); }
public class FakeValueListItem17l { public int ID; public string Name = ""; public int ValueListID; }
public class FakePropertyDef17l {
    public int ID; public string Name = ""; public int DataType; public bool BasedOnValueList; public int ValueList;
    public bool ObjectsSearchableByThisProperty; public int AutomaticValueType; public int UpdateType;
}
public class FakeAutomaticValue17l { public int ANSIncrement; public string CVSExpression = ""; public string ANVCode = ""; public string CVVCode = ""; public int CalculationOrderNumber; }
public class FakePropertyDefAdmin17l {
    public FakePropertyDef17l PropertyDef = new FakePropertyDef17l();
    public FakeAliases17l SemanticAliases = new FakeAliases17l();
    public object AutomaticValue;
}
public class FakeAssociation17l { public int PropertyDef; public bool Required; }
public class FakeList17l : System.Collections.IEnumerable {
    public System.Collections.Generic.List<object> Items = new System.Collections.Generic.List<object>();
    public void Add(int index, object item) { Items.Add(item); }
    public int Count { get { return Items.Count; } }
    public System.Collections.IEnumerator GetEnumerator() { return Items.GetEnumerator(); }
}
public class FakeClassAdmin17l {
    public int ID; public string Name = ""; public int ObjectType; public int NamePropertyDef; public int Workflow; public bool ForceWorkflow;
    public object AssociatedPropertyDefs; public FakeAliases17l SemanticAliases = new FakeAliases17l();
}
'@

function Import-ScriptFunctions([string]$Path, [string[]]$Only = @()) {
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -ne 0) { throw "Cannot parse $Path." }
    foreach ($node in @($ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] })) {
        if ($Only.Count -gt 0 -and $Only -cnotcontains $node.Name) { continue }
        . ([scriptblock]::Create($node.Extent.Text.Replace('$PSScriptRoot', '$script:commandRoot')))
    }
}
. Import-ScriptFunctions (Join-Path $script:commandRoot 'bridge-apply.ps1')
. Import-ScriptFunctions (Join-Path $script:commandRoot 'bridge-plan.ps1') @('Add-AutomaticValuePlans')
$applyAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:commandRoot 'bridge-apply.ps1'), [ref]$null, [ref]$null)
$paramNames = @($applyAst.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })

$script:passed = 0
function Assert-Test([string]$Name, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Name" }
    $script:passed++
    Write-Output "PASS: $Name"
}
function Copy-Object($Value) { return (ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Value -Depth 100) -AsHashtable) }
function Get-ErrorCode([scriptblock]$Block) { try { & $Block; return '' } catch { return [string]$_.Exception.Data['Code'] } }
function New-TestResult {
    return [ordered]@{
        command = ''; ok = $false; blueprintVersion = ''; vault = ''; startedAt = [DateTime]::UtcNow.ToString('o')
        planId = ''; dryRun = $true; items = [System.Collections.Generic.List[object]]::new()
        readback = [System.Collections.Generic.List[object]]::new(); observations = [System.Collections.Generic.List[object]]::new()
        counts = [ordered]@{}; rollbackRemoved = [System.Collections.Generic.List[object]]::new()
        rollbackRemaining = [System.Collections.Generic.List[object]]::new(); countsCheck = $null
        errors = [System.Collections.Generic.List[object]]::new(); warnings = [System.Collections.Generic.List[object]]::new(); auditFolder = ''
    }
}

function New-Object {
    param([string]$ComObject)
    switch ($ComObject) {
        'MFilesAPI.ObjTypeAdmin' { return [FakeObjTypeAdmin17l]::new() }
        'MFilesAPI.ValueListItem' { return [FakeValueListItem17l]::new() }
        'MFilesAPI.PropertyDefAdmin' { return [FakePropertyDefAdmin17l]::new() }
        'MFilesAPI.AutomaticValue' { return [FakeAutomaticValue17l]::new() }
        'MFilesAPI.ObjectClassAdmin' { return [FakeClassAdmin17l]::new() }
        'MFilesAPI.AssociatedPropertyDefs' { return , [FakeList17l]::new() }
        'MFilesAPI.AssociatedPropertyDef' { return [FakeAssociation17l]::new() }
        default { throw "Unexpected fake object type: $ComObject" }
    }
}
function Connect-BridgeVault { return @{ Vault = $script:fakeVault } }
function Invoke-PlanVerify([string]$Id) { return @{ ok = $true; errors = @() } }
function Confirm-Write([string]$Action, [string]$Id, [string]$Binding) { $script:confirmCount++; return @{ mock = $true; action = $Action } }
function Get-Counts($Vault) {
    return [ordered]@{ valueLists = $script:fakeLists.Count; objectTypes = 1; properties = $script:fakeProperties.Count; classes = $script:fakeClasses.Count; workflows = 0; metadataVersion = 1 }
}

$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
$SupportedKinds = @('valueList', 'value', 'objectType', 'propertyDef', 'implicitClassAssociation', 'workflow', 'state', 'transition', 'class', 'userGroup', 'view')
$ChildKinds = @('value', 'state', 'transition')
$WorkflowKinds = @('workflow', 'state', 'transition', 'automaticState', 'automaticTransition')
$SystemPropertyIds = @(0, 20, 21, 22, 23, 24, 25, 30, 31, 32, 89, 101)
$DataTypes = @{ Text = 1; Integer = 2; Floating = 3; Date = 5; Timestamp = 7; Boolean = 8; Lookup = 9; MultiSelectLookup = 10; MultiLineText = 13 }
$NamePropertyName = 'Name or title'
$ProvisioningProfile = 'FirstPass'
foreach ($switchName in @('OpenPermissionGuard', 'OpenGroupGuard', 'OpenSetPermissionsGuard', 'OpenEntryTransitionGuard', 'OpenTransitionCriteriaGuard', 'OpenPreconditionGuard', 'OpenAssignmentGuard', 'OpenDateCriteriaGuard', 'OpenViewGuard', 'OpenAutoValueGuard')) {
    Set-Variable -Name $switchName -Value $false
}
$script:ProvisioningGuardOpen = $false
foreach ($flag in @('entryTransitionScopeOpen', 'criteriaScopeOpen', 'preconditionScopeOpen', 'assignmentScopeOpen', 'dateCriteriaScopeOpen', 'viewScopeOpen', 'autoValueScopeOpen')) { Set-Variable -Scope Script -Name $flag -Value $false }
$script:confirmCount = 0
$script:fakeNextId = 600
$script:fakeProperties = [System.Collections.Generic.List[object]]::new()
$script:fakeLists = [System.Collections.Generic.List[object]]::new()
$script:fakeItems = [System.Collections.Generic.List[object]]::new()
$script:fakeClasses = [System.Collections.Generic.List[object]]::new()
$script:removeOrder = [System.Collections.Generic.List[string]]::new()
$document = [FakeObjTypeAdmin17l]::new(); $document.ObjectType.ID = 0; $document.ObjectType.NameSingular = 'Document'; $document.ObjectType.NamePlural = 'Documents'; $document.ObjectType.RealObjectType = $true
$nameOrTitle = [FakePropertyDefAdmin17l]::new(); $nameOrTitle.PropertyDef.ID = 0; $nameOrTitle.PropertyDef.Name = 'Name or title'; $nameOrTitle.PropertyDef.DataType = 1

$propOps = [pscustomobject]@{}
$propOps | Add-Member ScriptMethod GetPropertyDefsAdmin { return @($nameOrTitle) + $script:fakeProperties.ToArray() }
$propOps | Add-Member ScriptMethod AddPropertyDefAdmin { param($admin, $extra) $script:fakeNextId++; $admin.PropertyDef.ID = $script:fakeNextId; $script:fakeProperties.Add($admin); return $admin }
$propOps | Add-Member ScriptMethod GetPropertyDefAdmin { param($id) $f = @($script:fakeProperties | Where-Object { $_.PropertyDef.ID -eq $id }); if ($f.Count -ne 1) { throw 'Fake property not found.' }; return $f[0] }
$propOps | Add-Member ScriptMethod RemovePropertyDefAdmin { param($id, $a, $b, $c, $d) $f = @($script:fakeProperties | Where-Object { $_.PropertyDef.ID -eq $id }); $script:removeOrder.Add('propertyDef'); [void]$script:fakeProperties.Remove($f[0]) }
$listOps = [pscustomobject]@{}
$listOps | Add-Member ScriptMethod GetValueListsAdmin { return @($document) + $script:fakeLists.ToArray() }
$listOps | Add-Member ScriptMethod AddValueListAdmin { param($admin) $script:fakeNextId++; $admin.ObjectType.ID = $script:fakeNextId; $script:fakeLists.Add($admin); return $admin }
$listOps | Add-Member ScriptMethod GetValueListAdmin { param($id) $f = @($script:fakeLists | Where-Object { $_.ObjectType.ID -eq $id }); if ($f.Count -ne 1) { throw 'Fake list not found.' }; return $f[0] }
$listOps | Add-Member ScriptMethod RemoveValueListAdmin { param($id) $f = @($script:fakeLists | Where-Object { $_.ObjectType.ID -eq $id }); $script:removeOrder.Add('valueList'); [void]$script:fakeLists.Remove($f[0]) }
$itemOps = [pscustomobject]@{}
$itemOps | Add-Member ScriptMethod GetValueListItems { param($listId, $a, $b) return @($script:fakeItems | Where-Object { $_.ValueListID -eq $listId }) }
$itemOps | Add-Member ScriptMethod AddValueListItem { param($listId, $item, $flag) $script:fakeNextId++; $item.ID = $script:fakeNextId; $script:fakeItems.Add($item); return $item }
$itemOps | Add-Member ScriptMethod RemoveValueListItem { param($listId, $id) $f = @($script:fakeItems | Where-Object { $_.ID -eq $id }); $script:removeOrder.Add('value'); [void]$script:fakeItems.Remove($f[0]) }
$typeOps = [pscustomobject]@{}
$typeOps | Add-Member ScriptMethod GetObjectTypesAdmin { return @($document) }
$typeOps | Add-Member ScriptMethod GetObjectTypeAdmin { param($id) return $document }
$classOps = [pscustomobject]@{}
$classOps | Add-Member ScriptMethod GetAllObjectClasses { return $script:fakeClasses.ToArray() }
$classOps | Add-Member ScriptMethod GetObjectClass { param($id) $f = @($script:fakeClasses | Where-Object { $_.ID -eq $id }); if ($f.Count -ne 1) { throw 'Fake class not found.' }; return $f[0] }
$classOps | Add-Member ScriptMethod GetObjectClassAdmin { param($id) $f = @($script:fakeClasses | Where-Object { $_.ID -eq $id }); if ($f.Count -ne 1) { throw 'Fake class not found.' }; return $f[0] }
$classOps | Add-Member ScriptMethod GetObjectClassesAdmin { param($typeId) return @($script:fakeClasses | Where-Object { $_.ObjectType -eq $typeId }) }
$classOps | Add-Member ScriptMethod AddObjectClassAdmin { param($admin) $script:fakeNextId++; $admin.ID = $script:fakeNextId; $script:fakeClasses.Add($admin); return $admin }
$classOps | Add-Member ScriptMethod RemoveObjectClassAdmin { param($id) $f = @($script:fakeClasses | Where-Object { $_.ID -eq $id }); $script:removeOrder.Add('class'); [void]$script:fakeClasses.Remove($f[0]) }
$wfOps = [pscustomobject]@{}
$wfOps | Add-Member ScriptMethod GetWorkflowsAdmin { return @() }
$groupOps = [pscustomobject]@{}
$groupOps | Add-Member ScriptMethod GetUserGroupList { return @() }
$script:fakeVault = [pscustomobject]@{
    Name = 'testVault'; PropertyDefOperations = $propOps; ValueListOperations = $listOps; ValueListItemOperations = $itemOps
    ObjectTypeOperations = $typeOps; ClassOperations = $classOps; WorkflowOperations = $wfOps; UserGroupOperations = $groupOps
}
$script:fakeVault | Add-Member ScriptMethod GetGUID { return '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-17l-" + [guid]::NewGuid().ToString('N'))
$PlanDirectory = Join-Path $tempRoot 'plans'
$JournalDirectory = Join-Path $tempRoot 'applied'
[void](New-Item -ItemType Directory -Path $PlanDirectory -Force)

$fixturePath = Join-Path $root 'blueprints\spikes\automatic-values.json'
$fixtureRaw = [IO.File]::ReadAllText($fixturePath)
$fixture = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
$className = [string]$fixture.classes[0].name

function New-PlanItems($Blueprint) {
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($list in @($Blueprint.valueLists)) {
        $items.Add([ordered]@{ kind = 'valueList'; key = [string]$list.name; name = [string]$list.name; alias = [string]$list.alias; action = 'create' })
        foreach ($value in $list.values) { $items.Add([ordered]@{ kind = 'value'; key = "$($list.name)/$($value.name)"; name = [string]$value.name; alias = ''; action = 'create' }) }
    }
    $items.Add([ordered]@{ kind = 'objectType'; key = 'Document'; name = 'Document'; alias = ''; action = 'reuse'; vaultId = 0 })
    foreach ($property in $Blueprint.propertyDefs) {
        $item = [ordered]@{ kind = 'propertyDef'; key = [string]$property.name; name = [string]$property.name; alias = [string]$property.alias; action = 'create' }
        if ($property.Contains('automaticValue')) {
            $av = [ordered]@{ type = [string]$property.automaticValue.type }
            if ($av.type -ceq 'autoNumber') { $av.increment = [int]$property.automaticValue.increment }
            else { $av.expression = [string]$property.automaticValue.expression; $av.placeholders = @([regex]::Matches($av.expression, '\{([^{}]+)\}') | ForEach-Object { $_.Groups[1].Value }) }
            $item.automaticValue = $av
        }
        $items.Add($item)
    }
    foreach ($class in $Blueprint.classes) {
        $item = [ordered]@{ kind = 'class'; key = [string]$class.name; name = [string]$class.name; alias = [string]$class.alias; action = 'create' }
        if ($class.Contains('nameProperty')) { $item.nameProperty = [string]$class.nameProperty }
        $items.Add($item)
    }
    return @($items)
}
function Save-TestPlan($Blueprint, $Items) {
    $planId = [guid]::NewGuid().ToString()
    $blueprintPath = Join-Path $tempRoot "$planId.blueprint.json"
    [IO.File]::WriteAllText($blueprintPath, (ConvertTo-Json -InputObject $Blueprint -Depth 100), [Text.UTF8Encoding]::new($false))
    $plan = [ordered]@{
        planId = $planId; blueprintPath = $blueprintPath
        blueprintSha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($blueprintPath))).ToLowerInvariant()
        target = @{ vaultName = 'testVault'; vaultGuid = [string]$ExpectedVaultGuid }
        designApproved = $true; fingerprint = 'offline'; summary = @{ conflict = 0 }
        items = @($Items); securityChanges = @{ title = 'SECURITY CHANGES'; items = @() }
    }
    [IO.File]::WriteAllText((Join-Path $PlanDirectory "$planId.json"), (ConvertTo-Json -InputObject $plan -Depth 100), [Text.UTF8Encoding]::new($false))
    return (Copy-Object $plan)
}
function Invoke-Checker($Blueprint) {
    $path = Join-Path $tempRoot ("check-" + [guid]::NewGuid().ToString('N') + '.json')
    [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $Blueprint -Depth 100), [Text.UTF8Encoding]::new($false))
    $output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -File (Join-Path $script:commandRoot 'bridge-check.ps1') -BlueprintPath $path
    return (($output -join "`n") | ConvertFrom-Json -AsHashtable)
}
function Get-PropertyFake([string]$Name) { return @($script:fakeProperties | Where-Object { $_.PropertyDef.Name -ceq $Name })[0] }

try {
    # 1. Schema and checker.
    $schemaPath = Join-Path $root 'schema\blueprint-1.0.schema.json'
    Assert-Test 'fixture satisfies the schema' (Test-Json -Json $fixtureRaw -SchemaFile $schemaPath)
    Assert-Test 'fixture has a well-formed design approval' (
        ($fixture.approval.design -eq $false) -or
        ($fixture.approval.design -eq $true -and -not [string]::IsNullOrWhiteSpace([string]$fixture.approval.approvedBy) -and
         [string]$fixture.approval.date -cmatch '^\d{4}-\d{2}-\d{2}$'))
    $check = Invoke-Checker $fixture
    Assert-Test 'checker accepts the fixture' ($check.ok -eq $true -and @($check.errors).Count -eq 0)
    $checkCases = [ordered]@{}
    $bp = Copy-Object $fixture; $bp.propertyDefs[2].dataType = 'Text'; $checkCases['autoNumber on Text'] = @($bp, 'E_UNSUPPORTED')
    $bp = Copy-Object $fixture; $bp.propertyDefs[2].automaticValue.Remove('increment'); $checkCases['autoNumber without increment'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.propertyDefs[3].dataType = 'Integer'; $checkCases['placeholders on Integer'] = @($bp, 'E_UNSUPPORTED')
    $bp = Copy-Object $fixture; $bp.propertyDefs[3].automaticValue.expression = 'Service Agreement - {ZZ_SPIKE_Unknown}'; $checkCases['undeclared placeholder'] = @($bp, 'E_MISSING_DEPENDENCY')
    $bp = Copy-Object $fixture; $bp.propertyDefs[3].automaticValue.expression = 'Service Agreement'; $checkCases['no placeholder'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.propertyDefs = @($bp.propertyDefs[3], $bp.propertyDefs[0], $bp.propertyDefs[1], $bp.propertyDefs[2]); $checkCases['placeholder declared later'] = @($bp, 'E_MISSING_DEPENDENCY')
    $bp = Copy-Object $fixture; $bp.classes[0].nameProperty = 'ZZ_SPIKE_Unknown'; $checkCases['undeclared name property'] = @($bp, 'E_MISSING_DEPENDENCY')
    $bp = Copy-Object $fixture; $bp.classes[0].nameProperty = 'ZZ_SPIKE_AV_ContractNumber'; $checkCases['name property not Text'] = @($bp, 'E_UNSUPPORTED')
    $bp = Copy-Object $fixture; $bp.classes[0].properties += @(@{ name = 'ZZ_SPIKE_AV_Title'; required = $false }); $checkCases['name property also listed'] = @($bp, 'E_DUPLICATE')
    $bp = Copy-Object $fixture; $bp.propertyDefs[2].automaticValue.type = 'vbscript'; $checkCases['unknown type'] = @($bp, 'E_SCHEMA')
    foreach ($case in $checkCases.Keys) {
        $r = Invoke-Checker $checkCases[$case][0]
        Assert-Test "checker refuses: $case" ($r.ok -eq $false -and @($r.errors | Where-Object { $_.code -ceq $checkCases[$case][1] }).Count -ge 1)
    }
    foreach ($proven in @('views.json', 'transition-expiry.json', 'state-preconditions.json', 'config-propcalc-class.json')) {
        $r = Invoke-Checker (ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root "blueprints\spikes\$proven"))) -AsHashtable)
        Assert-Test "checker still accepts $proven" ($r.ok -eq $true)
    }

    # 2. Planner function.
    $script:result = New-TestResult
    $decisions = [System.Collections.Generic.List[object]]::new()
    foreach ($item in (New-PlanItems $fixture)) {
        $copy = [ordered]@{}; foreach ($k in $item.Keys) { if ($k -cnotin @('automaticValue', 'nameProperty')) { $copy[$k] = $item[$k] } }
        $decisions.Add([pscustomobject]@{ item = $copy })
    }
    $resolved = @{}
    foreach ($d in $decisions) { $resolved["$($d.item.kind):$($d.item.key)"] = $d.item }
    Add-AutomaticValuePlans $fixture $decisions $resolved
    $plannedNumber = @($decisions | Where-Object { $_.item.key -ceq 'ZZ_SPIKE_AV_ContractNumber' })[0].item
    $plannedTitle = @($decisions | Where-Object { $_.item.key -ceq 'ZZ_SPIKE_AV_Title' })[0].item
    $plannedClass = @($decisions | Where-Object { $_.item.kind -ceq 'class' })[0].item
    Assert-Test 'planner carries autoNumber 1, the placeholder expression with its names, and the class name property' (
        $script:result.errors.Count -eq 0 -and $plannedNumber.automaticValue.type -ceq 'autoNumber' -and $plannedNumber.automaticValue.increment -eq 1 -and
        $plannedTitle.automaticValue.expression -ceq $fixture.propertyDefs[3].automaticValue.expression -and
        (@($plannedTitle.automaticValue.placeholders) -join ',') -ceq 'ZZ_SPIKE_AV_Subject,ZZ_SPIKE_AV_Customer' -and
        $plannedClass.nameProperty -ceq 'ZZ_SPIKE_AV_Title')
    $script:result = New-TestResult
    $reuse = [System.Collections.Generic.List[object]]::new()
    $reuse.Add([pscustomobject]@{ item = [ordered]@{ kind = 'propertyDef'; key = 'ZZ_SPIKE_AV_ContractNumber'; action = 'reuse' } })
    $reuse.Add([pscustomobject]@{ item = [ordered]@{ kind = 'class'; key = $className; action = 'reuse' } })
    Add-AutomaticValuePlans $fixture $reuse $resolved
    Assert-Test 'planner refuses automatic values and a name property on reused items' (@($script:result.errors | Where-Object { $_.code -ceq 'E_UNSUPPORTED' }).Count -ge 2)

    # 3. Scope guard.
    $approved = Copy-Object $fixture
    $approved.approval = @{ design = $true; approvedBy = 'offline fixture'; date = '2026-11-22' }
    $plan = Save-TestPlan $approved (New-PlanItems $approved)
    Assert-Test 'exact Step 17l plan is in scope' (Test-AutoValuePlanScope $plan $approved)
    Assert-Test 'other scopes do not claim it' (
        -not (Test-ViewPlanScope $plan $approved) -and -not (Test-DateCriteriaPlanScope $plan $approved) -and
        -not (Test-TransitionCriteriaPlanScope $plan $approved) -and -not (Test-PreconditionPlanScope $plan $approved))
    $implicitItems = @(New-PlanItems $fixture) + @([ordered]@{ kind = 'propertyDef'; key = 'Owner (ZZ_SPIKE_AV_Customers)'; name = 'Owner'; action = 'implicit' })
    Assert-Test 'implicit plan items are allowed' (Test-AutoValuePlanScope (Save-TestPlan $fixture $implicitItems) $fixture)
    # Live plan shape (found 2026-11-22 20:03): the planner lists the implicit Document property and class as 'reuse' with this reason.
    $implicitReason = 'implicit item of the reused object type'
    $docReuse = @([ordered]@{ kind = 'propertyDef'; key = 'Document'; name = 'Document'; alias = ''; action = 'reuse'; reason = $implicitReason; vaultId = 1013 }, [ordered]@{ kind = 'class'; key = 'Document'; name = 'Document'; alias = ''; action = 'reuse'; reason = $implicitReason; vaultId = 0 })
    Assert-Test 'live plan shape with the Document implicit items as reuse is in scope' (Test-AutoValuePlanScope (Save-TestPlan $fixture (@(New-PlanItems $fixture) + $docReuse)) $fixture)
    $badReason = @([ordered]@{ kind = 'propertyDef'; key = 'Document'; name = 'Document'; alias = ''; action = 'reuse'; reason = 'Name and definition are compatible.'; vaultId = 1013 })
    Assert-Test 'scope refuses a Document property reuse with another reason' (-not (Test-AutoValuePlanScope (Save-TestPlan $fixture (@(New-PlanItems $fixture) + $badReason)) $fixture))
    $otherKey = @([ordered]@{ kind = 'propertyDef'; key = 'Subject'; name = 'Subject'; alias = ''; action = 'reuse'; reason = $implicitReason; vaultId = 5 })
    Assert-Test 'scope refuses a reuse of another property with the implicit reason' (-not (Test-AutoValuePlanScope (Save-TestPlan $fixture (@(New-PlanItems $fixture) + $otherKey)) $fixture))
    $otherKind = @([ordered]@{ kind = 'valueList'; key = 'Document'; name = 'Document'; alias = ''; action = 'reuse'; reason = $implicitReason })
    Assert-Test 'scope refuses a reuse of another kind with the implicit reason' (-not (Test-AutoValuePlanScope (Save-TestPlan $fixture (@(New-PlanItems $fixture) + $otherKind)) $fixture))
    $scopeCases = [ordered]@{}
    $bp = Copy-Object $fixture; foreach ($p in $bp.propertyDefs) { $p.Remove('automaticValue') }; $bp.classes[0].Remove('nameProperty'); $scopeCases['no automatic value'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.classes[0].Remove('nameProperty'); $scopeCases['no name property'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.classes[0].nameProperty = 'ZZ_SPIKE_AV_Subject'; $scopeCases['name property without placeholders'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.classes = @(); $scopeCases['no class'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.classes = $null; $scopeCases['classes null'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.classes[0].workflow = 'ZZ_SPIKE_WF'; $scopeCases['class with workflow'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.classes[0].objectType = 'Customer'; $scopeCases['class on another type'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.objectTypes[0].mode = 'create'; $scopeCases['Document not reused'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs[1].name = 'Subject'; $scopeCases['non-spike property'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs[1].mode = 'reuse'; $scopeCases['property not created'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows = @(@{ name = 'ZZ_SPIKE_WF' }); $scopeCases['workflow present'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.views = @(@{ name = 'ZZ_SPIKE_V' }); $scopeCases['view present'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.usersAndGroups = @(@{ group = 'ZZ_SPIKE_Permission_Readers'; members = @(); mode = 'reuse' }); $scopeCases['group present'] = @($bp, (New-PlanItems $bp))
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq 'ZZ_SPIKE_AV_ContractNumber' })[0].automaticValue.increment = 2; $scopeCases['planned increment differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq 'ZZ_SPIKE_AV_Title' })[0].automaticValue.expression = 'Other {ZZ_SPIKE_AV_Subject}'; $scopeCases['planned expression differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq 'ZZ_SPIKE_AV_Title' })[0].Remove('automaticValue'); $scopeCases['plan item lacks the automatic value'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.kind -ceq 'class' })[0].nameProperty = 'ZZ_SPIKE_AV_Subject'; $scopeCases['planned name property differs'] = @($fixture, $items)
    $items = @(New-PlanItems $fixture) + @([ordered]@{ kind = 'workflow'; key = 'ZZ_SPIKE_WF'; name = 'ZZ_SPIKE_WF'; action = 'create' }); $scopeCases['extra plan item'] = @($fixture, $items)
    $scopeCases['empty plan'] = @($fixture, @())
    foreach ($case in $scopeCases.Keys) {
        $p = Save-TestPlan $scopeCases[$case][0] $scopeCases[$case][1]
        Assert-Test "scope refuses: $case" (-not (Test-AutoValuePlanScope $p $scopeCases[$case][0]))
    }
    Assert-Test 'scope refuses a null plan and a null blueprint' (-not (Test-AutoValuePlanScope $null $fixture) -and -not (Test-AutoValuePlanScope $plan $null))

    # 4. Guards and helpers.
    $demo = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root 'blueprints\acme-demo-1.0.json'))) -AsHashtable
    Assert-Test 'guard passes a blueprint without automatic values, switch closed' ((Get-ErrorCode { Assert-AutoValueApplyGuard $demo }) -ceq '')
    Assert-Test 'guard refuses the fixture with the switch closed' ((Get-ErrorCode { Assert-AutoValueApplyGuard $approved $plan }) -ceq 'E_AUTO_VALUE_GUARD_CLOSED')
    Assert-Test 'name-property helper refuses with the switch closed' ((Get-ErrorCode { Get-ClassNamePropertyId $script:fakeVault $fixture.classes[0] @{} }) -ceq 'E_AUTO_VALUE_GUARD_CLOSED')
    Assert-Test 'name-property helper falls back to Name or title without a name property' ((Get-ClassNamePropertyId $script:fakeVault $demo.classes[0] @{}) -eq 0)
    Assert-Test 'placeholder conversion uses %PROPERTY_<id>%' (
        (ConvertTo-PlaceholderExpression 'Service Agreement - {A} - {B}' @{ 'propertyDef:A' = 11; 'propertyDef:B' = 12 }) -ceq 'Service Agreement - %PROPERTY_11% - %PROPERTY_12%')
    Assert-Test 'placeholder conversion refuses an unresolved name' ((Get-ErrorCode { ConvertTo-PlaceholderExpression '{C}' @{} }) -ceq 'E_MISSING_DEPENDENCY')
    $work = [pscustomobject]@{ kind = 'propertyDef'; key = 'ZZ_SPIKE_AV_ContractNumber'; name = 'ZZ_SPIKE_AV_ContractNumber'; entry = $fixture.propertyDefs[2]; planItem = $plannedNumber }
    Assert-Test 'property writer refuses an automatic value with the switch closed' ((Get-ErrorCode { Invoke-Create $script:fakeVault $work 0 0 0 }) -ceq 'E_AUTO_VALUE_GUARD_CLOSED')

    # 5. Apply: closed switch, dry run, open switch.
    $script:result = New-TestResult
    $code = Get-ErrorCode { Invoke-ApplyPlan $plan.planId $true }
    Assert-Test 'apply without -OpenAutoValueGuard is refused and writes nothing' (
        $code -ceq 'E_AUTO_VALUE_GUARD_CLOSED' -and $script:fakeProperties.Count -eq 0 -and $script:fakeClasses.Count -eq 0 -and
        $null -eq (Get-Journal $plan.planId) -and $script:confirmCount -eq 0)
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $false
    Assert-Test 'dry run needs no switch, writes nothing and lists eight creates' (
        $script:result.errors.Count -eq 0 -and $script:fakeProperties.Count -eq 0 -and $script:confirmCount -eq 0 -and
        @($script:result.items | Where-Object { $_.action -ceq 'create' }).Count -eq 8)
    $OpenAutoValueGuard = $true
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'apply completes with readback match on every item' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'complete' -and $script:result.readback.Count -eq 8 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)
    $number = Get-PropertyFake 'ZZ_SPIKE_AV_ContractNumber'
    $title = Get-PropertyFake 'ZZ_SPIKE_AV_Title'
    $subjectId = (Get-PropertyFake 'ZZ_SPIKE_AV_Subject').PropertyDef.ID
    $customerId = (Get-PropertyFake 'ZZ_SPIKE_AV_Customer').PropertyDef.ID
    Assert-Test 'Contract Number: auto-number (3), increment 1, searchable' (
        $number.PropertyDef.AutomaticValueType -eq 3 -and $number.AutomaticValue.ANSIncrement -eq 1 -and $number.PropertyDef.ObjectsSearchableByThisProperty)
    Assert-Test 'Title: placeholders (1) with the two property IDs' (
        $title.PropertyDef.AutomaticValueType -eq 1 -and $title.AutomaticValue.CVSExpression -ceq "Service Agreement - %PROPERTY_$subjectId% - %PROPERTY_$customerId%")
    $class = $script:fakeClasses[0]
    $classAssociations = @(foreach ($a in $class.AssociatedPropertyDefs) { $a })
    Assert-Test 'class name property is the title property and is associated first, required' (
        $class.NamePropertyDef -eq $title.PropertyDef.ID -and $classAssociations[0].PropertyDef -eq $title.PropertyDef.ID -and $classAssociations[0].Required -and $classAssociations.Count -eq 4)
    $titleJournal = @($journal.entries | Where-Object { $_.kind -ceq 'propertyDef' -and $_.name -ceq 'ZZ_SPIKE_AV_Title' })[0]
    Assert-Test 'journal records the resolved expression and the source expression' (
        $titleJournal.automaticValue.type -ceq 'placeholders' -and $titleJournal.automaticValue.expression -ceq $title.AutomaticValue.CVSExpression -and
        $titleJournal.automaticValue.source -ceq $fixture.propertyDefs[3].automaticValue.expression)
    Assert-Test 'readback records the update type of each automatic value' (@($script:result.observations | Where-Object { $_.question -ceq 'automatic value update type' }).Count -eq 2)

    # 6. Readback mismatches.
    $cases = @(
        @{ name = 'type changed'; set = { $number.PropertyDef.AutomaticValueType = 0 }; reset = { $number.PropertyDef.AutomaticValueType = 3 }; like = 'automatic value type is 0*' },
        @{ name = 'increment changed'; set = { $number.AutomaticValue.ANSIncrement = 2 }; reset = { $number.AutomaticValue.ANSIncrement = 1 }; like = 'auto-number increment is 2*' },
        @{ name = 'expression changed'; set = { $script:savedExpr = $title.AutomaticValue.CVSExpression; $title.AutomaticValue.CVSExpression = 'Other' }; reset = { $title.AutomaticValue.CVSExpression = $script:savedExpr }; like = "placeholder expression is 'Other'" },
        @{ name = 'automatic value missing'; set = { $script:savedAv = $title.AutomaticValue; $title.AutomaticValue = $null }; reset = { $title.AutomaticValue = $script:savedAv }; like = 'automatic value is missing' },
        @{ name = 'class name property changed'; set = { $class.NamePropertyDef = 0 }; reset = { $class.NamePropertyDef = $title.PropertyDef.ID }; like = 'name property is 0*' }
    )
    foreach ($case in $cases) {
        & $case.set
        $script:result = New-TestResult
        Invoke-ReadbackPlan $plan.planId
        $hit = @($script:result.readback | Where-Object { $_.status -ceq 'mismatch' -and $_.detail -clike $case.like })
        & $case.reset
        Assert-Test "readback reports: $($case.name)" ($hit.Count -eq 1)
    }
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'readback matches again after the values are restored' ($script:result.errors.Count -eq 0)

    # 7. Rollback and post-rollback readback.
    $OpenAutoValueGuard = $false
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'rollback removes the class, then the properties, values and list' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'rolledBack' -and $script:fakeClasses.Count -eq 0 -and
        $script:fakeProperties.Count -eq 0 -and $script:fakeLists.Count -eq 0 -and
        ($script:removeOrder -join ',') -ceq 'class,propertyDef,propertyDef,propertyDef,propertyDef,value,value,valueList')
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'post-rollback readback reports every item absent' (
        $script:result.errors.Count -eq 0 -and $script:result.readback.Count -eq 8 -and
        @($script:result.readback | Where-Object { $_.detail -cne 'not present after rollback' }).Count -eq 0)

    # 8. The switch is refused outside -PlanId.
    foreach ($name in $paramNames) { Set-Variable -Name $name -Value $null }
    $ProvisioningProfile = 'FirstPass'
    $OpenAutoValueGuard = $true
    $Readback = $plan.planId
    Assert-Test '-OpenAutoValueGuard with -Readback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')
    $Readback = $null
    $Rollback = $plan.planId
    Assert-Test '-OpenAutoValueGuard with -Rollback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')

    Write-Output "PASS: $($script:passed) checks"
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
