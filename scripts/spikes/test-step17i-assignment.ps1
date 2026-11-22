# Step 17i (PRD D52, 2026-11-22): offline tests for the state "create separate assignment" action (fixed groups)
# and the automatic transition on assignment completion (trigger mode 6). ACME 1.3.5 parallel review.
# Real checker (subprocess), real planner function, real bridge-apply functions against fakes that behave like the
# live COM objects: owners without a default member, enumerable collections. No vault or server connection.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:commandRoot = Join-Path $root 'scripts'
. (Join-Path $script:commandRoot '_mfiles-common.ps1')
. (Join-Path $script:commandRoot 'lib\provisioning-apply.ps1')

Add-Type -TypeDefinition @'
public class FakeAliases17i { public string Value = ""; }
public class FakeStateAdmin17i {
    public int ID; public string Name = ""; public object StateACL; public object Preconditions;
    public bool ActionSendNotification; public object ActionSendNotificationDefinition;
    public bool ActionSetPermissions; public object ActionSetPermissionsDetailedDefinition; public object ActionSetPermissionsDefinition;
    public bool ActionCreateSeparateAssignment; public object ActionCreateSeparateAssignmentDefinition;
    public FakeAliases17i SemanticAliases = new FakeAliases17i();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeStateTransition17i {
    public int ID; public string Name = ""; public int FromState = -1; public int ToState = -1; public int TriggerMode;
    public object AccessControlList; public object TriggerCriteria;
    public FakeAliases17i SemanticAliases = new FakeAliases17i();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeAssignment17i { public string Title = ""; public string Description = ""; public object AssignedTo; public object AssignedToUsers; }
public class FakeIdentity17i {
    public int UserOrGroupType; public int UserOrGroupID;
    public void SetUserGroup(int id) { UserOrGroupType = 2; UserOrGroupID = id; }
    public void SetUserAccount(int id) { UserOrGroupType = 1; UserOrGroupID = id; }
}
public class FakeIdentities17i : System.Collections.IEnumerable {
    public System.Collections.Generic.List<object> Items = new System.Collections.Generic.List<object>();
    public void Add(int index, object item) { Items.Add(item); }
    public int Count { get { return Items.Count; } }
    public System.Collections.IEnumerator GetEnumerator() { return Items.GetEnumerator(); }
}
public class FakeTaskInfo17i { public bool AnyAssigneeCompletes; }
public class FakeAssignmentInfo17i { public int AssignmentType; public FakeTaskInfo17i TaskAssignmentClassInfo = new FakeTaskInfo17i(); }
public class FakeAdditionalInfo17i { public FakeAssignmentInfo17i AssignmentClassInfo = new FakeAssignmentInfo17i(); }
public class FakeClassAdmin17i { public FakeAdditionalInfo17i AdditionalClassInfo = new FakeAdditionalInfo17i(); }
'@

class FakeChildren17i : System.Collections.IEnumerable {
    [System.Collections.Generic.List[object]]$Items
    FakeChildren17i() { $this.Items = [System.Collections.Generic.List[object]]::new() }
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
. Import-ScriptFunctions (Join-Path $script:commandRoot 'bridge-plan.ps1') @('Add-WorkflowAssignmentPlans', 'Add-WorkflowNotificationPlans')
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
                Workflow = [pscustomobject]@{ ID = 0; Name = '' }; SemanticAliases = [FakeAliases17i]::new()
                States = [FakeChildren17i]::new(); StateTransitions = [FakeChildren17i]::new()
            }
        }
        'MFilesAPI.StateAdmin' { return [FakeStateAdmin17i]::new() }
        'MFilesAPI.StateTransition' { return [FakeStateTransition17i]::new() }
        default { throw "Unexpected fake object type: $ComObject" }
    }
}
function New-WorkflowNotificationComObject([string]$TypeName) {
    switch ($TypeName) {
        'ActionCreateAssignmentClass' { return [FakeAssignment17i]::new() }
        'UserOrUserGroupIDExsClass' { return , [FakeIdentities17i]::new() }
        'UserOrUserGroupIDExClass' { return [FakeIdentity17i]::new() }
        default { throw "Unexpected fake COM class: $TypeName" }
    }
}
function Connect-BridgeVault { return @{ Vault = $script:fakeVault } }
function Invoke-PlanVerify([string]$Id) { return @{ ok = $true; errors = @() } }
function Confirm-Write([string]$Action, [string]$Id, [string]$Binding) { $script:confirmCount++; return @{ mock = $true; action = $Action } }
function Get-Counts($Vault) {
    return [ordered]@{ valueLists = 0; objectTypes = 0; properties = 0; classes = 0; workflows = $script:fakeWorkflows.Count; metadataVersion = 1 }
}

$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
$SupportedKinds = @('valueList', 'value', 'objectType', 'propertyDef', 'implicitClassAssociation', 'workflow', 'state', 'transition', 'class', 'userGroup')
$ChildKinds = @('value', 'state', 'transition')
$WorkflowKinds = @('workflow', 'state', 'transition', 'automaticState', 'automaticTransition')
$DataTypes = @{ Text = 1; Integer = 2; Floating = 3; Date = 5; Timestamp = 7; Boolean = 8; Lookup = 9; MultiSelectLookup = 10; MultiLineText = 13 }
$NamePropertyName = 'Name or title'
$ProvisioningProfile = 'FirstPass'
foreach ($switchName in @('OpenPermissionGuard', 'OpenGroupGuard', 'OpenSetPermissionsGuard', 'OpenEntryTransitionGuard', 'OpenTransitionCriteriaGuard', 'OpenPreconditionGuard', 'OpenAssignmentGuard')) {
    Set-Variable -Name $switchName -Value $false
}
$script:ProvisioningGuardOpen = $false
$script:entryTransitionScopeOpen = $false
$script:criteriaScopeOpen = $false
$script:preconditionScopeOpen = $false
$script:assignmentScopeOpen = $false
$script:confirmCount = 0
$script:fakeNextId = 980
$script:fakeWorkflows = [System.Collections.Generic.List[object]]::new()
$script:classAdmin = [FakeClassAdmin17i]::new()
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
    [void]$script:fakeWorkflows.Remove($found[0])
}
$groupOps = [pscustomobject]@{}
$groupOps | Add-Member ScriptMethod GetUserGroupList {
    return @([pscustomobject]@{ Key = 1; Name = 'All internal users' }, [pscustomobject]@{ Key = 106; Name = 'ZZ_SPIKE_Permission_Readers' },
        [pscustomobject]@{ Key = 107; Name = 'ZZ_SPIKE_Permission_Editors' })
}
$classOps = [pscustomobject]@{}
$classOps | Add-Member ScriptMethod GetAllObjectClasses { return @() }
$classOps | Add-Member ScriptMethod GetObjectClassAdmin { param($id) if ($id -ne -100) { throw 'Unexpected class read.' } return $script:classAdmin }
$script:fakeVault = [pscustomobject]@{ Name = 'testVault'; WorkflowOperations = $ops; UserGroupOperations = $groupOps; ClassOperations = $classOps }
$script:fakeVault | Add-Member ScriptMethod GetGUID { return '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-17i-" + [guid]::NewGuid().ToString('N'))
$PlanDirectory = Join-Path $tempRoot 'plans'
$JournalDirectory = Join-Path $tempRoot 'applied'
[void](New-Item -ItemType Directory -Path $PlanDirectory -Force)

$fixturePath = Join-Path $root 'blueprints\spikes\state-assignment.json'
$fixtureRaw = [IO.File]::ReadAllText($fixturePath)
$fixture = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
$wfName = [string]$fixture.workflows[0].name
$reviewKey = "$wfName/ZZ_SPIKE_InReview"
$allKey = "$wfName/ZZ_SPIKE_AllReviewed"

function New-GroupSkip([string]$Name, [int]$Id) {
    return [ordered]@{ kind = 'userGroup'; key = $Name; name = $Name; action = 'skip'; reason = 'Exact group name match.'; rollback = 'no (not created by the bridge)'; vaultId = $Id }
}
function New-PlanItems($Blueprint) {
    $wf = $Blueprint.workflows[0]
    $items = [System.Collections.Generic.List[object]]::new()
    $items.Add([ordered]@{ kind = 'workflow'; key = [string]$wf.name; name = [string]$wf.name; action = 'create' })
    foreach ($state in $wf.states) {
        $item = [ordered]@{ kind = 'state'; key = "$($wf.name)/$($state.name)"; name = [string]$state.name; action = 'create' }
        if ($state.Contains('actions')) {
            $a = $state.actions[0]
            $item.createAssignment = [ordered]@{
                title = [string]$a.title; description = $(if ($a.Contains('description')) { [string]$a.description } else { '' })
                assignees = @($a.assignees | ForEach-Object { [ordered]@{ group = [string]$_; vaultId = $(if ($_ -ceq 'ZZ_SPIKE_Permission_Readers') { 106 } else { 107 }) } })
            }
        }
        $items.Add($item)
    }
    foreach ($transition in $wf.transitions) {
        $item = [ordered]@{ kind = 'transition'; key = "$($wf.name)/$($transition.name)"; name = [string]$transition.name; action = 'create' }
        if ($transition.Contains('condition') -and $transition.condition.Contains('trigger')) { $item.trigger = [ordered]@{ name = 'allAssignmentsCompleted'; triggerMode = 6 } }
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
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions[0].assignees = @('ZZ_SPIKE_Unknown'); $checkCases['undeclared assignee group'] = @($bp, 'E_MISSING_DEPENDENCY')
    $bp = Copy-Object $fixture; $bp.usersAndGroups[0].Remove('mode'); $checkCases['assignee group not reuse-only'] = @($bp, 'E_MISSING_DEPENDENCY')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions[0].assignees = @('ZZ_SPIKE_Permission_Readers', 'ZZ_SPIKE_Permission_Readers'); $checkCases['duplicate assignee'] = @($bp, 'E_DUPLICATE')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions[0].assignees = @(); $checkCases['no assignees'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions[0].Remove('title'); $checkCases['no title'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions[0].deadlineInDays = 3; $checkCases['deadline field'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[1].condition.trigger = 'assignmentRejected'; $checkCases['rejection trigger'] = @($bp, 'E_UNSUPPORTED')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[1].from = 'draft'; $checkCases['trigger out of a state without the action'] = @($bp, 'E_UNSUPPORTED')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[1].condition.property = 'X'; $checkCases['trigger mixed with a property'] = @($bp, 'E_UNSUPPORTED')
    foreach ($case in $checkCases.Keys) {
        $r = Invoke-Checker $checkCases[$case][0]
        Assert-Test "checker refuses: $case" ($r.ok -eq $false -and @($r.errors | Where-Object { $_.code -ceq $checkCases[$case][1] }).Count -ge 1)
    }
    foreach ($proven in @('state-set-permissions.json', 'transition-routing.json', 'state-preconditions.json', 'entry-transition.json', 'state-action-notify.json')) {
        $r = Invoke-Checker (ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root "blueprints\spikes\$proven"))) -AsHashtable)
        Assert-Test "checker still accepts $proven" ($r.ok -eq $true)
    }

    # 2. Planner functions.
    $script:result = New-TestResult
    $decisions = @(
        foreach ($s in $fixture.workflows[0].states) { @{ item = [ordered]@{ kind = 'state'; key = "$wfName/$($s.name)"; name = [string]$s.name; action = 'create' } } }
        foreach ($t in $fixture.workflows[0].transitions) { @{ item = [ordered]@{ kind = 'transition'; key = "$wfName/$($t.name)"; name = [string]$t.name; action = 'create' } } }
    )
    $security = @{ items = @((New-GroupSkip 'ZZ_SPIKE_Permission_Readers' 106), (New-GroupSkip 'ZZ_SPIKE_Permission_Editors' 107)) }
    Add-WorkflowAssignmentPlans $fixture $security $decisions
    Add-WorkflowNotificationPlans $fixture @{ userGroup = @(); user = @() } $security @{} $decisions
    $hand = New-PlanItems $fixture
    $plannedReview = @($decisions | Where-Object { $_.item.key -ceq $reviewKey })[0].item
    $handReview = @($hand | Where-Object { $_.key -ceq $reviewKey })[0]
    $plannedAll = @($decisions | Where-Object { $_.item.key -ceq $allKey })[0].item
    Assert-Test 'planner resolves the assignee to group 106 and carries title and description' (
        $script:result.errors.Count -eq 0 -and $plannedReview.Contains('createAssignment') -and
        (ConvertTo-Json $plannedReview.createAssignment -Depth 10 -Compress) -ceq (ConvertTo-Json $handReview.createAssignment -Depth 10 -Compress))
    Assert-Test 'planner carries trigger mode 6 on the automatic transition only' (
        $plannedAll.trigger.triggerMode -eq 6 -and @($decisions | Where-Object { $_.item.Contains('trigger') }).Count -eq 1)
    Assert-Test 'notification planner ignores the assignment action' (@($decisions | Where-Object { $_.item.Contains('notificationActions') }).Count -eq 0)
    $script:result = New-TestResult
    $d = @(@{ item = [ordered]@{ kind = 'state'; key = $reviewKey; name = 'ZZ_SPIKE_InReview'; action = 'create' } })
    Add-WorkflowAssignmentPlans $fixture @{ items = @((New-GroupSkip 'ZZ_SPIKE_Permission_Editors' 107)) } $d
    Assert-Test 'planner refuses an unresolved assignee group' (@($script:result.errors | Where-Object { $_.code -ceq 'E_MISSING_DEPENDENCY' }).Count -eq 1 -and -not $d[0].item.Contains('createAssignment'))
    $script:result = New-TestResult
    $d = @(@{ item = [ordered]@{ kind = 'state'; key = $reviewKey; name = 'ZZ_SPIKE_InReview'; action = 'reuse' } }, @{ item = [ordered]@{ kind = 'transition'; key = $allKey; name = 'ZZ_SPIKE_AllReviewed'; action = 'reuse' } })
    Add-WorkflowAssignmentPlans $fixture $security $d
    Assert-Test 'planner refuses the action and the trigger on reused items' (@($script:result.errors | Where-Object { $_.code -ceq 'E_UNSUPPORTED' }).Count -eq 2)

    # 3. Scope guard.
    $approved = Copy-Object $fixture
    $approved.approval = @{ design = $true; approvedBy = 'offline fixture'; date = '2026-11-22' }
    $plan = Save-TestPlan $approved (New-PlanItems $approved)
    Assert-Test 'exact Step 17i plan is in scope' (Test-AssignmentPlanScope $plan $approved)
    Assert-Test 'other scopes do not claim it' (
        -not (Test-PermissionPlanScope $plan $approved) -and -not (Test-SetPermissionsPlanScope $plan $approved) -and
        -not (Test-GroupsOnlyPlanScope $plan $approved) -and -not (Test-EntryTransitionPlanScope $plan $approved) -and
        -not (Test-TransitionCriteriaPlanScope $plan $approved) -and -not (Test-PreconditionPlanScope $plan $approved) -and
        -not (Test-NotificationGroupPlanScope $plan $approved))
    $scopeCases = [ordered]@{}
    $bp = Copy-Object $fixture; $bp.workflows[0].states[0].actions = @($bp.workflows[0].states[1].actions[0]); $scopeCases['actions on two states'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions = @(); $scopeCases['empty actions'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions = $null; $scopeCases['actions null'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions[0].assignees = @('All internal users'); $scopeCases['non-spike assignee'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].permissions = @(@{ group = 'ZZ_SPIKE_Permission_Readers'; read = 'Allow'; edit = 'NotSet'; delete = 'NotSet'; changePermissions = 'NotSet' }); $scopeCases['state permissions'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[2].automatic = $true; $bp.workflows[0].transitions[2].condition = @{ trigger = 'allAssignmentsCompleted' }; $scopeCases['two automatic transitions'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[1].from = 'draft'; $scopeCases['trigger not out of the assignment state'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].permissions = @(@{ group = 'ZZ_SPIKE_Permission_Readers'; read = 'Allow'; edit = 'NotSet'; delete = 'NotSet'; changePermissions = 'NotSet' }); $scopeCases['transition permissions'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions = @($bp.workflows[0].transitions[0..1]); $scopeCases['two transitions'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions = $null; $scopeCases['transitions null'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].name = 'WF_Review'; $scopeCases['non-spike workflow'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs = @(@{ name = 'ZZ_SPIKE_P'; alias = 'ZZ_SPIKE.P'; dataType = 'Text'; mode = 'create'; source = 'Designed' }); $scopeCases['property present'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.usersAndGroups[1].Remove('mode'); $scopeCases['group not reuse'] = @($bp, (New-PlanItems $bp))
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $reviewKey })[0].createAssignment.assignees[0].vaultId = 107; $scopeCases['planned assignee ID differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $reviewKey })[0].createAssignment.title = 'Other'; $scopeCases['planned title differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $reviewKey })[0].Remove('createAssignment'); $scopeCases['plan item lacks the action'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $allKey })[0].trigger.triggerMode = 7; $scopeCases['planned trigger mode differs'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $allKey })[0].Remove('trigger'); $scopeCases['plan item lacks the trigger'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.kind -ceq 'userGroup' })[0].Remove('vaultId'); $scopeCases['group without vault ID'] = @($fixture, $items)
    $items = @(New-PlanItems $fixture) + @([ordered]@{ kind = 'class'; key = 'ZZ_SPIKE_C'; name = 'ZZ_SPIKE_C'; action = 'create' }); $scopeCases['extra plan item'] = @($fixture, $items)
    $scopeCases['empty plan'] = @($fixture, @())
    foreach ($case in $scopeCases.Keys) {
        $p = Save-TestPlan $scopeCases[$case][0] $scopeCases[$case][1]
        Assert-Test "scope refuses: $case" (-not (Test-AssignmentPlanScope $p $scopeCases[$case][0]))
    }
    Assert-Test 'scope refuses a null plan and a null blueprint' (
        -not (Test-AssignmentPlanScope $null $fixture) -and -not (Test-AssignmentPlanScope $plan $null))

    # 4. Writer guards.
    $action = Get-ResolvedStateAssignment ([pscustomobject]@{ key = $reviewKey; entry = $fixture.workflows[0].states[1]; planItem = $handReview })
    Assert-Test 'resolver returns title, description and group 106' ($action.title -ceq 'ZZ_SPIKE Review the contract' -and $action.assignees[0].vaultId -eq 106)
    Assert-Test 'action writer refuses with the switch closed' ((Get-ErrorCode { Set-WorkflowStateAssignment $script:fakeVault 1 'ZZ_SPIKE_InReview' $action }) -ceq 'E_ASSIGNMENT_GUARD_CLOSED')
    $workT = [pscustomobject]@{ kind = 'transition'; key = $allKey; name = 'ZZ_SPIKE_AllReviewed'; entry = $fixture.workflows[0].transitions[1]; planItem = @($hand | Where-Object { $_.key -ceq $allKey })[0]; entryTransition = $false }
    Assert-Test 'trigger writer refuses with the switch closed' ((Get-ErrorCode { Invoke-Create $null $workT 1 1 2 }) -ceq 'E_ASSIGNMENT_GUARD_CLOSED')
    $OpenAssignmentGuard = $true
    Assert-Test 'trigger writer refuses with the switch open but no accepted scope' ((Get-ErrorCode { Invoke-Create $null $workT 1 1 2 }) -ceq 'E_ASSIGNMENT_GUARD_CLOSED')
    $OpenAssignmentGuard = $false

    # 5. Apply: closed switch, dry run, open switch.
    $script:result = New-TestResult
    $code = Get-ErrorCode { Invoke-ApplyPlan $plan.planId $true }
    Assert-Test 'apply without -OpenAssignmentGuard is refused and writes nothing' (
        $code -ceq 'E_ASSIGNMENT_GUARD_CLOSED' -and $script:fakeWorkflows.Count -eq 0 -and $null -eq (Get-Journal $plan.planId) -and $script:confirmCount -eq 0)
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $false
    Assert-Test 'dry run needs no switch, writes nothing and lists seven creates' (
        $script:result.errors.Count -eq 0 -and $script:fakeWorkflows.Count -eq 0 -and $script:confirmCount -eq 0 -and
        @($script:result.items | Where-Object { $_.action -ceq 'create' }).Count -eq 7)
    $OpenAssignmentGuard = $true
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'apply completes with readback match on every item' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'complete' -and $script:result.readback.Count -eq 7 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)
    $wfAdmin = $script:fakeWorkflows[0]
    $review = @($wfAdmin.States | Where-Object { $_.Name -ceq 'ZZ_SPIKE_InReview' })[0]
    $others = @($wfAdmin.States | Where-Object { $_.Name -cne 'ZZ_SPIKE_InReview' })
    $assigned = @(foreach ($i in $review.ActionCreateSeparateAssignmentDefinition.AssignedTo) { $i })
    Assert-Test 'review state: assignment enabled, title, one assignee group 106; other states have none' (
        $review.ActionCreateSeparateAssignment -and $review.ActionCreateSeparateAssignmentDefinition.Title -ceq 'ZZ_SPIKE Review the contract' -and
        $assigned.Count -eq 1 -and $assigned[0].UserOrGroupType -eq 2 -and $assigned[0].UserOrGroupID -eq 106 -and
        @($others | Where-Object { $_.ActionCreateSeparateAssignment }).Count -eq 0)
    $allFake = @($wfAdmin.StateTransitions | Where-Object { $_.Name -ceq 'ZZ_SPIKE_AllReviewed' })[0]
    Assert-Test 'automatic transition mode 6, manual transitions mode 0, no criteria' (
        $allFake.TriggerMode -eq 6 -and $null -eq $allFake.TriggerCriteria -and
        @($wfAdmin.StateTransitions | Where-Object { $_.Name -cne 'ZZ_SPIKE_AllReviewed' -and $_.TriggerMode -ne 0 }).Count -eq 0)
    $reviewJournal = @($journal.entries | Where-Object { $_.kind -ceq 'state' -and $_.name -ceq 'ZZ_SPIKE_InReview' })[0]
    $allJournal = @($journal.entries | Where-Object { $_.kind -ceq 'transition' -and $_.name -ceq 'ZZ_SPIKE_AllReviewed' })[0]
    Assert-Test 'journal records the action and the trigger' (
        $reviewJournal.Contains('createAssignment') -and $reviewJournal.createAssignment.assignees[0].vaultId -eq 106 -and
        $allJournal.Contains('trigger') -and [int]$allJournal.trigger.triggerMode -eq 6)
    $obs = @($script:result.observations | Where-Object { $_.question -clike 'default assignment class*' })
    Assert-Test 'readback records the default assignment class setting as an observation' ($obs.Count -ge 1 -and $obs[0].anyAssigneeCompletes -eq $false)

    # 6. Readback mismatches.
    $definition = $review.ActionCreateSeparateAssignmentDefinition
    $cases = @(
        @{ name = 'disabled action'; set = { $review.ActionCreateSeparateAssignment = $false }; reset = { $review.ActionCreateSeparateAssignment = $true }; like = 'create-assignment action is disabled' },
        @{ name = 'changed title'; set = { $definition.Title = 'Other' }; reset = { $definition.Title = 'ZZ_SPIKE Review the contract' }; like = "assignment title is 'Other'" },
        @{ name = 'other assignee'; set = { $assigned[0].UserOrGroupID = 107 }; reset = { $assigned[0].UserOrGroupID = 106 }; like = 'assignee group 106 not found*' },
        @{ name = 'user instead of group'; set = { $assigned[0].UserOrGroupType = 1 }; reset = { $assigned[0].UserOrGroupType = 2 }; like = 'assignee group 106 not found*' },
        @{ name = 'no assignees'; set = { $definition.AssignedTo.Items.Clear() }; reset = { $definition.AssignedTo.Items.Add($assigned[0]) }; like = 'assignment holds 0 assignees*' },
        @{ name = 'missing definition'; set = { $review.ActionCreateSeparateAssignmentDefinition = $null }; reset = { $review.ActionCreateSeparateAssignmentDefinition = $definition }; like = 'create-assignment definition is unavailable' },
        @{ name = 'manual trigger mode'; set = { $allFake.TriggerMode = 0 }; reset = { $allFake.TriggerMode = 6 }; like = 'trigger mode is 0*' }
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
    $w = [pscustomobject]@{ kind = 'transition'; key = $allKey; entry = (Copy-Object $fixture.workflows[0].transitions[1]); entryTransition = $false }
    $w.entry.Remove('condition')
    Assert-Test 'readback refuses a journal trigger that the blueprint lacks' (
        (Test-WorkflowReadback $script:fakeVault $allJournal $w $journal) -ceq 'blueprint and journal differ on the assignment trigger')

    # 7. Rollback and post-rollback readback.
    $OpenAssignmentGuard = $false
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'rollback removes the workflow whole and keeps the groups' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'rolledBack' -and $script:fakeWorkflows.Count -eq 0)
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'post-rollback readback reports every item absent' (
        $script:result.errors.Count -eq 0 -and $script:result.readback.Count -eq 7 -and
        @($script:result.readback | Where-Object { $_.detail -cne 'not present after rollback' }).Count -eq 0)

    # 8. The switch is refused outside -PlanId.
    foreach ($name in $paramNames) { Set-Variable -Name $name -Value $null }
    $ProvisioningProfile = 'FirstPass'
    $OpenAssignmentGuard = $true
    $Readback = $plan.planId
    Assert-Test '-OpenAssignmentGuard with -Readback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')
    $Readback = $null
    $Rollback = $plan.planId
    Assert-Test '-OpenAssignmentGuard with -Rollback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')

    Write-Output "PASS: $($script:passed) checks"
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
