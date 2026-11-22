# Step 17f (PRD D52): offline tests for the workflow state "Set permissions" action.
# Real checker (subprocess), real planner function, real bridge-apply functions against fakes that behave like the
# live COM objects: owners without a default member, an enumerable ACL. No vault or server connection.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:commandRoot = Join-Path $root 'scripts'
. (Join-Path $script:commandRoot '_mfiles-common.ps1')
. (Join-Path $script:commandRoot 'lib\provisioning-apply.ps1')

Add-Type -TypeDefinition @'
public class FakeAliases { public string Value = ""; }
public class FakeActionSetPermissions { public object Permissions; public bool DiscardsAutomaticPermissions; }
public class FakeStateAdmin {
    public int ID; public string Name = ""; public object StateACL;
    public bool ActionSendNotification; public object ActionSendNotificationDefinition;
    public bool ActionSetPermissions; public object ActionSetPermissionsDetailedDefinition; public object ActionSetPermissionsDefinition;
    public FakeAliases SemanticAliases = new FakeAliases();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeStateTransition {
    public int ID; public string Name = ""; public int FromState; public int ToState; public int TriggerMode; public object AccessControlList;
    public FakeAliases SemanticAliases = new FakeAliases();
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
'@

class FakeChildren : System.Collections.IEnumerable {
    [System.Collections.Generic.List[object]]$Items
    FakeChildren() { $this.Items = [System.Collections.Generic.List[object]]::new() }
    [void] Add([int]$index, [object]$item) {
        $script:fakeNextId++
        $item.ID = $script:fakeNextId
        $this.Items.Add($item)
    }
    [System.Collections.IEnumerator] GetEnumerator() { return $this.Items.GetEnumerator() }
}
class FakeAcl : System.Collections.IEnumerable {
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
. Import-ScriptFunctions (Join-Path $script:commandRoot 'bridge-plan.ps1') @('Add-WorkflowSetPermissionsPlans', 'Add-WorkflowNotificationPlans')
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
                Workflow = [pscustomobject]@{ ID = 0; Name = '' }; SemanticAliases = [FakeAliases]::new()
                States = [FakeChildren]::new(); StateTransitions = [FakeChildren]::new()
            }
        }
        'MFilesAPI.StateAdmin' { return [FakeStateAdmin]::new() }
        'MFilesAPI.StateTransition' { return [FakeStateTransition]::new() }
        default { throw "Unexpected fake object type: $ComObject" }
    }
}
function New-WorkflowNotificationComObject([string]$TypeName) {
    switch ($TypeName) {
        'AccessControlListClass' { return , [FakeAcl]::new() }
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
        'ActionSetPermissionsClass' { return [FakeActionSetPermissions]::new() }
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
$NamePropertyName = 'Name or title'
$ProvisioningProfile = 'FirstPass'
$OpenPermissionGuard = $false
$OpenGroupGuard = $false
$OpenSetPermissionsGuard = $false
$script:ProvisioningGuardOpen = $false
$script:confirmCount = 0
$script:fakeNextId = 700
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
$ops | Add-Member ScriptMethod UpdateWorkflowAdmin { param($admin) $script:updateCount++; return $admin }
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
$script:fakeVault = [pscustomobject]@{ Name = 'testVault'; WorkflowOperations = $ops; UserGroupOperations = $groupOps; ClassOperations = $classOps }
$script:fakeVault | Add-Member ScriptMethod GetGUID { return '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-17f-" + [guid]::NewGuid().ToString('N'))
$PlanDirectory = Join-Path $tempRoot 'plans'
$JournalDirectory = Join-Path $tempRoot 'applied'
[void](New-Item -ItemType Directory -Path $PlanDirectory -Force)

$fixturePath = Join-Path $root 'blueprints\spikes\state-set-permissions.json'
$fixtureRaw = [IO.File]::ReadAllText($fixturePath)
$fixture = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
$wfName = [string]$fixture.workflows[0].name
$signedKey = "$wfName/ZZ_SPIKE_Signed"

function New-GroupSkip([string]$Name, [int]$Id) {
    return [ordered]@{ kind = 'userGroup'; key = $Name; name = $Name; action = 'skip'; reason = 'Exact group name match.'; rollback = 'no (not created by the bridge)'; vaultId = $Id }
}
function New-PlanItems($Blueprint, [bool]$Discard = $false) {
    $wf = $Blueprint.workflows[0]
    $items = [System.Collections.Generic.List[object]]::new()
    $items.Add([ordered]@{ kind = 'workflow'; key = [string]$wf.name; name = [string]$wf.name; action = 'create' })
    foreach ($state in $wf.states) {
        $item = [ordered]@{ kind = 'state'; key = "$($wf.name)/$($state.name)"; name = [string]$state.name; action = 'create' }
        if ($state.Contains('actions')) {
            $item.setPermissions = [ordered]@{
                permissions = @($state.actions[0].permissions | ForEach-Object {
                    $id = if ($_.group -ceq 'ZZ_SPIKE_Permission_Readers') { 106 } else { 107 }
                    [ordered]@{ group = $_.group; vaultId = $id; read = $_.read; edit = $_.edit; delete = $_.delete; changePermissions = $_.changePermissions }
                })
                discardAutomaticPermissions = $Discard
            }
        }
        $items.Add($item)
    }
    foreach ($transition in $wf.transitions) {
        $items.Add([ordered]@{ kind = 'transition'; key = "$($wf.name)/$($transition.name)"; name = [string]$transition.name; action = 'create' })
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
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions[0].permissions[0].group = 'ZZ_SPIKE_Unknown'; $checkCases['undeclared group'] = @($bp, 'E_MISSING_DEPENDENCY')
    $bp = Copy-Object $fixture; $bp.usersAndGroups[0].Remove('mode'); $checkCases['group not reuse-only'] = @($bp, 'E_MISSING_DEPENDENCY')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions[0].permissions += @($bp.workflows[0].states[1].actions[0].permissions[0]); $checkCases['duplicate group'] = @($bp, 'E_DUPLICATE')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions[0].permissions[0].edit = 'Maybe'; $checkCases['bad permission value'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions[0].extra = 1; $checkCases['extra field'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].states[1].actions[0].permissions = @(); $checkCases['empty permissions'] = @($bp, 'E_SCHEMA')
    $bp = Copy-Object $fixture; $bp.workflows[0].transitions[0].automatic = $true; $checkCases['automatic transition'] = @($bp, 'E_UNSUPPORTED')
    foreach ($case in $checkCases.Keys) {
        $r = Invoke-Checker $checkCases[$case][0]
        Assert-Test "checker refuses: $case" ($r.ok -eq $false -and @($r.errors | Where-Object { $_.code -ceq $checkCases[$case][1] }).Count -ge 1)
    }
    $notify = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root 'blueprints\spikes\state-action-notify.json'))) -AsHashtable
    $r = Invoke-Checker $notify
    Assert-Test 'checker still accepts the proven notification blueprint' ($r.ok -eq $true)

    # 2. Planner function and the notification planner beside it.
    $script:result = New-TestResult
    $decisions = @(
        @{ item = [ordered]@{ kind = 'state'; key = "$wfName/ZZ_SPIKE_Draft"; name = 'ZZ_SPIKE_Draft'; action = 'create' } },
        @{ item = [ordered]@{ kind = 'state'; key = $signedKey; name = 'ZZ_SPIKE_Signed'; action = 'create' } }
    )
    $security = @{ items = @((New-GroupSkip 'ZZ_SPIKE_Permission_Readers' 106), (New-GroupSkip 'ZZ_SPIKE_Permission_Editors' 107)) }
    Add-WorkflowSetPermissionsPlans $fixture $security $decisions
    Add-WorkflowNotificationPlans $fixture @{ userGroup = @(); user = @() } $security @{} $decisions
    $plannedItem = $decisions[1].item
    $handItems = New-PlanItems $fixture
    $handSigned = @($handItems | Where-Object { $_.key -ceq $signedKey })[0]
    Assert-Test 'planner resolves the action to group 106 with the blueprint values' (
        $script:result.errors.Count -eq 0 -and $plannedItem.Contains('setPermissions') -and
        (ConvertTo-Json $plannedItem.setPermissions -Depth 10 -Compress) -ceq (ConvertTo-Json $handSigned.setPermissions -Depth 10 -Compress))
    Assert-Test 'notification planner ignores a set-permissions-only state' (
        -not $plannedItem.Contains('notificationActions') -and -not $decisions[0].item.Contains('setPermissions'))
    $script:result = New-TestResult
    $decisionsMissing = @(@{ item = [ordered]@{ kind = 'state'; key = $signedKey; name = 'ZZ_SPIKE_Signed'; action = 'create' } })
    Add-WorkflowSetPermissionsPlans $fixture @{ items = @((New-GroupSkip 'ZZ_SPIKE_Permission_Editors' 107)) } $decisionsMissing
    Assert-Test 'planner refuses an unresolved group' (
        @($script:result.errors | Where-Object { $_.code -ceq 'E_MISSING_DEPENDENCY' }).Count -eq 1 -and -not $decisionsMissing[0].item.Contains('setPermissions'))
    $script:result = New-TestResult
    $decisionsReuse = @(@{ item = [ordered]@{ kind = 'state'; key = $signedKey; name = 'ZZ_SPIKE_Signed'; action = 'reuse' } })
    Add-WorkflowSetPermissionsPlans $fixture $security $decisionsReuse
    Assert-Test 'planner refuses an action on a state it does not create' (@($script:result.errors | Where-Object { $_.code -ceq 'E_UNSUPPORTED' }).Count -eq 1)

    # 3. Scope guard.
    $approved = Copy-Object $fixture
    $approved.approval = @{ design = $true; approvedBy = 'offline fixture'; date = '2026-11-21' }
    $plan = Save-TestPlan $approved (New-PlanItems $approved)
    Assert-Test 'exact Step 17f plan is in scope' (Test-SetPermissionsPlanScope $plan $approved)
    Assert-Test 'other security scopes do not claim it' (
        -not (Test-PermissionPlanScope $plan $approved) -and -not (Test-NotificationGroupPlanScope $plan $approved) -and
        -not (Test-GroupsOnlyPlanScope $plan $approved))
    $scopeCases = [ordered]@{}
    $bp = Copy-Object $approved; $bp.workflows[0].states[0].actions = @(@{ type = 'setPermissions'; permissions = @($bp.workflows[0].states[1].actions[0].permissions[0]) }); $scopeCases['actions on both states'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $approved; $bp.workflows[0].states[1].permissions = @($bp.workflows[0].states[1].actions[0].permissions[0]); $scopeCases['StateACL permissions beside the action'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $approved; $bp.workflows[0].states[1].actions[0].type = 'notification'; $scopeCases['notification type'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $approved; $bp.workflows[0].states[1].actions[0].permissions[0].group = 'All internal users'; $scopeCases['non-spike group'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $approved; $bp.usersAndGroups[1].Remove('mode'); $scopeCases['group not reuse'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $approved; $bp.workflows[0].transitions[0].automatic = $true; $scopeCases['automatic transition'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $approved; $bp.workflows[0].name = 'WF_SetPermissions'; $scopeCases['non-spike workflow'] = @($bp, (New-PlanItems $bp))
    $bp = Copy-Object $approved; $bp.classes = @(@{ name = 'ZZ_SPIKE_Class' }); $scopeCases['class present'] = @($bp, (New-PlanItems $bp))
    $items = New-PlanItems $approved; @($items | Where-Object { $_.key -ceq $signedKey })[0].setPermissions.permissions[0].vaultId = 107; $scopeCases['wrong vault ID'] = @($approved, $items)
    $items = New-PlanItems $approved; @($items | Where-Object { $_.key -ceq $signedKey })[0].setPermissions.permissions[0].edit = 'Allow'; $scopeCases['planned value differs'] = @($approved, $items)
    $items = New-PlanItems $approved; @($items | Where-Object { $_.key -ceq $signedKey })[0].Remove('setPermissions'); $scopeCases['plan item lacks the action'] = @($approved, $items)
    $items = New-PlanItems $approved $true; $scopeCases['discard flag differs'] = @($approved, $items)
    $items = New-PlanItems $approved; @($items | Where-Object { $_.key -ceq "$wfName/ZZ_SPIKE_Draft" })[0].setPermissions = @($items | Where-Object { $_.key -ceq $signedKey })[0].setPermissions; $scopeCases['action planned on the other state'] = @($approved, $items)
    $items = @(New-PlanItems $approved) + @([ordered]@{ kind = 'class'; key = 'ZZ_SPIKE_C'; name = 'ZZ_SPIKE_C'; action = 'create' }); $scopeCases['extra plan item'] = @($approved, $items)
    $items = New-PlanItems $approved; @($items | Where-Object { $_.kind -ceq 'userGroup' })[0].action = 'create'; $scopeCases['group planned as create'] = @($approved, $items)
    foreach ($case in $scopeCases.Keys) {
        $p = Save-TestPlan $scopeCases[$case][0] $scopeCases[$case][1]
        Assert-Test "scope refuses: $case" (-not (Test-SetPermissionsPlanScope $p $scopeCases[$case][0]))
    }

    # 4. Apply: closed switch, dry run, open switch.
    $script:result = New-TestResult
    $code = Get-ErrorCode { Invoke-ApplyPlan $plan.planId $true }
    Assert-Test 'apply without -OpenSetPermissionsGuard is refused and writes nothing' (
        $code -ceq 'E_SET_PERMISSIONS_GUARD_CLOSED' -and $script:fakeWorkflows.Count -eq 0 -and $null -eq (Get-Journal $plan.planId))
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $false
    Assert-Test 'dry run needs no switch and writes nothing' (
        $script:result.errors.Count -eq 0 -and $script:fakeWorkflows.Count -eq 0 -and $script:confirmCount -eq 0 -and
        @($script:result.items | Where-Object { $_.action -ceq 'create' }).Count -eq 4)
    $OpenSetPermissionsGuard = $true
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    $wfAdmin = $script:fakeWorkflows[0]
    $signed = @($wfAdmin.States | Where-Object { $_.Name -ceq 'ZZ_SPIKE_Signed' })[0]
    $draft = @($wfAdmin.States | Where-Object { $_.Name -ceq 'ZZ_SPIKE_Draft' })[0]
    Assert-Test 'apply completes with readback match on every item' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'complete' -and $script:result.readback.Count -eq 4 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)
    $stored = Get-WorkflowPermissionSnapshot $signed.ActionSetPermissionsDetailedDefinition.Permissions
    Assert-Test 'the action is enabled on the signed state with group 106 read Allow, edit Deny' (
        $signed.ActionSetPermissions -and -not $signed.ActionSetPermissionsDetailedDefinition.DiscardsAutomaticPermissions -and
        @($stored).Count -eq 1 -and $stored[0].vaultId -eq 106 -and $stored[0].read -eq 1 -and $stored[0].edit -eq 0 -and
        $stored[0].delete -eq 2 -and $stored[0].changePermissions -eq 2)
    Assert-Test 'the draft state has no action and no StateACL write' ((-not $draft.ActionSetPermissions) -and $null -eq $draft.StateACL -and $null -eq $signed.StateACL)
    $signedEntry = @($journal.entries | Where-Object { $_.kind -ceq 'state' -and $_.name -ceq 'ZZ_SPIKE_Signed' })[0]
    Assert-Test 'journal records the resolved action on the signed state' (
        $signedEntry.Contains('setPermissions') -and $signedEntry.setPermissions.permissions[0].vaultId -eq 106 -and
        $signedEntry.setPermissions.permissions[0].edit -ceq 'Deny' -and $signedEntry.setPermissions.discardAutomaticPermissions -eq $false)
    Assert-Test 'readback records the simple definition as an observation' (
        @($script:result.observations | Where-Object { $_.question -ceq 'set-permissions simple definition' }).Count -eq 1)

    # 5. Readback mismatches against the stored action.
    $data = $signed.ActionSetPermissionsDetailedDefinition.Permissions.CustomComponent.AccessControlEntries.pairs[0].data
    $data.EditPermission = 1
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'readback reports a changed edit value' (
        @($script:result.readback | Where-Object { $_.status -ceq 'mismatch' -and $_.detail -ceq 'set-permissions permission edit differs' }).Count -eq 1)
    $data.EditPermission = 0
    $signed.ActionSetPermissions = $false
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'readback reports a disabled action' (
        @($script:result.readback | Where-Object { $_.detail -ceq 'set-permissions action is disabled' }).Count -eq 1)
    $signed.ActionSetPermissions = $true
    $signed.ActionSetPermissionsDetailedDefinition.DiscardsAutomaticPermissions = $true
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'readback reports a changed discard flag' (
        @($script:result.readback | Where-Object { $_.detail -ceq 'set-permissions discard flag differs' }).Count -eq 1)
    $signed.ActionSetPermissionsDetailedDefinition.DiscardsAutomaticPermissions = $false
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'readback matches again after the values are restored' ($script:result.errors.Count -eq 0)

    # 6. Writer guards.
    $code = Get-ErrorCode { Set-WorkflowStateSetPermissions $script:fakeVault $wfAdmin.Workflow.ID 'ZZ_SPIKE_Signed' $signedEntry.setPermissions }
    Assert-Test 'writer refuses a state that already has the action' ($code -ceq 'E_PLAN_STALE')
    $OpenSetPermissionsGuard = $false
    $code = Get-ErrorCode { Set-WorkflowStateSetPermissions $script:fakeVault $wfAdmin.Workflow.ID 'ZZ_SPIKE_Draft' $signedEntry.setPermissions }
    Assert-Test 'writer refuses with the switch closed' ($code -ceq 'E_SET_PERMISSIONS_GUARD_CLOSED' -and -not $draft.ActionSetPermissions)
    $work = [pscustomobject]@{ key = $signedKey; entry = $approved.workflows[0].states[1]; planItem = @($plan.items | Where-Object { $_.key -ceq $signedKey })[0] }
    Assert-Test 'notification resolver returns nothing for a set-permissions-only state' ($null -eq (Get-ResolvedWorkflowNotification $work @{}))

    # 7. Rollback and post-rollback readback.
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'rollback removes the workflow whole' ($script:result.errors.Count -eq 0 -and $journal.status -ceq 'rolledBack' -and $script:fakeWorkflows.Count -eq 0)
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'post-rollback readback reports every item absent' (
        $script:result.errors.Count -eq 0 -and $script:result.readback.Count -eq 4 -and
        @($script:result.readback | Where-Object { $_.detail -cne 'not present after rollback' }).Count -eq 0)

    # 8. The switch is refused outside -PlanId.
    foreach ($name in $paramNames) { Set-Variable -Name $name -Value $null }
    $ProvisioningProfile = 'FirstPass'
    $OpenSetPermissionsGuard = $true
    $Readback = $plan.planId
    Assert-Test '-OpenSetPermissionsGuard with -Readback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')
    $Readback = $null
    $Rollback = $plan.planId
    Assert-Test '-OpenSetPermissionsGuard with -Rollback is refused' ((Get-ErrorCode { Invoke-Main }) -ceq 'E_SCHEMA')

    Write-Output "PASS: $($script:passed) checks"
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
