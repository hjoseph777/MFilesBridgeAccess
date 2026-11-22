# Step 18b (PRD D52, 2026-11-22): offline tests for the guarded entry transition write.
# Real bridge-apply functions against fakes that behave like the live COM objects: owners without a default
# member, enumerable child collections. Marker FromState 0 was observed live by read probe on 2026-11-22.
# No vault or server connection.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:commandRoot = Join-Path $root 'scripts'
. (Join-Path $script:commandRoot '_mfiles-common.ps1')
. (Join-Path $script:commandRoot 'lib\provisioning-apply.ps1')

Add-Type -TypeDefinition @'
public class FakeAliases18b { public string Value = ""; }
public class FakeStateAdmin18b {
    public int ID; public string Name = ""; public object StateACL;
    public bool ActionSendNotification; public object ActionSendNotificationDefinition;
    public bool ActionSetPermissions; public object ActionSetPermissionsDetailedDefinition; public object ActionSetPermissionsDefinition;
    public FakeAliases18b SemanticAliases = new FakeAliases18b();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeStateTransition18b {
    public int ID; public string Name = ""; public int FromState = -1; public int ToState = -1; public int TriggerMode; public object AccessControlList;
    public FakeAliases18b SemanticAliases = new FakeAliases18b();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
'@

class FakeChildren18b : System.Collections.IEnumerable {
    [System.Collections.Generic.List[object]]$Items
    FakeChildren18b() { $this.Items = [System.Collections.Generic.List[object]]::new() }
    [void] Add([int]$index, [object]$item) {
        $script:fakeNextId++
        $item.ID = $script:fakeNextId
        $this.Items.Add($item)
    }
    [void] Remove([int]$index) { $this.Items.RemoveAt($index - 1) }
    [int] get_Count() { return $this.Items.Count }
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
                Workflow = [pscustomobject]@{ ID = 0; Name = '' }; SemanticAliases = [FakeAliases18b]::new()
                States = [FakeChildren18b]::new(); StateTransitions = [FakeChildren18b]::new()
            }
        }
        'MFilesAPI.StateAdmin' { return [FakeStateAdmin18b]::new() }
        'MFilesAPI.StateTransition' { return [FakeStateTransition18b]::new() }
        default { throw "Unexpected fake object type: $ComObject" }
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
$NamePropertyName = 'Name or title'
$ProvisioningProfile = 'FirstPass'
$OpenPermissionGuard = $false
$OpenGroupGuard = $false
$OpenSetPermissionsGuard = $false
$OpenEntryTransitionGuard = $false
$script:ProvisioningGuardOpen = $false
$script:entryTransitionScopeOpen = $false
$script:confirmCount = 0
$script:failTransitionUpdate = $false
$script:fakeNextId = 800
$script:fakeWorkflows = [System.Collections.Generic.List[object]]::new()
$ops = [pscustomobject]@{}
$ops | Add-Member ScriptMethod GetWorkflowsAdmin { return $script:fakeWorkflows.ToArray() }
$ops | Add-Member ScriptMethod AddWorkflowAdmin { param($admin) $script:fakeNextId++; $admin.Workflow.ID = $script:fakeNextId; $script:fakeWorkflows.Add($admin); return $admin }
$ops | Add-Member ScriptMethod GetWorkflowAdmin {
    param($id)
    $found = @($script:fakeWorkflows | Where-Object { $_.Workflow.ID -eq $id })
    if ($found.Count -ne 1) { throw 'Fake workflow not found exactly once.' }
    return $found[0]
}
$ops | Add-Member ScriptMethod UpdateWorkflowAdmin {
    param($admin)
    # Failure recovery: the server refuses the transition write; nothing of it is kept.
    if ($script:failTransitionUpdate -and $admin.StateTransitions.Items.Count -gt 0) {
        $admin.StateTransitions.Items.RemoveAt($admin.StateTransitions.Items.Count - 1)
        throw 'Fake server refused the transition update.'
    }
    return $admin
}
$ops | Add-Member ScriptMethod RemoveWorkflowAdmin {
    param($id)
    $found = @($script:fakeWorkflows | Where-Object { $_.Workflow.ID -eq $id })
    if ($found.Count -ne 1) { throw 'Fake workflow removal was not unique.' }
    [void]$script:fakeWorkflows.Remove($found[0])
}
$groupOps = [pscustomobject]@{}
$groupOps | Add-Member ScriptMethod GetUserGroupList { return @([pscustomobject]@{ Key = 1; Name = 'All internal users' }) }
$classOps = [pscustomobject]@{}
$classOps | Add-Member ScriptMethod GetAllObjectClasses { return @() }
$script:fakeVault = [pscustomobject]@{ Name = 'testVault'; WorkflowOperations = $ops; UserGroupOperations = $groupOps; ClassOperations = $classOps }
$script:fakeVault | Add-Member ScriptMethod GetGUID { return '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-18b-" + [guid]::NewGuid().ToString('N'))
$PlanDirectory = Join-Path $tempRoot 'plans'
$JournalDirectory = Join-Path $tempRoot 'applied'
[void](New-Item -ItemType Directory -Path $PlanDirectory -Force)

$fixturePath = Join-Path $root 'blueprints\spikes\entry-transition.json'
$fixtureRaw = [IO.File]::ReadAllText($fixturePath)
$fixture = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
$wfName = [string]$fixture.workflows[0].name
$entryName = [string]$fixture.workflows[0].entryTransition.name
$entryKey = "$wfName/$entryName"

function New-PlanItems($Blueprint) {
    $wf = $Blueprint.workflows[0]
    $items = [System.Collections.Generic.List[object]]::new()
    $items.Add([ordered]@{ kind = 'workflow'; key = [string]$wf.name; name = [string]$wf.name; action = 'create' })
    foreach ($state in $wf.states) {
        $items.Add([ordered]@{ kind = 'state'; key = "$($wf.name)/$($state.name)"; name = [string]$state.name; action = 'create' })
    }
    foreach ($transition in @($wf.transitions)) {
        $items.Add([ordered]@{ kind = 'transition'; key = "$($wf.name)/$($transition.name)"; name = [string]$transition.name; action = 'create' })
    }
    if ($wf.Contains('entryTransition')) {
        $items.Add([ordered]@{
            kind = 'transition'; key = "$($wf.name)/$($wf.entryTransition.name)"; name = [string]$wf.entryTransition.name
            action = 'create'; reason = "(no state) -> $($wf.entryTransition.to)"; fromRef = $null; entryTransition = $true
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
function Get-EntryFake {
    $admin = $script:fakeWorkflows[0]
    return @($admin.StateTransitions | Where-Object { $_.Name -ceq $entryName })
}

try {
    # 1. Fixture.
    $schemaPath = Join-Path $root 'schema\blueprint-1.0.schema.json'
    Assert-Test 'fixture satisfies the schema' (Test-Json -Json $fixtureRaw -SchemaFile $schemaPath)
    Assert-Test 'fixture is design-approved with an approver and a date' (
        $fixture.approval.design -eq $true -and -not [string]::IsNullOrWhiteSpace([string]$fixture.approval.approvedBy) -and
        [string]$fixture.approval.date -cmatch '^\d{4}-\d{2}-\d{2}$')
    Assert-Test 'the marker constant is 0, as observed live' ($EntryTransitionNoStateIdUnverified -eq 0)

    # 2. Scope guard.
    $plan = Save-TestPlan $fixture (New-PlanItems $fixture)
    Assert-Test 'exact Step 18b plan is in scope' (Test-EntryTransitionPlanScope $plan $fixture)
    Assert-Test 'other security scopes do not claim it' (
        -not (Test-PermissionPlanScope $plan $fixture) -and -not (Test-SetPermissionsPlanScope $plan $fixture) -and
        -not (Test-GroupsOnlyPlanScope $plan $fixture))
    $scopeCases = [ordered]@{}
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions = @(@{ name = 'ZZ_SPIKE_Move'; from = 'draft'; to = 'done'; source = 'Designed' }); $scopeCases['ordinary transition beside the entry'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].Remove('transitions'); $scopeCases['transitions absent'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions = $null; $scopeCases['transitions null'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].states = @($bp.workflows[0].states[0]); $scopeCases['one state'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states = @(); $scopeCases['no states'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states = $null; $scopeCases['states null'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].states += @(@{ id = 'third'; name = 'ZZ_SPIKE_Third'; x = 400; y = 0; source = 'Designed' }); $scopeCases['three states'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[0].name = 'Draft'; $bp.workflows[0].entryTransition.to = 'Draft'; $scopeCases['non-spike state'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].permissions = @(@{ group = 'ZZ_SPIKE_Permission_Readers'; read = 'Allow'; edit = 'NotSet'; delete = 'NotSet'; changePermissions = 'NotSet' }); $scopeCases['state permissions'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions = @(@{ type = 'notification'; subject = 's'; message = 'm'; recipients = @('x') }); $scopeCases['state action'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].entryTransition.name = 'Entry'; $scopeCases['non-spike entry name'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].entryTransition.permissions = @(); $scopeCases['entry transition extra field'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].entryTransition.to = 'ZZ_SPIKE_Missing'; $scopeCases['entry target not a state'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.workflows[0].name = 'EntryWorkflow'; $scopeCases['non-spike workflow'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].mode = 'reuse'; $scopeCases['workflow not created'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows[0].alias = 'ZZ_SPIKE.Entry'; $scopeCases['workflow alias'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.workflows += @(Copy-Object $fixture.workflows[0]); $scopeCases['second workflow'] = @($bp, (New-PlanItems $fixture))
    $bp = Copy-Object $fixture; $bp.classes = @(@{ name = 'ZZ_SPIKE_Class' }); $scopeCases['class present'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.propertyDefs = @(@{ name = 'ZZ_SPIKE_P'; dataType = 'Text' }); $scopeCases['property present'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $fixture; $bp.usersAndGroups = @(@{ group = 'ZZ_SPIKE_Permission_Readers'; members = @(); mode = 'reuse' }); $scopeCases['group present'] = @($bp, (New-PlanItems $bp))
    $items = @(New-PlanItems $fixture) + @([ordered]@{ kind = 'class'; key = 'ZZ_SPIKE_C'; name = 'ZZ_SPIKE_C'; action = 'create' }); $scopeCases['extra plan item'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.key -ceq $entryKey })[0].Remove('entryTransition'); $scopeCases['plan item not marked as entry'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.kind -ceq 'state' })[0].entryTransition = $true; $scopeCases['state marked as entry'] = @($fixture, $items)
    $items = New-PlanItems $fixture; @($items | Where-Object { $_.kind -ceq 'workflow' })[0].action = 'reuse'; $scopeCases['workflow planned as reuse'] = @($fixture, $items)
    $items = @(New-PlanItems $fixture | Where-Object { $_.key -cne $entryKey }); $scopeCases['entry item missing'] = @($fixture, $items)
    $scopeCases['empty plan'] = @($fixture, @())
    foreach ($case in $scopeCases.Keys) {
        $p = Save-TestPlan $scopeCases[$case][0] $scopeCases[$case][1]
        Assert-Test "scope refuses: $case" (-not (Test-EntryTransitionPlanScope $p $scopeCases[$case][0]))
    }
    Assert-Test 'scope refuses a null plan and a null blueprint' (
        -not (Test-EntryTransitionPlanScope $null $fixture) -and -not (Test-EntryTransitionPlanScope $plan $null))

    # 3. Guards with the switch closed and open.
    $demo = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root 'blueprints\acme-demo-1.0.json'))) -AsHashtable
    Assert-Test 'guard passes a blueprint without an entry transition, switch closed' ((Get-ErrorCode { Assert-EntryTransitionApplyGuard $demo }) -ceq '')
    Assert-Test 'guard refuses the fixture without a plan (blueprint-only call)' ((Get-ErrorCode { Assert-EntryTransitionApplyGuard $fixture }) -ceq 'E_ENTRY_TRANSITION_GUARD_CLOSED')
    Assert-Test 'guard refuses the exact plan with the switch closed' ((Get-ErrorCode { Assert-EntryTransitionApplyGuard $fixture $plan }) -ceq 'E_ENTRY_TRANSITION_GUARD_CLOSED')
    $OpenEntryTransitionGuard = $true
    $wide = Copy-Object $fixture; $wide.workflows[0].transitions = @(@{ name = 'ZZ_SPIKE_Move'; from = 'draft'; to = 'done'; source = 'Designed' })
    $widePlan = Save-TestPlan $wide (New-PlanItems $wide)
    Assert-Test 'guard refuses a wider plan with the switch open' ((Get-ErrorCode { Assert-EntryTransitionApplyGuard $wide $widePlan }) -ceq 'E_ENTRY_TRANSITION_GUARD_CLOSED')
    $script:entryTransitionScopeOpen = $false
    $work = [pscustomobject]@{ kind = 'transition'; name = $entryName; entry = [ordered]@{ name = $entryName; from = 0; to = 'draft' }; entryTransition = $true }
    Assert-Test 'writer refuses with the switch open but no accepted scope' ((Get-ErrorCode { Invoke-Create $null $work 1 0 1 }) -ceq 'E_ENTRY_TRANSITION_GUARD_CLOSED')
    $script:entryTransitionScopeOpen = $true
    Assert-Test 'writer refuses a source other than the marker' ((Get-ErrorCode { Invoke-Create $null $work 1 5 1 }) -ceq 'E_ENTRY_TRANSITION_INVALID')
    Assert-Test 'writer refuses a missing target' ((Get-ErrorCode { Invoke-Create $null $work 1 0 0 }) -ceq 'E_ENTRY_TRANSITION_INVALID')
    $workPerm = [pscustomobject]@{ kind = 'transition'; name = $entryName; entry = [ordered]@{ name = $entryName; from = 0; to = 'draft'; permissions = @() }; entryTransition = $true }
    # The Step 17d permission guard is reached first and refuses; the entry check would refuse as well.
    Assert-Test 'writer refuses permissions on the entry transition' (
        (Get-ErrorCode { Invoke-Create $null $workPerm 1 0 1 }) -cin @('E_PERMISSION_GUARD_CLOSED', 'E_ENTRY_TRANSITION_INVALID'))
    $OpenEntryTransitionGuard = $false
    $script:entryTransitionScopeOpen = $false

    # 4. Apply: closed switch, dry run, open switch.
    $script:result = New-TestResult
    $code = Get-ErrorCode { Invoke-ApplyPlan $plan.planId $true }
    Assert-Test 'apply without -OpenEntryTransitionGuard is refused and writes nothing' (
        $code -ceq 'E_ENTRY_TRANSITION_GUARD_CLOSED' -and $script:fakeWorkflows.Count -eq 0 -and $null -eq (Get-Journal $plan.planId) -and $script:confirmCount -eq 0)
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $false
    Assert-Test 'dry run needs no switch, writes nothing and lists four creates' (
        $script:result.errors.Count -eq 0 -and $script:fakeWorkflows.Count -eq 0 -and $script:confirmCount -eq 0 -and
        @($script:result.items | Where-Object { $_.action -ceq 'create' }).Count -eq 4)
    $OpenEntryTransitionGuard = $true
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    $wfAdmin = $script:fakeWorkflows[0]
    $draft = @($wfAdmin.States | Where-Object { $_.Name -ceq 'ZZ_SPIKE_Draft' })[0]
    $entryFake = @(Get-EntryFake)
    Assert-Test 'apply completes with readback match on every item' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'complete' -and $script:result.readback.Count -eq 4 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)
    Assert-Test 'one entry transition from 0 into the draft state, manual, no ACL' (
        $entryFake.Count -eq 1 -and $entryFake[0].FromState -eq 0 -and $entryFake[0].ToState -eq $draft.ID -and
        $entryFake[0].TriggerMode -eq 0 -and $null -eq $entryFake[0].AccessControlList)
    Assert-Test 'no other transition is written' (@($wfAdmin.StateTransitions).Count -eq 1)
    $entryJournal = @($journal.entries | Where-Object { $_.kind -ceq 'transition' })
    Assert-Test 'journal records the entry transition as owned, source 0, target the draft state' (
        $entryJournal.Count -eq 1 -and $entryJournal[0].entryTransition -eq $true -and $entryJournal[0].rollback -eq $true -and
        [int]$entryJournal[0].fromStateId -eq 0 -and [int]$entryJournal[0].toStateId -eq $draft.ID -and
        [string]$entryJournal[0].fromRef -ceq '0' -and [string]$entryJournal[0].toRef -ceq 'draft')

    # 5. Readback mismatches against the stored entry transition.
    $done = @($wfAdmin.States | Where-Object { $_.Name -ceq 'ZZ_SPIKE_Done' })[0]
    $entryFake[0].FromState = $done.ID
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'readback reports a changed source' (@($script:result.readback | Where-Object { $_.status -ceq 'mismatch' -and $_.detail -clike 'from state is*' }).Count -eq 1)
    $entryFake[0].FromState = 0
    $entryFake[0].ToState = $done.ID
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'readback reports a changed target' (@($script:result.readback | Where-Object { $_.detail -clike 'to state is*' }).Count -eq 1)
    $entryFake[0].ToState = $draft.ID
    $entryFake[0].TriggerMode = 4
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'readback reports a changed trigger mode' (@($script:result.readback | Where-Object { $_.detail -clike 'trigger mode is*' }).Count -eq 1)
    $entryFake[0].TriggerMode = 0
    $saved = $wfAdmin.StateTransitions.Items[0]
    $wfAdmin.StateTransitions.Items.Clear()
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'readback reports a missing entry transition' (@($script:result.readback | Where-Object { $_.detail -clike 'not found in workflow*' }).Count -eq 1)
    $wfAdmin.StateTransitions.Items.Add($saved)
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'readback matches again after the values are restored' ($script:result.errors.Count -eq 0)
    $entryJ = @($journal.entries | Where-Object { $_.kind -ceq 'transition' })[0]
    $w = [pscustomobject]@{ kind = 'transition'; key = $entryKey; entry = [ordered]@{ name = $entryName; from = 0; to = 'draft' }; entryTransition = $false }
    Assert-Test 'readback refuses a journal entry transition that the blueprint does not mark' (
        (Test-WorkflowReadback $script:fakeVault $entryJ $w $journal) -ceq 'blueprint and journal differ on entry transition')
    $bad = Copy-Object $entryJ; $bad.fromStateId = 7
    $w.entryTransition = $true
    Assert-Test 'readback refuses a journal source other than the marker' ((Test-WorkflowReadback $script:fakeVault $bad $w $journal) -clike 'from state is*')

    # 6. Rollback and post-rollback readback.
    $OpenEntryTransitionGuard = $false
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'rollback removes the workflow whole' ($script:result.errors.Count -eq 0 -and $journal.status -ceq 'rolledBack' -and $script:fakeWorkflows.Count -eq 0)
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'post-rollback readback reports every item absent' (
        $script:result.errors.Count -eq 0 -and $script:result.readback.Count -eq 4 -and
        @($script:result.readback | Where-Object { $_.detail -cne 'not present after rollback' }).Count -eq 0)

    # 7. Failure recovery: the server refuses the entry transition write.
    $plan2 = Save-TestPlan $fixture (New-PlanItems $fixture)
    $OpenEntryTransitionGuard = $true
    $script:failTransitionUpdate = $true
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan2.planId $true
    $script:failTransitionUpdate = $false
    $journal2 = Get-Journal $plan2.planId
    Assert-Test 'a refused write leaves a failed journal with no transition entry' (
        $journal2.status -ceq 'failed' -and $script:result.errors.Count -ge 1 -and
        @($journal2.entries | Where-Object { $_.kind -ceq 'transition' }).Count -eq 0 -and
        @($journal2.entries | Where-Object { $_.kind -ceq 'state' }).Count -eq 2)
    $OpenEntryTransitionGuard = $false
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan2.planId $true
    Assert-Test 'rollback after the failure removes the partial workflow' ($script:result.errors.Count -eq 0 -and $script:fakeWorkflows.Count -eq 0)

    # 8. The switch is refused outside -PlanId.
    foreach ($name in $paramNames) { Set-Variable -Name $name -Value $null }
    $ProvisioningProfile = 'FirstPass'
    $OpenEntryTransitionGuard = $true
    $Readback = $plan.planId
    Assert-Test '-OpenEntryTransitionGuard with -Readback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')
    $Readback = $null
    $Rollback = $plan.planId
    Assert-Test '-OpenEntryTransitionGuard with -Rollback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')

    Write-Output "PASS: $($script:passed) checks"
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
