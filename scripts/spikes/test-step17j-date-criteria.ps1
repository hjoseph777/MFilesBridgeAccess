# Step 17j (PRD D52, 2026-11-22): offline tests for automatic transitions on a days-to date criterion (ACME 1.3.8).
# Real checker (subprocess), real planner function, real bridge-apply functions against fakes that behave like the
# live COM objects: owners without a default member, enumerable collections. No vault or server connection.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:commandRoot = Join-Path $root 'scripts'
. (Join-Path $script:commandRoot '_mfiles-common.ps1')
. (Join-Path $script:commandRoot 'lib\provisioning-apply.ps1')

Add-Type -TypeDefinition @'
public class FakeAliases17j { public string Value = ""; }
public class FakeStateAdmin17j {
    public int ID; public string Name = ""; public object StateACL; public object Preconditions;
    public bool ActionSendNotification; public object ActionSendNotificationDefinition;
    public bool ActionSetPermissions; public object ActionSetPermissionsDetailedDefinition; public object ActionSetPermissionsDefinition;
    public bool ActionCreateSeparateAssignment; public object ActionCreateSeparateAssignmentDefinition;
    public FakeAliases17j SemanticAliases = new FakeAliases17j();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeStateTransition17j {
    public int ID; public string Name = ""; public int FromState = -1; public int ToState = -1; public int TriggerMode;
    public object AccessControlList; public object TriggerCriteria;
    public FakeAliases17j SemanticAliases = new FakeAliases17j();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakePropertyDef17j { public int ID; public string Name = ""; public int DataType; public bool BasedOnValueList; public int ValueList; public bool ObjectsSearchableByThisProperty; }
public class FakePropertyDefAdmin17j {
    public FakePropertyDef17j PropertyDef = new FakePropertyDef17j();
    public FakeAliases17j SemanticAliases = new FakeAliases17j();
}
public class FakeDataFunctionCall17j {
    public int DataFunction;
    public void SetDataDaysTo() { DataFunction = 6; }
    public void SetDataDaysFrom() { DataFunction = 5; }
    public void SetDataNoOp() { DataFunction = 0; }
}
public class FakeExpression17j {
    public int Type; public int DataPropertyValuePropertyDef; public int DataPropertyValueDataFunction;
    public void SetPropertyValueExpression(int propertyDef, int pcBehavior, FakeDataFunctionCall17j call) {
        Type = 1; DataPropertyValuePropertyDef = propertyDef; DataPropertyValueDataFunction = call == null ? 0 : call.DataFunction;
    }
}
public class FakeTypedValue17j {
    public int DataType; public object Value;
    public void SetValue(int dataType, object value) { DataType = dataType; Value = value; }
}
public class FakeSearchCondition17j {
    public FakeExpression17j Expression = new FakeExpression17j();
    public int ConditionType;
    public FakeTypedValue17j TypedValue = new FakeTypedValue17j();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeSearchConditions17j : System.Collections.IEnumerable {
    public System.Collections.Generic.List<object> Items = new System.Collections.Generic.List<object>();
    public void Add(int index, object item) { Items.Add(item); }
    public int Count { get { return Items.Count; } }
    public System.Collections.IEnumerator GetEnumerator() { return Items.GetEnumerator(); }
}
'@

class FakeChildren17j : System.Collections.IEnumerable {
    [System.Collections.Generic.List[object]]$Items
    FakeChildren17j() { $this.Items = [System.Collections.Generic.List[object]]::new() }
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
. Import-ScriptFunctions (Join-Path $script:commandRoot 'bridge-plan.ps1') @('Add-WorkflowDateCriteriaPlans', 'Add-WorkflowCriteriaPlans')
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
                Workflow = [pscustomobject]@{ ID = 0; Name = '' }; SemanticAliases = [FakeAliases17j]::new()
                States = [FakeChildren17j]::new(); StateTransitions = [FakeChildren17j]::new()
            }
        }
        'MFilesAPI.StateAdmin' { return [FakeStateAdmin17j]::new() }
        'MFilesAPI.StateTransition' { return [FakeStateTransition17j]::new() }
        'MFilesAPI.PropertyDefAdmin' { return [FakePropertyDefAdmin17j]::new() }
        'MFilesAPI.SearchCondition' { return [FakeSearchCondition17j]::new() }
        'MFilesAPI.SearchConditions' { return , [FakeSearchConditions17j]::new() }
        'MFilesAPI.DataFunctionCall' { return [FakeDataFunctionCall17j]::new() }
        default { throw "Unexpected fake object type: $ComObject" }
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
foreach ($switchName in @('OpenPermissionGuard', 'OpenGroupGuard', 'OpenSetPermissionsGuard', 'OpenEntryTransitionGuard', 'OpenTransitionCriteriaGuard', 'OpenPreconditionGuard', 'OpenAssignmentGuard', 'OpenDateCriteriaGuard')) {
    Set-Variable -Name $switchName -Value $false
}
$script:ProvisioningGuardOpen = $false
foreach ($flag in @('entryTransitionScopeOpen', 'criteriaScopeOpen', 'preconditionScopeOpen', 'assignmentScopeOpen', 'dateCriteriaScopeOpen')) { Set-Variable -Scope Script -Name $flag -Value $false }
$script:confirmCount = 0
$script:fakeNextId = 990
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
$groupOps | Add-Member ScriptMethod GetUserGroupList { return @([pscustomobject]@{ Key = 1; Name = 'All internal users' }) }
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

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-17j-" + [guid]::NewGuid().ToString('N'))
$PlanDirectory = Join-Path $tempRoot 'plans'
$JournalDirectory = Join-Path $tempRoot 'applied'
[void](New-Item -ItemType Directory -Path $PlanDirectory -Force)

$fixturePath = Join-Path $root 'blueprints\spikes\transition-expiry.json'
$fixtureRaw = [IO.File]::ReadAllText($fixturePath)
$fixture = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
$wfName = [string]$fixture.workflows[0].name
$conditionTypes = @{ '=' = 1; '!=' = 2; '>' = 3; '<' = 4; '>=' = 5; '<=' = 6 }

function New-PlanItems($Blueprint) {
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($property in @($Blueprint.propertyDefs)) {
        $items.Add([ordered]@{ kind = 'propertyDef'; key = [string]$property.name; name = [string]$property.name; alias = [string]$property.alias; action = 'create' })
    }
    $wf = $Blueprint.workflows[0]
    $items.Add([ordered]@{ kind = 'workflow'; key = [string]$wf.name; name = [string]$wf.name; action = 'create' })
    foreach ($state in $wf.states) { $items.Add([ordered]@{ kind = 'state'; key = "$($wf.name)/$($state.name)"; name = [string]$state.name; action = 'create' }) }
    foreach ($transition in @($wf.transitions)) {
        $item = [ordered]@{ kind = 'transition'; key = "$($wf.name)/$($transition.name)"; name = [string]$transition.name; action = 'create' }
        if ($transition.Contains('condition')) {
            $item.condition = [ordered]@{
                property = [string]$transition.condition.property; function = 'daysTo'; dataFunction = 6
                operator = [string]$transition.condition.operator; conditionType = [int]$conditionTypes[[string]$transition.condition.operator]
                dataType = 'Integer'; value = [long]$transition.condition.value
            }
        }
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
function Get-TransitionFake([string]$Name) { return @($script:fakeWorkflows[0].StateTransitions | Where-Object { $_.Name -ceq $Name })[0] }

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
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].dataType = 'Text'; $checkCases['non-Date property'] = @($bp, 'E_UNSUPPORTED')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.property = 'ZZ_SPIKE_Unknown'; $checkCases['undeclared property'] = @($bp, 'E_MISSING_DEPENDENCY')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.value = 30.5; $checkCases['fractional value'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.value = '30'; $checkCases['string value'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.Remove('operator'); $checkCases['missing operator'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.Remove('property'); $checkCases['missing property'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.trigger = 'allAssignmentsCompleted'; $checkCases['trigger mixed in'] = @($bp, 'E_UNSUPPORTED')
    foreach ($case in $checkCases.Keys) {
        $r = Invoke-Checker $checkCases[$case][0]
        Assert-Test "checker refuses: $case" ($r.ok -eq $false -and @($r.errors | Where-Object { $_.code -ceq $checkCases[$case][1] }).Count -ge 1)
    }
    foreach ($proven in @('transition-routing.json', 'state-preconditions.json', 'state-assignment.json', 'state-set-permissions.json', 'entry-transition.json')) {
        $r = Invoke-Checker (ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root "blueprints\spikes\$proven"))) -AsHashtable)
        Assert-Test "checker still accepts $proven" ($r.ok -eq $true)
    }

    # 2. Planner functions.
    $script:result = New-TestResult
    $decisions = @(foreach ($t in $fixture.workflows[0].transitions) { @{ item = [ordered]@{ kind = 'transition'; key = "$wfName/$($t.name)"; name = [string]$t.name; action = 'create' } } })
    Add-WorkflowCriteriaPlans $fixture $decisions
    Add-WorkflowDateCriteriaPlans $fixture $decisions
    $hand = New-PlanItems $fixture
    $handFirst = @($hand | Where-Object { $_.key -ceq "$wfName/ZZ_SPIKE_ToAboutToExpire" })[0]
    Assert-Test 'planner carries daysTo, data function 6, <= (6), Integer 30 and 0; the 17g planner ignores it' (
        $script:result.errors.Count -eq 0 -and
        (ConvertTo-Json $decisions[0].item.condition -Compress) -ceq (ConvertTo-Json $handFirst.condition -Compress) -and
        [long]$decisions[1].item.condition.value -eq 0)
    $script:result = New-TestResult
    $reuse = @(@{ item = [ordered]@{ kind = 'transition'; key = "$wfName/ZZ_SPIKE_ToAboutToExpire"; name = 'ZZ_SPIKE_ToAboutToExpire'; action = 'reuse' } })
    Add-WorkflowDateCriteriaPlans $fixture $reuse
    Assert-Test 'planner refuses a days-to criterion on a reused transition' (
        @($script:result.errors | Where-Object { $_.code -ceq 'E_UNSUPPORTED' -and $_.where -ceq "transition.$wfName/ZZ_SPIKE_ToAboutToExpire" }).Count -eq 1)
    $script:result = New-TestResult
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].dataType = 'Integer'
    $d = @(@{ item = [ordered]@{ kind = 'transition'; key = "$wfName/ZZ_SPIKE_ToAboutToExpire"; name = 'ZZ_SPIKE_ToAboutToExpire'; action = 'create' } })
    Add-WorkflowDateCriteriaPlans $bp $d
    Assert-Test 'planner refuses a non-Date property' (@($script:result.errors | Where-Object { $_.code -ceq 'E_MISSING_DEPENDENCY' }).Count -ge 1 -and -not $d[0].item.Contains('condition'))

    # 3. Scope guard.
    $approved = Copy-Object $fixture
    $approved.approval = @{ design = $true; approvedBy = 'offline fixture'; date = '2026-11-22' }
    $plan = Save-TestPlan $approved (New-PlanItems $approved)
    Assert-Test 'exact Step 17j plan is in scope' (Test-DateCriteriaPlanScope $plan $approved)
    Assert-Test 'other scopes do not claim it' (
        -not (Test-TransitionCriteriaPlanScope $plan $approved) -and -not (Test-PreconditionPlanScope $plan $approved) -and
        -not (Test-AssignmentPlanScope $plan $approved) -and -not (Test-EntryTransitionPlanScope $plan $approved) -and
        -not (Test-PermissionPlanScope $plan $approved) -and -not (Test-SetPermissionsPlanScope $plan $approved))
    $scopeCases = [ordered]@{}
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions = @($bp.workflows[0].transitions[0]); $scopeCases['one transition'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions = $null; $scopeCases['transitions null'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions = @(); $scopeCases['no transitions'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[1].automatic = $false; $scopeCases['manual transition'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].condition.Remove('function'); $scopeCases['plain criterion'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].permissions = @(@{ group = 'ZZ_SPIKE_Permission_Readers'; read = 'Allow'; edit = 'NotSet'; delete = 'NotSet'; changePermissions = 'NotSet' }); $scopeCases['transition permissions'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions = @(@{ type = 'notification'; subject = 's'; message = 'm'; recipients = @('x') }); $scopeCases['state action'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states = @($bp.workflows[0].states[0..1]); $scopeCases['two states'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].dataType = 'Floating'; $scopeCases['non-Date property'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].mode = 'reuse'; $scopeCases['property not created'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].name = 'WF_Expiry'; $scopeCases['non-spike workflow'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.usersAndGroups = @(@{ group = 'ZZ_SPIKE_Permission_Readers'; members = @(); mode = 'reuse' }); $scopeCases['group present'] = @($bp, (New-PlanItems $bp))
    $items = New-PlanItems $fixture; $items[5].condition.value = 31; $scopeCases['planned value differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; $items[5].condition.dataFunction = 5; $scopeCases['planned data function differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; $items[5].condition.conditionType = 5; $scopeCases['planned operator differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; $items[5].Remove('condition'); $scopeCases['plan item lacks the criterion'] = @($fixture, $items)
    $items = @(New-PlanItems $fixture) + @([ordered]@{ kind = 'class'; key = 'ZZ_SPIKE_C'; name = 'ZZ_SPIKE_C'; action = 'create' }); $scopeCases['extra plan item'] = @($fixture, $items)
    $scopeCases['empty plan'] = @($fixture, @())
    foreach ($case in $scopeCases.Keys) {
        $p = Save-TestPlan $scopeCases[$case][0] $scopeCases[$case][1]
        Assert-Test "scope refuses: $case" (-not (Test-DateCriteriaPlanScope $p $scopeCases[$case][0]))
    }
    Assert-Test 'scope refuses a null plan and a null blueprint' (
        -not (Test-DateCriteriaPlanScope $null $fixture) -and -not (Test-DateCriteriaPlanScope $plan $null))

    # 4. Guards and builder.
    $demo = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root 'blueprints\acme-demo-1.0.json'))) -AsHashtable
    Assert-Test 'guard passes a blueprint without a days-to criterion, switch closed' ((Get-ErrorCode { Assert-DateCriteriaApplyGuard $demo }) -ceq '')
    Assert-Test 'guard refuses the fixture with the switch closed' ((Get-ErrorCode { Assert-DateCriteriaApplyGuard $approved $plan }) -ceq 'E_DATE_CRITERIA_GUARD_CLOSED')
    $work = [pscustomobject]@{ kind = 'transition'; key = "$wfName/ZZ_SPIKE_ToAboutToExpire"; name = 'ZZ_SPIKE_ToAboutToExpire'; entry = $fixture.workflows[0].transitions[0]; planItem = $handFirst; entryTransition = $false }
    Assert-Test 'writer refuses with the switch closed' ((Get-ErrorCode { Invoke-Create $null $work 1 1 2 }) -ceq 'E_DATE_CRITERIA_GUARD_CLOSED')
    $OpenDateCriteriaGuard = $true
    Assert-Test 'writer refuses with the switch open but no accepted scope' ((Get-ErrorCode { Invoke-Create $null $work 1 1 2 }) -ceq 'E_DATE_CRITERIA_GUARD_CLOSED')
    $script:dateCriteriaScopeOpen = $true
    Assert-Test 'writer refuses without a resolved property ID' ((Get-ErrorCode { Invoke-Create $null $work 1 1 2 }) -ceq 'E_PLAN_STALE')
    $OpenDateCriteriaGuard = $false
    $script:dateCriteriaScopeOpen = $false
    $OpenTransitionCriteriaGuard = $true
    $script:criteriaScopeOpen = $true
    Assert-Test 'the 17g switch does not open the date writer' ((Get-ErrorCode { Invoke-Create $null $work 1 1 2 }) -ceq 'E_DATE_CRITERIA_GUARD_CLOSED')
    $OpenTransitionCriteriaGuard = $false
    $script:criteriaScopeOpen = $false
    $built = New-DateTransitionCriteria $handFirst.condition 77
    $builtItems = @(foreach ($c in $built) { $c })
    Assert-Test 'builder returns the collection with one days-to condition, Integer 30' (
        $built -is [FakeSearchConditions17j] -and $builtItems.Count -eq 1 -and $builtItems[0].Expression.Type -eq 1 -and
        $builtItems[0].Expression.DataPropertyValuePropertyDef -eq 77 -and $builtItems[0].Expression.DataPropertyValueDataFunction -eq 6 -and
        $builtItems[0].ConditionType -eq 6 -and $builtItems[0].TypedValue.DataType -eq 2 -and $builtItems[0].TypedValue.Value -is [int] -and
        $builtItems[0].TypedValue.Value -eq 30)

    # 5. Apply: closed switch, dry run, open switch.
    $script:result = New-TestResult
    $code = Get-ErrorCode { Invoke-ApplyPlan $plan.planId $true }
    Assert-Test 'apply without -OpenDateCriteriaGuard is refused and writes nothing' (
        $code -ceq 'E_DATE_CRITERIA_GUARD_CLOSED' -and $script:fakeWorkflows.Count -eq 0 -and $script:fakeProperties.Count -eq 0 -and
        $null -eq (Get-Journal $plan.planId) -and $script:confirmCount -eq 0)
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $false
    Assert-Test 'dry run needs no switch, writes nothing and lists seven creates' (
        $script:result.errors.Count -eq 0 -and $script:fakeWorkflows.Count -eq 0 -and $script:confirmCount -eq 0 -and
        @($script:result.items | Where-Object { $_.action -ceq 'create' }).Count -eq 7)
    $OpenDateCriteriaGuard = $true
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'apply completes with readback match on every item' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'complete' -and $script:result.readback.Count -eq 7 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)
    $propertyId = [int]$script:fakeProperties[0].PropertyDef.ID
    $first = Get-TransitionFake 'ZZ_SPIKE_ToAboutToExpire'
    $second = Get-TransitionFake 'ZZ_SPIKE_ToExpired'
    $firstItems = @(foreach ($c in $first.TriggerCriteria) { $c })
    $secondItems = @(foreach ($c in $second.TriggerCriteria) { $c })
    Assert-Test 'both transitions: mode 4, one days-to condition on the new Date property, <= 30 and <= 0' (
        $first.TriggerMode -eq 4 -and $second.TriggerMode -eq 4 -and $firstItems.Count -eq 1 -and $secondItems.Count -eq 1 -and
        $firstItems[0].Expression.DataPropertyValuePropertyDef -eq $propertyId -and $firstItems[0].Expression.DataPropertyValueDataFunction -eq 6 -and
        $firstItems[0].TypedValue.Value -eq 30 -and $secondItems[0].TypedValue.Value -eq 0)
    $firstJournal = @($journal.entries | Where-Object { $_.kind -ceq 'transition' -and $_.name -ceq 'ZZ_SPIKE_ToAboutToExpire' })[0]
    Assert-Test 'journal records the days-to criterion with the property ID' (
        $firstJournal.condition.function -ceq 'daysTo' -and [int]$firstJournal.condition.dataFunction -eq 6 -and
        [int]$firstJournal.condition.propertyId -eq $propertyId -and $firstJournal.condition.dataType -ceq 'Integer' -and [long]$firstJournal.condition.value -eq 30)

    # 6. Readback mismatches.
    $c0 = $firstItems[0]
    $cases = @(
        @{ name = 'changed data function'; set = { $c0.Expression.DataPropertyValueDataFunction = 5 }; reset = { $c0.Expression.DataPropertyValueDataFunction = 6 }; like = 'criterion data function is 5*' },
        @{ name = 'changed value'; set = { $c0.TypedValue.Value = 31 }; reset = { $c0.TypedValue.Value = 30 }; like = 'criterion value is 31*' },
        @{ name = 'changed operator'; set = { $c0.ConditionType = 5 }; reset = { $c0.ConditionType = 6 }; like = 'criterion operator is 5*' },
        @{ name = 'changed data type'; set = { $c0.TypedValue.DataType = 3 }; reset = { $c0.TypedValue.DataType = 2 }; like = 'criterion data type is 3*' },
        @{ name = 'changed property'; set = { $c0.Expression.DataPropertyValuePropertyDef = 1 }; reset = { $c0.Expression.DataPropertyValuePropertyDef = $propertyId }; like = 'criterion property is 1*' },
        @{ name = 'manual mode'; set = { $first.TriggerMode = 0 }; reset = { $first.TriggerMode = 4 }; like = 'trigger mode is 0*' },
        @{ name = 'empty criteria'; set = { $script:saved = $first.TriggerCriteria; $first.TriggerCriteria = [FakeSearchConditions17j]::new() }; reset = { $first.TriggerCriteria = $script:saved }; like = 'trigger criteria hold 0*' }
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
    $w = [pscustomobject]@{ kind = 'transition'; key = "$wfName/ZZ_SPIKE_ToAboutToExpire"; entry = (Copy-Object $fixture.workflows[0].transitions[0]); entryTransition = $false }
    $w.entry.condition.Remove('function')
    Assert-Test 'readback refuses a blueprint that lost the days-to function' (
        (Test-WorkflowReadback $script:fakeVault $firstJournal $w $journal) -ceq 'blueprint and journal criterion differ')

    # 7. Rollback and post-rollback readback.
    $OpenDateCriteriaGuard = $false
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'rollback removes the workflow, then the property' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'rolledBack' -and $script:fakeWorkflows.Count -eq 0 -and
        $script:fakeProperties.Count -eq 0 -and ($script:removeOrder -join ',') -ceq 'workflow,propertyDef')
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'post-rollback readback reports every item absent' (
        $script:result.errors.Count -eq 0 -and $script:result.readback.Count -eq 7 -and
        @($script:result.readback | Where-Object { $_.detail -cne 'not present after rollback' }).Count -eq 0)

    # 8. The switch is refused outside -PlanId.
    foreach ($name in $paramNames) { Set-Variable -Name $name -Value $null }
    $ProvisioningProfile = 'FirstPass'
    $OpenDateCriteriaGuard = $true
    $Readback = $plan.planId
    Assert-Test '-OpenDateCriteriaGuard with -Readback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')
    $Readback = $null
    $Rollback = $plan.planId
    Assert-Test '-OpenDateCriteriaGuard with -Rollback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')

    Write-Output "PASS: $($script:passed) checks"
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
