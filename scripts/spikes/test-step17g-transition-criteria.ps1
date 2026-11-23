# Step 17g (PRD D52, 2026-11-22): offline tests for automatic transitions with one property-value criterion.
# Real checker (subprocess), real planner function, real bridge-apply functions against fakes that behave like the
# live COM objects: owners without a default member, enumerable collections. No vault or server connection.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:commandRoot = Join-Path $root 'scripts'
. (Join-Path $script:commandRoot '_mfiles-common.ps1')
. (Join-Path $script:commandRoot 'lib\provisioning-apply.ps1')

Add-Type -TypeDefinition @'
public class FakeAliases17g { public string Value = ""; }
public class FakeStateAdmin17g {
    public int ID; public string Name = ""; public object StateACL;
    public bool ActionSendNotification; public object ActionSendNotificationDefinition;
    public bool ActionSetPermissions; public object ActionSetPermissionsDetailedDefinition; public object ActionSetPermissionsDefinition;
    public FakeAliases17g SemanticAliases = new FakeAliases17g();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeStateTransition17g {
    public int ID; public string Name = ""; public int FromState = -1; public int ToState = -1; public int TriggerMode;
    public object AccessControlList; public object TriggerCriteria;
    public FakeAliases17g SemanticAliases = new FakeAliases17g();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakePropertyDef17g { public int ID; public string Name = ""; public int DataType; public bool BasedOnValueList; public int ValueList; public bool ObjectsSearchableByThisProperty; }
public class FakePropertyDefAdmin17g {
    public FakePropertyDef17g PropertyDef = new FakePropertyDef17g();
    public FakeAliases17g SemanticAliases = new FakeAliases17g();
}
public class FakeExpression17g {
    private int propertyDef;
    public int Type;
    public int DataPropertyValuePropertyDef { get { return propertyDef; } set { propertyDef = value; Type = 1; } }
}
public class FakeTypedValue17g {
    public int DataType; public object Value;
    public void SetValue(int dataType, object value) { DataType = dataType; Value = value; }
}
public class FakeSearchCondition17g {
    public FakeExpression17g Expression = new FakeExpression17g();
    public int ConditionType;
    public FakeTypedValue17g TypedValue = new FakeTypedValue17g();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeSearchConditions17g : System.Collections.IEnumerable {
    public System.Collections.Generic.List<object> Items = new System.Collections.Generic.List<object>();
    public void Add(int index, object item) { Items.Add(item); }
    public int Count { get { return Items.Count; } }
    public System.Collections.IEnumerator GetEnumerator() { return Items.GetEnumerator(); }
}
'@

class FakeChildren17g : System.Collections.IEnumerable {
    [System.Collections.Generic.List[object]]$Items
    FakeChildren17g() { $this.Items = [System.Collections.Generic.List[object]]::new() }
    [void] Add([int]$index, [object]$item) {
        $script:fakeNextId++
        $item.ID = $script:fakeNextId
        $this.Items.Add($item)
    }
    [System.Collections.IEnumerator] GetEnumerator() { return $this.Items.GetEnumerator() }
}
class FakeAcl17g : System.Collections.IEnumerable {
    [object]$CustomComponent
    [System.Collections.IEnumerator] GetEnumerator() {
        $list = [System.Collections.Generic.List[object]]::new()
        $list.Add([pscustomobject]@{ Kind = 'AccessControlEntry' })
        return $list.GetEnumerator()
    }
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
. Import-ScriptFunctions (Join-Path $script:commandRoot 'bridge-plan.ps1') @('Add-WorkflowCriteriaPlans', 'Add-WorkflowPermissionPlans')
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

# Fakes for COM creation, the vault, approval and plan verification.
function New-Object {
    param([string]$ComObject)
    switch ($ComObject) {
        'MFilesAPI.WorkflowAdmin' {
            return [pscustomobject]@{
                Workflow = [pscustomobject]@{ ID = 0; Name = '' }; SemanticAliases = [FakeAliases17g]::new()
                States = [FakeChildren17g]::new(); StateTransitions = [FakeChildren17g]::new()
            }
        }
        'MFilesAPI.StateAdmin' { return [FakeStateAdmin17g]::new() }
        'MFilesAPI.StateTransition' { return [FakeStateTransition17g]::new() }
        'MFilesAPI.PropertyDefAdmin' { return [FakePropertyDefAdmin17g]::new() }
        'MFilesAPI.SearchCondition' { return [FakeSearchCondition17g]::new() }
        'MFilesAPI.SearchConditions' { return , [FakeSearchConditions17g]::new() }
        default { throw "Unexpected fake object type: $ComObject" }
    }
}
function New-WorkflowNotificationComObject([string]$TypeName) {
    switch ($TypeName) {
        'AccessControlListClass' { return , [FakeAcl17g]::new() }
        'AccessControlListComponentClass' { return [pscustomobject]@{ AccessControlEntries = $null } }
        'AccessControlEntryKeyClass' {
            $key = [pscustomobject]@{ UserOrGroupID = 0; IsGroup = $false; IsPseudoUser = $false }
            $key | Add-Member ScriptMethod SetUserOrGroupID { param($id, $group) $this.UserOrGroupID = $id; $this.IsGroup = $group }
            return $key
        }
        'AccessControlEntryDataClass' {
            $data = [pscustomobject]@{ ReadPermission = 0; EditPermission = 0; DeletePermission = 0; ChangePermissionsPermission = 0 }
            $data | Add-Member ScriptMethod SetAllPermissions { param($value) $this.ReadPermission = $value; $this.EditPermission = $value; $this.DeletePermission = $value; $this.ChangePermissionsPermission = $value }
            return $data
        }
        'AccessControlEntryContainerClass' {
            $container = [pscustomobject]@{ pairs = [System.Collections.Generic.List[object]]::new() }
            $container | Add-Member ScriptMethod Add { param($key, $data) $this.pairs.Add(@{ key = $key; data = $data }) }
            $container | Add-Member ScriptMethod GetKeys { return , @($this.pairs | ForEach-Object { $_.key }) }
            $container | Add-Member ScriptMethod At { param($key) return @($this.pairs | Where-Object { $_.key.UserOrGroupID -eq $key.UserOrGroupID })[0].data }
            return $container
        }
        default { throw "Unexpected fake COM class: $TypeName" }
    }
}
function Connect-BridgeVault { return @{ Vault = $script:fakeVault } }
function Invoke-PlanVerify([string]$Id) { return @{ ok = $true; errors = @() } }
function Confirm-Write([string]$Action, [string]$Id, [string]$Binding) { $script:confirmCount++; return @{ mock = $true; action = $Action } }
function Get-Counts($Vault) {
    return [ordered]@{ valueLists = 0; objectTypes = 0; properties = $script:fakeProperties.Count; classes = 0; workflows = $script:fakeWorkflows.Count; metadataVersion = 1 }
}

$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
$SupportedKinds = @('valueList', 'value', 'objectType', 'propertyDef', 'implicitClassAssociation', 'workflow', 'state', 'transition', 'class', 'userGroup')
$ChildKinds = @('value', 'state', 'transition')
$WorkflowKinds = @('workflow', 'state', 'transition', 'automaticState', 'automaticTransition')
$DataTypes = @{ Text = 1; Integer = 2; Floating = 3; Date = 5; Timestamp = 7; Boolean = 8; Lookup = 9; MultiSelectLookup = 10; MultiLineText = 13 }
$NamePropertyName = 'Name or title'
$ProvisioningProfile = 'FirstPass'
$OpenPermissionGuard = $false
$OpenGroupGuard = $false
$OpenSetPermissionsGuard = $false
$OpenEntryTransitionGuard = $false
$OpenTransitionCriteriaGuard = $false
$script:ProvisioningGuardOpen = $false
$script:entryTransitionScopeOpen = $false
$script:criteriaScopeOpen = $false
$script:confirmCount = 0
$script:fakeNextId = 900
$script:fakeWorkflows = [System.Collections.Generic.List[object]]::new()
$script:fakeProperties = [System.Collections.Generic.List[object]]::new()
$script:removeOrder = [System.Collections.Generic.List[string]]::new()
$ops = [pscustomobject]@{}
$ops | Add-Member ScriptMethod GetWorkflowsAdmin { return $script:fakeWorkflows.ToArray() }
$ops | Add-Member ScriptMethod AddWorkflowAdmin { param($admin) $script:fakeNextId++; $admin.Workflow.ID = $script:fakeNextId; $script:fakeWorkflows.Add($admin); return $admin }
$ops | Add-Member ScriptMethod GetWorkflowAdmin {
    param($id)
    $found = @($script:fakeWorkflows | Where-Object { $_.Workflow.ID -eq $id })
    if ($found.Count -ne 1) { throw 'Fake workflow not found exactly once.' }
    return $found[0]
}
$ops | Add-Member ScriptMethod UpdateWorkflowAdmin { param($admin) return $admin }
$ops | Add-Member ScriptMethod RemoveWorkflowAdmin {
    param($id)
    $found = @($script:fakeWorkflows | Where-Object { $_.Workflow.ID -eq $id })
    if ($found.Count -ne 1) { throw 'Fake workflow removal was not unique.' }
    $script:removeOrder.Add('workflow')
    [void]$script:fakeWorkflows.Remove($found[0])
}
$propOps = [pscustomobject]@{}
$propOps | Add-Member ScriptMethod GetPropertyDefsAdmin { return $script:fakeProperties.ToArray() }
$propOps | Add-Member ScriptMethod AddPropertyDefAdmin { param($admin, $extra) $script:fakeNextId++; $admin.PropertyDef.ID = $script:fakeNextId; $script:fakeProperties.Add($admin); return $admin }
$propOps | Add-Member ScriptMethod GetPropertyDefAdmin {
    param($id)
    $found = @($script:fakeProperties | Where-Object { $_.PropertyDef.ID -eq $id })
    if ($found.Count -ne 1) { throw 'Fake property not found exactly once.' }
    return $found[0]
}
$propOps | Add-Member ScriptMethod RemovePropertyDefAdmin {
    param($id, $a, $b, $c, $d)
    $found = @($script:fakeProperties | Where-Object { $_.PropertyDef.ID -eq $id })
    if ($found.Count -ne 1) { throw 'Fake property removal was not unique.' }
    $script:removeOrder.Add('propertyDef')
    [void]$script:fakeProperties.Remove($found[0])
}
$groupOps = [pscustomobject]@{}
$groupOps | Add-Member ScriptMethod GetUserGroupList {
    return @([pscustomobject]@{ Key = 1; Name = 'All internal users' }, [pscustomobject]@{ Key = 106; Name = 'ZZ_SPIKE_Permission_Readers' },
        [pscustomobject]@{ Key = 107; Name = 'ZZ_SPIKE_Permission_Editors' })
}
$classOps = [pscustomobject]@{}
$classOps | Add-Member ScriptMethod GetAllObjectClasses { return @() }
$classOps | Add-Member ScriptMethod GetObjectClassesAdmin { param($id) return @() }
$typeOps = [pscustomobject]@{}
$typeOps | Add-Member ScriptMethod GetObjectTypesAdmin { return @() }
$listOps = [pscustomobject]@{}
$listOps | Add-Member ScriptMethod GetValueListsAdmin { return @() }
$script:fakeVault = [pscustomobject]@{
    Name = 'testVault'; WorkflowOperations = $ops; PropertyDefOperations = $propOps; UserGroupOperations = $groupOps
    ClassOperations = $classOps; ObjectTypeOperations = $typeOps; ValueListOperations = $listOps
}
$script:fakeVault | Add-Member ScriptMethod GetGUID { return '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-17g-" + [guid]::NewGuid().ToString('N'))
$PlanDirectory = Join-Path $tempRoot 'plans'
$JournalDirectory = Join-Path $tempRoot 'applied'
[void](New-Item -ItemType Directory -Path $PlanDirectory -Force)

$fixturePath = Join-Path $root 'blueprints\spikes\transition-routing.json'
$fixtureRaw = [IO.File]::ReadAllText($fixturePath)
$fixture = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
$wfName = [string]$fixture.workflows[0].name
$propertyName = [string]$fixture.propertyDefs[0].name
$conditionTypes = @{ '=' = 1; '!=' = 2; '>' = 3; '<' = 4; '>=' = 5; '<=' = 6 }

function New-GroupSkip([string]$Name, [int]$Id) {
    return [ordered]@{ kind = 'userGroup'; key = $Name; name = $Name; action = 'skip'; reason = 'Exact group name match.'; rollback = 'no (not created by the bridge)'; vaultId = $Id }
}
function New-PlanItems($Blueprint) {
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($property in @($Blueprint.propertyDefs)) {
        $items.Add([ordered]@{ kind = 'propertyDef'; key = [string]$property.name; name = [string]$property.name; alias = [string]$property.alias; action = 'create' })
    }
    $wf = $Blueprint.workflows[0]
    $items.Add([ordered]@{ kind = 'workflow'; key = [string]$wf.name; name = [string]$wf.name; action = 'create' })
    foreach ($state in $wf.states) { $items.Add([ordered]@{ kind = 'state'; key = "$($wf.name)/$($state.name)"; name = [string]$state.name; action = 'create' }) }
    foreach ($transition in $wf.transitions) {
        $item = [ordered]@{ kind = 'transition'; key = "$($wf.name)/$($transition.name)"; name = [string]$transition.name; action = 'create' }
        if ($transition.Contains('condition')) {
            $declared = @($Blueprint.propertyDefs | Where-Object { $_.name -ceq $transition.condition.property })
            $dataType = if ($declared.Count -eq 1) { [string]$declared[0].dataType } else { 'Floating' }
            $item.condition = [ordered]@{
                property = [string]$transition.condition.property; operator = [string]$transition.condition.operator
                conditionType = [int]$conditionTypes[[string]$transition.condition.operator]; dataType = $dataType
                value = if ($dataType -ceq 'Integer') { [long]$transition.condition.value } else { [double]$transition.condition.value }
            }
        }
        if ($transition.Contains('permissions')) {
            $item.permissions = @($transition.permissions | ForEach-Object {
                $id = if ($_.group -ceq 'ZZ_SPIKE_Permission_Readers') { 106 } else { 107 }
                [ordered]@{ group = $_.group; vaultId = $id; read = $_.read; edit = $_.edit; delete = $_.delete; changePermissions = $_.changePermissions }
            })
        }
        $items.Add($item)
    }
    $items.Add((New-GroupSkip 'ZZ_SPIKE_Permission_Readers' 106))
    $items.Add((New-GroupSkip 'ZZ_SPIKE_Permission_Editors' 107))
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
        items = @($Items); securityChanges = @{ title = 'SECURITY CHANGES'; items = @($Items | Where-Object { $_.kind -ceq 'userGroup' }) }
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
function Get-TransitionFake([string]$Name) {
    return @($script:fakeWorkflows[0].StateTransitions | Where-Object { $_.Name -ceq $Name })[0]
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
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.Remove('property'); $checkCases['criterion without property'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.property = 'ZZ_SPIKE_Unknown'; $checkCases['undeclared property'] = @($bp, 'E_MISSING_DEPENDENCY')
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].dataType = 'Text'; $checkCases['Text property'] = @($bp, 'E_UNSUPPORTED')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.value = '50000'; $checkCases['string value'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.Remove('value'); $checkCases['missing value'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].dataType = 'Integer'; $bp.workflows[0].transitions[0].condition.value = 1.5; $checkCases['fraction on Integer'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.Remove('operator'); $checkCases['missing operator'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].permissions = @($bp.workflows[0].transitions[2].permissions[0]); $checkCases['permissions on an automatic transition'] = @($bp, 'E_UNSUPPORTED')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].Remove('condition'); $checkCases['automatic without condition'] = @($bp, 'E_SCHEMA')
    foreach ($case in $checkCases.Keys) {
        $r = Invoke-Checker $checkCases[$case][0]
        Assert-Test "checker refuses: $case" ($r.ok -eq $false -and @($r.errors | Where-Object { $_.code -ceq $checkCases[$case][1] }).Count -ge 1)
    }
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].dataType = 'Integer'
    $r = Invoke-Checker $bp
    Assert-Test 'checker accepts an Integer property with an integer value' ($r.ok -eq $true)
    foreach ($proven in @('state-set-permissions.json', 'state-permissions.json', 'entry-transition.json')) {
        $r = Invoke-Checker (ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root "blueprints\spikes\$proven"))) -AsHashtable)
        Assert-Test "checker still accepts $proven" ($r.ok -eq $true)
    }

    # 2. Planner function.
    $script:result = New-TestResult
    $decisions = @(
        foreach ($t in $fixture.workflows[0].transitions) { @{ item = [ordered]@{ kind = 'transition'; key = "$wfName/$($t.name)"; name = [string]$t.name; action = 'create' } } }
    )
    Add-WorkflowCriteriaPlans $fixture $decisions
    $handItems = New-PlanItems $fixture
    $plannedExec = $decisions[0].item
    $handExec = @($handItems | Where-Object { $_.key -ceq "$wfName/ZZ_SPIKE_RouteExec" })[0]
    Assert-Test 'planner carries the criterion: property, operator, type 3, Floating, 50000' (
        $script:result.errors.Count -eq 0 -and $plannedExec.Contains('condition') -and
        (ConvertTo-Json $plannedExec.condition -Compress) -ceq (ConvertTo-Json $handExec.condition -Compress))
    Assert-Test 'planner maps <= to type 6 and leaves manual transitions without a criterion' (
        $decisions[1].item.condition.conditionType -eq 6 -and -not $decisions[2].item.Contains('condition') -and -not $decisions[3].item.Contains('condition'))
    $script:result = New-TestResult
    $reuse = @(@{ item = [ordered]@{ kind = 'transition'; key = "$wfName/ZZ_SPIKE_RouteExec"; name = 'ZZ_SPIKE_RouteExec'; action = 'reuse' } })
    Add-WorkflowCriteriaPlans $fixture $reuse
    Assert-Test 'planner refuses a criterion on a reused transition' (
        @($script:result.errors | Where-Object { $_.code -ceq 'E_UNSUPPORTED' -and $_.where -ceq "transition.$wfName/ZZ_SPIKE_RouteExec" }).Count -eq 1 -and
        -not $reuse[0].item.Contains('condition'))
    $script:result = New-TestResult
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.property = 'ZZ_SPIKE_Unknown'
    $d = @(@{ item = [ordered]@{ kind = 'transition'; key = "$wfName/ZZ_SPIKE_RouteExec"; name = 'ZZ_SPIKE_RouteExec'; action = 'create' } })
    Add-WorkflowCriteriaPlans $bp $d
    Assert-Test 'planner refuses an undeclared criterion property' (@($script:result.errors | Where-Object { $_.code -ceq 'E_MISSING_DEPENDENCY' }).Count -eq 1 -and -not $d[0].item.Contains('condition'))
    $script:result = New-TestResult
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].dataType = 'Integer'
    $d = @(@{ item = [ordered]@{ kind = 'transition'; key = "$wfName/ZZ_SPIKE_RouteExec"; name = 'ZZ_SPIKE_RouteExec'; action = 'create' } })
    Add-WorkflowCriteriaPlans $bp $d
    Assert-Test 'planner keeps an Integer value as an integer' ($d[0].item.condition.dataType -ceq 'Integer' -and $d[0].item.condition.value -is [long])

    # 3. Scope guard.
    $approved = Copy-Object $fixture
    $approved.approval = @{ design = $true; approvedBy = 'offline fixture'; date = '2026-11-22' }
    $plan = Save-TestPlan $approved (New-PlanItems $approved)
    Assert-Test 'exact Step 17g plan is in scope' (Test-TransitionCriteriaPlanScope $plan $approved)
    Assert-Test 'other security scopes do not claim it' (
        -not (Test-PermissionPlanScope $plan $fixture) -and -not (Test-SetPermissionsPlanScope $plan $fixture) -and
        -not (Test-GroupsOnlyPlanScope $plan $fixture) -and -not (Test-NotificationGroupPlanScope $plan $fixture) -and
        -not (Test-EntryTransitionPlanScope $plan $fixture))
    $scopeCases = [ordered]@{}
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[1].automatic = $false; $bp.workflows[0].transitions[1].Remove('condition'); $bp.workflows[0].transitions[1].permissions = @($bp.workflows[0].transitions[2].permissions[0]); $scopeCases['one automatic transition only'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].permissions = @($bp.workflows[0].transitions[2].permissions[0]); $scopeCases['permissions on an automatic transition'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.function = 'daysTo'; $scopeCases['daysTo function'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.property = 'ZZ_SPIKE_Other'; $scopeCases['criterion on another property'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[2].Remove('permissions'); $scopeCases['manual transition without permissions'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[2].permissions[0].group = 'All internal users'; $scopeCases['non-spike group'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[0].permissions = @($bp.workflows[0].transitions[2].permissions[0]); $scopeCases['state permissions'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states = @($bp.workflows[0].states[0..2]); $scopeCases['three states'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions = $null; $scopeCases['transitions null'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions = @(); $scopeCases['no transitions'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].entryTransition = @{ name = 'ZZ_SPIKE_Entry'; to = 'ZZ_SPIKE_Route' }; $scopeCases['entry transition'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].name = 'WF_Routing'; $scopeCases['non-spike workflow'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].dataType = 'Text'; $scopeCases['Text property'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].mode = 'reuse'; $scopeCases['property not created'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs += @(@{ name = 'ZZ_SPIKE_Second'; alias = 'ZZ_SPIKE.Second'; dataType = 'Floating'; mode = 'create'; source = 'Designed' }); $scopeCases['second property'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs = @(); $scopeCases['no property'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.classes = @(@{ name = 'ZZ_SPIKE_Class' }); $scopeCases['class present'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.usersAndGroups[1].Remove('mode'); $scopeCases['group not reuse'] = @($bp, (New-PlanItems $bp))
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq "$wfName/ZZ_SPIKE_RouteExec" })[0].condition.value = 60000; $scopeCases['planned value differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq "$wfName/ZZ_SPIKE_RouteExec" })[0].condition.conditionType = 5; $scopeCases['planned operator differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq "$wfName/ZZ_SPIKE_RouteExec" })[0].Remove('condition'); $scopeCases['plan item lacks the criterion'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq "$wfName/ZZ_SPIKE_SignExec" })[0].Remove('permissions'); $scopeCases['plan item lacks the permissions'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.kind -ceq 'userGroup' })[0].Remove('vaultId'); $scopeCases['group without vault ID'] = @($fixture, $items)
    $items = @(New-PlanItems $fixture) + @([ordered]@{ kind = 'class'; key = 'ZZ_SPIKE_C'; name = 'ZZ_SPIKE_C'; action = 'create' }); $scopeCases['extra plan item'] = @($fixture, $items)
    $scopeCases['empty plan'] = @($fixture, @())
    foreach ($case in $scopeCases.Keys) {
        $p = Save-TestPlan $scopeCases[$case][0] $scopeCases[$case][1]
        Assert-Test "scope refuses: $case" (-not (Test-TransitionCriteriaPlanScope $p $scopeCases[$case][0]))
    }
    Assert-Test 'scope refuses a null plan and a null blueprint' (
        -not (Test-TransitionCriteriaPlanScope $null $fixture) -and -not (Test-TransitionCriteriaPlanScope $plan $null))

    # 4. Writer guards.
    $work = [pscustomobject]@{ kind = 'transition'; key = "$wfName/ZZ_SPIKE_RouteExec"; name = 'ZZ_SPIKE_RouteExec'; entry = $fixture.workflows[0].transitions[0]; planItem = $handExec; entryTransition = $false }
    Assert-Test 'writer refuses a criterion with the switch closed' ((Get-ErrorCode { Invoke-Create $null $work 1 1 2 }) -ceq 'E_TRANSITION_CRITERIA_GUARD_CLOSED')
    $OpenTransitionCriteriaGuard = $true
    Assert-Test 'writer refuses with the switch open but no accepted scope' ((Get-ErrorCode { Invoke-Create $null $work 1 1 2 }) -ceq 'E_TRANSITION_CRITERIA_GUARD_CLOSED')
    $script:criteriaScopeOpen = $true
    Assert-Test 'writer refuses without a resolved property ID' ((Get-ErrorCode { Invoke-Create $null $work 1 1 2 }) -ceq 'E_PLAN_STALE')
    $OpenTransitionCriteriaGuard = $false
    $script:criteriaScopeOpen = $false
    $criteria = New-TransitionCriteria $handExec.condition 55
    $items = @(foreach ($c in $criteria) { $c })
    Assert-Test 'criteria builder returns the collection, not its item, with one Floating condition' (
        $criteria -is [FakeSearchConditions17g] -and $items.Count -eq 1 -and $items[0].Expression.DataPropertyValuePropertyDef -eq 55 -and
        $items[0].ConditionType -eq 3 -and $items[0].TypedValue.DataType -eq 3 -and $items[0].TypedValue.Value -is [double] -and $items[0].TypedValue.Value -eq 50000)

    # 5. Apply: closed switch, dry run, open switch.
    $script:result = New-TestResult
    $code = Get-ErrorCode { Invoke-ApplyPlan $plan.planId $true }
    Assert-Test 'apply without -OpenTransitionCriteriaGuard is refused and writes nothing' (
        $code -ceq 'E_TRANSITION_CRITERIA_GUARD_CLOSED' -and $script:fakeWorkflows.Count -eq 0 -and $script:fakeProperties.Count -eq 0 -and
        $null -eq (Get-Journal $plan.planId) -and $script:confirmCount -eq 0)
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $false
    Assert-Test 'dry run needs no switch, writes nothing and lists ten creates' (
        $script:result.errors.Count -eq 0 -and $script:fakeWorkflows.Count -eq 0 -and $script:confirmCount -eq 0 -and
        @($script:result.items | Where-Object { $_.action -ceq 'create' }).Count -eq 10)
    $OpenTransitionCriteriaGuard = $true
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'apply completes with readback match on every item' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'complete' -and $script:result.readback.Count -eq 10 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)
    $propertyId = [int]$script:fakeProperties[0].PropertyDef.ID
    $exec = Get-TransitionFake 'ZZ_SPIKE_RouteExec'
    $mgr = Get-TransitionFake 'ZZ_SPIKE_RouteMgr'
    $signExec = Get-TransitionFake 'ZZ_SPIKE_SignExec'
    $execItems = @(foreach ($c in $exec.TriggerCriteria) { $c })
    $mgrItems = @(foreach ($c in $mgr.TriggerCriteria) { $c })
    Assert-Test 'automatic transitions: mode 4, one criterion on the new property, > and <= 50000 Floating' (
        $exec.TriggerMode -eq 4 -and $mgr.TriggerMode -eq 4 -and $execItems.Count -eq 1 -and $mgrItems.Count -eq 1 -and
        $execItems[0].Expression.DataPropertyValuePropertyDef -eq $propertyId -and $execItems[0].ConditionType -eq 3 -and
        $mgrItems[0].ConditionType -eq 6 -and $execItems[0].TypedValue.DataType -eq 3 -and [double]$mgrItems[0].TypedValue.Value -eq 50000 -and
        $null -eq $exec.AccessControlList)
    Assert-Test 'manual transitions: mode 0, no criteria, an ACL written' (
        $signExec.TriggerMode -eq 0 -and $null -eq $signExec.TriggerCriteria -and $null -ne $signExec.AccessControlList)
    $execJournal = @($journal.entries | Where-Object { $_.kind -ceq 'transition' -and $_.name -ceq 'ZZ_SPIKE_RouteExec' })[0]
    Assert-Test 'journal records the criterion with the property ID' (
        $execJournal.Contains('condition') -and [int]$execJournal.condition.propertyId -eq $propertyId -and
        $execJournal.condition.operator -ceq '>' -and [int]$execJournal.condition.conditionType -eq 3 -and
        $execJournal.condition.dataType -ceq 'Floating' -and [double]$execJournal.condition.value -eq 50000)

    # 6. Readback mismatches.
    $c0 = $execItems[0]
    $cases = @(
        @{ name = 'changed value'; set = { $c0.TypedValue.Value = [double]60000 }; reset = { $c0.TypedValue.Value = [double]50000 }; like = 'criterion value is*' },
        @{ name = 'changed operator'; set = { $c0.ConditionType = 5 }; reset = { $c0.ConditionType = 3 }; like = 'criterion operator is*' },
        @{ name = 'changed property'; set = { $c0.Expression.DataPropertyValuePropertyDef = 1 }; reset = { $c0.Expression.DataPropertyValuePropertyDef = $propertyId }; like = 'criterion property is*' },
        @{ name = 'changed data type'; set = { $c0.TypedValue.DataType = 2 }; reset = { $c0.TypedValue.DataType = 3 }; like = 'criterion data type is*' },
        @{ name = 'manual trigger mode'; set = { $exec.TriggerMode = 0 }; reset = { $exec.TriggerMode = 4 }; like = 'trigger mode is 0*' },
        @{ name = 'missing criteria'; set = { $script:savedCriteria = $exec.TriggerCriteria; $exec.TriggerCriteria = $null }; reset = { $exec.TriggerCriteria = $script:savedCriteria }; like = 'trigger criteria are missing' },
        @{ name = 'empty criteria'; set = { $script:savedCriteria = $exec.TriggerCriteria; $exec.TriggerCriteria = [FakeSearchConditions17g]::new() }; reset = { $exec.TriggerCriteria = $script:savedCriteria }; like = 'trigger criteria hold 0*' },
        @{ name = 'two criteria'; set = { $exec.TriggerCriteria.Items.Add($c0) }; reset = { $exec.TriggerCriteria.Items.RemoveAt(1) }; like = 'trigger criteria hold 2*' }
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
    $w = [pscustomobject]@{ kind = 'transition'; key = "$wfName/ZZ_SPIKE_RouteExec"; entry = (Copy-Object $fixture.workflows[0].transitions[0]); entryTransition = $false }
    $w.entry.Remove('condition')
    Assert-Test 'readback refuses a journal criterion that the blueprint lacks' (
        (Test-WorkflowReadback $script:fakeVault $execJournal $w $journal) -ceq 'blueprint and journal differ on the transition criterion')

    # 7. Rollback and post-rollback readback.
    $OpenTransitionCriteriaGuard = $false
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'rollback removes the workflow, then the property' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'rolledBack' -and $script:fakeWorkflows.Count -eq 0 -and
        $script:fakeProperties.Count -eq 0 -and ($script:removeOrder -join ',') -ceq 'workflow,propertyDef')
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'post-rollback readback reports every owned item absent' (
        $script:result.errors.Count -eq 0 -and $script:result.readback.Count -eq 10 -and
        @($script:result.readback | Where-Object { $_.detail -cne 'not present after rollback' }).Count -eq 0)

    # 8. The switch is refused outside -PlanId.
    foreach ($name in $paramNames) { Set-Variable -Name $name -Value $null }
    $ProvisioningProfile = 'FirstPass'
    $OpenTransitionCriteriaGuard = $true
    $Readback = $plan.planId
    Assert-Test '-OpenTransitionCriteriaGuard with -Readback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')
    $Readback = $null
    $Rollback = $plan.planId
    Assert-Test '-OpenTransitionCriteriaGuard with -Rollback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')

    Write-Output "PASS: $($script:passed) checks"
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
