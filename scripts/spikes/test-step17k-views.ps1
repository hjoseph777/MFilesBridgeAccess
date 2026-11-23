# Step 17k (PRD D52, 2026-11-22): offline tests for common views (ACME 1.3.10, "Active grouped by customer" and
# "About to expire"). Real checker (subprocess), real planner function, real bridge-apply functions against fakes that
# behave like the live COM objects: owners without a default member, enumerable collections. No vault connection.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:commandRoot = Join-Path $root 'scripts'
. (Join-Path $script:commandRoot '_mfiles-common.ps1')
. (Join-Path $script:commandRoot 'lib\provisioning-apply.ps1')

Add-Type -TypeDefinition @'
public class FakeAliases17k { public string Value = ""; }
public class FakeStateAdmin17k {
    public int ID; public string Name = ""; public object StateACL; public object Preconditions;
    public bool ActionSendNotification; public object ActionSendNotificationDefinition;
    public bool ActionSetPermissions; public object ActionSetPermissionsDetailedDefinition; public object ActionSetPermissionsDefinition;
    public bool ActionCreateSeparateAssignment; public object ActionCreateSeparateAssignmentDefinition;
    public FakeAliases17k SemanticAliases = new FakeAliases17k();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeStateTransition17k {
    public int ID; public string Name = ""; public int FromState = -1; public int ToState = -1; public int TriggerMode;
    public object AccessControlList; public object TriggerCriteria;
    public FakeAliases17k SemanticAliases = new FakeAliases17k();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeObjectType17k {
    public int ID; public string NameSingular = ""; public string NamePlural = ""; public bool RealObjectType; public bool External;
    public bool CanHaveFiles; public bool Hierarchical; public int OwnerPropertyDef; public int DefaultPropertyDef;
}
public class FakeObjTypeAdmin17k { public FakeObjectType17k ObjectType = new FakeObjectType17k(); public FakeAliases17k SemanticAliases = new FakeAliases17k(); }
public class FakeValueListItem17k { public int ID; public string Name = ""; public int ValueListID; }
public class FakePropertyDef17k { public int ID; public string Name = ""; public int DataType; public bool BasedOnValueList; public int ValueList; public bool ObjectsSearchableByThisProperty; }
public class FakePropertyDefAdmin17k { public FakePropertyDef17k PropertyDef = new FakePropertyDef17k(); public FakeAliases17k SemanticAliases = new FakeAliases17k(); }
public class FakeExpression17k {
    private int propertyDef;
    public int Type;
    public int DataPropertyValuePropertyDef { get { return propertyDef; } set { propertyDef = value; Type = 1; } }
}
public class FakeTypedValue17k {
    public int DataType; public object Value;
    public void SetValue(int dataType, object value) { DataType = dataType; Value = value; }
    public int GetLookupID() { return System.Convert.ToInt32(Value); }
}
public class FakeSearchCondition17k {
    public FakeExpression17k Expression = new FakeExpression17k();
    public int ConditionType;
    public FakeTypedValue17k TypedValue = new FakeTypedValue17k();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeList17k : System.Collections.IEnumerable {
    public System.Collections.Generic.List<object> Items = new System.Collections.Generic.List<object>();
    public void Add(int index, object item) { Items.Add(item); }
    public int Count { get { return Items.Count; } }
    public System.Collections.IEnumerator GetEnumerator() { return Items.GetEnumerator(); }
}
public class FakeExpressionEx17k { public object Expression; }
public class FakeView17k {
    public int ID; public string Name = ""; public bool Common; public int ViewType; public object SearchConditions; public object Levels;
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
'@

class FakeChildren17k : System.Collections.IEnumerable {
    [System.Collections.Generic.List[object]]$Items
    FakeChildren17k() { $this.Items = [System.Collections.Generic.List[object]]::new() }
    [void] Add([int]$index, [object]$item) {
        $script:fakeNextId++
        $item.ID = $script:fakeNextId
        $this.Items.Add($item)
    }
    [System.Collections.IEnumerator] GetEnumerator() { return $this.Items.GetEnumerator() }
}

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
$planFunctions = @{}
$planAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:commandRoot 'bridge-plan.ps1'), [ref]$null, [ref]$null)
foreach ($node in @($planAst.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Add-ViewDecisions' })) {
    # Renamed on import so it does not replace the apply script's Get-VaultViewList (both are identical).
    . ([scriptblock]::Create($node.Extent.Text))
}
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
        'MFilesAPI.WorkflowAdmin' {
            return [pscustomobject]@{
                Workflow = [pscustomobject]@{ ID = 0; Name = '' }; SemanticAliases = [FakeAliases17k]::new()
                States = [FakeChildren17k]::new(); StateTransitions = [FakeChildren17k]::new()
            }
        }
        'MFilesAPI.StateAdmin' { return [FakeStateAdmin17k]::new() }
        'MFilesAPI.StateTransition' { return [FakeStateTransition17k]::new() }
        'MFilesAPI.ObjTypeAdmin' { return [FakeObjTypeAdmin17k]::new() }
        'MFilesAPI.ValueListItem' { return [FakeValueListItem17k]::new() }
        'MFilesAPI.PropertyDefAdmin' { return [FakePropertyDefAdmin17k]::new() }
        'MFilesAPI.View' { return [FakeView17k]::new() }
        'MFilesAPI.SearchConditions' { return , [FakeList17k]::new() }
        'MFilesAPI.SearchCondition' { return [FakeSearchCondition17k]::new() }
        'MFilesAPI.ExpressionExs' { return , [FakeList17k]::new() }
        'MFilesAPI.ExpressionEx' { return [FakeExpressionEx17k]::new() }
        'MFilesAPI.Expression' { return [FakeExpression17k]::new() }
        default { throw "Unexpected fake object type: $ComObject" }
    }
}
function Connect-BridgeVault { return @{ Vault = $script:fakeVault } }
function Invoke-PlanVerify([string]$Id) { return @{ ok = $true; errors = @() } }
function Confirm-Write([string]$Action, [string]$Id, [string]$Binding) { $script:confirmCount++; return @{ mock = $true; action = $Action } }
function Get-Counts($Vault) {
    return [ordered]@{ valueLists = $script:fakeLists.Count; objectTypes = 0; properties = $script:fakeProperties.Count; classes = 0; workflows = $script:fakeWorkflows.Count; metadataVersion = 1 }
}

$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
$SupportedKinds = @('valueList', 'value', 'objectType', 'propertyDef', 'implicitClassAssociation', 'workflow', 'state', 'transition', 'class', 'userGroup', 'view')
$ChildKinds = @('value', 'state', 'transition')
$WorkflowKinds = @('workflow', 'state', 'transition', 'automaticState', 'automaticTransition')
$DataTypes = @{ Text = 1; Integer = 2; Floating = 3; Date = 5; Timestamp = 7; Boolean = 8; Lookup = 9; MultiSelectLookup = 10; MultiLineText = 13 }
$NamePropertyName = 'Name or title'
$ProvisioningProfile = 'FirstPass'
foreach ($switchName in @('OpenPermissionGuard', 'OpenGroupGuard', 'OpenSetPermissionsGuard', 'OpenEntryTransitionGuard', 'OpenTransitionCriteriaGuard', 'OpenPreconditionGuard', 'OpenAssignmentGuard', 'OpenDateCriteriaGuard', 'OpenViewGuard')) {
    Set-Variable -Name $switchName -Value $false
}
$script:ProvisioningGuardOpen = $false
foreach ($flag in @('entryTransitionScopeOpen', 'criteriaScopeOpen', 'preconditionScopeOpen', 'assignmentScopeOpen', 'dateCriteriaScopeOpen', 'viewScopeOpen')) { Set-Variable -Scope Script -Name $flag -Value $false }
$script:confirmCount = 0
$script:fakeNextId = 700
$script:fakeWorkflows = [System.Collections.Generic.List[object]]::new()
$script:fakeProperties = [System.Collections.Generic.List[object]]::new()
$script:fakeLists = [System.Collections.Generic.List[object]]::new()
$script:fakeItems = [System.Collections.Generic.List[object]]::new()
$script:fakeViews = [System.Collections.Generic.List[object]]::new()
$script:removeOrder = [System.Collections.Generic.List[string]]::new()

$ops = [pscustomobject]@{}
$ops | Add-Member ScriptMethod GetWorkflowsAdmin { return $script:fakeWorkflows.ToArray() }
$ops | Add-Member ScriptMethod AddWorkflowAdmin { param($admin) $script:fakeNextId++; $admin.Workflow.ID = $script:fakeNextId; $script:fakeWorkflows.Add($admin); return $admin }
$ops | Add-Member ScriptMethod GetWorkflowAdmin { param($id) $f = @($script:fakeWorkflows | Where-Object { $_.Workflow.ID -eq $id }); if ($f.Count -ne 1) { throw 'Fake workflow not found.' }; return $f[0] }
$ops | Add-Member ScriptMethod UpdateWorkflowAdmin { param($admin) return $admin }
$ops | Add-Member ScriptMethod RemoveWorkflowAdmin { param($id) $f = @($script:fakeWorkflows | Where-Object { $_.Workflow.ID -eq $id }); $script:removeOrder.Add('workflow'); [void]$script:fakeWorkflows.Remove($f[0]) }
$propOps = [pscustomobject]@{}
$propOps | Add-Member ScriptMethod GetPropertyDefsAdmin { return $script:fakeProperties.ToArray() }
$propOps | Add-Member ScriptMethod AddPropertyDefAdmin { param($admin, $extra) $script:fakeNextId++; $admin.PropertyDef.ID = $script:fakeNextId; $script:fakeProperties.Add($admin); return $admin }
$propOps | Add-Member ScriptMethod GetPropertyDefAdmin { param($id) $f = @($script:fakeProperties | Where-Object { $_.PropertyDef.ID -eq $id }); if ($f.Count -ne 1) { throw 'Fake property not found.' }; return $f[0] }
$propOps | Add-Member ScriptMethod RemovePropertyDefAdmin { param($id, $a, $b, $c, $d) $f = @($script:fakeProperties | Where-Object { $_.PropertyDef.ID -eq $id }); $script:removeOrder.Add('propertyDef'); [void]$script:fakeProperties.Remove($f[0]) }
$listOps = [pscustomobject]@{}
$listOps | Add-Member ScriptMethod GetValueListsAdmin { return $script:fakeLists.ToArray() }
$listOps | Add-Member ScriptMethod AddValueListAdmin { param($admin) $script:fakeNextId++; $admin.ObjectType.ID = $script:fakeNextId; $script:fakeLists.Add($admin); return $admin }
$listOps | Add-Member ScriptMethod GetValueListAdmin { param($id) $f = @($script:fakeLists | Where-Object { $_.ObjectType.ID -eq $id }); if ($f.Count -ne 1) { throw 'Fake list not found.' }; return $f[0] }
$listOps | Add-Member ScriptMethod RemoveValueListAdmin { param($id) $f = @($script:fakeLists | Where-Object { $_.ObjectType.ID -eq $id }); $script:removeOrder.Add('valueList'); [void]$script:fakeLists.Remove($f[0]) }
$itemOps = [pscustomobject]@{}
$itemOps | Add-Member ScriptMethod GetValueListItems { param($listId, $a, $b) return @($script:fakeItems | Where-Object { $_.ValueListID -eq $listId }) }
$itemOps | Add-Member ScriptMethod AddValueListItem { param($listId, $item, $flag) $script:fakeNextId++; $item.ID = $script:fakeNextId; $script:fakeItems.Add($item); return $item }
$itemOps | Add-Member ScriptMethod RemoveValueListItem { param($listId, $id) $f = @($script:fakeItems | Where-Object { $_.ID -eq $id }); $script:removeOrder.Add('value'); [void]$script:fakeItems.Remove($f[0]) }
$viewOps = [pscustomobject]@{}
$viewOps | Add-Member ScriptMethod GetViews { param($category, $all, $parent) return $script:fakeViews.ToArray() }
$viewOps | Add-Member ScriptMethod AddView { param($view) $script:fakeNextId++; $view.ID = $script:fakeNextId; $script:fakeViews.Add($view); return $view }
$viewOps | Add-Member ScriptMethod GetView { param($id) $f = @($script:fakeViews | Where-Object { $_.ID -eq $id }); if ($f.Count -ne 1) { throw 'Fake view not found.' }; return $f[0] }
$viewOps | Add-Member ScriptMethod RemoveView { param($id) $f = @($script:fakeViews | Where-Object { $_.ID -eq $id }); $script:removeOrder.Add('view'); [void]$script:fakeViews.Remove($f[0]) }
$groupOps = [pscustomobject]@{}
$groupOps | Add-Member ScriptMethod GetUserGroupList { return @([pscustomobject]@{ Key = 1; Name = 'All internal users' }) }
$classOps = [pscustomobject]@{}
$classOps | Add-Member ScriptMethod GetAllObjectClasses { return @() }
$classOps | Add-Member ScriptMethod GetObjectClassesAdmin { param($id) return @() }
$typeOps = [pscustomobject]@{}
$typeOps | Add-Member ScriptMethod GetObjectTypesAdmin { return @() }
$script:fakeVault = [pscustomobject]@{
    Name = 'testVault'; WorkflowOperations = $ops; PropertyDefOperations = $propOps; ValueListOperations = $listOps
    ValueListItemOperations = $itemOps; ViewOperations = $viewOps; UserGroupOperations = $groupOps
    ClassOperations = $classOps; ObjectTypeOperations = $typeOps
}
$script:fakeVault | Add-Member ScriptMethod GetGUID { return '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-17k-" + [guid]::NewGuid().ToString('N'))
$PlanDirectory = Join-Path $tempRoot 'plans'
$JournalDirectory = Join-Path $tempRoot 'applied'
[void](New-Item -ItemType Directory -Path $PlanDirectory -Force)

$fixturePath = Join-Path $root 'blueprints\spikes\views.json'
$fixtureRaw = [IO.File]::ReadAllText($fixturePath)
$fixture = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
$wfName = [string]$fixture.workflows[0].name
$activeView = 'ZZ_SPIKE_Active by customer'
$expiryView = 'ZZ_SPIKE_About to expire'

function New-PlanItems($Blueprint) {
    $items = [System.Collections.Generic.List[object]]::new()
    $list = $Blueprint.valueLists[0]
    $items.Add([ordered]@{ kind = 'valueList'; key = [string]$list.name; name = [string]$list.name; alias = [string]$list.alias; action = 'create' })
    foreach ($value in $list.values) { $items.Add([ordered]@{ kind = 'value'; key = "$($list.name)/$($value.name)"; name = [string]$value.name; alias = ''; action = 'create' }) }
    foreach ($property in $Blueprint.propertyDefs) { $items.Add([ordered]@{ kind = 'propertyDef'; key = [string]$property.name; name = [string]$property.name; alias = [string]$property.alias; action = 'create' }) }
    $wf = $Blueprint.workflows[0]
    $items.Add([ordered]@{ kind = 'workflow'; key = [string]$wf.name; name = [string]$wf.name; alias = ''; action = 'create' })
    foreach ($state in $wf.states) { $items.Add([ordered]@{ kind = 'state'; key = "$($wf.name)/$($state.name)"; name = [string]$state.name; alias = ''; action = 'create' }) }
    foreach ($transition in @($wf.transitions)) { $items.Add([ordered]@{ kind = 'transition'; key = "$($wf.name)/$($transition.name)"; name = [string]$transition.name; alias = ''; action = 'create' }) }
    foreach ($view in @($Blueprint.views)) {
        $conditions = @(foreach ($c in @($view.conditions)) {
            $stateName = $c.state
            $state = @($wf.states | Where-Object { $_.name -ceq $stateName })
            [ordered]@{ workflow = [string]$wf.name; state = [string]$c.state; stateRef = $(if ($state.Count -eq 1) { [string]$state[0].id } else { '' })
                operator = [string]$c.operator; conditionType = $(if ($c.operator -ceq '!=') { 2 } else { 1 }) }
        })
        $items.Add([ordered]@{
            kind = 'view'; key = [string]$view.name; name = [string]$view.name; alias = ''; action = 'create'
            view = [ordered]@{ common = $true; conditions = @($conditions); groupBy = $(if ($view.Contains('groupBy')) { [string]$view.groupBy } else { '' }) }
        })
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
    $bp = Copy-Object $fixture; $bp.views[1].name = $activeView; $checkCases['duplicate view name'] = @($bp, 'E_DUPLICATE')
    $bp = Copy-Object $fixture; $bp.views[0].conditions[0].state = 'ZZ_SPIKE_Unknown'; $checkCases['unknown state'] = @($bp, 'E_MISSING_DEPENDENCY')
    $bp = Copy-Object $fixture; $bp.views[0].conditions[1].state = 'ZZ_SPIKE_Expired'; $checkCases['duplicate state condition'] = @($bp, 'E_DUPLICATE')
    $bp = Copy-Object $fixture; $bp.views[0].groupBy = 'ZZ_SPIKE_Unknown'; $checkCases['undeclared grouping property'] = @($bp, 'E_MISSING_DEPENDENCY')
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].dataType = 'Text'; $bp.propertyDefs[0].Remove('lookupTarget'); $checkCases['grouping property not a lookup'] = @($bp, 'E_UNSUPPORTED')
    $bp = Copy-Object $fixture; $bp.views[0].common = $false; $checkCases['private view'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.views[0].conditions[0].operator = '>'; $checkCases['unsupported operator'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.views[0].conditions = @(); $checkCases['no conditions'] = @($bp, 'E_SCHEMA')
    foreach ($case in $checkCases.Keys) {
        $r = Invoke-Checker $checkCases[$case][0]
        Assert-Test "checker refuses: $case" ($r.ok -eq $false -and @($r.errors | Where-Object { $_.code -ceq $checkCases[$case][1] }).Count -ge 1)
    }
    foreach ($proven in @('transition-expiry.json', 'state-assignment.json', 'state-preconditions.json', 'transition-routing.json', 'entry-transition.json')) {
        $r = Invoke-Checker (ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root "blueprints\spikes\$proven"))) -AsHashtable)
        Assert-Test "checker still accepts $proven" ($r.ok -eq $true)
    }

    # 2. Planner function.
    $script:result = New-TestResult
    $resolved = @{ "workflow:$wfName" = @{ action = 'create' }; 'propertyDef:ZZ_SPIKE_Customer' = @{ action = 'create' } }
    $decisions = [System.Collections.Generic.List[object]]::new()
    Add-ViewDecisions $fixture $script:fakeVault $decisions $resolved
    $hand = New-PlanItems $fixture
    $plannedActive = @($decisions | Where-Object { $_.item.key -ceq $activeView })[0].item
    $handActive = @($hand | Where-Object { $_.key -ceq $activeView })[0]
    Assert-Test 'planner plans two view creates with the resolved shape' (
        $script:result.errors.Count -eq 0 -and $decisions.Count -eq 2 -and $plannedActive.action -ceq 'create' -and
        (ConvertTo-Json $plannedActive.view -Depth 10 -Compress) -ceq (ConvertTo-Json $handActive.view -Depth 10 -Compress))
    $script:fakeViews.Add([FakeView17k]@{ ID = 5; Name = $activeView })
    $script:result = New-TestResult
    $decisions = [System.Collections.Generic.List[object]]::new()
    Add-ViewDecisions $fixture $script:fakeVault $decisions $resolved
    Assert-Test 'planner refuses a view whose name exists' (
        @($decisions | Where-Object { $_.item.key -ceq $activeView })[0].item.action -ceq 'refuse' -and
        @($script:result.errors | Where-Object { $_.code -ceq 'E_DUPLICATE' }).Count -eq 1)
    $script:fakeViews.Clear()
    $script:result = New-TestResult
    $decisions = [System.Collections.Generic.List[object]]::new()
    Add-ViewDecisions $fixture $script:fakeVault $decisions @{ "workflow:$wfName" = @{ action = 'reuse' }; 'propertyDef:ZZ_SPIKE_Customer' = @{ action = 'create' } }
    Assert-Test 'planner refuses views on a workflow not created by the plan' (@($script:result.errors | Where-Object { $_.code -ceq 'E_MISSING_DEPENDENCY' }).Count -eq 2)
    $script:result = New-TestResult
    $decisions = [System.Collections.Generic.List[object]]::new()
    $noViews = Copy-Object $fixture; $noViews.Remove('views')
    Add-ViewDecisions $noViews $null $decisions $resolved
    Assert-Test 'planner reads no views when the blueprint has none' ($decisions.Count -eq 0 -and $script:result.errors.Count -eq 0)

    # 3. Scope guard.
    $approved = Copy-Object $fixture
    $approved.approval = @{ design = $true; approvedBy = 'offline fixture'; date = '2026-11-22' }
    $plan = Save-TestPlan $approved (New-PlanItems $approved)
    Assert-Test 'exact Step 17k plan is in scope' (Test-ViewPlanScope $plan $approved)
    Assert-Test 'other scopes do not claim it' (
        -not (Test-DateCriteriaPlanScope $plan $approved) -and -not (Test-TransitionCriteriaPlanScope $plan $approved) -and
        -not (Test-PreconditionPlanScope $plan $approved) -and -not (Test-AssignmentPlanScope $plan $approved) -and
        -not (Test-EntryTransitionPlanScope $plan $approved) -and -not (Test-PermissionPlanScope $plan $approved))
    $implicitItems = @(New-PlanItems $fixture) + @([ordered]@{ kind = 'propertyDef'; key = 'Owner (ZZ_SPIKE_Customers)'; name = 'Owner'; action = 'implicit' })
    Assert-Test 'implicit plan items are allowed' (Test-ViewPlanScope (Save-TestPlan $fixture $implicitItems) $fixture)
    $scopeCases = [ordered]@{}
    $bp = Copy-Object $fixture; $bp.views = @($bp.views[0]); $scopeCases['one view'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.views = @(); $scopeCases['no views'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.views = $null; $scopeCases['views null'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.views[0].name = 'Active by customer'; $scopeCases['non-spike view name'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.views[1].groupBy = 'ZZ_SPIKE_Other'; $scopeCases['grouping on another property'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[0].actions = @(@{ type = 'notification'; subject = 's'; message = 'm'; recipients = @('x') }); $scopeCases['state action'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].automatic = $true; $scopeCases['automatic transition'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.valueLists[0].mode = 'reuse'; $scopeCases['value list not created'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].lookupTarget.name = 'Region'; $scopeCases['lookup to another list'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.classes = @(@{ name = 'ZZ_SPIKE_Class' }); $scopeCases['class present'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.usersAndGroups = @(@{ group = 'ZZ_SPIKE_Permission_Readers'; members = @(); mode = 'reuse' }); $scopeCases['group present'] = @($bp, (New-PlanItems $bp))
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $activeView })[0].view.conditions[0].conditionType = 1; $scopeCases['planned operator differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $activeView })[0].view.groupBy = ''; $scopeCases['planned grouping missing'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $activeView })[0].view.conditions[0].stateRef = 'active'; $scopeCases['planned state differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $activeView })[0].Remove('view'); $scopeCases['plan item lacks the view shape'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $expiryView })[0].action = 'reuse'; $scopeCases['view planned as reuse'] = @($fixture, $items)
    $items = @(New-PlanItems $fixture) + @([ordered]@{ kind = 'class'; key = 'ZZ_SPIKE_C'; name = 'ZZ_SPIKE_C'; action = 'create' }); $scopeCases['extra plan item'] = @($fixture, $items)
    $scopeCases['empty plan'] = @($fixture, @())
    foreach ($case in $scopeCases.Keys) {
        $p = Save-TestPlan $scopeCases[$case][0] $scopeCases[$case][1]
        Assert-Test "scope refuses: $case" (-not (Test-ViewPlanScope $p $scopeCases[$case][0]))
    }
    Assert-Test 'scope refuses a null plan and a null blueprint' (-not (Test-ViewPlanScope $null $fixture) -and -not (Test-ViewPlanScope $plan $null))

    # 4. Guards and builder.
    $demo = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root 'blueprints\acme-demo-1.0.json'))) -AsHashtable
    Assert-Test 'guard passes a blueprint without views, switch closed' ((Get-ErrorCode { Assert-ViewApplyGuard $demo }) -ceq '')
    Assert-Test 'guard refuses the fixture with the switch closed' ((Get-ErrorCode { Assert-ViewApplyGuard $approved $plan }) -ceq 'E_VIEW_GUARD_CLOSED')
    $work = [pscustomobject]@{ kind = 'view'; key = $activeView; name = $activeView; entry = $fixture.views[0]; planItem = $handActive }
    Assert-Test 'writer refuses with the switch closed' ((Get-ErrorCode { Invoke-Create $script:fakeVault $work 0 0 0 }) -ceq 'E_VIEW_GUARD_CLOSED')
    $OpenViewGuard = $true
    Assert-Test 'writer refuses with the switch open but no accepted scope' ((Get-ErrorCode { Invoke-Create $script:fakeVault $work 0 0 0 }) -ceq 'E_VIEW_GUARD_CLOSED')
    $script:viewScopeOpen = $true
    Assert-Test 'writer refuses without resolved states' ((Get-ErrorCode { Invoke-Create $script:fakeVault $work 0 0 0 }) -ceq 'E_PLAN_STALE')
    $OpenViewGuard = $false
    $script:viewScopeOpen = $false
    $work | Add-Member -NotePropertyName viewStateIds -NotePropertyValue @(31, 32)
    $work | Add-Member -NotePropertyName viewGroupById -NotePropertyValue 77
    $built = New-ViewDefinition $work
    $builtConditions = @(foreach ($c in $built.SearchConditions) { $c })
    $builtLevels = @(foreach ($l in $built.Levels) { $l })
    Assert-Test 'builder: common normal view, two state conditions (!=, Lookup IDs), one grouping level' (
        $built.Name -ceq $activeView -and $built.Common -and $built.ViewType -eq 0 -and $builtConditions.Count -eq 2 -and
        $builtConditions[0].Expression.DataPropertyValuePropertyDef -eq 39 -and $builtConditions[0].ConditionType -eq 2 -and
        $builtConditions[0].TypedValue.DataType -eq 9 -and $builtConditions[1].TypedValue.GetLookupID() -eq 32 -and
        $builtLevels.Count -eq 1 -and $builtLevels[0].Expression.DataPropertyValuePropertyDef -eq 77)

    # 5. Apply: closed switch, dry run, open switch.
    $script:result = New-TestResult
    $code = Get-ErrorCode { Invoke-ApplyPlan $plan.planId $true }
    Assert-Test 'apply without -OpenViewGuard is refused and writes nothing' (
        $code -ceq 'E_VIEW_GUARD_CLOSED' -and $script:fakeViews.Count -eq 0 -and $script:fakeWorkflows.Count -eq 0 -and
        $null -eq (Get-Journal $plan.planId) -and $script:confirmCount -eq 0)
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $false
    Assert-Test 'dry run needs no switch, writes nothing and lists twelve creates' (
        $script:result.errors.Count -eq 0 -and $script:fakeViews.Count -eq 0 -and $script:confirmCount -eq 0 -and
        @($script:result.items | Where-Object { $_.action -ceq 'create' }).Count -eq 12)
    $OpenViewGuard = $true
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'apply completes with readback match on every item' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'complete' -and $script:result.readback.Count -eq 12 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)
    $wfAdmin = $script:fakeWorkflows[0]
    $stateId = @{}
    foreach ($s in $wfAdmin.States) { $stateId[$s.Name] = $s.ID }
    $propertyId = [int]$script:fakeProperties[0].PropertyDef.ID
    $active = @($script:fakeViews | Where-Object { $_.Name -ceq $activeView })[0]
    $expiry = @($script:fakeViews | Where-Object { $_.Name -ceq $expiryView })[0]
    $activeConditions = @(foreach ($c in $active.SearchConditions) { $c })
    $expiryConditions = @(foreach ($c in $expiry.SearchConditions) { $c })
    Assert-Test 'views written: Active excludes Expired and Discarded and groups by the lookup; About to expire is one state' (
        $script:fakeViews.Count -eq 2 -and $active.Common -and $expiry.Common -and $activeConditions.Count -eq 2 -and
        $activeConditions[0].TypedValue.GetLookupID() -eq $stateId['ZZ_SPIKE_Expired'] -and $activeConditions[1].TypedValue.GetLookupID() -eq $stateId['ZZ_SPIKE_Discarded'] -and
        @(foreach ($l in $active.Levels) { $l })[0].Expression.DataPropertyValuePropertyDef -eq $propertyId -and
        $expiryConditions.Count -eq 1 -and $expiryConditions[0].ConditionType -eq 1 -and $expiryConditions[0].TypedValue.GetLookupID() -eq $stateId['ZZ_SPIKE_AboutToExpire'] -and
        $null -eq $expiry.Levels)
    $activeJournal = @($journal.entries | Where-Object { $_.kind -ceq 'view' -and $_.name -ceq $activeView })[0]
    Assert-Test 'journal records each view with state IDs and the grouping property ID' (
        $null -ne $activeJournal -and $activeJournal.rollback -eq $true -and @($activeJournal.conditions).Count -eq 2 -and
        [int]$activeJournal.groupByPropertyId -eq $propertyId -and [int]$activeJournal.conditions[0].stateId -eq $stateId['ZZ_SPIKE_Expired'])
    Assert-Test 'Step 17k-fix: the property the bridge created is searchable' ($script:fakeProperties[0].PropertyDef.ObjectsSearchableByThisProperty -eq $true)

    # 6. Readback mismatches.
    $c0 = $activeConditions[0]
    $cases = @(
        @{ name = 'changed state'; set = { $c0.TypedValue.Value = 1 }; reset = { $c0.TypedValue.Value = $stateId['ZZ_SPIKE_Expired'] }; like = 'view condition on state*' },
        @{ name = 'changed operator'; set = { $c0.ConditionType = 1 }; reset = { $c0.ConditionType = 2 }; like = 'view condition on state*' },
        @{ name = 'not common'; set = { $active.Common = $false }; reset = { $active.Common = $true }; like = 'view is not common' },
        @{ name = 'renamed'; set = { $active.Name = 'Other' }; reset = { $active.Name = $activeView }; like = "name is 'Other'" },
        @{ name = 'grouping removed'; set = { $script:savedLevels = $active.Levels; $active.Levels = [FakeList17k]::new() }; reset = { $active.Levels = $script:savedLevels }; like = 'view holds 0 grouping levels, expected 1' },
        @{ name = 'grouping on another property'; set = { @(foreach ($l in $active.Levels) { $l })[0].Expression.DataPropertyValuePropertyDef = 1 }; reset = { @(foreach ($l in $active.Levels) { $l })[0].Expression.DataPropertyValuePropertyDef = $propertyId }; like = 'view groups by property 1*' },
        @{ name = 'view missing'; set = { $script:savedView = $active; [void]$script:fakeViews.Remove($active) }; reset = { $script:fakeViews.Add($script:savedView) }; like = 'view not found' },
        @{ name = 'Step 17k-fix: property not searchable'; set = { $script:fakeProperties[0].PropertyDef.ObjectsSearchableByThisProperty = $false }; reset = { $script:fakeProperties[0].PropertyDef.ObjectsSearchableByThisProperty = $true }; like = 'property is not searchable' }
    )
    foreach ($case in $cases) {
        & $case.set
        $script:result = New-TestResult
        Invoke-ReadbackPlan $plan.planId
        $hit = @($script:result.readback | Where-Object { $_.status -ceq 'mismatch' -and $_.detail -clike $case.like })
        & $case.reset
        Assert-Test "readback reports: $($case.name)" ($hit.Count -eq 1)
    }
    $extra = [FakeSearchCondition17k]::new()
    $active.SearchConditions.Items.Add($extra)
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    $active.SearchConditions.Items.Remove($extra) | Out-Null
    Assert-Test 'an extra server condition is a warning, not a mismatch' (
        $script:result.errors.Count -eq 0 -and @($script:result.warnings | Where-Object { $_.code -ceq 'W_VIEW_EXTRA_CONDITION' }).Count -eq 1)

    # 7. Rollback and post-rollback readback.
    $OpenViewGuard = $false
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'rollback removes the views first, then the workflow, property, values and list' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'rolledBack' -and $script:fakeViews.Count -eq 0 -and
        $script:fakeWorkflows.Count -eq 0 -and $script:fakeProperties.Count -eq 0 -and $script:fakeLists.Count -eq 0 -and
        ($script:removeOrder -join ',') -ceq 'view,view,workflow,propertyDef,value,value,valueList')
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'post-rollback readback reports every item absent' (
        $script:result.errors.Count -eq 0 -and $script:result.readback.Count -eq 12 -and
        @($script:result.readback | Where-Object { $_.detail -cne 'not present after rollback' }).Count -eq 0)

    # 8. The switch is refused outside -PlanId.
    foreach ($name in $paramNames) { Set-Variable -Name $name -Value $null }
    $ProvisioningProfile = 'FirstPass'
    $OpenViewGuard = $true
    $Readback = $plan.planId
    Assert-Test '-OpenViewGuard with -Readback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')
    $Readback = $null
    $Rollback = $plan.planId
    Assert-Test '-OpenViewGuard with -Rollback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')

    Write-Output "PASS: $($script:passed) checks"
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
