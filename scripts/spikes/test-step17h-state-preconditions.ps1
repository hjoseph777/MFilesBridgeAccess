# Step 17h (PRD D52, 2026-11-22): offline tests for workflow state preconditions "is not missing".
# Real checker (subprocess), real planner function, real bridge-apply functions against fakes that behave like the
# live COM objects: owners without a default member, enumerable collections. No vault or server connection.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:commandRoot = Join-Path $root 'scripts'
. (Join-Path $script:commandRoot '_mfiles-common.ps1')
. (Join-Path $script:commandRoot 'lib\provisioning-apply.ps1')

Add-Type -TypeDefinition @'
public class FakeAliases17h { public string Value = ""; }
public class FakeStateConditions17h { public bool PropertyConditions; public object PropertyConditionsDefinition; public bool VBScript; public string VBScriptDefinition = ""; }
public class FakeStateAdmin17h {
    public int ID; public string Name = ""; public object StateACL; public object Preconditions;
    public bool ActionSendNotification; public object ActionSendNotificationDefinition;
    public bool ActionSetPermissions; public object ActionSetPermissionsDetailedDefinition; public object ActionSetPermissionsDefinition;
    public FakeAliases17h SemanticAliases = new FakeAliases17h();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeStateTransition17h {
    public int ID; public string Name = ""; public int FromState = -1; public int ToState = -1; public int TriggerMode;
    public object AccessControlList; public object TriggerCriteria;
    public FakeAliases17h SemanticAliases = new FakeAliases17h();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakePropertyDef17h { public int ID; public string Name = ""; public int DataType; public bool BasedOnValueList; public int ValueList; public bool ObjectsSearchableByThisProperty; }
public class FakePropertyDefAdmin17h {
    public FakePropertyDef17h PropertyDef = new FakePropertyDef17h();
    public FakeAliases17h SemanticAliases = new FakeAliases17h();
}
public class FakeExpression17h {
    private int propertyDef;
    public int Type;
    public int DataPropertyValuePropertyDef { get { return propertyDef; } set { propertyDef = value; Type = 1; } }
}
public class FakeTypedValue17h {
    public int DataType; public object Value; public bool IsNull;
    public void SetValue(int dataType, object value) { DataType = dataType; Value = value; IsNull = false; }
    public void SetValueToNULL(int dataType) { DataType = dataType; Value = null; IsNull = true; }
}
public class FakeSearchCondition17h {
    public FakeExpression17h Expression = new FakeExpression17h();
    public int ConditionType;
    public FakeTypedValue17h TypedValue = new FakeTypedValue17h();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeSearchConditions17h : System.Collections.IEnumerable {
    public System.Collections.Generic.List<object> Items = new System.Collections.Generic.List<object>();
    public void Add(int index, object item) { Items.Add(item); }
    public int Count { get { return Items.Count; } }
    public System.Collections.IEnumerator GetEnumerator() { return Items.GetEnumerator(); }
}
'@

class FakeChildren17h : System.Collections.IEnumerable {
    [System.Collections.Generic.List[object]]$Items
    FakeChildren17h() { $this.Items = [System.Collections.Generic.List[object]]::new() }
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
. Import-ScriptFunctions (Join-Path $script:commandRoot 'bridge-plan.ps1') @('Add-WorkflowPreconditionPlans')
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
                Workflow = [pscustomobject]@{ ID = 0; Name = '' }; SemanticAliases = [FakeAliases17h]::new()
                States = [FakeChildren17h]::new(); StateTransitions = [FakeChildren17h]::new()
            }
        }
        'MFilesAPI.StateAdmin' { return [FakeStateAdmin17h]::new() }
        'MFilesAPI.StateTransition' { return [FakeStateTransition17h]::new() }
        'MFilesAPI.PropertyDefAdmin' { return [FakePropertyDefAdmin17h]::new() }
        'MFilesAPI.SearchCondition' { return [FakeSearchCondition17h]::new() }
        'MFilesAPI.SearchConditions' { return , [FakeSearchConditions17h]::new() }
        'MFilesAPI.StateConditions' { return [FakeStateConditions17h]::new() }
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
$OpenPermissionGuard = $false
$OpenGroupGuard = $false
$OpenSetPermissionsGuard = $false
$OpenEntryTransitionGuard = $false
$OpenTransitionCriteriaGuard = $false
$OpenPreconditionGuard = $false
$script:ProvisioningGuardOpen = $false
$script:entryTransitionScopeOpen = $false
$script:criteriaScopeOpen = $false
$script:preconditionScopeOpen = $false
$script:confirmCount = 0
$script:fakeNextId = 950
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

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-17h-" + [guid]::NewGuid().ToString('N'))
$PlanDirectory = Join-Path $tempRoot 'plans'
$JournalDirectory = Join-Path $tempRoot 'applied'
[void](New-Item -ItemType Directory -Path $PlanDirectory -Force)

$fixturePath = Join-Path $root 'blueprints\spikes\state-preconditions.json'
$fixtureRaw = [IO.File]::ReadAllText($fixturePath)
$fixture = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
$wfName = [string]$fixture.workflows[0].name
$signedKey = "$wfName/ZZ_SPIKE_Signed"
$draftKey = "$wfName/ZZ_SPIKE_Draft"

function New-PlanItems($Blueprint) {
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($property in @($Blueprint.propertyDefs)) {
        $items.Add([ordered]@{ kind = 'propertyDef'; key = [string]$property.name; name = [string]$property.name; alias = [string]$property.alias; action = 'create' })
    }
    $wf = $Blueprint.workflows[0]
    $items.Add([ordered]@{ kind = 'workflow'; key = [string]$wf.name; name = [string]$wf.name; action = 'create' })
    foreach ($state in $wf.states) {
        $item = [ordered]@{ kind = 'state'; key = "$($wf.name)/$($state.name)"; name = [string]$state.name; action = 'create' }
        if ($state.Contains('preconditions')) {
            $item.preconditions = @($state.preconditions | ForEach-Object {
                $name = $_.property
                $declared = @($Blueprint.propertyDefs | Where-Object { $_.name -ceq $name })
                $dataType = if ($declared.Count -eq 1) { [string]$declared[0].dataType } else { 'Date' }
                [ordered]@{ property = [string]$name; operator = 'isNotMissing'; conditionType = 14; dataType = $dataType }
            })
        }
        $items.Add($item)
    }
    foreach ($transition in @($wf.transitions)) {
        $items.Add([ordered]@{ kind = 'transition'; key = "$($wf.name)/$($transition.name)"; name = [string]$transition.name; action = 'create' })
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
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].preconditions[0].operator = 'isMissing'; $checkCases['other operator'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].preconditions[0].Remove('property'); $checkCases['missing property'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].preconditions = @(); $checkCases['empty preconditions'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].preconditions[0].extra = 1; $checkCases['extra field'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].preconditions[0].property = 'ZZ_SPIKE_Unknown'; $checkCases['undeclared property'] = @($bp, 'E_MISSING_DEPENDENCY')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].preconditions[1].property = 'ZZ_SPIKE_EffectiveDate'; $checkCases['duplicate property'] = @($bp, 'E_DUPLICATE')
    foreach ($case in $checkCases.Keys) {
        $r = Invoke-Checker $checkCases[$case][0]
        Assert-Test "checker refuses: $case" ($r.ok -eq $false -and @($r.errors | Where-Object { $_.code -ceq $checkCases[$case][1] }).Count -ge 1)
    }
    foreach ($proven in @('state-set-permissions.json', 'transition-routing.json', 'entry-transition.json', 'state-action-notify.json')) {
        $r = Invoke-Checker (ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root "blueprints\spikes\$proven"))) -AsHashtable)
        Assert-Test "checker still accepts $proven" ($r.ok -eq $true)
    }

    # 2. Planner function.
    $script:result = New-TestResult
    $decisions = @(
        @{ item = [ordered]@{ kind = 'state'; key = $draftKey; name = 'ZZ_SPIKE_Draft'; action = 'create' } },
        @{ item = [ordered]@{ kind = 'state'; key = $signedKey; name = 'ZZ_SPIKE_Signed'; action = 'create' } }
    )
    Add-WorkflowPreconditionPlans $fixture $decisions
    $hand = @(New-PlanItems $fixture | Where-Object { $_.key -ceq $signedKey })[0]
    Assert-Test 'planner carries both preconditions: type 14, Date' (
        $script:result.errors.Count -eq 0 -and $decisions[1].item.Contains('preconditions') -and -not $decisions[0].item.Contains('preconditions') -and
        (ConvertTo-Json $decisions[1].item.preconditions -Compress) -ceq (ConvertTo-Json $hand.preconditions -Compress))
    $script:result = New-TestResult
    $reuse = @(@{ item = [ordered]@{ kind = 'state'; key = $signedKey; name = 'ZZ_SPIKE_Signed'; action = 'reuse' } })
    Add-WorkflowPreconditionPlans $fixture $reuse
    Assert-Test 'planner refuses preconditions on a reused state' (
        @($script:result.errors | Where-Object { $_.code -ceq 'E_UNSUPPORTED' }).Count -eq 1 -and -not $reuse[0].item.Contains('preconditions'))
    $script:result = New-TestResult
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].preconditions[0].property = 'ZZ_SPIKE_Unknown'
    $d = @(@{ item = [ordered]@{ kind = 'state'; key = $signedKey; name = 'ZZ_SPIKE_Signed'; action = 'create' } })
    Add-WorkflowPreconditionPlans $bp $d
    Assert-Test 'planner refuses an undeclared property and plans nothing for the state' (
        @($script:result.errors | Where-Object { $_.code -ceq 'E_MISSING_DEPENDENCY' }).Count -eq 1 -and -not $d[0].item.Contains('preconditions'))

    # 3. Scope guard.
    $approved = Copy-Object $fixture
    $approved.approval = @{ design = $true; approvedBy = 'offline fixture'; date = '2026-11-22' }
    $plan = Save-TestPlan $approved (New-PlanItems $approved)
    Assert-Test 'exact Step 17h plan is in scope' (Test-PreconditionPlanScope $plan $approved)
    Assert-Test 'other scopes do not claim it' (
        -not (Test-PermissionPlanScope $plan $approved) -and -not (Test-SetPermissionsPlanScope $plan $approved) -and
        -not (Test-GroupsOnlyPlanScope $plan $approved) -and -not (Test-EntryTransitionPlanScope $plan $approved) -and
        -not (Test-TransitionCriteriaPlanScope $plan $approved))
    $scopeCases = [ordered]@{}
    $bp = Copy-Object $fixture; $bp.workflows[0].states[0].preconditions = @($bp.workflows[0].states[1].preconditions[0]); $scopeCases['preconditions on both states'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].Remove('preconditions'); $scopeCases['no preconditions'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].preconditions = $null; $scopeCases['preconditions null'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].preconditions = @(); $scopeCases['preconditions empty'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].preconditions[1].property = 'ZZ_SPIKE_EffectiveDate'; $scopeCases['duplicate property'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].permissions = @(@{ group = 'ZZ_SPIKE_Permission_Readers'; read = 'Allow'; edit = 'NotSet'; delete = 'NotSet'; changePermissions = 'NotSet' }); $scopeCases['state permissions'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions = @(@{ type = 'notification'; subject = 's'; message = 'm'; recipients = @('x') }); $scopeCases['state action'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states += @(@{ id = 'third'; name = 'ZZ_SPIKE_Third'; x = 400; y = 0; source = 'Designed' }); $scopeCases['three states'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].automatic = $true; $scopeCases['automatic transition'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions = $null; $scopeCases['transitions null'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.propertyDefs = @($bp.propertyDefs[0]); $bp.workflows[0].states[1].preconditions = @($bp.workflows[0].states[1].preconditions[0]); $scopeCases['one property'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].mode = 'reuse'; $scopeCases['property not created'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs[0].name = 'Effective Date'; $bp.workflows[0].states[1].preconditions[0].property = 'Effective Date'; $scopeCases['non-spike property'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].name = 'WF_Required'; $scopeCases['non-spike workflow'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.classes = @(@{ name = 'ZZ_SPIKE_Class' }); $scopeCases['class present'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.usersAndGroups = @(@{ group = 'ZZ_SPIKE_Permission_Readers'; members = @(); mode = 'reuse' }); $scopeCases['group present'] = @($bp, (New-PlanItems $bp))
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $signedKey })[0].Remove('preconditions'); $scopeCases['plan item lacks preconditions'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $signedKey })[0].preconditions[0].dataType = 'Text'; $scopeCases['planned data type differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $signedKey })[0].preconditions[0].conditionType = 13; $scopeCases['planned operator differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $signedKey })[0].preconditions = @(@($items | Where-Object { $_.key -ceq $signedKey })[0].preconditions[0]); $scopeCases['planned count differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $draftKey })[0].preconditions = @($hand.preconditions[0]); $scopeCases['preconditions planned on the other state'] = @($fixture, $items)
    $items = @(New-PlanItems $fixture) + @([ordered]@{ kind = 'class'; key = 'ZZ_SPIKE_C'; name = 'ZZ_SPIKE_C'; action = 'create' }); $scopeCases['extra plan item'] = @($fixture, $items)
    $scopeCases['empty plan'] = @($fixture, @())
    foreach ($case in $scopeCases.Keys) {
        $p = Save-TestPlan $scopeCases[$case][0] $scopeCases[$case][1]
        Assert-Test "scope refuses: $case" (-not (Test-PreconditionPlanScope $p $scopeCases[$case][0]))
    }
    Assert-Test 'scope refuses a null plan and a null blueprint' (
        -not (Test-PreconditionPlanScope $null $fixture) -and -not (Test-PreconditionPlanScope $plan $null))

    # 4. Guards and builder.
    $demo = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root 'blueprints\acme-demo-1.0.json'))) -AsHashtable
    Assert-Test 'guard passes a blueprint without preconditions, switch closed' ((Get-ErrorCode { Assert-PreconditionApplyGuard $demo }) -ceq '')
    Assert-Test 'guard refuses the fixture with the switch closed' ((Get-ErrorCode { Assert-PreconditionApplyGuard $approved $plan }) -ceq 'E_PRECONDITION_GUARD_CLOSED')
    $work = [pscustomobject]@{ kind = 'state'; key = $signedKey; name = 'ZZ_SPIKE_Signed'; entry = $fixture.workflows[0].states[1]; planItem = $hand }
    Assert-Test 'writer refuses preconditions with the switch closed' ((Get-ErrorCode { Invoke-Create $null $work 1 0 0 }) -ceq 'E_PRECONDITION_GUARD_CLOSED')
    $OpenPreconditionGuard = $true
    Assert-Test 'writer refuses with the switch open but no accepted scope' ((Get-ErrorCode { Invoke-Create $null $work 1 0 0 }) -ceq 'E_PRECONDITION_GUARD_CLOSED')
    $script:preconditionScopeOpen = $true
    Assert-Test 'writer refuses without resolved property IDs' ((Get-ErrorCode { Invoke-Create $null $work 1 0 0 }) -ceq 'E_PLAN_STALE')
    $OpenPreconditionGuard = $false
    $script:preconditionScopeOpen = $false
    $built = New-StatePreconditions $hand.preconditions @(71, 72)
    $builtItems = @(foreach ($c in $built.PropertyConditionsDefinition) { $c })
    Assert-Test 'builder: property conditions on, two isNotMissing conditions with null Date values' (
        $built.PropertyConditions -and $builtItems.Count -eq 2 -and $builtItems[0].Expression.DataPropertyValuePropertyDef -eq 71 -and
        $builtItems[1].Expression.DataPropertyValuePropertyDef -eq 72 -and $builtItems[0].ConditionType -eq 14 -and
        $builtItems[0].TypedValue.IsNull -and $builtItems[0].TypedValue.DataType -eq 5)

    # 5. Apply: closed switch, dry run, open switch.
    $script:result = New-TestResult
    $code = Get-ErrorCode { Invoke-ApplyPlan $plan.planId $true }
    Assert-Test 'apply without -OpenPreconditionGuard is refused and writes nothing' (
        $code -ceq 'E_PRECONDITION_GUARD_CLOSED' -and $script:fakeWorkflows.Count -eq 0 -and $script:fakeProperties.Count -eq 0 -and
        $null -eq (Get-Journal $plan.planId) -and $script:confirmCount -eq 0)
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $false
    Assert-Test 'dry run needs no switch, writes nothing and lists six creates' (
        $script:result.errors.Count -eq 0 -and $script:fakeWorkflows.Count -eq 0 -and $script:confirmCount -eq 0 -and
        @($script:result.items | Where-Object { $_.action -ceq 'create' }).Count -eq 6)
    $OpenPreconditionGuard = $true
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'apply completes with readback match on every item' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'complete' -and $script:result.readback.Count -eq 6 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)
    $wfAdmin = $script:fakeWorkflows[0]
    $signed = @($wfAdmin.States | Where-Object { $_.Name -ceq 'ZZ_SPIKE_Signed' })[0]
    $draft = @($wfAdmin.States | Where-Object { $_.Name -ceq 'ZZ_SPIKE_Draft' })[0]
    $effectiveId = [int]@($script:fakeProperties | Where-Object { $_.PropertyDef.Name -ceq 'ZZ_SPIKE_EffectiveDate' })[0].PropertyDef.ID
    $expirationId = [int]@($script:fakeProperties | Where-Object { $_.PropertyDef.Name -ceq 'ZZ_SPIKE_ExpirationDate' })[0].PropertyDef.ID
    $stored = @(foreach ($c in $signed.Preconditions.PropertyConditionsDefinition) { $c })
    Assert-Test 'signed state: two isNotMissing preconditions on the two new date properties; draft has none' (
        $signed.Preconditions.PropertyConditions -and $stored.Count -eq 2 -and
        (@($stored | ForEach-Object { $_.Expression.DataPropertyValuePropertyDef }) -join ',') -ceq "$effectiveId,$expirationId" -and
        $null -eq $draft.Preconditions)
    $signedJournal = @($journal.entries | Where-Object { $_.kind -ceq 'state' -and $_.name -ceq 'ZZ_SPIKE_Signed' })[0]
    Assert-Test 'journal records the preconditions with property IDs' (
        $signedJournal.Contains('preconditions') -and @($signedJournal.preconditions).Count -eq 2 -and
        [int]$signedJournal.preconditions[0].propertyId -eq $effectiveId -and [int]$signedJournal.preconditions[0].conditionType -eq 14 -and
        $signedJournal.preconditions[1].dataType -ceq 'Date')

    # 6. Readback mismatches.
    $c0 = $stored[0]
    $cases = @(
        @{ name = 'disabled'; set = { $signed.Preconditions.PropertyConditions = $false }; reset = { $signed.Preconditions.PropertyConditions = $true }; like = 'state property preconditions are disabled' },
        @{ name = 'changed operator'; set = { $c0.ConditionType = 13 }; reset = { $c0.ConditionType = 14 }; like = 'precondition operator is 13*' },
        @{ name = 'changed property'; set = { $c0.Expression.DataPropertyValuePropertyDef = 1 }; reset = { $c0.Expression.DataPropertyValuePropertyDef = $effectiveId }; like = "precondition on property $effectiveId not found*" },
        @{ name = 'changed data type'; set = { $c0.TypedValue.DataType = 1 }; reset = { $c0.TypedValue.DataType = 5 }; like = 'precondition data type is 1*' },
        @{ name = 'one condition'; set = { $script:savedItem = $signed.Preconditions.PropertyConditionsDefinition.Items[1]; $signed.Preconditions.PropertyConditionsDefinition.Items.RemoveAt(1) }; reset = { $signed.Preconditions.PropertyConditionsDefinition.Items.Add($script:savedItem) }; like = 'state preconditions hold 1*' },
        @{ name = 'missing definition'; set = { $script:savedDef = $signed.Preconditions.PropertyConditionsDefinition; $signed.Preconditions.PropertyConditionsDefinition = $null }; reset = { $signed.Preconditions.PropertyConditionsDefinition = $script:savedDef }; like = 'state precondition definition is missing' },
        @{ name = 'missing preconditions'; set = { $script:savedPre = $signed.Preconditions; $signed.Preconditions = $null }; reset = { $signed.Preconditions = $script:savedPre }; like = 'state preconditions are missing' }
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
    $w = [pscustomobject]@{ kind = 'state'; key = $signedKey; entry = (Copy-Object $fixture.workflows[0].states[1]) }
    $w.entry.Remove('preconditions')
    Assert-Test 'readback refuses journal preconditions that the blueprint lacks' (
        (Test-WorkflowReadback $script:fakeVault $signedJournal $w $journal) -ceq 'blueprint and journal differ on state preconditions')

    # 7. Rollback and post-rollback readback.
    $OpenPreconditionGuard = $false
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'rollback removes the workflow, then both properties' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'rolledBack' -and $script:fakeWorkflows.Count -eq 0 -and
        $script:fakeProperties.Count -eq 0 -and ($script:removeOrder -join ',') -ceq 'workflow,propertyDef,propertyDef')
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'post-rollback readback reports every item absent' (
        $script:result.errors.Count -eq 0 -and $script:result.readback.Count -eq 6 -and
        @($script:result.readback | Where-Object { $_.detail -cne 'not present after rollback' }).Count -eq 0)

    # 8. The switch is refused outside -PlanId.
    foreach ($name in $paramNames) { Set-Variable -Name $name -Value $null }
    $ProvisioningProfile = 'FirstPass'
    $OpenPreconditionGuard = $true
    $Readback = $plan.planId
    Assert-Test '-OpenPreconditionGuard with -Readback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')
    $Readback = $null
    $Rollback = $plan.planId
    Assert-Test '-OpenPreconditionGuard with -Rollback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')

    Write-Output "PASS: $($script:passed) checks"
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
