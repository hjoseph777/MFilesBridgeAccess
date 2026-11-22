# Step 17e-prep2 (PRD D52): offline fake-adapter tests for the groups-only security plan.
# No vault or server connection. The real bridge-apply.ps1 functions run against a fake group store.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:commandRoot = Join-Path $root 'scripts'
. (Join-Path $script:commandRoot '_mfiles-common.ps1')
. (Join-Path $script:commandRoot 'lib\provisioning-apply.ps1')

$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $script:commandRoot 'bridge-apply.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw 'Cannot parse bridge-apply.ps1.' }
foreach ($node in @($ast.EndBlock.Statements | Where-Object {
    $_ -is [System.Management.Automation.Language.FunctionDefinitionAst]
})) {
    . ([scriptblock]::Create($node.Extent.Text.Replace('$PSScriptRoot', '$script:commandRoot')))
}
$paramNames = @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })

$script:passed = 0
function Assert-Test([string]$Name, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Name" }
    $script:passed++
    Write-Output "PASS: $Name"
}
function Copy-Object($Value) {
    return (ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Value -Depth 100) -AsHashtable)
}
function Get-ErrorCode([scriptblock]$Block) {
    try { & $Block; return '' } catch { return [string]$_.Exception.Data['Code'] }
}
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

# Fakes for the vault, approval and plan verification. Nothing here opens a COM object or a connection.
function New-ProvisioningUserGroupObject([string]$Name, [string]$AssemblyPath) {
    if (-not $Name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal)) { throw 'Group name must start with ZZ_SPIKE_.' }
    return [pscustomobject]@{ UserGroup = [pscustomobject]@{ Name = $Name; Members = @() } }
}
function Connect-BridgeVault { return @{ Vault = $script:fakeVault } }
function Invoke-PlanVerify([string]$Id) { return @{ ok = $true; errors = @() } }
function Confirm-Write([string]$Action, [string]$Id, [string]$Binding) {
    $script:confirmCount++
    return @{ mock = $true; action = $Action }
}
function Get-Counts($Vault) {
    return [ordered]@{ valueLists = 0; objectTypes = 0; properties = 0; classes = 0; workflows = 0; metadataVersion = 1 }
}

$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
$SupportedKinds = @('valueList', 'value', 'objectType', 'propertyDef', 'implicitClassAssociation', 'workflow', 'state', 'transition', 'class', 'userGroup')
$ChildKinds = @('value', 'state', 'transition')
$WorkflowKinds = @('workflow', 'state', 'transition', 'automaticState', 'automaticTransition')
$NamePropertyName = 'Name or title'
$ProvisioningProfile = 'FirstPass'
$OpenPermissionGuard = $false
$OpenProvisioningGuard = $false
$OpenGroupGuard = $false
$script:ProvisioningGuardOpen = $false
$script:confirmCount = 0
$script:failAddName = ''
$script:nextGroupId = 200

function Reset-FakeGroups {
    $script:fakeGroups = [System.Collections.Generic.List[object]]::new()
    $script:fakeGroups.Add([pscustomobject]@{ Key = 1; Name = 'All internal users'; Members = [System.Collections.Generic.List[int]]::new() })
    $script:fakeGroups.Add([pscustomobject]@{ Key = 101; Name = 'ZZ_SPIKE_Reviewers'; Members = [System.Collections.Generic.List[int]]::new() })
    $script:removedOrder = [System.Collections.Generic.List[string]]::new()
}
function Get-FakeGroup([int]$Id) {
    $found = @($script:fakeGroups | Where-Object { $_.Key -eq $Id })
    if ($found.Count -ne 1) { throw "Fake group $Id not found exactly once." }
    return $found[0]
}
function Get-FakeGroupState {
    return (@($script:fakeGroups | Sort-Object Key | ForEach-Object { "$($_.Key)|$($_.Name)|$(@($_.Members) -join ',')" }) -join ';')
}
$groupOps = [pscustomobject]@{}
$groupOps | Add-Member ScriptMethod GetUserGroupList {
    return @($script:fakeGroups | ForEach-Object { [pscustomobject]@{ Key = $_.Key; Name = $_.Name } })
}
$groupOps | Add-Member ScriptMethod GetUserGroupAdmin {
    param($id)
    $group = Get-FakeGroup ([int]$id)
    return [pscustomobject]@{ UserGroup = [pscustomobject]@{ Name = $group.Name; Members = @($group.Members) } }
}
$groupOps | Add-Member ScriptMethod AddUserGroupAdmin {
    param($admin)
    $name = [string]$admin.UserGroup.Name
    if ($name -ceq $script:failAddName) { throw 'Fake server refused the group.' }
    $script:nextGroupId++
    $script:fakeGroups.Add([pscustomobject]@{ Key = $script:nextGroupId; Name = $name; Members = [System.Collections.Generic.List[int]]::new() })
    return $admin
}
$groupOps | Add-Member ScriptMethod RemoveUserGroupAdmin {
    param($id)
    $group = Get-FakeGroup ([int]$id)
    $script:removedOrder.Add($group.Name)
    [void]$script:fakeGroups.Remove($group)
}
$script:fakeVault = [pscustomobject]@{ Name = 'testVault'; UserGroupOperations = $groupOps }
$script:fakeVault | Add-Member ScriptMethod GetGUID { return '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }

$names = @('ZZ_SPIKE_Permission_Readers', 'ZZ_SPIKE_Permission_Editors')
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-17e-prep2-" + [guid]::NewGuid().ToString('N'))
$PlanDirectory = Join-Path $tempRoot 'plans'
$JournalDirectory = Join-Path $tempRoot 'applied'
[void](New-Item -ItemType Directory -Path $PlanDirectory -Force)

function New-GroupItem([string]$Name, [string]$Action = 'create') {
    return @{ kind = 'userGroup'; key = $Name; name = $Name; action = $Action; reason = 'offline fixture'; rollback = 'yes (bridge will create it)' }
}
function New-GroupPlan($Blueprint, $Items = $null, $SecurityItems = $null) {
    $planId = [guid]::NewGuid().ToString()
    $blueprintPath = Join-Path $tempRoot "$planId.blueprint.json"
    [IO.File]::WriteAllText($blueprintPath, (ConvertTo-Json -InputObject $Blueprint -Depth 100), [Text.UTF8Encoding]::new($false))
    if ($null -eq $Items) { $Items = @($names | ForEach-Object { New-GroupItem $_ }) }
    if ($null -eq $SecurityItems) { $SecurityItems = @($Items | Where-Object { $_.kind -ceq 'userGroup' }) }
    $plan = @{
        planId = $planId; blueprintPath = $blueprintPath
        blueprintSha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($blueprintPath))).ToLowerInvariant()
        target = @{ vaultName = 'testVault'; vaultGuid = [string]$ExpectedVaultGuid }
        designApproved = $true; fingerprint = 'offline'; summary = @{ conflict = 0 }
        items = @($Items); securityChanges = @{ title = 'SECURITY CHANGES'; items = @($SecurityItems) }
    }
    [IO.File]::WriteAllText((Join-Path $PlanDirectory "$planId.json"), (ConvertTo-Json -InputObject $plan -Depth 100), [Text.UTF8Encoding]::new($false))
    return (Copy-Object $plan)
}

try {
    # 1. Fixture and schema.
    $fixturePath = Join-Path $root 'blueprints\spikes\state-permissions-groups.json'
    $raw = [IO.File]::ReadAllText($fixturePath)
    $fixture = ConvertFrom-Json -InputObject $raw -AsHashtable
    Assert-Test 'fixture satisfies blueprint-1.0 schema' (Test-Json -Json $raw -SchemaFile (Join-Path $root 'schema\blueprint-1.0.schema.json'))
    $approvalWellFormed = ($fixture.approval.design -eq $false) -or
        ($fixture.approval.design -eq $true -and -not [string]::IsNullOrWhiteSpace([string]$fixture.approval.approvedBy) -and
         [string]$fixture.approval.date -cmatch '^\d{4}-\d{2}-\d{2}$')
    Assert-Test 'fixture declares exactly the two empty spike groups with a well-formed design approval' (
        $approvalWellFormed -and @($fixture.usersAndGroups).Count -eq 2 -and
        (@($fixture.usersAndGroups | ForEach-Object { $_.group }) -join ',') -ceq ($names -join ',') -and
        @($fixture.usersAndGroups | Where-Object { @($_.members).Count -ne 0 -or $_.Contains('mode') }).Count -eq 0)
    $approved = Copy-Object $fixture
    $approved.approval = @{ design = $true; approvedBy = 'offline fixture'; date = '2026-11-21' }

    # 2. Plan scope: exact shape accepted, every other shape refused.
    $plan = New-GroupPlan $approved
    Assert-Test 'exact groups-only plan is in scope' (Test-GroupsOnlyPlanScope $plan $approved)
    $cases = [ordered]@{}
    $bp = Copy-Object $approved; $bp.usersAndGroups = @($bp.usersAndGroups[0]); $cases['one group'] = @($bp, (New-GroupPlan $bp @(New-GroupItem $names[0])))
    $bp = Copy-Object $approved; $bp.usersAndGroups = @($bp.usersAndGroups) + @(@{ group = 'ZZ_SPIKE_Permission_Other'; members = @() })
    $cases['three groups'] = @($bp, (New-GroupPlan $bp @(@($names) + 'ZZ_SPIKE_Permission_Other' | ForEach-Object { New-GroupItem $_ })))
    $bp = Copy-Object $approved; $bp.usersAndGroups[0].members = @('Person One'); $cases['declared member'] = @($bp, (New-GroupPlan $bp))
    $bp = Copy-Object $approved; $bp.usersAndGroups[0].membersComplete = $true; $cases['membersComplete field'] = @($bp, (New-GroupPlan $bp))
    $bp = Copy-Object $approved; $bp.usersAndGroups[0].mode = 'reuse'; $cases['reuse mode'] = @($bp, (New-GroupPlan $bp))
    $bp = Copy-Object $approved; $bp.usersAndGroups[1].group = 'ZZ_SPIKE_Other'
    $cases['other spike name'] = @($bp, (New-GroupPlan $bp @(@($names[0], 'ZZ_SPIKE_Other') | ForEach-Object { New-GroupItem $_ })))
    $bp = Copy-Object $approved; $bp.usersAndGroups[1].group = 'Permission_Editors'
    $cases['non-spike name'] = @($bp, (New-GroupPlan $bp @(@($names[0], 'Permission_Editors') | ForEach-Object { New-GroupItem $_ })))
    $bp = Copy-Object $approved; $bp.usersAndGroups[1].group = 'zz_spike_permission_readers'; $cases['case-variant duplicate'] = @($bp, (New-GroupPlan $bp))
    $bp = Copy-Object $approved; $bp.usersAndGroups[1].group = $names[0]; $cases['exact duplicate'] = @($bp, (New-GroupPlan $bp))
    $bp = Copy-Object $approved; $bp.workflows = @(@{ name = 'ZZ_SPIKE_WF'; mode = 'create'; states = @(); transitions = @() }); $cases['workflow present'] = @($bp, (New-GroupPlan $bp))
    $bp = Copy-Object $approved; $bp.peopleToProvision = @(@{ name = 'ZZ_SPIKE_Casey Moore' }); $cases['peopleToProvision present'] = @($bp, (New-GroupPlan $bp))
    $cases['extra plan item'] = @($approved, (New-GroupPlan $approved (@($names | ForEach-Object { New-GroupItem $_ }) + @(@{ kind = 'workflow'; key = 'ZZ_SPIKE_WF'; name = 'ZZ_SPIKE_WF'; action = 'create' }))))
    $cases['skip action'] = @($approved, (New-GroupPlan $approved @(@((New-GroupItem $names[0] 'skip')) + @(New-GroupItem $names[1]))))
    $withId = New-GroupItem $names[0]; $withId.vaultId = 300
    $cases['planned vault ID'] = @($approved, (New-GroupPlan $approved @($withId, (New-GroupItem $names[1]))))
    $cases['membership item'] = @($approved, (New-GroupPlan $approved @($names | ForEach-Object { New-GroupItem $_ }) (@($names | ForEach-Object { New-GroupItem $_ }) + @(@{ kind = 'userGroupMember'; key = "$($names[0])/Person"; name = 'Person'; action = 'add' }))))
    $cases['security list missing a group'] = @($approved, (New-GroupPlan $approved $null @(New-GroupItem $names[0])))
    foreach ($case in $cases.Keys) {
        Assert-Test "plan scope refuses: $case" (-not (Test-GroupsOnlyPlanScope $cases[$case][1] $cases[$case][0]))
    }
    Assert-Test 'plan scope refuses null and non-dictionary input' (
        -not (Test-GroupsOnlyPlanScope $null $approved) -and -not (Test-GroupsOnlyPlanScope $plan $null) -and
        -not (Test-GroupsOnlyPlanScope 'plan' $approved))
    Assert-Test 'other security scopes do not claim the groups-only plan' (
        -not (Test-NotificationGroupPlanScope $plan $approved) -and -not (Test-PermissionPlanScope $plan $approved))

    # 3. Apply guard closed.
    Reset-FakeGroups
    $before = Get-FakeGroupState
    $script:result = New-TestResult
    $OpenGroupGuard = $false
    $code = Get-ErrorCode { Invoke-ApplyPlan $plan.planId $true }
    Assert-Test 'apply without -OpenGroupGuard is refused with E_GROUP_GUARD_CLOSED and writes nothing' (
        $code -ceq 'E_GROUP_GUARD_CLOSED' -and (Get-FakeGroupState) -ceq $before -and $null -eq (Get-Journal $plan.planId))

    # 4. Dry run needs no switch and writes nothing.
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $false
    Assert-Test 'dry run reports two would-create groups and writes nothing' (
        $script:result.errors.Count -eq 0 -and
        @($script:result.items | Where-Object { $_.kind -ceq 'userGroup' -and $_.action -ceq 'create' }).Count -eq 2 -and
        (Get-FakeGroupState) -ceq $before -and $null -eq (Get-Journal $plan.planId) -and $script:confirmCount -eq 0)

    # 5. Shapes outside the scope still take the closed generic guard, even with -OpenGroupGuard.
    $OpenGroupGuard = $true
    $generic = Copy-Object $approved
    $generic.usersAndGroups = @(@{ group = 'ZZ_SPIKE_Reviewers'; members = @('Person One') })
    $genericPlan = New-GroupPlan $generic @(New-GroupItem 'ZZ_SPIKE_Reviewers')
    $script:result = New-TestResult
    $code = Get-ErrorCode { Invoke-ApplyPlan $genericPlan.planId $true }
    Assert-Test 'a non-matching group plan still fails E_USER_GROUP_APPLY_GUARD_CLOSED with the switch open' (
        $code -ceq 'E_USER_GROUP_APPLY_GUARD_CLOSED' -and (Get-FakeGroupState) -ceq $before)
    $threePlan = $cases['three groups']
    $script:result = New-TestResult
    $code = Get-ErrorCode { Invoke-ApplyPlan $threePlan[1].planId $true }
    Assert-Test 'a three-group plan is refused with the switch open' ($code -ceq 'E_USER_GROUP_APPLY_GUARD_CLOSED' -and (Get-FakeGroupState) -ceq $before)

    # 6. Apply with the switch: two groups created, journaled, read back; foreign groups untouched.
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    $created = @($script:fakeGroups | Where-Object { $names -ccontains $_.Name })
    Assert-Test 'apply creates exactly the two groups, empty' (
        $script:result.errors.Count -eq 0 -and $created.Count -eq 2 -and
        @($created | Where-Object { @($_.Members).Count -ne 0 }).Count -eq 0 -and $script:confirmCount -eq 1)
    Assert-Test 'journal is complete with two rollback-owned userGroup entries matching the vault IDs' (
        $journal.status -ceq 'complete' -and $journal.entries.Count -eq 2 -and
        @($journal.entries | Where-Object {
            $entry = $_
            $_.kind -ceq 'userGroup' -and $_.rollback -eq $true -and
            @($created | Where-Object { $_.Key -eq [int]$entry.vaultId -and $_.Name -ceq $entry.name }).Count -eq 1
        }).Count -eq 2 -and
        (@($journal.entries | Sort-Object { [int]$_.seq } | ForEach-Object { $_.name }) -join ',') -ceq ($names -join ','))
    Assert-Test 'apply readback matches both groups' (
        $script:result.readback.Count -eq 2 -and @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)
    Assert-Test 'foreign groups are unchanged after apply' (
        @($script:fakeGroups | Where-Object { $_.Key -in @(1, 101) }).Count -eq 2 -and $script:fakeGroups.Count -eq 4)
    Assert-Test 'loaded journal (List entries) is in groups-only journal scope' (
        $journal.entries -is [System.Collections.Generic.List[object]] -and (Test-GroupsOnlyJournalScope $journal))
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan.planId $true
    Assert-Test 'a second apply of the same plan is refused (journal exists)' (
        @($script:result.errors | Where-Object { $_.code -ceq 'E_PLAN_STALE' }).Count -ge 1 -and $script:fakeGroups.Count -eq 4)

    # 7. Standalone readback: match, then a member makes it a mismatch.
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'readback command matches both groups' (
        $script:result.errors.Count -eq 0 -and $script:result.readback.Count -eq 2 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)
    $editors = @($script:fakeGroups | Where-Object { $_.Name -ceq $names[1] })[0]
    $editors.Members.Add(5)
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'readback reports a mismatch when a group has a member' (
        @($script:result.readback | Where-Object { $_.status -ceq 'mismatch' -and $_.key -ceq $names[1] -and $_.detail -like '*not empty*' }).Count -eq 1)

    # 8. Rollback: dry run, closed switch, member refusal, then success in reverse order.
    $OpenGroupGuard = $false
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan.planId $false
    Assert-Test 'rollback dry run needs no switch and lists two removals' (
        $script:result.errors.Count -eq 0 -and $script:fakeGroups.Count -eq 4 -and
        @($script:result.items | Where-Object { $_.kind -ceq 'userGroup' -and $_.action -ceq 'delete' }).Count -eq 2)
    $confirmBefore = $script:confirmCount
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan.planId $true
    Assert-Test 'rollback -Apply without -OpenGroupGuard is refused and removes nothing' (
        @($script:result.errors | Where-Object { $_.code -ceq 'E_GROUP_GUARD_CLOSED' }).Count -eq 1 -and
        $script:fakeGroups.Count -eq 4 -and $script:confirmCount -eq $confirmBefore -and $script:removedOrder.Count -eq 0)
    $OpenGroupGuard = $true
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'rollback keeps a group with a member and reports E_IN_USE' (
        @($script:result.errors | Where-Object { $_.code -ceq 'E_IN_USE' }).Count -eq 1 -and
        @($script:fakeGroups | Where-Object { $_.Name -ceq $names[1] }).Count -eq 1 -and
        $journal.status -ceq 'rollbackFailed' -and $script:removedOrder.Count -eq 0 -and
        @($script:result.rollbackRemaining | Where-Object { $_.name -ceq $names[1] -and $_.reason -like 'stopped here*' }).Count -eq 1)
    $editors.Members.Clear()
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan.planId $true
    $journal = Get-Journal $plan.planId
    Assert-Test 'rollback removes both owned groups, last created first' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'rolledBack' -and
        ($script:removedOrder -join ',') -ceq "$($names[1]),$($names[0])" -and
        @($journal.entries | Where-Object { -not $_.removedAt }).Count -eq 0)
    Assert-Test 'foreign groups are unchanged after rollback' ((Get-FakeGroupState) -ceq $before)
    $script:result = New-TestResult
    Invoke-ReadbackPlan $plan.planId
    Assert-Test 'post-rollback readback reports both groups absent (match)' (
        $script:result.errors.Count -eq 0 -and $script:result.readback.Count -eq 2 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' -or $_.detail -cne 'not present after rollback' }).Count -eq 0)

    # 9. A renamed group is not removed.
    Reset-FakeGroups
    $plan2 = New-GroupPlan $approved
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan2.planId $true
    $readers = @($script:fakeGroups | Where-Object { $_.Name -ceq $names[0] })[0]
    $readers.Name = 'ZZ_SPIKE_Renamed'
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan2.planId $true
    Assert-Test 'rollback refuses a group whose name changed and removes nothing' (
        @($script:result.errors | Where-Object { $_.code -ceq 'E_NAME_CHECK' }).Count -eq 1 -and
        $script:removedOrder.Count -eq 0 -and @($script:fakeGroups | Where-Object { $_.Name -ceq 'ZZ_SPIKE_Renamed' }).Count -eq 1)

    # 10. Partial apply: the second create fails; the one-entry journal reads back and rolls back.
    Reset-FakeGroups
    $plan3 = New-GroupPlan $approved
    $script:failAddName = $names[1]
    $script:result = New-TestResult
    Invoke-ApplyPlan $plan3.planId $true
    $script:failAddName = ''
    $journal = Get-Journal $plan3.planId
    Assert-Test 'partial apply journals the one created group with status failed' (
        $journal.status -ceq 'failed' -and $journal.entries.Count -eq 1 -and $journal.entries[0].name -ceq $names[0] -and
        @($script:result.errors | Where-Object { $_.code -ceq 'E_API' }).Count -eq 1)
    $script:result = New-TestResult
    Invoke-RollbackPlan $plan3.planId $true
    Assert-Test 'partial journal rolls back the one created group' (
        $script:result.errors.Count -eq 0 -and ($script:removedOrder -join ',') -ceq $names[0] -and (Get-FakeGroupState) -ceq $before)

    # 11. Journal scope edge cases.
    $good = @{ entries = @(
        @{ seq = 1; kind = 'userGroup'; key = $names[0]; name = $names[0]; vaultId = 201; rollback = $true },
        @{ seq = 2; kind = 'userGroup'; key = $names[1]; name = $names[1]; vaultId = 202; rollback = $true }) }
    Assert-Test 'journal scope accepts an array of two owned entries' (Test-GroupsOnlyJournalScope $good)
    $journalCases = [ordered]@{
        'no entries' = @{ entries = @() }
        'null entries' = @{ entries = $null }
        'missing entries' = @{}
        'three entries' = @{ entries = @($good.entries) + @(@{ seq = 3; kind = 'userGroup'; key = 'ZZ_SPIKE_X'; name = 'ZZ_SPIKE_X'; vaultId = 203; rollback = $true }) }
        'wrong kind' = @{ entries = @(@{ seq = 1; kind = 'group'; key = $names[0]; name = $names[0]; vaultId = 201; rollback = $true }) }
        'not rollback-owned' = @{ entries = @(@{ seq = 1; kind = 'userGroup'; key = $names[0]; name = $names[0]; vaultId = 201; rollback = $false }) }
        'foreign name' = @{ entries = @(@{ seq = 1; kind = 'userGroup'; key = 'ZZ_SPIKE_Reviewers'; name = 'ZZ_SPIKE_Reviewers'; vaultId = 101; rollback = $true }) }
        'duplicate name' = @{ entries = @($good.entries[0], $good.entries[0]) }
        'key differs from name' = @{ entries = @(@{ seq = 1; kind = 'userGroup'; key = 'x'; name = $names[0]; vaultId = 201; rollback = $true }) }
        'zero vault ID' = @{ entries = @(@{ seq = 1; kind = 'userGroup'; key = $names[0]; name = $names[0]; vaultId = 0; rollback = $true }) }
        'null entry' = @{ entries = @($null) }
    }
    foreach ($case in $journalCases.Keys) {
        Assert-Test "journal scope refuses: $case" (-not (Test-GroupsOnlyJournalScope $journalCases[$case]))
    }
    $code = Get-ErrorCode { Assert-UserGroupRollbackGuard $journalCases['foreign name'] }
    Assert-Test 'rollback guard still refuses an out-of-scope userGroup array journal' ($code -ceq 'E_USER_GROUP_ROLLBACK_GUARD_CLOSED')
    $code = Get-ErrorCode { Assert-UserGroupReadbackGuard $good; Assert-UserGroupRollbackGuard $good }
    Assert-Test 'readback and rollback guards accept the in-scope array journal' ($code -ceq '')

    # 12. The switch is refused with read-only modes.
    foreach ($name in $paramNames) { Set-Variable -Name $name -Value $null }
    $ProvisioningProfile = 'FirstPass'
    $OpenGroupGuard = $true
    $Readback = $plan.planId
    $code = Get-ErrorCode { Invoke-Main }
    Assert-Test '-OpenGroupGuard with -Readback is refused (E_SCHEMA)' ($code -ceq 'E_SCHEMA')
    $Readback = $null
    $Status = $true
    $code = Get-ErrorCode { Invoke-Main }
    Assert-Test '-OpenGroupGuard with -Status is refused (E_SCHEMA)' ($code -ceq 'E_SCHEMA')

    Write-Output "PASS: $($script:passed) checks"
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
