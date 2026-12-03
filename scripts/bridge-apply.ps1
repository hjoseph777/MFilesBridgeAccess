param(
    [string]$PlanId,
    [string]$Rollback,
    [string]$Readback,
    [switch]$Status,
    [switch]$Apply,
    [string]$ApprovalFile,
    [switch]$Json,
    [switch]$OpenProvisioningGuard,
    [switch]$OpenPermissionGuard,
    [switch]$OpenGroupGuard,
    [switch]$OpenSetPermissionsGuard,
    [switch]$OpenEntryTransitionGuard,
    [switch]$OpenTransitionCriteriaGuard,
    [switch]$OpenPreconditionGuard,
    [switch]$OpenAssignmentGuard,
    [switch]$OpenDateCriteriaGuard,
    [switch]$OpenViewGuard,
    [switch]$OpenAutoValueGuard,
    [ValidateSet('FirstPass', 'PersonGroup')][string]$ProvisioningProfile = 'FirstPass',
    [switch]$DeleteOwnedAccounts
)

. "$PSScriptRoot\_mfiles-common.ps1"
. "$PSScriptRoot\lib\bridge-guard.ps1"
. "$PSScriptRoot\lib\provisioning-apply.ps1"
. "$PSScriptRoot\lib\provisioning-recovery.ps1"
. "$PSScriptRoot\lib\provisioning-disable.ps1"
. "$PSScriptRoot\lib\provisioning-live.ps1"
. "$PSScriptRoot\lib\provisioning-real-adapter.ps1"

# Steps 8b, 8c and 8d: apply and rollback for value lists, values, object types, property definitions,
# workflows, states, (manual) transitions and classes.
$ErrorActionPreference = 'Stop'
$ExpectedVaultName = 'testVault'
# The vault is found by name (libridge-guard.ps1). The first GUID checked in a run (plan, approval, journal
# or connected vault) binds the run; every later GUID must be the same vault.
$script:BoundVaultGuid = [guid]::Empty
function Test-BoundVaultGuid([string]$Text) {
    $parsed = [guid]::Empty
    if (-not [guid]::TryParse($Text, [ref]$parsed) -or $parsed -eq [guid]::Empty) { return $false }
    if ($script:BoundVaultGuid -eq [guid]::Empty) { $script:BoundVaultGuid = $parsed; return $true }
    return ($parsed -eq $script:BoundVaultGuid)
}
$PlanDirectory = Join-Path $PSScriptRoot '..\local\plans'
$JournalDirectory = Join-Path $PSScriptRoot '..\local\applied'
$ApprovalDirectory = Join-Path $PSScriptRoot '..\local\approvals'
$ApprovalMinutes = 15
$script:consumedApproval = $null
$script:entryTransitionScopeOpen = $false
$script:criteriaScopeOpen = $false
$script:preconditionScopeOpen = $false
$script:assignmentScopeOpen = $false
$script:dateCriteriaScopeOpen = $false
$script:viewScopeOpen = $false
$script:autoValueScopeOpen = $false
$SupportedKinds = @('valueList', 'value', 'objectType', 'propertyDef', 'implicitClassAssociation', 'workflow', 'state', 'transition', 'class', 'userGroup', 'view')
# Property 0 (name or title) and the 11 system properties; class readback ignores them.
$SystemPropertyIds = @(0, 20, 21, 22, 23, 24, 25, 30, 31, 32, 89, 101)
$NamePropertyName = 'Name or title'
$DataTypes = @{ Text = 1; Integer = 2; Floating = 3; Date = 5; Timestamp = 7; Boolean = 8; Lookup = 9; MultiSelectLookup = 10; MultiLineText = 13 }
$result = [ordered]@{
    command = 'apply'; ok = $false; bridgeVersion = '0.1.0'
    blueprintVersion = ''; vault = ''; startedAt = [DateTime]::UtcNow.ToString('o')
    planId = ''; dryRun = $true
    items = [System.Collections.Generic.List[object]]::new()
    readback = [System.Collections.Generic.List[object]]::new()
    observations = [System.Collections.Generic.List[object]]::new()
    counts = [ordered]@{}
    rollbackRemoved = [System.Collections.Generic.List[object]]::new()
    rollbackRemaining = [System.Collections.Generic.List[object]]::new()
    countsCheck = $null
    errors = [System.Collections.Generic.List[object]]::new()
    warnings = [System.Collections.Generic.List[object]]::new()
    auditFolder = ''
}

function Add-Error([string]$Code, [string]$Message, [string]$Where) {
    $result.errors.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

function Add-Warning([string]$Code, [string]$Message, [string]$Where) {
    $result.warnings.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

function Add-Item([string]$Kind, [string]$Key, [string]$Name, [string]$Action, [string]$Reason, $VaultId = $null) {
    $item = [ordered]@{ kind = $Kind; key = $Key; name = $Name; action = $Action; reason = $Reason }
    if ($null -ne $VaultId) { $item.vaultId = [int]$VaultId }
    $result.items.Add($item)
}

function New-BridgeError([string]$Code, [string]$Message) {
    $exception = [System.InvalidOperationException]::new($Message)
    $exception.Data['Code'] = $Code
    return $exception
}

# Step 18b (PRD D52, 2026-11-22): the only plan that may write an entry transition. One ZZ_SPIKE_ workflow
# created whole, exactly two ZZ_SPIKE_ states, no ordinary transition, one ZZ_SPIKE_ entry transition, and
# nothing else in the blueprint or the plan. Marker FromState 0 observed live by read probe, 2026-11-22.
function Test-EntryTransitionPlanScope($Plan, $Blueprint) {
    if ($Plan -isnot [System.Collections.IDictionary] -or $Blueprint -isnot [System.Collections.IDictionary] -or
        $Plan.items -isnot [array] -or $Blueprint.workflows -isnot [array] -or $Blueprint.workflows.Count -ne 1 -or
        $Blueprint.Contains('peopleToProvision')) { return $false }
    foreach ($field in @('valueLists', 'objectTypes', 'propertyDefs', 'classes')) {
        if ($Blueprint[$field] -isnot [array] -or $Blueprint[$field].Count -ne 0) { return $false }
    }
    if ($Blueprint.Contains('usersAndGroups') -and ($Blueprint.usersAndGroups -isnot [array] -or $Blueprint.usersAndGroups.Count -ne 0)) { return $false }
    $wf = $Blueprint.workflows[0]
    if ($wf -isnot [System.Collections.IDictionary] -or $wf.name -isnot [string] -or
        -not $wf.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $wf.mode -cne 'create' -or
        $wf.states -isnot [array] -or $wf.states.Count -ne 2 -or
        -not $wf.Contains('transitions') -or $null -eq $wf.transitions -or @($wf.transitions).Count -ne 0 -or
        -not $wf.Contains('entryTransition')) { return $false }
    foreach ($field in $wf.Keys) {
        if ($field -cnotin @('name', 'mode', 'source', 'evidence', 'states', 'transitions', 'entryTransition')) { return $false }
    }
    $stateIds = @{}
    $stateNames = @{}
    foreach ($state in $wf.states) {
        if ($state -isnot [System.Collections.IDictionary] -or $state.name -isnot [string] -or
            -not $state.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
            $state.id -isnot [string] -or [string]::IsNullOrWhiteSpace($state.id) -or $stateIds.ContainsKey($state.id)) { return $false }
        foreach ($field in $state.Keys) { if ($field -cnotin @('id', 'name', 'x', 'y', 'source', 'evidence', 'mode')) { return $false } }
        if ($state.Contains('mode') -and $state.mode -cne 'create') { return $false }
        $key = Get-BridgeNameKey $state.name
        if ($stateNames.ContainsKey($key)) { return $false }
        $stateIds[$state.id] = $true
        $stateNames[$key] = $true
    }
    $entry = $wf.entryTransition
    if ($entry -isnot [System.Collections.IDictionary] -or $entry.Count -ne 2 -or
        $entry.name -isnot [string] -or -not $entry.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
        $entry.to -isnot [string] -or -not $stateNames.ContainsKey((Get-BridgeNameKey $entry.to))) { return $false }
    # Plan: exactly the workflow, the two states and the entry transition, all creates.
    $expected = [System.Collections.Generic.List[object]]::new()
    $expected.Add(@{ kind = 'workflow'; key = [string]$wf.name; name = [string]$wf.name })
    foreach ($state in $wf.states) { $expected.Add(@{ kind = 'state'; key = "$($wf.name)/$($state.name)"; name = [string]$state.name }) }
    $expected.Add(@{ kind = 'transition'; key = "$($wf.name)/$($entry.name)"; name = [string]$entry.name; entry = $true })
    if ($Plan.items.Count -ne $expected.Count) { return $false }
    foreach ($want in $expected) {
        $matches = @($Plan.items | Where-Object {
            $_ -is [System.Collections.IDictionary] -and $_.kind -ceq $want.kind -and $_.key -ceq $want.key -and
            $_.name -ceq $want.name -and $_.action -ceq 'create'
        })
        if ($matches.Count -ne 1) { return $false }
        $isEntry = $matches[0].Contains('entryTransition') -and $matches[0].entryTransition -eq $true
        if ([bool]$want.entry -ne $isEntry) { return $false }
    }
    return $true
}

# Without -OpenEntryTransitionGuard and the exact Step 18b scope, any entryTransition is refused.
# The plan is optional so a call with the blueprint alone stays closed.
function Assert-EntryTransitionApplyGuard($Blueprint, $Plan = $null) {
    foreach ($workflow in @($Blueprint.workflows)) {
        if ($workflow -is [System.Collections.IDictionary] -and $workflow.Contains('entryTransition')) {
            if (-not $OpenEntryTransitionGuard -or -not (Test-EntryTransitionPlanScope $Plan $Blueprint)) {
                throw (New-BridgeError 'E_ENTRY_TRANSITION_GUARD_CLOSED' 'Entry-transition apply requires -OpenEntryTransitionGuard and the exact Step 18b spike scope.')
            }
            $script:entryTransitionScopeOpen = $true
        }
    }
}

function Assert-UserGroupApplyGuard($Plan) {
    $securityItems = @(Get-ProvisioningPlanItems $Plan)
    if ($ProvisioningProfile -ceq 'PersonGroup' -and $securityItems.Count -eq 0) {
        throw (New-BridgeError 'E_PROVISIONING_PERSON_GROUP_SCOPE' 'PersonGroup requires its complete security plan.')
    }
    if ($securityItems.Count -eq 0) { return }
    if (-not [bool]$script:ProvisioningGuardOpen) {
        if (@($securityItems | Where-Object { $_.kind -ceq 'personProvisioning' }).Count -gt 0) {
            throw (New-BridgeError 'E_USER_PROVISIONING_APPLY_GUARD_CLOSED' 'Vault-user provisioning apply is disabled pending a separately approved live spike.')
        }
        throw (New-BridgeError 'E_USER_GROUP_APPLY_GUARD_CLOSED' 'User-group apply is disabled pending a separately approved live spike.')
    }
    $scopeError = Test-ProvisioningFirstPassPlanShape $Plan $ProvisioningProfile
    if ($null -ne $scopeError) {
        throw (New-BridgeError $scopeError.code $scopeError.message)
    }
}

function Test-PermissionPlanScope($Plan, $Blueprint) {
    if ($Plan -isnot [System.Collections.IDictionary] -or $Blueprint -isnot [System.Collections.IDictionary] -or
        $Plan.items -isnot [array] -or $Blueprint.workflows -isnot [array] -or $Blueprint.workflows.Count -ne 1 -or
        $Blueprint.usersAndGroups -isnot [array] -or $Blueprint.usersAndGroups.Count -ne 2 -or
        $Blueprint.Contains('peopleToProvision')) { return $false }
    foreach ($field in @('valueLists', 'objectTypes', 'propertyDefs', 'classes')) {
        if ($Blueprint[$field] -isnot [array] -or $Blueprint[$field].Count -ne 0) { return $false }
    }
    $wf = $Blueprint.workflows[0]
    if ($wf -isnot [System.Collections.IDictionary] -or -not ([string]$wf.name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
        $wf.mode -cne 'create' -or $wf.states -isnot [array] -or $wf.states.Count -ne 2 -or
        $wf.transitions -isnot [array] -or $wf.transitions.Count -ne 1 -or $wf.Contains('entryTransition')) { return $false }
    foreach ($field in $wf.Keys) {
        if ($field -cnotin @('name', 'mode', 'source', 'evidence', 'states', 'transitions')) { return $false }
    }
    $groups = @{}
    foreach ($group in $Blueprint.usersAndGroups) {
        if ($group -isnot [System.Collections.IDictionary] -or $group.Count -ne 3 -or
            $group.mode -cne 'reuse' -or $group.members -isnot [array] -or $group.members.Count -ne 0 -or
            $group.group -isnot [string] -or -not $group.group.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal)) { return $false }
        $key = Get-BridgeNameKey $group.group
        if ($groups.ContainsKey($key)) { return $false }
        $groups[$key] = $group.group
    }
    $expected = [System.Collections.Generic.List[object]]::new()
    $expected.Add(@{ kind = 'workflow'; key = [string]$wf.name; name = [string]$wf.name; action = 'create' })
    foreach ($groupName in $groups.Values) {
        $expected.Add(@{ kind = 'userGroup'; key = [string]$groupName; name = [string]$groupName; action = 'skip' })
    }
    $stateIds = @{}
    $stateNames = @{}
    foreach ($state in $wf.states) {
        if ($state -isnot [System.Collections.IDictionary] -or
            -not ([string]$state.name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
            $state.id -isnot [string] -or [string]::IsNullOrWhiteSpace($state.id) -or
            $stateIds.ContainsKey([string]$state.id) -or
            $stateNames.ContainsKey((Get-BridgeNameKey ([string]$state.name))) -or $state.Contains('actions')) { return $false }
        foreach ($field in $state.Keys) {
            if ($field -cnotin @('id', 'name', 'x', 'y', 'source', 'evidence', 'mode', 'permissions')) { return $false }
        }
        if ($state.Contains('mode') -and $state.mode -cne 'create') { return $false }
        $stateIds[[string]$state.id] = $true
        $stateNames[(Get-BridgeNameKey ([string]$state.name))] = $true
    }
    $permissionCount = 0
    foreach ($kind in @('state', 'transition')) {
        $children = if ($kind -ceq 'state') { $wf.states } else { $wf.transitions }
        foreach ($child in $children) {
            if ($child -isnot [System.Collections.IDictionary] -or
                -not ([string]$child.name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal)) { return $false }
            if ($kind -ceq 'transition' -and
                (($child.Contains('automatic') -and $child.automatic -cne $false) -or
                 $child.Contains('condition') -or -not $stateIds.ContainsKey([string]$child.from) -or
                 -not $stateIds.ContainsKey([string]$child.to))) { return $false }
            if ($kind -ceq 'transition') {
                foreach ($field in $child.Keys) {
                    if ($field -cnotin @('name', 'from', 'to', 'automatic', 'source', 'evidence', 'mode', 'permissions')) { return $false }
                }
                if ($child.Contains('mode') -and $child.mode -cne 'create') { return $false }
            }
            $key = "$($wf.name)/$($child.name)"
            $expected.Add(@{ kind = $kind; key = $key; name = [string]$child.name; action = 'create' })
            $items = @($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.kind -ceq $kind -and $_.key -ceq $key })
            if ($items.Count -ne 1) { return $false }
            if (-not $child.Contains('permissions')) {
                if ($items[0].Contains('permissions')) { return $false }
                continue
            }
            if ($child.permissions -isnot [array] -or $child.permissions.Count -eq 0) { return $false }
            if ($items.Count -ne 1 -or $items[0].permissions -isnot [array] -or
                $items[0].permissions.Count -ne $child.permissions.Count) { return $false }
            $seen = @{}
            foreach ($permission in $child.permissions) {
                if ($permission -isnot [System.Collections.IDictionary] -or $permission.Count -ne 5 -or
                    $permission.group -isnot [string]) { return $false }
                $groupKey = Get-BridgeNameKey $permission.group
                if (-not $groups.ContainsKey($groupKey) -or $seen.ContainsKey($groupKey)) { return $false }
                $seen[$groupKey] = $true
                $matching = @($items[0].permissions | Where-Object {
                    $_ -is [System.Collections.IDictionary] -and (Test-BridgeNameEqual ([string]$_.group) $permission.group)
                })
                $plannedGroup = @($Plan.items | Where-Object {
                    $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'userGroup' -and
                    $_.action -ceq 'skip' -and (Test-BridgeNameEqual ([string]$_.name) $permission.group)
                })
                if ($matching.Count -ne 1 -or $matching[0].Count -ne 6 -or $plannedGroup.Count -ne 1 -or
                    -not $plannedGroup[0].Contains('vaultId') -or -not $matching[0].Contains('vaultId') -or
                    [int]$plannedGroup[0].vaultId -le 0 -or [int]$matching[0].vaultId -ne [int]$plannedGroup[0].vaultId) { return $false }
                foreach ($field in @('read', 'edit', 'delete', 'changePermissions')) {
                    if ($permission[$field] -cnotin @('Allow', 'Deny', 'NotSet') -or $matching[0][$field] -cne $permission[$field]) { return $false }
                }
                $permissionCount++
            }
        }
    }
    if ($permissionCount -eq 0 -or $Plan.items.Count -ne $expected.Count) { return $false }
    foreach ($want in $expected) {
        $matches = @($Plan.items | Where-Object {
            $_ -is [System.Collections.IDictionary] -and $_.kind -ceq $want.kind -and
            $_.key -ceq $want.key -and $_.name -ceq $want.name -and $_.action -ceq $want.action
        })
        if ($matches.Count -ne 1) { return $false }
    }
    $securityItems = @(Get-ProvisioningPlanItems $Plan)
    if ($securityItems.Count -ne 2) { return $false }
    foreach ($item in $securityItems) {
        if ($item -isnot [System.Collections.IDictionary] -or $item.kind -cne 'userGroup' -or
            $item.action -cne 'skip' -or -not $groups.ContainsKey((Get-BridgeNameKey ([string]$item.name)))) { return $false }
    }
    foreach ($groupName in $groups.Values) {
        $matches = @($securityItems | Where-Object { (Test-BridgeNameEqual ([string]$_.name) ([string]$groupName)) })
        $planMatches = @($Plan.items | Where-Object { $_.kind -ceq 'userGroup' -and $_.name -ceq $groupName })
        if ($matches.Count -ne 1 -or $planMatches.Count -ne 1 -or
            -not $matches[0].Contains('vaultId') -or -not $planMatches[0].Contains('vaultId') -or
            [int]$matches[0].vaultId -ne [int]$planMatches[0].vaultId) { return $false }
    }
    return $true
}

function Assert-PermissionApplyGuard($Plan, $Blueprint) {
    if (-not $OpenPermissionGuard -or -not (Test-PermissionPlanScope $Plan $Blueprint)) {
        throw (New-BridgeError 'E_PERMISSION_GUARD_CLOSED' 'Permission apply requires the explicitly opened, exact spike scope.')
    }
}

# Step 17e-prep2 (PRD D52): the only groups-only security plan. It creates exactly these two empty spike
# groups and nothing else. The names are fixed here, not taken from the blueprint.
function Get-GroupsOnlySpikeNames {
    return @('ZZ_SPIKE_Permission_Readers', 'ZZ_SPIKE_Permission_Editors')
}

function Test-GroupsOnlyPlanScope($Plan, $Blueprint) {
    if ($Plan -isnot [System.Collections.IDictionary] -or $Blueprint -isnot [System.Collections.IDictionary] -or
        $Plan.items -isnot [array] -or $Blueprint.usersAndGroups -isnot [array] -or
        $Blueprint.Contains('peopleToProvision')) { return $false }
    foreach ($field in @('valueLists', 'objectTypes', 'propertyDefs', 'workflows', 'classes')) {
        if ($Blueprint[$field] -isnot [array] -or $Blueprint[$field].Count -ne 0) { return $false }
    }
    $names = @(Get-GroupsOnlySpikeNames)
    if ($Blueprint.usersAndGroups.Count -ne $names.Count) { return $false }
    $seen = @{}
    foreach ($group in $Blueprint.usersAndGroups) {
        if ($group -isnot [System.Collections.IDictionary] -or $group.Count -ne 2 -or
            -not $group.Contains('group') -or -not $group.Contains('members') -or
            $group['group'] -isnot [string] -or $group['members'] -isnot [array] -or $group['members'].Count -ne 0 -or
            $names -cnotcontains $group['group'] -or $seen.ContainsKey($group['group'])) { return $false }
        $seen[$group['group']] = $true
    }
    $securityItems = @(Get-ProvisioningPlanItems $Plan)
    foreach ($list in @(, @($Plan.items)) + @(, $securityItems)) {
        if ($list.Count -ne $names.Count) { return $false }
        foreach ($name in $names) {
            $matches = @($list | Where-Object {
                $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'userGroup' -and
                $_.key -ceq $name -and $_.name -ceq $name -and $_.action -ceq 'create' -and -not $_.Contains('vaultId')
            })
            if ($matches.Count -ne 1) { return $false }
        }
    }
    return $true
}

function Assert-GroupsOnlyApplyGuard($Plan, $Blueprint) {
    if (-not $OpenGroupGuard -or -not (Test-GroupsOnlyPlanScope $Plan $Blueprint)) {
        throw (New-BridgeError 'E_GROUP_GUARD_CLOSED' 'Groups-only apply requires -OpenGroupGuard and the exact Step 17e-prep2 spike scope.')
    }
}

# Step 17f (PRD D52): the only plan that may write a state "Set permissions" action. One ZZ_SPIKE_ workflow
# created whole (two states, one manual transition), exactly one setPermissions action on one state, fixed
# groups only: the two groups-only spike groups, reuse-only and resolved (skip with vault IDs).
function Test-SetPermissionsPlanScope($Plan, $Blueprint) {
    $permissionValues = @('Allow', 'Deny', 'NotSet')
    if ($Plan -isnot [System.Collections.IDictionary] -or $Blueprint -isnot [System.Collections.IDictionary] -or
        $Plan.items -isnot [array] -or $Blueprint.workflows -isnot [array] -or $Blueprint.workflows.Count -ne 1 -or
        $Blueprint.usersAndGroups -isnot [array] -or $Blueprint.Contains('peopleToProvision')) { return $false }
    foreach ($field in @('valueLists', 'objectTypes', 'propertyDefs', 'classes')) {
        if ($Blueprint[$field] -isnot [array] -or $Blueprint[$field].Count -ne 0) { return $false }
    }
    $names = @(Get-GroupsOnlySpikeNames)
    if ($Blueprint.usersAndGroups.Count -ne $names.Count) { return $false }
    $groups = @{}
    foreach ($group in $Blueprint.usersAndGroups) {
        if ($group -isnot [System.Collections.IDictionary] -or $group.Count -ne 3 -or $group['mode'] -cne 'reuse' -or
            $group['members'] -isnot [array] -or $group['members'].Count -ne 0 -or $group['group'] -isnot [string] -or
            $names -cnotcontains $group['group'] -or $groups.ContainsKey($group['group'])) { return $false }
        $groups[$group['group']] = $true
    }
    $wf = $Blueprint.workflows[0]
    if ($wf -isnot [System.Collections.IDictionary] -or -not ([string]$wf.name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
        $wf.mode -cne 'create' -or $wf.states -isnot [array] -or $wf.states.Count -ne 2 -or
        $wf.transitions -isnot [array] -or $wf.transitions.Count -ne 1) { return $false }
    foreach ($field in $wf.Keys) { if ($field -cnotin @('name', 'mode', 'source', 'evidence', 'states', 'transitions')) { return $false } }
    $stateIds = @{}
    $actionStates = [System.Collections.Generic.List[object]]::new()
    foreach ($state in $wf.states) {
        if ($state -isnot [System.Collections.IDictionary] -or -not ([string]$state.name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
            $state.id -isnot [string] -or [string]::IsNullOrWhiteSpace($state.id) -or $stateIds.ContainsKey($state.id)) { return $false }
        foreach ($field in $state.Keys) { if ($field -cnotin @('id', 'name', 'x', 'y', 'source', 'evidence', 'mode', 'actions')) { return $false } }
        if ($state.Contains('mode') -and $state.mode -cne 'create') { return $false }
        $stateIds[$state.id] = $true
        if ($state.Contains('actions')) { $actionStates.Add($state) }
    }
    if ($actionStates.Count -ne 1) { return $false }
    $actionState = $actionStates[0]
    if ($actionState.actions -isnot [array] -or $actionState.actions.Count -ne 1) { return $false }
    $action = $actionState.actions[0]
    if ($action -isnot [System.Collections.IDictionary] -or $action['type'] -cne 'setPermissions' -or
        $action['permissions'] -isnot [array] -or $action['permissions'].Count -eq 0) { return $false }
    foreach ($field in $action.Keys) { if ($field -cnotin @('type', 'permissions', 'discardAutomaticPermissions')) { return $false } }
    if ($action.Contains('discardAutomaticPermissions') -and $action['discardAutomaticPermissions'] -isnot [bool]) { return $false }
    $transition = $wf.transitions[0]
    if ($transition -isnot [System.Collections.IDictionary] -or -not ([string]$transition.name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
        ($transition.Contains('automatic') -and $transition.automatic -cne $false) -or
        -not $stateIds.ContainsKey([string]$transition.from) -or -not $stateIds.ContainsKey([string]$transition.to)) { return $false }
    foreach ($field in $transition.Keys) { if ($field -cnotin @('name', 'from', 'to', 'automatic', 'source', 'evidence', 'mode')) { return $false } }
    if ($transition.Contains('mode') -and $transition.mode -cne 'create') { return $false }

    # Plan items: exactly the workflow, two states and the transition as creates, and the two groups as skips.
    $groupIds = @{}
    foreach ($name in $names) {
        $planned = @($Plan.items | Where-Object {
            $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'userGroup' -and $_.key -ceq $name -and $_.name -ceq $name -and $_.action -ceq 'skip'
        })
        if ($planned.Count -ne 1 -or -not $planned[0].Contains('vaultId') -or [int]$planned[0].vaultId -le 0) { return $false }
        $groupIds[$name] = [int]$planned[0].vaultId
    }
    $expected = @(
        @{ kind = 'workflow'; key = [string]$wf.name; name = [string]$wf.name }
        foreach ($state in $wf.states) { @{ kind = 'state'; key = "$($wf.name)/$($state.name)"; name = [string]$state.name } }
        @{ kind = 'transition'; key = "$($wf.name)/$($transition.name)"; name = [string]$transition.name }
    )
    if ($Plan.items.Count -ne ($expected.Count + $names.Count)) { return $false }
    foreach ($want in $expected) {
        $matches = @($Plan.items | Where-Object {
            $_ -is [System.Collections.IDictionary] -and $_.kind -ceq $want.kind -and $_.key -ceq $want.key -and
            $_.name -ceq $want.name -and $_.action -ceq 'create'
        })
        if ($matches.Count -ne 1 -or $matches[0].Contains('permissions') -or $matches[0].Contains('notificationActions')) { return $false }
        $isActionState = $want.kind -ceq 'state' -and $want.name -ceq [string]$actionState.name
        if (-not $isActionState) {
            if ($matches[0].Contains('setPermissions')) { return $false }
            continue
        }
        $plannedAction = $matches[0].setPermissions
        if ($plannedAction -isnot [System.Collections.IDictionary] -or $plannedAction.permissions -isnot [array] -or
            $plannedAction.permissions.Count -ne $action['permissions'].Count -or
            $plannedAction.discardAutomaticPermissions -isnot [bool] -or
            $plannedAction.discardAutomaticPermissions -ne ($action.Contains('discardAutomaticPermissions') -and $action['discardAutomaticPermissions'])) { return $false }
        $seen = @{}
        foreach ($permission in $action['permissions']) {
            if ($permission -isnot [System.Collections.IDictionary] -or $permission.Count -ne 5 -or $permission['group'] -isnot [string] -or
                -not $groups.ContainsKey($permission['group']) -or $seen.ContainsKey($permission['group'])) { return $false }
            $seen[$permission['group']] = $true
            $plannedEntry = @($plannedAction.permissions | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.group -ceq $permission['group'] })
            if ($plannedEntry.Count -ne 1 -or $plannedEntry[0].Count -ne 6 -or [int]$plannedEntry[0].vaultId -ne $groupIds[$permission['group']]) { return $false }
            foreach ($field in @('read', 'edit', 'delete', 'changePermissions')) {
                if ($permission[$field] -cnotin $permissionValues -or $plannedEntry[0][$field] -cne $permission[$field]) { return $false }
            }
        }
    }
    $securityItems = @(Get-ProvisioningPlanItems $Plan)
    if ($securityItems.Count -ne $names.Count) { return $false }
    foreach ($item in $securityItems) {
        if ($item -isnot [System.Collections.IDictionary] -or $item.kind -cne 'userGroup' -or $item.action -cne 'skip' -or
            -not $groupIds.ContainsKey([string]$item.name) -or [int]$item.vaultId -ne $groupIds[[string]$item.name]) { return $false }
    }
    return $true
}

function Assert-SetPermissionsApplyGuard($Plan, $Blueprint) {
    if (-not $OpenSetPermissionsGuard -or -not (Test-SetPermissionsPlanScope $Plan $Blueprint)) {
        throw (New-BridgeError 'E_SET_PERMISSIONS_GUARD_CLOSED' 'Set-permissions apply requires -OpenSetPermissionsGuard and the exact Step 17f spike scope.')
    }
}

# Step 17g (PRD D52, 2026-11-22): the only plan that may write transition criteria. One ZZ_SPIKE_ Integer or
# Floating property created by the plan; one ZZ_SPIKE_ workflow created whole with four states, two automatic
# transitions (one property-value criterion each, on that property, no permissions) and two manual transitions
# (fixed-group permissions, Step 17d); the two groups-only spike groups, reuse-only and resolved. Nothing else.
function Test-TransitionCriteriaPlanScope($Plan, $Blueprint) {
    $conditionTypes = @{ '=' = 1; '!=' = 2; '>' = 3; '<' = 4; '>=' = 5; '<=' = 6 }
    if ($Plan -isnot [System.Collections.IDictionary] -or $Blueprint -isnot [System.Collections.IDictionary] -or
        $Plan.items -isnot [array] -or $Blueprint.workflows -isnot [array] -or $Blueprint.workflows.Count -ne 1 -or
        $Blueprint.propertyDefs -isnot [array] -or $Blueprint.propertyDefs.Count -ne 1 -or
        $Blueprint.usersAndGroups -isnot [array] -or $Blueprint.Contains('peopleToProvision')) { return $false }
    foreach ($field in @('valueLists', 'objectTypes', 'classes')) {
        if ($Blueprint[$field] -isnot [array] -or $Blueprint[$field].Count -ne 0) { return $false }
    }
    $property = $Blueprint.propertyDefs[0]
    if ($property -isnot [System.Collections.IDictionary] -or $property.name -isnot [string] -or
        -not $property.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
        [string]$property.dataType -cnotin @('Integer', 'Floating') -or $property.mode -cne 'create') { return $false }
    foreach ($field in $property.Keys) { if ($field -cnotin @('name', 'alias', 'dataType', 'mode', 'source', 'evidence')) { return $false } }
    $names = @(Get-GroupsOnlySpikeNames)
    if ($Blueprint.usersAndGroups.Count -ne $names.Count) { return $false }
    $groups = @{}
    foreach ($group in $Blueprint.usersAndGroups) {
        if ($group -isnot [System.Collections.IDictionary] -or $group.Count -ne 3 -or $group['mode'] -cne 'reuse' -or
            $group['members'] -isnot [array] -or $group['members'].Count -ne 0 -or $group['group'] -isnot [string] -or
            $names -cnotcontains $group['group'] -or $groups.ContainsKey($group['group'])) { return $false }
        $groups[$group['group']] = $true
    }
    $wf = $Blueprint.workflows[0]
    if ($wf -isnot [System.Collections.IDictionary] -or $wf.name -isnot [string] -or
        -not $wf.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $wf.mode -cne 'create' -or
        $wf.states -isnot [array] -or $wf.states.Count -ne 4 -or $wf.transitions -isnot [array] -or $wf.transitions.Count -ne 4) { return $false }
    foreach ($field in $wf.Keys) { if ($field -cnotin @('name', 'mode', 'source', 'evidence', 'states', 'transitions')) { return $false } }
    $stateIds = @{}
    foreach ($state in $wf.states) {
        if ($state -isnot [System.Collections.IDictionary] -or $state.name -isnot [string] -or
            -not $state.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
            $state.id -isnot [string] -or [string]::IsNullOrWhiteSpace($state.id) -or $stateIds.ContainsKey($state.id)) { return $false }
        foreach ($field in $state.Keys) { if ($field -cnotin @('id', 'name', 'x', 'y', 'source', 'evidence', 'mode')) { return $false } }
        if ($state.Contains('mode') -and $state.mode -cne 'create') { return $false }
        $stateIds[$state.id] = $true
    }
    $expected = [System.Collections.Generic.List[object]]::new()
    $expected.Add(@{ kind = 'propertyDef'; key = [string]$property.name; action = 'create' })
    $expected.Add(@{ kind = 'workflow'; key = [string]$wf.name; action = 'create' })
    foreach ($state in $wf.states) { $expected.Add(@{ kind = 'state'; key = "$($wf.name)/$($state.name)"; action = 'create' }) }
    $automaticCount = 0
    foreach ($transition in $wf.transitions) {
        if ($transition -isnot [System.Collections.IDictionary] -or $transition.name -isnot [string] -or
            -not $transition.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
            -not $stateIds.ContainsKey([string]$transition.from) -or -not $stateIds.ContainsKey([string]$transition.to)) { return $false }
        foreach ($field in $transition.Keys) {
            if ($field -cnotin @('name', 'from', 'to', 'automatic', 'condition', 'permissions', 'source', 'evidence', 'mode')) { return $false }
        }
        if ($transition.Contains('mode') -and $transition.mode -cne 'create') { return $false }
        $key = "$($wf.name)/$($transition.name)"
        $items = @($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'transition' -and $_.key -ceq $key })
        if ($items.Count -ne 1) { return $false }
        $isAutomatic = $transition.Contains('automatic') -and $transition.automatic -eq $true
        if ($isAutomatic) {
            $automaticCount++
            $condition = $transition.condition
            if ($transition.Contains('permissions') -or $items[0].Contains('permissions') -or
                $condition -isnot [System.Collections.IDictionary] -or $condition.Count -ne 3 -or
                -not (Test-BridgeNameEqual ([string]$condition.property) ([string]$property.name)) -or
                -not $conditionTypes.ContainsKey([string]$condition.operator) -or
                -not ($condition.value -is [int] -or $condition.value -is [long] -or $condition.value -is [double])) { return $false }
            $planned = $items[0].condition
            if ($planned -isnot [System.Collections.IDictionary] -or
                -not (Test-BridgeNameEqual ([string]$planned.property) ([string]$property.name)) -or
                [string]$planned.operator -cne [string]$condition.operator -or
                [int]$planned.conditionType -ne [int]$conditionTypes[[string]$condition.operator] -or
                [string]$planned.dataType -cne [string]$property.dataType -or
                [double]$planned.value -ne [double]$condition.value) { return $false }
        } else {
            if ($transition.Contains('condition') -or $items[0].Contains('condition') -or
                $transition.permissions -isnot [array] -or $transition.permissions.Count -eq 0 -or
                $items[0].permissions -isnot [array] -or $items[0].permissions.Count -ne $transition.permissions.Count) { return $false }
            foreach ($permission in $transition.permissions) {
                if ($permission -isnot [System.Collections.IDictionary] -or $names -cnotcontains [string]$permission.group) { return $false }
            }
        }
        $expected.Add(@{ kind = 'transition'; key = $key; action = 'create' })
    }
    if ($automaticCount -ne 2) { return $false }
    foreach ($groupName in $names) { $expected.Add(@{ kind = 'userGroup'; key = $groupName; action = 'skip' }) }
    if ($Plan.items.Count -ne $expected.Count) { return $false }
    foreach ($want in $expected) {
        $matches = @($Plan.items | Where-Object {
            $_ -is [System.Collections.IDictionary] -and $_.kind -ceq $want.kind -and $_.key -ceq $want.key -and $_.action -ceq $want.action
        })
        if ($matches.Count -ne 1) { return $false }
        if ($want.kind -ceq 'userGroup' -and (-not $matches[0].Contains('vaultId') -or [int]$matches[0].vaultId -le 0)) { return $false }
    }
    return $true
}

function Assert-TransitionCriteriaApplyGuard($Plan, $Blueprint) {
    if (-not $OpenTransitionCriteriaGuard -or -not (Test-TransitionCriteriaPlanScope $Plan $Blueprint)) {
        throw (New-BridgeError 'E_TRANSITION_CRITERIA_GUARD_CLOSED' 'Transition-criteria apply requires -OpenTransitionCriteriaGuard and the exact Step 17g spike scope.')
    }
    $script:criteriaScopeOpen = $true
}

# Builds the criteria collection for one transition: one property-value condition. Unary comma on return:
# SearchConditions is enumerable and would otherwise be unrolled by the pipeline.
function New-TransitionCriteria($Condition, [int]$PropertyId) {
    $searchCondition = New-Object -ComObject MFilesAPI.SearchCondition
    $searchCondition.Expression.DataPropertyValuePropertyDef = $PropertyId
    $searchCondition.ConditionType = [int]$Condition.conditionType
    $dataTypeId = [int]$DataTypes[[string]$Condition.dataType]
    $value = if ([string]$Condition.dataType -ceq 'Integer') { [int]$Condition.value } else { [double]$Condition.value }
    $searchCondition.TypedValue.SetValue($dataTypeId, $value)
    $criteria = New-Object -ComObject MFilesAPI.SearchConditions
    $criteria.Add(-1, $searchCondition)
    return , $criteria
}

# Step 17l (PRD D52, 2026-11-22): the only plan that may write automatic values or a class name property. Built-in
# Document type reused; at most one ZZ_SPIKE_ value list with ZZ_SPIKE_ items; ZZ_SPIKE_ properties, all created, at
# least one with an automatic value; exactly one ZZ_SPIKE_ class on Document, created, no workflow, with a name
# property that has a placeholders value. No workflow, group or person. Implicit plan items are allowed.
function Test-AutoValuePlanScope($Plan, $Blueprint) {
    if ($Plan -isnot [System.Collections.IDictionary] -or $Blueprint -isnot [System.Collections.IDictionary] -or
        $Plan.items -isnot [array] -or $Blueprint.propertyDefs -isnot [array] -or $Blueprint.propertyDefs.Count -eq 0 -or
        $Blueprint.propertyDefs.Count -gt 6 -or $Blueprint.classes -isnot [array] -or $Blueprint.classes.Count -ne 1 -or
        $Blueprint.objectTypes -isnot [array] -or $Blueprint.objectTypes.Count -ne 1 -or $Blueprint.valueLists -isnot [array] -or
        $Blueprint.valueLists.Count -gt 1 -or $Blueprint.Contains('peopleToProvision')) { return $false }
    if ($Blueprint.workflows -isnot [array] -or $Blueprint.workflows.Count -ne 0) { return $false }
    foreach ($field in @('usersAndGroups', 'views')) {
        if ($Blueprint.Contains($field) -and ($Blueprint[$field] -isnot [array] -or $Blueprint[$field].Count -ne 0)) { return $false }
    }
    $type = $Blueprint.objectTypes[0]
    if ($type -isnot [System.Collections.IDictionary] -or [string]$type.name -cne 'Document' -or $type.mode -cne 'reuse') { return $false }
    $expected = [System.Collections.Generic.List[string]]::new()
    $listName = ''
    if ($Blueprint.valueLists.Count -eq 1) {
        $list = $Blueprint.valueLists[0]
        if ($list -isnot [System.Collections.IDictionary] -or $list.name -isnot [string] -or
            -not $list.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $list.mode -cne 'create' -or $list.values -isnot [array]) { return $false }
        $listName = [string]$list.name
        $expected.Add("valueList|$listName")
        foreach ($value in $list.values) {
            if ($value -isnot [System.Collections.IDictionary] -or $value.name -isnot [string] -or
                -not $value.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal)) { return $false }
            $expected.Add("value|$listName/$($value.name)")
        }
    }
    $properties = @{}
    $automaticCount = 0
    foreach ($property in $Blueprint.propertyDefs) {
        if ($property -isnot [System.Collections.IDictionary] -or $property.name -isnot [string] -or
            -not $property.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $property.mode -cne 'create') { return $false }
        foreach ($field in $property.Keys) { if ($field -cnotin @('name', 'alias', 'dataType', 'mode', 'source', 'evidence', 'lookupTarget', 'automaticValue')) { return $false } }
        if ($property.Contains('lookupTarget') -and ([string]$property.lookupTarget.kind -cne 'valueList' -or [string]$property.lookupTarget.name -cne $listName)) { return $false }
        $items = @($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'propertyDef' -and $_.key -ceq $property.name })
        if ($items.Count -ne 1) { return $false }
        if ($property.Contains('automaticValue')) {
            $automaticCount++
            $declared = $property.automaticValue
            $planned = $items[0].automaticValue
            if ($planned -isnot [System.Collections.IDictionary] -or [string]$planned.type -cne [string]$declared.type) { return $false }
            if ([string]$declared.type -ceq 'autoNumber') {
                if ([int]$planned.increment -ne [int]$declared.increment) { return $false }
            } elseif ([string]$planned.expression -cne [string]$declared.expression) { return $false }
        } elseif ($items[0].Contains('automaticValue')) { return $false }
        $properties[$property.name] = $property
        $expected.Add("propertyDef|$($property.name)")
    }
    if ($automaticCount -eq 0) { return $false }
    $class = $Blueprint.classes[0]
    if ($class -isnot [System.Collections.IDictionary] -or $class.name -isnot [string] -or
        -not $class.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $class.mode -cne 'create' -or
        [string]$class.objectType -cne 'Document' -or $null -ne $class.workflow -or -not $class.Contains('nameProperty')) { return $false }
    $nameProperty = $properties[[string]$class.nameProperty]
    if ($null -eq $nameProperty -or -not $nameProperty.Contains('automaticValue') -or [string]$nameProperty.automaticValue.type -cne 'placeholders') { return $false }
    $classItems = @($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'class' -and $_.key -ceq $class.name })
    if ($classItems.Count -ne 1 -or [string]$classItems[0].nameProperty -cne [string]$class.nameProperty) { return $false }
    $expected.Add("class|$($class.name)")
    # The planner lists the implicit Document property and class of the reused Document type as 'reuse' (bridge-plan.ps1, reason below), not as 'implicit'.
    $others = @($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.action -cne 'implicit' -and -not ($_.action -ceq 'reuse' -and $_.kind -cin @('propertyDef', 'class') -and [string]$_.key -ceq 'Document' -and [string]$_.reason -ceq 'implicit item of the reused object type') })
    $creates = @($others | Where-Object { $_.action -ceq 'create' })
    $nonCreates = @($others | Where-Object { $_.action -cne 'create' })
    if ($nonCreates.Count -ne 1 -or $nonCreates[0].kind -cne 'objectType' -or [string]$nonCreates[0].key -cne 'Document' -or $nonCreates[0].action -cne 'reuse') { return $false }
    if ($creates.Count -ne $expected.Count) { return $false }
    foreach ($want in $expected) {
        $parts = $want.Split('|', 2)
        if (@($creates | Where-Object { $_.kind -ceq $parts[0] -and $_.key -ceq $parts[1] }).Count -ne 1) { return $false }
    }
    return $true
}

# Without -OpenAutoValueGuard and the exact Step 17l scope, any automatic value or class name property is refused.
function Assert-AutoValueApplyGuard($Blueprint, $Plan = $null) {
    if ($Blueprint -isnot [System.Collections.IDictionary]) { return }
    $usesAutomatic = @(@($Blueprint.propertyDefs) | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.Contains('automaticValue') }).Count -gt 0 -or
        @(@($Blueprint.classes) | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.Contains('nameProperty') }).Count -gt 0
    if (-not $usesAutomatic) { return }
    if (-not $OpenAutoValueGuard -or -not (Test-AutoValuePlanScope $Plan $Blueprint)) {
        throw (New-BridgeError 'E_AUTO_VALUE_GUARD_CLOSED' 'Automatic-value apply requires -OpenAutoValueGuard and the exact Step 17l spike scope.')
    }
    $script:autoValueScopeOpen = $true
}

# The class name property: a declared property of this run (Step 17l, guarded) or the built-in name property.
function Get-ClassNamePropertyId($Vault, $Entry, $Ids) {
    if ($Entry -is [System.Collections.IDictionary] -and $Entry.Contains('nameProperty')) {
        if (-not $OpenAutoValueGuard -or -not $script:autoValueScopeOpen) {
            throw (New-BridgeError 'E_AUTO_VALUE_GUARD_CLOSED' 'Automatic-value apply requires -OpenAutoValueGuard and the exact Step 17l spike scope.')
        }
        $key = "propertyDef:$((Normalize-BridgeName ([string]$Entry.nameProperty)))"
        if (-not $Ids.ContainsKey($key)) { throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Name property '$($Entry.nameProperty)' has no ID.") }
        return [int]$Ids[$key]
    }
    return Get-NamePropertyId $Vault
}

# Replaces each {property name} with the server placeholder for that property ID.
function ConvertTo-PlaceholderExpression([string]$Expression, $Ids) {
    $text = $Expression
    foreach ($match in [regex]::Matches($Expression, '\{([^{}]+)\}')) {
        $key = "propertyDef:$((Normalize-BridgeName $match.Groups[1].Value))"
        if (-not $Ids.ContainsKey($key)) { throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Placeholder property '$($match.Groups[1].Value)' has no ID.") }
        $text = $text.Replace($match.Value, "%PROPERTY_$([int]$Ids[$key])%")
    }
    return $text
}

# Step 17k (PRD D52, 2026-11-22): views. The vault's views visible to the admin session (normal category, all).
function Get-VaultViewList($Vault) {
    return @($Vault.ViewOperations.GetViews(0, $true, 0) | ForEach-Object { [pscustomobject]@{ id = [int]$_.ID; name = [string]$_.Name } })
}

# The only plan that may write views: one ZZ_SPIKE_ value list with ZZ_SPIKE_ items and one ZZ_SPIKE_ lookup property
# to it, all created; one ZZ_SPIKE_ workflow created whole with four plain states and one manual transition; exactly
# two common ZZ_SPIKE_ views with state conditions on that workflow and at most a grouping level on that property.
# Implicit plan items are allowed (never written); any other item is refused.
function Test-ViewPlanScope($Plan, $Blueprint) {
    if ($Plan -isnot [System.Collections.IDictionary] -or $Blueprint -isnot [System.Collections.IDictionary] -or
        $Plan.items -isnot [array] -or $Blueprint.views -isnot [array] -or $Blueprint.views.Count -ne 2 -or
        $Blueprint.valueLists -isnot [array] -or $Blueprint.valueLists.Count -ne 1 -or
        $Blueprint.propertyDefs -isnot [array] -or $Blueprint.propertyDefs.Count -ne 1 -or
        $Blueprint.workflows -isnot [array] -or $Blueprint.workflows.Count -ne 1 -or $Blueprint.Contains('peopleToProvision')) { return $false }
    foreach ($field in @('objectTypes', 'classes')) {
        if ($Blueprint[$field] -isnot [array] -or $Blueprint[$field].Count -ne 0) { return $false }
    }
    if ($Blueprint.Contains('usersAndGroups') -and ($Blueprint.usersAndGroups -isnot [array] -or $Blueprint.usersAndGroups.Count -ne 0)) { return $false }
    $list = $Blueprint.valueLists[0]
    if ($list -isnot [System.Collections.IDictionary] -or $list.name -isnot [string] -or
        -not $list.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $list.mode -cne 'create' -or
        $list.values -isnot [array] -or $list.values.Count -eq 0) { return $false }
    foreach ($value in $list.values) {
        if ($value -isnot [System.Collections.IDictionary] -or $value.name -isnot [string] -or
            -not $value.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal)) { return $false }
    }
    $property = $Blueprint.propertyDefs[0]
    if ($property -isnot [System.Collections.IDictionary] -or $property.name -isnot [string] -or
        -not $property.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $property.mode -cne 'create' -or
        [string]$property.dataType -cne 'Lookup' -or $property.lookupTarget -isnot [System.Collections.IDictionary] -or
        [string]$property.lookupTarget.kind -cne 'valueList' -or [string]$property.lookupTarget.name -cne [string]$list.name) { return $false }
    $wf = $Blueprint.workflows[0]
    if ($wf -isnot [System.Collections.IDictionary] -or $wf.name -isnot [string] -or
        -not $wf.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $wf.mode -cne 'create' -or
        $wf.states -isnot [array] -or $wf.states.Count -ne 4 -or $wf.transitions -isnot [array] -or $wf.transitions.Count -ne 1) { return $false }
    foreach ($field in $wf.Keys) { if ($field -cnotin @('name', 'mode', 'source', 'evidence', 'states', 'transitions')) { return $false } }
    $stateNames = @{}
    foreach ($state in $wf.states) {
        if ($state -isnot [System.Collections.IDictionary] -or $state.name -isnot [string] -or
            -not $state.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal)) { return $false }
        foreach ($field in $state.Keys) { if ($field -cnotin @('id', 'name', 'x', 'y', 'source', 'evidence', 'mode')) { return $false } }
        $stateNames[(Get-BridgeNameKey $state.name)] = [string]$state.id
    }
    $transition = $wf.transitions[0]
    if ($transition -isnot [System.Collections.IDictionary] -or
        ($transition.Contains('automatic') -and $transition.automatic -cne $false)) { return $false }
    foreach ($field in $transition.Keys) { if ($field -cnotin @('name', 'from', 'to', 'automatic', 'source', 'evidence', 'mode')) { return $false } }
    $expected = [System.Collections.Generic.List[string]]::new()
    $expected.Add("valueList|$($list.name)")
    foreach ($value in $list.values) { $expected.Add("value|$($list.name)/$($value.name)") }
    $expected.Add("propertyDef|$($property.name)")
    $expected.Add("workflow|$($wf.name)")
    foreach ($state in $wf.states) { $expected.Add("state|$($wf.name)/$($state.name)") }
    $expected.Add("transition|$($wf.name)/$($transition.name)")
    $seenViews = @{}
    foreach ($view in $Blueprint.views) {
        if ($view -isnot [System.Collections.IDictionary] -or $view.name -isnot [string] -or
            -not $view.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $view.common -ne $true -or
            $view.conditions -isnot [array] -or $view.conditions.Count -eq 0 -or $seenViews.ContainsKey($view.name)) { return $false }
        foreach ($field in $view.Keys) { if ($field -cnotin @('name', 'common', 'conditions', 'groupBy', 'source', 'evidence')) { return $false } }
        $seenViews[$view.name] = $true
        if ($view.Contains('groupBy') -and [string]$view.groupBy -cne [string]$property.name) { return $false }
        $items = @($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'view' -and $_.key -ceq $view.name })
        if ($items.Count -ne 1 -or $items[0].view -isnot [System.Collections.IDictionary]) { return $false }
        $planned = $items[0].view
        $plannedConditions = @($planned.conditions)
        if ($planned.common -ne $true -or $plannedConditions.Count -ne $view.conditions.Count -or
            [string]$planned.groupBy -cne $(if ($view.Contains('groupBy')) { [string]$view.groupBy } else { '' })) { return $false }
        for ($i = 0; $i -lt $view.conditions.Count; $i++) {
            $c = $view.conditions[$i]
            $p = $plannedConditions[$i]
            $key = Get-BridgeNameKey ([string]$c.state)
            if ($c -isnot [System.Collections.IDictionary] -or $p -isnot [System.Collections.IDictionary] -or -not $stateNames.ContainsKey($key) -or
                [string]$p.workflow -cne [string]$wf.name -or [string]$p.stateRef -cne $stateNames[$key] -or
                -not (Test-BridgeNameEqual ([string]$p.state) ([string]$c.state)) -or [string]$p.operator -cne [string]$c.operator -or
                [int]$p.conditionType -ne $(if ([string]$c.operator -ceq '!=') { 2 } else { 1 })) { return $false }
        }
        $expected.Add("view|$($view.name)")
    }
    $creates = @($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.action -cne 'implicit' })
    if ($creates.Count -ne $expected.Count) { return $false }
    foreach ($want in $expected) {
        $parts = $want.Split('|', 2)
        $matches = @($creates | Where-Object { $_.kind -ceq $parts[0] -and $_.key -ceq $parts[1] -and $_.action -ceq 'create' })
        if ($matches.Count -ne 1) { return $false }
    }
    return $true
}

# Without -OpenViewGuard and the exact Step 17k scope, any view is refused.
function Assert-ViewApplyGuard($Blueprint, $Plan = $null) {
    if ($Blueprint -isnot [System.Collections.IDictionary] -or -not $Blueprint.Contains('views') -or @($Blueprint.views | Where-Object { $null -ne $_ }).Count -eq 0) { return }
    if (-not $OpenViewGuard -or -not (Test-ViewPlanScope $Plan $Blueprint)) {
        throw (New-BridgeError 'E_VIEW_GUARD_CLOSED' 'View apply requires -OpenViewGuard and the exact Step 17k spike scope.')
    }
    $script:viewScopeOpen = $true
}

# Builds one common view: state conditions on the built-in State property (39) with Lookup values, and at most one
# grouping level on a property.
function New-ViewDefinition($Work) {
    $planned = $Work.planItem.view
    $conditions = @($planned.conditions)
    $stateIdList = @($Work.viewStateIds)
    $view = New-Object -ComObject MFilesAPI.View
    $view.Name = Normalize-BridgeName ([string]$Work.name)
    $view.Common = $true
    $view.ViewType = 0
    $searchConditions = New-Object -ComObject MFilesAPI.SearchConditions
    for ($i = 0; $i -lt $conditions.Count; $i++) {
        $condition = New-Object -ComObject MFilesAPI.SearchCondition
        $condition.Expression.DataPropertyValuePropertyDef = 39
        $condition.ConditionType = [int]$conditions[$i].conditionType
        $condition.TypedValue.SetValue(9, [int]$stateIdList[$i])
        $searchConditions.Add(-1, $condition)
    }
    $view.SearchConditions = $searchConditions
    if ([int]$Work.viewGroupById -gt 0) {
        $levels = New-Object -ComObject MFilesAPI.ExpressionExs
        $level = New-Object -ComObject MFilesAPI.ExpressionEx
        $expression = New-Object -ComObject MFilesAPI.Expression
        $expression.DataPropertyValuePropertyDef = [int]$Work.viewGroupById
        $level.Expression = $expression
        $levels.Add(-1, $level)
        $view.Levels = $levels
    }
    return $view
}

# Readback of one view from the server. Expected conditions must each be found once; extra conditions the server
# adds are reported as a warning, not a mismatch (Not verified whether it adds any).
function Test-ViewReadback($Vault, $Entry, $Work) {
    $view = $null
    try { $view = $Vault.ViewOperations.GetView([int]$Entry.vaultId) } catch { return 'view not found' }
    if ($null -eq $view) { return 'view not found' }
    if (-not (Test-BridgeNameEqual ([string]$view.Name) ([string]$Entry.name))) { return "name is '$($view.Name)'" }
    if ($null -eq $Work -or $Work.entry -isnot [System.Collections.IDictionary]) { return 'blueprint entry not found' }
    if (@($Work.entry.conditions).Count -ne @($Entry.conditions).Count) { return 'blueprint and journal view conditions differ' }
    if (-not [bool]$view.Common) { return 'view is not common' }
    $searchConditions = $null
    $searchConditions = $view.SearchConditions
    $items = @(foreach ($item in $searchConditions) { $item })
    foreach ($expected in @($Entry.conditions)) {
        $found = @($items | Where-Object {
            [int]$_.Expression.DataPropertyValuePropertyDef -eq 39 -and [int]$_.ConditionType -eq [int]$expected.conditionType -and
            [int]$_.TypedValue.GetLookupID() -eq [int]$expected.stateId
        })
        if ($found.Count -ne 1) { return "view condition on state $($expected.stateId) not found exactly once" }
    }
    if ($items.Count -gt @($Entry.conditions).Count) {
        Add-Warning 'W_VIEW_EXTRA_CONDITION' "View '$($Entry.name)' holds $($items.Count) conditions, $(@($Entry.conditions).Count) written." "view.$($Entry.key)"
    }
    $levels = $null
    $levels = $view.Levels
    $levelItems = @(foreach ($item in $levels) { $item })
    if ([int]$Entry.groupByPropertyId -gt 0) {
        if ($levelItems.Count -ne 1) { return "view holds $($levelItems.Count) grouping levels, expected 1" }
        if ([int]$levelItems[0].Expression.DataPropertyValuePropertyDef -ne [int]$Entry.groupByPropertyId) {
            return "view groups by property $([int]$levelItems[0].Expression.DataPropertyValuePropertyDef), expected $($Entry.groupByPropertyId)"
        }
    } elseif ($levelItems.Count -ne 0) { return "view holds $($levelItems.Count) grouping levels, expected 0" }
    return ''
}

# Step 17j (PRD D52, 2026-11-22): the only plan that may write a days-to date criterion. One ZZ_SPIKE_ Date property
# created by the plan; one ZZ_SPIKE_ workflow created whole with three states (no actions, permissions or
# preconditions) and exactly two transitions, both automatic with one daysTo criterion on that property. No groups.
function Test-DateCriteriaPlanScope($Plan, $Blueprint) {
    $conditionTypes = @{ '=' = 1; '!=' = 2; '>' = 3; '<' = 4; '>=' = 5; '<=' = 6 }
    if ($Plan -isnot [System.Collections.IDictionary] -or $Blueprint -isnot [System.Collections.IDictionary] -or
        $Plan.items -isnot [array] -or $Blueprint.workflows -isnot [array] -or $Blueprint.workflows.Count -ne 1 -or
        $Blueprint.propertyDefs -isnot [array] -or $Blueprint.propertyDefs.Count -ne 1 -or
        $Blueprint.Contains('peopleToProvision')) { return $false }
    foreach ($field in @('valueLists', 'objectTypes', 'classes')) {
        if ($Blueprint[$field] -isnot [array] -or $Blueprint[$field].Count -ne 0) { return $false }
    }
    if ($Blueprint.Contains('usersAndGroups') -and ($Blueprint.usersAndGroups -isnot [array] -or $Blueprint.usersAndGroups.Count -ne 0)) { return $false }
    $property = $Blueprint.propertyDefs[0]
    if ($property -isnot [System.Collections.IDictionary] -or $property.name -isnot [string] -or
        -not $property.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
        [string]$property.dataType -cne 'Date' -or $property.mode -cne 'create') { return $false }
    foreach ($field in $property.Keys) { if ($field -cnotin @('name', 'alias', 'dataType', 'mode', 'source', 'evidence')) { return $false } }
    $wf = $Blueprint.workflows[0]
    if ($wf -isnot [System.Collections.IDictionary] -or $wf.name -isnot [string] -or
        -not $wf.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $wf.mode -cne 'create' -or
        $wf.states -isnot [array] -or $wf.states.Count -ne 3 -or $wf.transitions -isnot [array] -or $wf.transitions.Count -ne 2) { return $false }
    foreach ($field in $wf.Keys) { if ($field -cnotin @('name', 'mode', 'source', 'evidence', 'states', 'transitions')) { return $false } }
    $stateIds = @{}
    foreach ($state in $wf.states) {
        if ($state -isnot [System.Collections.IDictionary] -or $state.name -isnot [string] -or
            -not $state.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
            $state.id -isnot [string] -or [string]::IsNullOrWhiteSpace($state.id) -or $stateIds.ContainsKey($state.id)) { return $false }
        foreach ($field in $state.Keys) { if ($field -cnotin @('id', 'name', 'x', 'y', 'source', 'evidence', 'mode')) { return $false } }
        if ($state.Contains('mode') -and $state.mode -cne 'create') { return $false }
        $stateIds[$state.id] = $true
    }
    foreach ($transition in $wf.transitions) {
        if ($transition -isnot [System.Collections.IDictionary] -or $transition.name -isnot [string] -or
            -not $transition.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
            -not ($transition.Contains('automatic') -and $transition.automatic -eq $true) -or $transition.Contains('permissions') -or
            -not $stateIds.ContainsKey([string]$transition.from) -or -not $stateIds.ContainsKey([string]$transition.to)) { return $false }
        foreach ($field in $transition.Keys) { if ($field -cnotin @('name', 'from', 'to', 'automatic', 'condition', 'source', 'evidence', 'mode')) { return $false } }
        if ($transition.Contains('mode') -and $transition.mode -cne 'create') { return $false }
        $condition = $transition.condition
        if ($condition -isnot [System.Collections.IDictionary] -or $condition.Count -ne 4 -or [string]$condition.function -cne 'daysTo' -or
            -not (Test-BridgeNameEqual ([string]$condition.property) ([string]$property.name)) -or
            -not $conditionTypes.ContainsKey([string]$condition.operator) -or
            -not ($condition.value -is [int] -or $condition.value -is [long])) { return $false }
        $items = @($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'transition' -and $_.key -ceq "$($wf.name)/$($transition.name)" })
        if ($items.Count -ne 1) { return $false }
        $planned = $items[0].condition
        if ($planned -isnot [System.Collections.IDictionary] -or [string]$planned.function -cne 'daysTo' -or [int]$planned.dataFunction -ne 6 -or
            -not (Test-BridgeNameEqual ([string]$planned.property) ([string]$property.name)) -or
            [string]$planned.operator -cne [string]$condition.operator -or
            [int]$planned.conditionType -ne [int]$conditionTypes[[string]$condition.operator] -or
            [string]$planned.dataType -cne 'Integer' -or [long]$planned.value -ne [long]$condition.value -or
            $items[0].Contains('permissions') -or $items[0].Contains('trigger')) { return $false }
    }
    $expected = @(
        @(@{ kind = 'propertyDef'; key = [string]$property.name }) + @(@{ kind = 'workflow'; key = [string]$wf.name }) +
        @($wf.states | ForEach-Object { @{ kind = 'state'; key = "$($wf.name)/$($_.name)" } }) +
        @($wf.transitions | ForEach-Object { @{ kind = 'transition'; key = "$($wf.name)/$($_.name)" } })
    )
    if ($Plan.items.Count -ne $expected.Count) { return $false }
    foreach ($want in $expected) {
        $matches = @($Plan.items | Where-Object {
            $_ -is [System.Collections.IDictionary] -and $_.kind -ceq $want.kind -and $_.key -ceq $want.key -and $_.action -ceq 'create'
        })
        if ($matches.Count -ne 1) { return $false }
    }
    return $true
}

# Without -OpenDateCriteriaGuard and the exact Step 17j scope, any days-to criterion is refused.
function Assert-DateCriteriaApplyGuard($Blueprint, $Plan = $null) {
    foreach ($workflow in @($Blueprint.workflows)) {
        if ($workflow -isnot [System.Collections.IDictionary]) { continue }
        $dated = @($workflow.transitions | Where-Object {
            $_ -is [System.Collections.IDictionary] -and $_.condition -is [System.Collections.IDictionary] -and $_.condition.Contains('function')
        })
        if ($dated.Count -gt 0) {
            if (-not $OpenDateCriteriaGuard -or -not (Test-DateCriteriaPlanScope $Plan $Blueprint)) {
                throw (New-BridgeError 'E_DATE_CRITERIA_GUARD_CLOSED' 'Date-criteria apply requires -OpenDateCriteriaGuard and the exact Step 17j spike scope.')
            }
            $script:dateCriteriaScopeOpen = $true
        }
    }
}

# Builds the criteria for one transition: one days-to condition on a Date property with an Integer value.
# Unary comma on return: SearchConditions is enumerable.
function New-DateTransitionCriteria($Condition, [int]$PropertyId) {
    $searchCondition = New-Object -ComObject MFilesAPI.SearchCondition
    $dataFunction = New-Object -ComObject MFilesAPI.DataFunctionCall
    $dataFunction.SetDataDaysTo()
    $searchCondition.Expression.SetPropertyValueExpression($PropertyId, 0, $dataFunction)
    $searchCondition.ConditionType = [int]$Condition.conditionType
    $searchCondition.TypedValue.SetValue(2, [int]$Condition.value)
    $criteria = New-Object -ComObject MFilesAPI.SearchConditions
    $criteria.Add(-1, $searchCondition)
    return , $criteria
}

# Step 17i (PRD D52, 2026-11-22): the only plan that may write a "create separate assignment" action and an
# assignment-completion trigger. One ZZ_SPIKE_ workflow created whole with three states and three transitions;
# exactly one state with exactly one createAssignment action to spike groups; exactly one automatic transition
# out of that state with the trigger allAssignmentsCompleted; two manual transitions; the two groups-only spike
# groups reuse-only and resolved. Nothing else.
function Test-AssignmentPlanScope($Plan, $Blueprint) {
    if ($Plan -isnot [System.Collections.IDictionary] -or $Blueprint -isnot [System.Collections.IDictionary] -or
        $Plan.items -isnot [array] -or $Blueprint.workflows -isnot [array] -or $Blueprint.workflows.Count -ne 1 -or
        $Blueprint.usersAndGroups -isnot [array] -or $Blueprint.Contains('peopleToProvision')) { return $false }
    foreach ($field in @('valueLists', 'objectTypes', 'propertyDefs', 'classes')) {
        if ($Blueprint[$field] -isnot [array] -or $Blueprint[$field].Count -ne 0) { return $false }
    }
    $names = @(Get-GroupsOnlySpikeNames)
    if ($Blueprint.usersAndGroups.Count -ne $names.Count) { return $false }
    $groups = @{}
    foreach ($group in $Blueprint.usersAndGroups) {
        if ($group -isnot [System.Collections.IDictionary] -or $group.Count -ne 3 -or $group['mode'] -cne 'reuse' -or
            $group['members'] -isnot [array] -or $group['members'].Count -ne 0 -or $group['group'] -isnot [string] -or
            $names -cnotcontains $group['group'] -or $groups.ContainsKey($group['group'])) { return $false }
        $groups[$group['group']] = $true
    }
    $groupIds = @{}
    foreach ($name in $names) {
        $planned = @($Plan.items | Where-Object {
            $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'userGroup' -and $_.key -ceq $name -and $_.action -ceq 'skip'
        })
        if ($planned.Count -ne 1 -or -not $planned[0].Contains('vaultId') -or [int]$planned[0].vaultId -le 0) { return $false }
        $groupIds[$name] = [int]$planned[0].vaultId
    }
    $wf = $Blueprint.workflows[0]
    if ($wf -isnot [System.Collections.IDictionary] -or $wf.name -isnot [string] -or
        -not $wf.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $wf.mode -cne 'create' -or
        $wf.states -isnot [array] -or $wf.states.Count -ne 3 -or $wf.transitions -isnot [array] -or $wf.transitions.Count -ne 3) { return $false }
    foreach ($field in $wf.Keys) { if ($field -cnotin @('name', 'mode', 'source', 'evidence', 'states', 'transitions')) { return $false } }
    $stateIds = @{}
    $assignmentStateId = ''
    foreach ($state in $wf.states) {
        if ($state -isnot [System.Collections.IDictionary] -or $state.name -isnot [string] -or
            -not $state.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
            $state.id -isnot [string] -or [string]::IsNullOrWhiteSpace($state.id) -or $stateIds.ContainsKey($state.id)) { return $false }
        foreach ($field in $state.Keys) { if ($field -cnotin @('id', 'name', 'x', 'y', 'source', 'evidence', 'mode', 'actions')) { return $false } }
        if ($state.Contains('mode') -and $state.mode -cne 'create') { return $false }
        $stateIds[$state.id] = $true
        $items = @($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'state' -and $_.key -ceq "$($wf.name)/$($state.name)" })
        if ($items.Count -ne 1) { return $false }
        if (-not $state.Contains('actions')) {
            if ($items[0].Contains('createAssignment')) { return $false }
            continue
        }
        if ($assignmentStateId -or $state.actions -isnot [array] -or $state.actions.Count -ne 1) { return $false }
        $action = $state.actions[0]
        if ($action -isnot [System.Collections.IDictionary] -or $action['type'] -cne 'createAssignment' -or
            $action['title'] -isnot [string] -or $action['assignees'] -isnot [array] -or $action['assignees'].Count -eq 0) { return $false }
        foreach ($field in $action.Keys) { if ($field -cnotin @('type', 'title', 'description', 'assignees')) { return $false } }
        $planned = $items[0].createAssignment
        if ($planned -isnot [System.Collections.IDictionary] -or [string]$planned.title -cne [string]$action['title'] -or
            $planned.assignees -isnot [array] -or $planned.assignees.Count -ne $action['assignees'].Count) { return $false }
        foreach ($assignee in $action['assignees']) {
            if ($names -cnotcontains [string]$assignee) { return $false }
            $match = @($planned.assignees | Where-Object { $_ -is [System.Collections.IDictionary] -and [string]$_.group -ceq [string]$assignee })
            if ($match.Count -ne 1 -or [int]$match[0].vaultId -ne $groupIds[[string]$assignee]) { return $false }
        }
        $assignmentStateId = $state.id
    }
    if (-not $assignmentStateId) { return $false }
    $automaticCount = 0
    foreach ($transition in $wf.transitions) {
        if ($transition -isnot [System.Collections.IDictionary] -or $transition.name -isnot [string] -or
            -not $transition.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
            -not $stateIds.ContainsKey([string]$transition.from) -or -not $stateIds.ContainsKey([string]$transition.to) -or
            $transition.Contains('permissions')) { return $false }
        foreach ($field in $transition.Keys) { if ($field -cnotin @('name', 'from', 'to', 'automatic', 'condition', 'source', 'evidence', 'mode')) { return $false } }
        if ($transition.Contains('mode') -and $transition.mode -cne 'create') { return $false }
        $items = @($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'transition' -and $_.key -ceq "$($wf.name)/$($transition.name)" })
        if ($items.Count -ne 1) { return $false }
        if ($transition.Contains('automatic') -and $transition.automatic -eq $true) {
            $automaticCount++
            $condition = $transition.condition
            if ($condition -isnot [System.Collections.IDictionary] -or $condition.Count -ne 1 -or
                [string]$condition.trigger -cne 'allAssignmentsCompleted' -or [string]$transition.from -cne $assignmentStateId) { return $false }
            $trigger = $items[0].trigger
            if ($trigger -isnot [System.Collections.IDictionary] -or [string]$trigger.name -cne 'allAssignmentsCompleted' -or
                [int]$trigger.triggerMode -ne 6 -or $items[0].Contains('condition')) { return $false }
        } else {
            if ($transition.Contains('condition') -or $items[0].Contains('trigger')) { return $false }
        }
    }
    if ($automaticCount -ne 1) { return $false }
    $expected = 1 + 3 + 3 + $names.Count
    if ($Plan.items.Count -ne $expected) { return $false }
    if (@($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'workflow' -and $_.key -ceq [string]$wf.name -and $_.action -ceq 'create' }).Count -ne 1) { return $false }
    if (@($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.kind -in @('state', 'transition') -and $_.action -ceq 'create' }).Count -ne 6) { return $false }
    return $true
}

function Assert-AssignmentApplyGuard($Plan, $Blueprint) {
    if (-not $OpenAssignmentGuard -or -not (Test-AssignmentPlanScope $Plan $Blueprint)) {
        throw (New-BridgeError 'E_ASSIGNMENT_GUARD_CLOSED' 'Assignment apply requires -OpenAssignmentGuard and the exact Step 17i spike scope.')
    }
    $script:assignmentScopeOpen = $true
}

# The planned assignment for one state, checked against the blueprint. $null when the state has none.
function Get-ResolvedStateAssignment($Work) {
    $actions = @($Work.entry.actions | Where-Object { $_ -is [System.Collections.IDictionary] -and $_['type'] -ceq 'createAssignment' })
    $planned = $null
    if ($Work.planItem -is [System.Collections.IDictionary] -and $Work.planItem.Contains('createAssignment')) { $planned = $Work.planItem.createAssignment }
    if ($actions.Count -eq 0 -and $null -eq $planned) { return $null }
    if ($actions.Count -ne 1 -or $planned -isnot [System.Collections.IDictionary] -or $planned.assignees -isnot [array] -or
        [string]$planned.title -cne [string]$actions[0].title -or $planned.assignees.Count -ne @($actions[0].assignees).Count) {
        throw (New-BridgeError 'E_PLAN_STALE' "Assignment plan for state '$($Work.key)' does not match the blueprint.")
    }
    $resolved = [System.Collections.Generic.List[object]]::new()
    foreach ($assignee in @($actions[0].assignees)) {
        $name = Normalize-BridgeName ([string]$assignee)
        $match = @($planned.assignees | Where-Object { $_ -is [System.Collections.IDictionary] -and (Test-BridgeNameEqual ([string]$_.group) $name) })
        if ($match.Count -ne 1 -or [int]$match[0].vaultId -le 0) {
            throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Assignee group '$name' has no resolved vault identity.")
        }
        $resolved.Add([ordered]@{ group = $name; vaultId = [int]$match[0].vaultId })
    }
    $description = if ($actions[0].Contains('description')) { [string]$actions[0].description } else { '' }
    return [ordered]@{ type = 'createAssignment'; title = [string]$actions[0].title; description = $description; assignees = @($resolved) }
}

# Written after the state exists, in its own workflow update (the proven Step 15a and 17f pattern).
function Set-WorkflowStateAssignment($Vault, [int]$WorkflowId, [string]$StateName, $Action) {
    if (-not $OpenAssignmentGuard -or -not $script:assignmentScopeOpen) {
        throw (New-BridgeError 'E_ASSIGNMENT_GUARD_CLOSED' 'Assignment apply requires -OpenAssignmentGuard and the exact Step 17i spike scope.')
    }
    $admin = $Vault.WorkflowOperations.GetWorkflowAdmin($WorkflowId)
    $states = @($admin.States | Where-Object { Test-BridgeNameEqual ([string]$_.Name) $StateName })
    if ($states.Count -ne 1) {
        throw (New-BridgeError 'E_NAME_CHECK' "State '$StateName' was not found exactly once in workflow '$($admin.Workflow.Name)'.")
    }
    $state = $states[0]
    if ([bool]$state.ActionCreateSeparateAssignment) {
        throw (New-BridgeError 'E_PLAN_STALE' "State '$StateName' already has a create-assignment action.")
    }
    $definition = New-WorkflowNotificationComObject 'ActionCreateAssignmentClass'
    $definition.Title = [string]$Action.title
    if ([string]$Action.description) { $definition.Description = [string]$Action.description }
    $assigned = New-WorkflowNotificationComObject 'UserOrUserGroupIDExsClass'
    foreach ($assignee in @($Action.assignees)) {
        $identity = New-WorkflowNotificationComObject 'UserOrUserGroupIDExClass'
        $identity.SetUserGroup([int]$assignee.vaultId)
        $assigned.Add(-1, $identity)
    }
    $definition.AssignedTo = $assigned
    $state.ActionCreateSeparateAssignmentDefinition = $definition
    $state.ActionCreateSeparateAssignment = $true
    [void]$Vault.WorkflowOperations.UpdateWorkflowAdmin($admin)
}

# Readback of the action from the server, every COM value by direct assignment (Step 17e-fix), plus a read-only
# observation of the default assignment class setting (all or any assignee). The class is never changed.
function Test-StateAssignmentReadback($Vault, [int]$WorkflowId, [int]$StateId, $Entry, $Actions) {
    if (@($Actions).Count -ne 1 -or -not $Entry.Contains('createAssignment') -or $Entry.createAssignment -isnot [System.Collections.IDictionary]) {
        return 'blueprint and journal assignment actions differ'
    }
    $journalAction = $Entry.createAssignment
    $blueprintAction = @($Actions)[0]
    $journalAssignees = @($journalAction.assignees | Where-Object { $null -ne $_ })
    if ([string]$blueprintAction.title -cne [string]$journalAction.title -or @($blueprintAction.assignees).Count -ne $journalAssignees.Count) {
        return 'blueprint and journal assignment actions differ'
    }
    $admin = $Vault.WorkflowOperations.GetWorkflowAdmin($WorkflowId)
    $states = @($admin.States | Where-Object { [int]$_.ID -eq $StateId })
    if ($states.Count -ne 1) { return 'state not found for assignment readback' }
    $state = $states[0]
    if (-not [bool]$state.ActionCreateSeparateAssignment) { return 'create-assignment action is disabled' }
    $definition = $null
    $definition = $state.ActionCreateSeparateAssignmentDefinition
    if ($null -eq $definition) { return 'create-assignment definition is unavailable' }
    if ([string]$definition.Title -cne [string]$journalAction.title) { return "assignment title is '$($definition.Title)'" }
    $assigned = $null
    $assigned = $definition.AssignedTo
    if ($null -eq $assigned) { return 'assignment assignees are unavailable' }
    $identities = @(foreach ($item in $assigned) { $item })
    if ($identities.Count -ne $journalAssignees.Count) { return "assignment holds $($identities.Count) assignees, expected $($journalAssignees.Count)" }
    foreach ($assignee in $journalAssignees) {
        $found = @($identities | Where-Object { [int]$_.UserOrGroupType -eq 2 -and [int]$_.UserOrGroupID -eq [int]$assignee.vaultId })
        if ($found.Count -ne 1) { return "assignee group $($assignee.vaultId) not found exactly once" }
    }
    $observation = [ordered]@{ question = 'default assignment class: any assignee completes'; classId = -100 }
    try {
        $classAdmin = $Vault.ClassOperations.GetObjectClassAdmin(-100)
        $info = $null
        $info = $classAdmin.AdditionalClassInfo
        $assignmentInfo = $null
        $assignmentInfo = $info.AssignmentClassInfo
        $observation.assignmentType = [int]$assignmentInfo.AssignmentType
        $task = $null
        $task = $assignmentInfo.TaskAssignmentClassInfo
        $observation.anyAssigneeCompletes = [bool]$task.AnyAssigneeCompletes
    } catch { $observation.error = ([string]$_.Exception.Message).Substring(0, [Math]::Min(120, ([string]$_.Exception.Message).Length)) }
    $result.observations.Add($observation)
    return ''
}

# Step 17h (PRD D52, 2026-11-22): the only plan that may write state preconditions. Exactly two ZZ_SPIKE_
# properties created by the plan; one ZZ_SPIKE_ workflow created whole with two states and one manual transition;
# exactly one state with isNotMissing preconditions on those properties. No groups, permissions or actions.
function Test-PreconditionPlanScope($Plan, $Blueprint) {
    if ($Plan -isnot [System.Collections.IDictionary] -or $Blueprint -isnot [System.Collections.IDictionary] -or
        $Plan.items -isnot [array] -or $Blueprint.workflows -isnot [array] -or $Blueprint.workflows.Count -ne 1 -or
        $Blueprint.propertyDefs -isnot [array] -or $Blueprint.propertyDefs.Count -ne 2 -or
        $Blueprint.Contains('peopleToProvision')) { return $false }
    foreach ($field in @('valueLists', 'objectTypes', 'classes')) {
        if ($Blueprint[$field] -isnot [array] -or $Blueprint[$field].Count -ne 0) { return $false }
    }
    if ($Blueprint.Contains('usersAndGroups') -and ($Blueprint.usersAndGroups -isnot [array] -or $Blueprint.usersAndGroups.Count -ne 0)) { return $false }
    $propertyNames = @{}
    foreach ($property in $Blueprint.propertyDefs) {
        if ($property -isnot [System.Collections.IDictionary] -or $property.name -isnot [string] -or
            -not $property.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $property.mode -cne 'create' -or
            $property.Contains('lookupTarget')) { return $false }
        foreach ($field in $property.Keys) { if ($field -cnotin @('name', 'alias', 'dataType', 'mode', 'source', 'evidence')) { return $false } }
        $propertyNames[(Get-BridgeNameKey $property.name)] = [string]$property.dataType
    }
    if ($propertyNames.Count -ne 2) { return $false }
    $wf = $Blueprint.workflows[0]
    if ($wf -isnot [System.Collections.IDictionary] -or $wf.name -isnot [string] -or
        -not $wf.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or $wf.mode -cne 'create' -or
        $wf.states -isnot [array] -or $wf.states.Count -ne 2 -or $wf.transitions -isnot [array] -or $wf.transitions.Count -ne 1) { return $false }
    foreach ($field in $wf.Keys) { if ($field -cnotin @('name', 'mode', 'source', 'evidence', 'states', 'transitions')) { return $false } }
    $stateIds = @{}
    $withPreconditions = 0
    foreach ($state in $wf.states) {
        if ($state -isnot [System.Collections.IDictionary] -or $state.name -isnot [string] -or
            -not $state.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
            $state.id -isnot [string] -or [string]::IsNullOrWhiteSpace($state.id) -or $stateIds.ContainsKey($state.id)) { return $false }
        foreach ($field in $state.Keys) { if ($field -cnotin @('id', 'name', 'x', 'y', 'source', 'evidence', 'mode', 'preconditions')) { return $false } }
        if ($state.Contains('mode') -and $state.mode -cne 'create') { return $false }
        $stateIds[$state.id] = $true
        $items = @($Plan.items | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'state' -and $_.key -ceq "$($wf.name)/$($state.name)" })
        if ($items.Count -ne 1) { return $false }
        if (-not $state.Contains('preconditions')) {
            if ($items[0].Contains('preconditions')) { return $false }
            continue
        }
        $withPreconditions++
        $declared = $state.preconditions
        $planned = $items[0].preconditions
        if ($declared -isnot [array] -or $declared.Count -eq 0 -or $planned -isnot [array] -or $planned.Count -ne $declared.Count) { return $false }
        $seen = @{}
        for ($i = 0; $i -lt $declared.Count; $i++) {
            $d = $declared[$i]
            $p = $planned[$i]
            if ($d -isnot [System.Collections.IDictionary] -or $d.Count -ne 2 -or [string]$d.operator -cne 'isNotMissing' -or
                $p -isnot [System.Collections.IDictionary]) { return $false }
            $key = Get-BridgeNameKey ([string]$d.property)
            if (-not $propertyNames.ContainsKey($key) -or $seen.ContainsKey($key) -or
                -not (Test-BridgeNameEqual ([string]$p.property) ([string]$d.property)) -or [int]$p.conditionType -ne 14 -or
                [string]$p.operator -cne 'isNotMissing' -or [string]$p.dataType -cne $propertyNames[$key]) { return $false }
            $seen[$key] = $true
        }
    }
    if ($withPreconditions -ne 1) { return $false }
    $transition = $wf.transitions[0]
    if ($transition -isnot [System.Collections.IDictionary] -or $transition.name -isnot [string] -or
        -not $transition.name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
        ($transition.Contains('automatic') -and $transition.automatic -cne $false) -or
        -not $stateIds.ContainsKey([string]$transition.from) -or -not $stateIds.ContainsKey([string]$transition.to)) { return $false }
    foreach ($field in $transition.Keys) { if ($field -cnotin @('name', 'from', 'to', 'automatic', 'source', 'evidence', 'mode')) { return $false } }
    $expected = @(
        @($Blueprint.propertyDefs | ForEach-Object { @{ kind = 'propertyDef'; key = [string]$_.name } }) +
        @(@{ kind = 'workflow'; key = [string]$wf.name }) +
        @($wf.states | ForEach-Object { @{ kind = 'state'; key = "$($wf.name)/$($_.name)" } }) +
        @(@{ kind = 'transition'; key = "$($wf.name)/$($transition.name)" })
    )
    if ($Plan.items.Count -ne $expected.Count) { return $false }
    foreach ($want in $expected) {
        $matches = @($Plan.items | Where-Object {
            $_ -is [System.Collections.IDictionary] -and $_.kind -ceq $want.kind -and $_.key -ceq $want.key -and $_.action -ceq 'create'
        })
        if ($matches.Count -ne 1) { return $false }
    }
    return $true
}

# Without -OpenPreconditionGuard and the exact Step 17h scope, any state precondition is refused.
function Assert-PreconditionApplyGuard($Blueprint, $Plan = $null) {
    foreach ($workflow in @($Blueprint.workflows)) {
        if ($workflow -isnot [System.Collections.IDictionary]) { continue }
        if (@($workflow.states | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.Contains('preconditions') }).Count -gt 0) {
            if (-not $OpenPreconditionGuard -or -not (Test-PreconditionPlanScope $Plan $Blueprint)) {
                throw (New-BridgeError 'E_PRECONDITION_GUARD_CLOSED' 'State-precondition apply requires -OpenPreconditionGuard and the exact Step 17h spike scope.')
            }
            $script:preconditionScopeOpen = $true
        }
    }
}

# Builds the precondition object for one state: property conditions on, one isNotMissing condition per entry
# with a null typed value of the property's data type.
function New-StatePreconditions($Preconditions, $PropertyIds) {
    $criteria = New-Object -ComObject MFilesAPI.SearchConditions
    $planned = @($Preconditions)
    $propertyIdList = @($PropertyIds)
    for ($i = 0; $i -lt $planned.Count; $i++) {
        $searchCondition = New-Object -ComObject MFilesAPI.SearchCondition
        $searchCondition.Expression.DataPropertyValuePropertyDef = [int]$propertyIdList[$i]
        $searchCondition.ConditionType = 14
        $searchCondition.TypedValue.SetValueToNULL([int]$DataTypes[[string]$planned[$i].dataType])
        $criteria.Add(-1, $searchCondition)
    }
    $conditions = New-Object -ComObject MFilesAPI.StateConditions
    $conditions.PropertyConditions = $true
    $conditions.PropertyConditionsDefinition = $criteria
    return $conditions
}

# Reads the stored preconditions of one state and compares them with the journal (order-independent by property).
function Test-StatePreconditionReadback($Vault, [int]$WorkflowId, [int]$StateId, $Expected) {
    $admin = $Vault.WorkflowOperations.GetWorkflowAdmin($WorkflowId)
    $objects = @($admin.States | Where-Object { [int]$_.ID -eq $StateId })
    if ($objects.Count -ne 1) { return 'precondition state not found exactly once' }
    $preconditions = $null
    $preconditions = $objects[0].Preconditions
    if ($null -eq $preconditions) { return 'state preconditions are missing' }
    if (-not [bool]$preconditions.PropertyConditions) { return 'state property preconditions are disabled' }
    $definition = $null
    $definition = $preconditions.PropertyConditionsDefinition
    if ($null -eq $definition) { return 'state precondition definition is missing' }
    $conditions = @(foreach ($item in $definition) { $item })
    $wanted = @($Expected)
    if ($conditions.Count -ne $wanted.Count) { return "state preconditions hold $($conditions.Count) conditions, expected $($wanted.Count)" }
    foreach ($want in $wanted) {
        $found = @($conditions | Where-Object { [int]$_.Expression.DataPropertyValuePropertyDef -eq [int]$want.propertyId })
        if ($found.Count -ne 1) { return "precondition on property $($want.propertyId) not found exactly once" }
        if ([int]$found[0].Expression.Type -ne 1) { return "precondition expression type is $([int]$found[0].Expression.Type), expected 1 (property value)" }
        if ([int]$found[0].ConditionType -ne 14) { return "precondition operator is $([int]$found[0].ConditionType), expected 14 (is not missing)" }
        $dataTypeId = [int]$DataTypes[[string]$want.dataType]
        if ([int]$found[0].TypedValue.DataType -ne $dataTypeId) { return "precondition data type is $([int]$found[0].TypedValue.DataType), expected $dataTypeId" }
    }
    return ''
}

# Reads the stored criteria of one transition and compares them with the journal. The collection is read by
# direct assignment (Step 17e-fix pattern) and enumerated once.
function Test-TransitionCriteriaReadback($Vault, [int]$WorkflowId, [int]$TransitionId, $Expected) {
    $admin = $Vault.WorkflowOperations.GetWorkflowAdmin($WorkflowId)
    $objects = @($admin.StateTransitions | Where-Object { [int]$_.ID -eq $TransitionId })
    if ($objects.Count -ne 1) { return 'criteria transition not found exactly once' }
    $criteria = $null
    $criteria = $objects[0].TriggerCriteria
    if ($null -eq $criteria) { return 'trigger criteria are missing' }
    $conditions = @(foreach ($item in $criteria) { $item })
    if ($conditions.Count -ne 1) { return "trigger criteria hold $($conditions.Count) conditions, expected 1" }
    $condition = $conditions[0]
    if ([int]$condition.Expression.Type -ne 1) { return "criterion expression type is $([int]$condition.Expression.Type), expected 1 (property value)" }
    if ([int]$condition.Expression.DataPropertyValuePropertyDef -ne [int]$Expected.propertyId) {
        return "criterion property is $([int]$condition.Expression.DataPropertyValuePropertyDef), expected $($Expected.propertyId)"
    }
    # Step 17j: a days-to criterion also carries its data function (6).
    if ($Expected -is [System.Collections.IDictionary] -and $Expected.Contains('dataFunction') -and
        [int]$condition.Expression.DataPropertyValueDataFunction -ne [int]$Expected.dataFunction) {
        return "criterion data function is $([int]$condition.Expression.DataPropertyValueDataFunction), expected $($Expected.dataFunction)"
    }
    if ([int]$condition.ConditionType -ne [int]$Expected.conditionType) { return "criterion operator is $([int]$condition.ConditionType), expected $($Expected.conditionType)" }
    $dataTypeId = [int]$DataTypes[[string]$Expected.dataType]
    if ([int]$condition.TypedValue.DataType -ne $dataTypeId) { return "criterion data type is $([int]$condition.TypedValue.DataType), expected $dataTypeId" }
    if ([double]$condition.TypedValue.Value -ne [double]$Expected.value) { return "criterion value is $($condition.TypedValue.Value), expected $($Expected.value)" }
    return ''
}

# Accepts a journal loaded from disk (entries as a List) or built in memory (entries as an array).
# One entry is allowed so that a partial apply can still be read back and rolled back.
function Test-GroupsOnlyJournalScope($Journal) {
    if ($Journal -isnot [System.Collections.IDictionary] -or -not $Journal.Contains('entries') -or
        $null -eq $Journal['entries']) { return $false }
    $entries = @($Journal['entries'])
    $names = @(Get-GroupsOnlySpikeNames)
    if ($entries.Count -lt 1 -or $entries.Count -gt $names.Count) { return $false }
    $seen = @{}
    foreach ($entry in $entries) {
        if ($entry -isnot [System.Collections.IDictionary] -or $entry.kind -cne 'userGroup' -or
            $entry.rollback -isnot [bool] -or -not $entry.rollback -or
            $names -cnotcontains [string]$entry.name -or [string]$entry.key -cne [string]$entry.name -or
            [int]$entry.vaultId -le 0 -or $seen.ContainsKey([string]$entry.name)) { return $false }
        $seen[[string]$entry.name] = $true
    }
    return $true
}

function Test-NotificationGroupPlanScope($Plan, $Blueprint) {
    if ($null -eq $Plan -or $null -eq $Blueprint -or
        $Blueprint -isnot [System.Collections.IDictionary]) { return $false }
    if (@($Blueprint.valueLists).Count -gt 0 -or @($Blueprint.objectTypes).Count -gt 0 -or
        @($Blueprint.propertyDefs).Count -gt 0 -or @($Blueprint.classes).Count -gt 0 -or
        @($Blueprint.workflows).Count -ne 1 -or $Blueprint.Contains('peopleToProvision')) { return $false }
    $workflow = @($Blueprint.workflows)[0]
    if (-not ([string]$workflow.name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
        @($workflow.states).Count -ne 2 -or @($workflow.transitions).Count -ne 1) { return $false }
    if (@($workflow.states | Where-Object {
        -not ([string]$_.name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal)
    }).Count -gt 0 -or @($workflow.transitions | Where-Object {
        -not ([string]$_.name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal)
    }).Count -gt 0) { return $false }
    $groups = @($Blueprint.usersAndGroups)
    if ($groups.Count -ne 1 -or
        -not ([string]$groups[0].group).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
        @($groups[0].members).Count -ne 0) { return $false }
    $securityItems = @(Get-ProvisioningPlanItems $Plan)
    if ($securityItems.Count -ne 1 -or $securityItems[0].kind -cne 'userGroup' -or
        $securityItems[0].action -cne 'create' -or
        -not (Test-BridgeNameEqual ([string]$securityItems[0].name) ([string]$groups[0].group))) { return $false }

    $actions = @(
        foreach ($state in $workflow.states) {
            if ($state -isnot [System.Collections.IDictionary]) { return $false }
            if (-not $state.Contains('actions')) { continue }
            if ($state['actions'] -isnot [array]) { return $false }
            foreach ($action in $state['actions']) { [pscustomobject]@{ state = $state; action = $action } }
        }
    )
    if ($actions.Count -ne 1 -or $actions[0].action.type -cne 'notification' -or
        @($actions[0].action.recipients).Count -ne 1 -or
        -not (Test-BridgeNameEqual ([string]$actions[0].action.recipients[0]) ([string]$groups[0].group))) { return $false }

    $createdItems = @($Plan.items | Where-Object { $_.action -ceq 'create' })
    if (@($Plan.items).Count -ne 5 -or $createdItems.Count -ne 5 -or
        @($createdItems | Where-Object kind -CEQ 'workflow').Count -ne 1 -or
        @($createdItems | Where-Object kind -CEQ 'state').Count -ne 2 -or
        @($createdItems | Where-Object kind -CEQ 'transition').Count -ne 1 -or
        @($createdItems | Where-Object kind -CEQ 'userGroup').Count -ne 1) { return $false }
    $expectedItems = @(
        @{ kind = 'workflow'; key = [string]$workflow.name; name = [string]$workflow.name }
        foreach ($state in $workflow.states) {
            @{ kind = 'state'; key = "$($workflow.name)/$($state.name)"; name = [string]$state.name }
        }
        foreach ($transition in $workflow.transitions) {
            @{ kind = 'transition'; key = "$($workflow.name)/$($transition.name)"; name = [string]$transition.name }
        }
        @{ kind = 'userGroup'; key = [string]$groups[0].group; name = [string]$groups[0].group }
    )
    foreach ($expected in $expectedItems) {
        $matches = @($createdItems | Where-Object {
            $_.kind -ceq $expected.kind -and
            (Test-BridgeNameEqual ([string]$_.key) $expected.key) -and
            (Test-BridgeNameEqual ([string]$_.name) $expected.name)
        })
        if ($matches.Count -ne 1) { return $false }
    }
    return $true
}

function Get-ProvisioningJournalEntries($Journal) {
    if ($Journal -isnot [System.Collections.IDictionary] -or
        -not $Journal.Contains('entries') -or $Journal['entries'] -isnot [array] -and
        $Journal['entries'] -isnot [System.Collections.Generic.List[object]]) {
        return @()
    }
    return @($Journal['entries'] | Where-Object { $_.kind -in @('login', 'vaultUser', 'group', 'membership') })
}

function Test-ProvisioningFirstPassJournal($Journal) {
    if ($ProvisioningProfile -ceq 'PersonGroup') { return (Test-PersonGroupJournal $Journal) }
    if ((Get-ProvisioningField $Journal 'provisioningProfile') -ceq 'PersonGroup') { return $false }
    $entries = @(Get-ProvisioningJournalEntries $Journal)
    if ($entries.Count -lt 1 -or $entries.Count -gt 2) { return $false }
    if ($entries.Count -ne @($Journal['entries']).Count) { return $false }
    if (@($entries | Where-Object { $_.kind -cnotin @('login', 'vaultUser') -or $_.action -cne 'create' }).Count -gt 0) { return $false }
    return @($entries | Where-Object { $_.kind -ceq 'login' }).Count -le 1 -and
        @($entries | Where-Object { $_.kind -ceq 'vaultUser' }).Count -le 1
}

function Get-UserGroupJournalEntries($Journal) {
    if ($Journal -isnot [System.Collections.IDictionary] -or
        -not $Journal.Contains('entries') -or $Journal['entries'] -isnot [array]) {
        return @()
    }
    return @($Journal['entries'] | Where-Object { $_.kind -in @('userGroup', 'userGroupMember') })
}

function Test-NotificationGroupJournalScope($Journal) {
    if ($Journal -isnot [System.Collections.IDictionary] -or
        $Journal['entries'] -isnot [array]) { return $false }
    $entries = @($Journal['entries'])
    $groups = @($entries | Where-Object { $_.kind -ceq 'userGroup' })
    $workflows = @($entries | Where-Object { $_.kind -ceq 'workflow' })
    $states = @($entries | Where-Object { $_.kind -ceq 'state' })
    $transitions = @($entries | Where-Object { $_.kind -ceq 'transition' })
    if ($groups.Count -ne 1 -or $workflows.Count -ne 1 -or $states.Count -ne 2 -or $transitions.Count -ne 1 -or
        -not ([string]$groups[0].name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
        -not ([string]$workflows[0].name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
        @($groups + $workflows + $states + $transitions | Where-Object { -not $_.rollback }).Count -gt 0) { return $false }
    if (@($states | Where-Object { [int]$_.workflowId -ne [int]$workflows[0].vaultId }).Count -gt 0 -or
        @($transitions | Where-Object { [int]$_.workflowId -ne [int]$workflows[0].vaultId }).Count -gt 0 -or
        @($states + $transitions | Where-Object {
            -not ([string]$_.name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal)
        }).Count -gt 0) { return $false }
    $notificationStates = @($states | Where-Object { $_.Contains('notification') })
    if ($notificationStates.Count -ne 1) { return $false }
    $notification = $notificationStates[0].notification
    if ($notification.type -cne 'notification' -or @($notification.recipients).Count -ne 1) { return $false }
    $recipient = @($notification.recipients)[0]
    if ($recipient.recipientType -cne 'group' -or [int]$recipient.vaultId -ne [int]$groups[0].vaultId -or
        -not (Test-BridgeNameEqual ([string]$recipient.name) ([string]$groups[0].name))) { return $false }
    $allowedKinds = @('userGroup', 'workflow', 'state', 'transition', 'automaticState', 'automaticTransition')
    if (@($entries | Where-Object { $allowedKinds -cnotcontains $_.kind }).Count -gt 0) { return $false }
    return @($entries | Where-Object {
        $_.kind -in @('automaticState', 'automaticTransition') -and
        ($_.rollback -or $_.parentKind -cne 'workflow' -or [int]$_.parentId -ne [int]$workflows[0].vaultId)
    }).Count -eq 0
}

function Assert-UserGroupReadbackGuard($Journal) {
    $journalEntries = @()
    if ($Journal -is [System.Collections.IDictionary] -and $Journal.Contains('entries')) {
        $journalEntries = @($Journal['entries'])
    }
    $provisioningEntries = @($journalEntries | Where-Object { $_.kind -in @('login', 'vaultUser', 'personProvisioning') })
    if ($provisioningEntries.Count -gt 0) {
        if (-not [bool]$script:ProvisioningGuardOpen) {
            throw (New-BridgeError 'E_USER_PROVISIONING_READBACK_GUARD_CLOSED' 'Vault-user provisioning readback is disabled pending a separately approved live spike.')
        }
        if (-not (Test-ProvisioningFirstPassJournal $Journal)) {
            throw (New-BridgeError 'E_PROVISIONING_FIRST_PASS_SCOPE' 'The readback guard supports only the one-person first-pass journal.')
        }
        return
    }
    if (@(Get-UserGroupJournalEntries $Journal).Count -gt 0) {
        if (Test-NotificationGroupJournalScope $Journal) { return }
        if (Test-GroupsOnlyJournalScope $Journal) { return }
        throw (New-BridgeError 'E_USER_GROUP_READBACK_GUARD_CLOSED' 'User-group readback is disabled pending a separately approved live spike.')
    }
}

function Assert-UserGroupRollbackGuard($Journal) {
    $journalEntries = @()
    if ($Journal -is [System.Collections.IDictionary] -and $Journal.Contains('entries')) {
        $journalEntries = @($Journal['entries'])
    }
    $provisioningEntries = @($journalEntries | Where-Object { $_.kind -in @('login', 'vaultUser', 'personProvisioning') })
    if ($provisioningEntries.Count -gt 0) {
        if (-not [bool]$script:ProvisioningGuardOpen) {
            throw (New-BridgeError 'E_USER_PROVISIONING_ROLLBACK_GUARD_CLOSED' 'Vault-user provisioning rollback is disabled pending a separately approved live spike.')
        }
        if (-not (Test-ProvisioningFirstPassJournal $Journal)) {
            throw (New-BridgeError 'E_PROVISIONING_FIRST_PASS_SCOPE' 'The rollback guard supports only the one-person first-pass journal.')
        }
        return
    }
    if (@(Get-UserGroupJournalEntries $Journal).Count -gt 0) {
        if (Test-NotificationGroupJournalScope $Journal) { return }
        if (Test-GroupsOnlyJournalScope $Journal) { return }
        throw (New-BridgeError 'E_USER_GROUP_ROLLBACK_GUARD_CLOSED' 'User-group rollback is disabled pending a separately approved live spike.')
    }
}

function Finish-Result {
    $result.ok = $result.errors.Count -eq 0
    if ($Json) {
        $result | ConvertTo-Json -Depth 100 -Compress
    } else {
        foreach ($field in @('command', 'ok', 'dryRun', 'bridgeVersion', 'blueprintVersion', 'vault', 'planId', 'startedAt', 'auditFolder')) {
            Write-Output ("{0}: {1}" -f $field, $result[$field])
        }
        foreach ($name in $result.counts.Keys) {
            $c = $result.counts[$name]
            Write-Output ("counts {0}: value lists={1}, object types={2}, properties={3}, classes={4}, workflows={5}, metadata version={6}" -f
                $name, $c.valueLists, $c.objectTypes, $c.properties, $c.classes, $c.workflows, $c.metadataVersion)
        }
        foreach ($item in $result.items) {
            $id = if ($item.Contains('vaultId')) { $item.vaultId } else { '' }
            Write-Output ("item: kind={0}; key={1}; action={2}; reason={3}; vaultId={4}" -f $item.kind, $item.key, $item.action, $item.reason, $id)
        }
        foreach ($line in $result.readback) {
            Write-Output ("readback: kind={0}; key={1}; vaultId={2}; status={3}; detail={4}" -f $line.kind, $line.key, $line.vaultId, $line.status, $line.detail)
        }
        foreach ($observation in $result.observations) {
            Write-Output ("observation: {0}" -f ($observation | ConvertTo-Json -Depth 10 -Compress))
        }
        foreach ($line in $result.rollbackRemoved) {
            Write-Output ("removed: kind={0}; key={1}; vaultId={2}; reason={3}" -f $line.kind, $line.key, $line.vaultId, $line.reason)
        }
        foreach ($line in $result.rollbackRemaining) {
            Write-Output ("remaining: kind={0}; key={1}; vaultId={2}; reason={3}" -f $line.kind, $line.key, $line.vaultId, $line.reason)
        }
        if ($null -ne $result.countsCheck) {
            $deltaText = if ($result.countsCheck.delta.Count -eq 0) { 'none' } else { ($result.countsCheck.delta.Keys | ForEach-Object { '{0} {1:+0;-0}' -f $_, $result.countsCheck.delta[$_] }) -join ', ' }
            Write-Output ("countsCheck: against={0}; match={1}; delta={2}" -f $result.countsCheck.against, $result.countsCheck.match, $deltaText)
        }
        foreach ($errorItem in $result.errors) {
            Write-Output ("error: {0}; {1}; {2}" -f $errorItem.code, $errorItem.where, $errorItem.message)
        }
        foreach ($warning in $result.warnings) {
            Write-Output ("warning: {0}; {1}; {2}" -f $warning.code, $warning.where, $warning.message)
        }
    }
    if ($result.ok) { exit 0 }
    exit 1
}

function Read-Confirmation {
    return (Read-Host "Type $ExpectedVaultName to confirm")
}

function Get-CurrentUserName {
    return "$([Environment]::UserDomainName)\$([Environment]::UserName)"
}

# A typed confirmation needs a real console: input not redirected, interactive session, no -NonInteractive.
function Test-ConsoleAvailable {
    if ([Console]::IsInputRedirected -or -not [Environment]::UserInteractive) { return $false }
    return (@([Environment]::GetCommandLineArgs() | Where-Object { $_ -ieq '-NonInteractive' -or $_ -ieq '-noni' }).Count -eq 0)
}

function Test-ProvisioningInteractiveConsole {
    return (Test-ConsoleAvailable) -and $Host.Name -ceq 'ConsoleHost' -and -not [Console]::IsOutputRedirected
}

function Write-JsonAtomic([string]$Path, $Object) {
    $temporary = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    [IO.File]::WriteAllText($temporary, ($Object | ConvertTo-Json -Depth 20), [Text.UTF8Encoding]::new($false))
    [IO.File]::Move($temporary, $Path, $true)
}

function Get-JournalSha256([string]$Id) {
    $path = Get-JournalPath $Id
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($path))).ToLowerInvariant()
}

function Get-ApprovalTime($Value) {
    $parsed = [DateTimeOffset]::MinValue
    if (-not [DateTimeOffset]::TryParse([string]$Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$parsed)) { return $null }
    return $parsed.ToUniversalTime()
}

function Test-ApprovalFileLink($Item) {
    $linkType = [string]$Item.LinkType
    $linkTarget = [string]$Item.LinkTarget
    return ($linkType -in @('SymbolicLink', 'Junction') -or -not [string]::IsNullOrEmpty($linkTarget))
}

# Validates an approval file written by bridge-approve.ps1, then consumes it (single use) before any write.
# Returns the approval record for the journal, or $null after adding E_NOT_APPROVED or E_VAULT_NOT_ALLOWED.
function Use-ApprovalFile([string]$Action, [string]$Id, [string]$Binding) {
    $planGuid = ConvertTo-PlanGuid $Id
    $directory = [IO.Path]::GetFullPath($ApprovalDirectory).TrimEnd('\')
    $path = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ApprovalFile))
    $fail = { param($Code, $Message) Add-Error $Code $Message 'approval'; return $null }
    if ([IO.Path]::GetDirectoryName($path) -ine $directory) { return (& $fail 'E_NOT_APPROVED' 'The approval file must be in local\approvals.') }
    if ([IO.Path]::GetFileName($path) -ine "$planGuid.$Action.json") { return (& $fail 'E_NOT_APPROVED' "The approval file must be named $planGuid.$Action.json.") }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return (& $fail 'E_NOT_APPROVED' 'The approval file was not found.') }
    if (Test-ApprovalFileLink (Get-Item -LiteralPath $path -Force)) { return (& $fail 'E_NOT_APPROVED' 'The approval file must not be a link.') }
    try { $approval = [IO.File]::ReadAllText($path) | ConvertFrom-Json -AsHashtable } catch { return (& $fail 'E_NOT_APPROVED' 'The approval file is not valid JSON.') }
    if ($approval -isnot [System.Collections.IDictionary]) { return (& $fail 'E_NOT_APPROVED' 'The approval file is not valid JSON.') }
    if ($ProvisioningProfile -ceq 'PersonGroup' -and
        $approval.provisioningProfile -cne 'PersonGroup') {
        return (& $fail 'E_NOT_APPROVED' 'PersonGroup requires a matching profile approval.')
    }
    $approvedPlan = [guid]::Empty
    if (-not [guid]::TryParse([string]$approval.planId, [ref]$approvedPlan) -or $approvedPlan.ToString() -cne $planGuid) { return (& $fail 'E_NOT_APPROVED' 'The approval is for another plan.') }
    if ([string]$approval.action -cne $Action) { return (& $fail 'E_NOT_APPROVED' "The approval is not for $Action.") }
    if ([string]$approval.vaultName -cne $ExpectedVaultName -or -not (Test-BoundVaultGuid ([string]$approval.vaultGuid))) {
        return (& $fail 'E_VAULT_NOT_ALLOWED' "The approval must name $ExpectedVaultName with its GUID.")
    }
    $field = if ($Action -ceq 'apply') { 'planFingerprint' } else { 'journalSha256' }
    if (-not [string]$approval[$field] -or [string]$approval[$field] -cne $Binding) {
        $what = if ($Action -ceq 'apply') { 'plan fingerprint' } else { 'journal' }
        return (& $fail 'E_NOT_APPROVED' "The approved $what does not match the current one; approve again.")
    }
    if ($Action -ceq 'rollback' -and [string]$approval.journalId -cne $planGuid) { return (& $fail 'E_NOT_APPROVED' 'The approval names another journal.') }
    # PRD D62: a delete-first rollback needs a delete-first approval, and a disable approval cannot delete.
    if ($Action -ceq 'rollback' -and
        (([string]$approval.rollbackOperation -ceq 'deleteFirst') -ne [bool]$DeleteOwnedAccounts)) {
        return (& $fail 'E_NOT_APPROVED' 'The approved rollback operation (delete-first or disable) does not match this command; approve again.')
    }
    $approvedAt = Get-ApprovalTime $approval.approvedAt
    $expiresAt = Get-ApprovalTime $approval.expiresAt
    $now = [DateTimeOffset]::UtcNow
    if ($null -eq $approvedAt -or $null -eq $expiresAt -or $approvedAt -gt $now.AddMinutes(1) -or
        $expiresAt -gt $approvedAt.AddMinutes($ApprovalMinutes) -or $now -ge $expiresAt) {
        return (& $fail 'E_NOT_APPROVED' 'The approval has expired or its times are not valid; approve again.')
    }
    $approvalId = [guid]::Empty
    if (-not [guid]::TryParse([string]$approval.approvalId, [ref]$approvalId)) { return (& $fail 'E_NOT_APPROVED' 'The approval has no valid approvalId.') }
    $marker = Join-Path $directory "$planGuid.$Action.$approvalId.used"
    if ($approval.used -ne $false -or (Test-Path -LiteralPath $marker)) { return (& $fail 'E_NOT_APPROVED' 'The approval was already used; approve again.') }
    if ([string]$approval.approvedBy -ine (Get-CurrentUserName)) { return (& $fail 'E_NOT_APPROVED' 'The approval was given by another Windows user.') }
    # Single use: the marker is created exclusively, so a second run with the same approval fails here.
    try { ([IO.File]::Open($marker, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)).Dispose() }
    catch { return (& $fail 'E_NOT_APPROVED' 'The approval was already used; approve again.') }
    $approval.used = $true
    $approval.usedAt = $now.ToString('o')
    $approval.outcome = 'started'
    Write-JsonAtomic $path $approval
    $script:consumedApproval = [pscustomobject]@{ path = $path; data = $approval }
    return [ordered]@{ method = 'approvalFile'; approvalId = $approvalId.ToString(); approvedBy = [string]$approval.approvedBy
        approvedAt = $approvedAt.ToString('o'); at = $now.ToString('o') }
}

# Records the run outcome in a consumed approval file (atomically), also when the run failed.
function Complete-Approval([bool]$Ok) {
    if ($null -eq $script:consumedApproval) { return }
    $data = $script:consumedApproval.data
    $data.outcome = if ($Ok) { 'ok' } else { 'failed' }
    $data.finishedAt = [DateTime]::UtcNow.ToString('o')
    Write-JsonAtomic $script:consumedApproval.path $data
    $script:consumedApproval = $null
}

# Confirmation before the first write: approval file when given, otherwise the typed vault name in a console.
function Confirm-Write([string]$Action, [string]$Id, [string]$Binding) {
    if ($ApprovalFile) { return (Use-ApprovalFile $Action $Id $Binding) }
    if (-not (Test-ConsoleAvailable)) {
        Add-Error 'E_NOT_APPROVED' 'No console for the typed confirmation and no -ApprovalFile; nothing written. A person must run scripts\bridge-approve.ps1 in a console first.' 'confirmation'
        return $null
    }
    $confirmation = Read-Confirmation
    if ([string]$confirmation -cne $ExpectedVaultName) {
        $verb = if ($Action -ceq 'apply') { 'written' } else { 'removed' }
        Add-Error 'E_VAULT_NOT_ALLOWED' "Typed confirmation did not match testVault exactly; nothing $verb." 'confirmation'
        return $null
    }
    return [ordered]@{ method = 'typedConfirmation'; typedConfirmation = $true; at = [DateTime]::UtcNow.ToString('o') }
}

function Get-Aliases($Admin) {
    return @(([string]$Admin.SemanticAliases.Value -split ';') |
        ForEach-Object { Normalize-BridgeName $_ } | Where-Object { $_ -ne '' } | Sort-Object)
}

function Get-EntryAlias($Entry) {
    if ($null -ne $Entry -and $Entry.Contains('alias')) { return (Normalize-BridgeName ([string]$Entry.alias)) }
    return ''
}

function ConvertTo-PlanGuid([string]$Id) {
    $parsed = [guid]::Empty
    if (-not [guid]::TryParse($Id, [ref]$parsed)) { throw (New-BridgeError 'E_PLAN_STALE' 'A plan GUID is required.') }
    return $parsed.ToString()
}

function Get-StoredPlan([string]$Id) {
    $guid = ConvertTo-PlanGuid $Id
    $path = Join-Path $PlanDirectory "$guid.json"
    if (-not (Test-Path -LiteralPath $path)) { throw (New-BridgeError 'E_PLAN_STALE' "Plan '$guid' was not found.") }
    $plan = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    if ([string]$plan.planId -ine $guid) { throw (New-BridgeError 'E_PLAN_STALE' 'Plan ID does not match its filename.') }
    return $plan
}

function Get-JournalPath([string]$Id) {
    return Join-Path $JournalDirectory "$(ConvertTo-PlanGuid $Id).json"
}

function Get-Journal([string]$Id) {
    $path = Get-JournalPath $Id
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $journal = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    $journal.entries = [System.Collections.Generic.List[object]]@($journal.entries | Where-Object { $null -ne $_ })
    return $journal
}

function Save-Journal($Journal) {
    [void](New-Item -ItemType Directory -Path $JournalDirectory -Force)
    $path = Get-JournalPath $Journal.planId
    $temp = "$path.tmp"
    $Journal | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $temp -Encoding utf8NoBOM
    Move-Item -LiteralPath $temp -Destination $path -Force
    return $path
}

function Add-JournalEntry($Journal, [string]$Kind, [string]$Key, [string]$Name, [int]$VaultId, [bool]$CanRollback, [hashtable]$Extra = @{}) {
    $entry = [ordered]@{
        seq = $Journal.entries.Count + 1; kind = $Kind; key = $Key; name = $Name; vaultId = $VaultId
        rollback = $CanRollback; timestamp = [DateTime]::UtcNow.ToString('o')
    }
    foreach ($field in $Extra.Keys) { $entry[$field] = $Extra[$field] }
    $Journal.entries.Add($entry)
    return $entry
}

function Test-PlanTarget($Plan) {
    $guid = [guid]::Empty
    if ([string]$Plan.target.vaultName -cne $ExpectedVaultName -or
        -not (Test-BoundVaultGuid ([string]$Plan.target.vaultGuid))) {
        Add-Error 'E_VAULT_NOT_ALLOWED' "The plan target must be $ExpectedVaultName with its recorded GUID." 'plan.target'
        return $false
    }
    return $true
}

function Test-ConnectedVault($Vault, [string]$Where) {
    $guid = [guid]::Empty
    if ($null -eq $Vault -or [string]$Vault.Name -cne $ExpectedVaultName -or
        -not (Test-BoundVaultGuid ([string]$Vault.GetGUID()))) {
        Add-Error 'E_VAULT_NOT_ALLOWED' 'Connected vault name or GUID does not match.' $Where
        return $false
    }
    return $true
}

function Invoke-PlanVerify([string]$Id) {
    $planner = Join-Path $PSScriptRoot 'bridge-plan.ps1'
    $output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -File $planner -Verify $Id -Json
    $verification = ($output -join "`n") | ConvertFrom-Json -AsHashtable
    if ($verification -isnot [System.Collections.IDictionary] -or -not $verification.Contains('ok')) {
        throw (New-BridgeError 'E_API' 'Plan verification returned an invalid result.')
    }
    return $verification
}

function Get-PlanBlueprint($Plan) {
    $path = [string]$Plan.blueprintPath
    if (-not $path -or -not (Test-Path -LiteralPath $path)) {
        Add-Error 'E_PLAN_STALE' 'The plan blueprint file is missing.' 'blueprint'
        return $null
    }
    $text = [IO.File]::ReadAllText($path)
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($path))).ToLowerInvariant()
    if ($hash -cne [string]$Plan.blueprintSha256) {
        Add-Error 'E_PLAN_STALE' 'Blueprint checksum changed since the plan was made.' 'blueprint'
        return $null
    }
    return ($text | ConvertFrom-Json -AsHashtable)
}

function Test-ApplyGates($Plan, $Blueprint, $Verification) {
    if (-not [bool]$Verification.ok) {
        $stale = @($Verification.errors | Where-Object { $null -ne $_ })
        if ($stale.Count -eq 0) { Add-Error 'E_PLAN_STALE' 'Plan verification failed.' 'plan' }
        foreach ($errorItem in $stale) { Add-Error ([string]$errorItem.code) ([string]$errorItem.message) ([string]$errorItem.where) }
    }
    $conflicts = @($Plan.items | Where-Object { $_.action -ceq 'refuse' }).Count
    if ($conflicts -gt 0 -or [int]$Plan.summary.conflict -gt 0) {
        Add-Error 'E_DIFFERS' "The plan has $([Math]::Max($conflicts, [int]$Plan.summary.conflict)) conflict(s); apply refused." 'plan.items'
    }
    if (-not [bool]$Plan.designApproved -or $null -eq $Blueprint -or -not [bool]$Blueprint.approval.design) {
        Add-Error 'E_NOT_APPROVED' 'Design approval is not true; apply refused.' 'approval.design'
    }
    $allowedKinds = @($SupportedKinds)
    if ($ProvisioningProfile -ceq 'PersonGroup' -and $null -eq (Test-PersonGroupPlanShape $Plan)) {
        $allowedKinds += 'userGroup'
    }
    if (Test-NotificationGroupPlanScope $Plan $Blueprint) { $allowedKinds += 'userGroup' }
    foreach ($item in @($Plan.items | Where-Object { $_.action -ceq 'create' -and $allowedKinds -cnotcontains $_.kind })) {
        Add-Error 'E_UNSUPPORTED' "Create of $($item.kind) is not supported." "$($item.kind).$($item.key)"
    }
    if ($null -ne $Blueprint) {
        Test-WorkflowScope $Plan $Blueprint
        Test-ClassScope $Plan $Blueprint
        Test-ImplicitClassScope $Plan $Blueprint
    }
}

# 8d scope: a class is written with object type, name, alias, associated properties (required flag) and
# workflow (forced flag). Anything else on a class or an association is refused.
function Test-ClassScope($Plan, $Blueprint) {
    $allowedClass = @('name', 'alias', 'mode', 'objectType', 'properties', 'workflow', 'workflowMode', 'source', 'evidence')
    # Step 17l: inside the exact automatic-value spike scope, a class may name its name property.
    if (Test-AutoValuePlanScope $Plan $Blueprint) { $allowedClass += 'nameProperty' }
    $allowedAssociation = @('name', 'required', 'mode')
    foreach ($class in @($Blueprint.classes)) {
        $key = [string]$class.name
        $item = @($Plan.items | Where-Object { $_.kind -ceq 'class' -and $_.key -ceq $key -and $_.action -cne 'implicit' })
        if ($item.Count -ne 1 -or $item[0].action -cne 'create') { continue }
        foreach ($field in @($class.Keys)) {
            if ($allowedClass -cnotcontains $field) {
                Add-Error 'E_UNSUPPORTED' "Field '$field' on a class is outside the 8d scope (object type, name, alias, properties with required, workflow with forced)." "class.$key"
            }
        }
        $mode = if ($class.Contains('workflowMode')) { [string]$class.workflowMode } else { 'default' }
        $hasWorkflow = $class.Contains('workflow') -and $null -ne $class.workflow -and ([string]$class.workflow).Trim()
        if ($mode -cnotin @('default', 'forced')) { Add-Error 'E_UNSUPPORTED' "workflowMode '$mode' is not supported." "class.$key" }
        if ($mode -ceq 'forced' -and -not $hasWorkflow) { Add-Error 'E_UNSUPPORTED' 'workflowMode forced needs a workflow.' "class.$key" }
        $seen = @{}
        foreach ($association in @($class.properties)) {
            $name = ([string]$association.name).Trim()
            foreach ($field in @($association.Keys)) {
                if ($allowedAssociation -cnotcontains $field) {
                    Add-Error 'E_UNSUPPORTED' "Field '$field' on a class property is outside the 8d scope (name, required)." "class.$key.$name"
                }
            }
            if ($name -ieq $NamePropertyName) {
                Add-Error 'E_UNSUPPORTED' "'$NamePropertyName' is the class name property; the bridge adds it (required) and it must not be listed." "class.$key.$name"
            }
            if ($seen.ContainsKey($name.ToLowerInvariant())) { Add-Error 'E_UNSUPPORTED' "Property '$name' is listed twice." "class.$key.$name" }
            $seen[$name.ToLowerInvariant()] = $true
        }
    }
}

function Test-ImplicitClassScope($Plan, $Blueprint) {
    $allowedType = @('name', 'plural', 'alias', 'mode', 'implicitClassProperties', 'source', 'evidence')
    $allowedAssociation = @('name', 'required')
    foreach ($type in @($Blueprint.objectTypes)) {
        if ($type -isnot [System.Collections.IDictionary] -or -not $type.Contains('implicitClassProperties')) { continue }
        $associations = $type['implicitClassProperties']
        if ($associations -isnot [array]) {
            Add-Error 'E_SCHEMA' 'implicitClassProperties must be an array.' "objectType.$($type.name).implicitClassProperties"
            continue
        }
        if ($associations.Count -eq 0) { continue }
        $key = [string]$type.name
        foreach ($field in @($type.Keys)) {
            if ($allowedType -cnotcontains $field) {
                Add-Error 'E_UNSUPPORTED' "Field '$field' on an object type with implicit-class properties is outside the supported scope." "objectType.$key"
            }
        }
        foreach ($association in $associations) {
            if ($association -isnot [System.Collections.IDictionary]) {
                Add-Error 'E_SCHEMA' 'Each implicitClassProperties entry must be an object.' "objectType.$key.implicitClassProperties"
                continue
            }
            $propertyName = Normalize-BridgeName ([string]$association.name)
            foreach ($field in @($association.Keys)) {
                if ($allowedAssociation -cnotcontains $field) {
                    Add-Error 'E_UNSUPPORTED' "Field '$field' on an implicit-class property is outside the supported scope (name, required)." "objectType.$key.implicitClassProperties.$propertyName"
                }
            }
            $propertyItem = @($Plan.items | Where-Object { $_.kind -ceq 'propertyDef' -and $_.key -ceq $propertyName })
            if ($propertyItem.Count -ne 1 -or $propertyItem[0].action -cnotin @('create', 'reuse')) {
                Add-Error 'E_MISSING_DEPENDENCY' "Declared property '$propertyName' is not resolved by the plan." "objectType.$key.implicitClassProperties.$propertyName"
            }
        }
    }
}

# 8c scope: workflows, states and manual transitions (name, from, to) only, with the D52 Step 15a
# send-notification action. Automatic transitions, criteria and triggers remain outside scope.
function Test-WorkflowScope($Plan, $Blueprint) {
    $allowed = @{
        workflow = @('name', 'alias', 'mode', 'states', 'transitions', 'entryTransition', 'source', 'evidence')
        state = @('id', 'name', 'alias', 'mode', 'x', 'y', 'source', 'evidence', 'actions')
        transition = @('from', 'to', 'name', 'mode', 'source', 'evidence', 'automatic')
    }
    $permissionChildren = @(
        foreach ($workflow in @($Blueprint.workflows)) {
            if ($workflow -isnot [System.Collections.IDictionary]) { continue }
            foreach ($child in @($workflow.states) + @($workflow.transitions)) {
                if ($child -is [System.Collections.IDictionary] -and $child.Contains('permissions')) { $child }
            }
        }
    )
    if ($permissionChildren.Count -gt 0 -and (Test-PermissionPlanScope $Plan $Blueprint)) {
        $allowed.state += 'permissions'
        $allowed.transition += 'permissions'
    }
    # Step 17g: inside the exact criteria spike scope, transitions may carry permissions or one criterion.
    $criteriaScope = Test-TransitionCriteriaPlanScope $Plan $Blueprint
    if ($criteriaScope) { $allowed.transition += @('permissions', 'condition') }
    # Step 17h: inside the exact precondition spike scope, states may carry preconditions.
    if (Test-PreconditionPlanScope $Plan $Blueprint) { $allowed.state += 'preconditions' }
    # Step 17i: inside the exact assignment spike scope, a transition may carry the assignment trigger.
    $assignmentScope = Test-AssignmentPlanScope $Plan $Blueprint
    if ($assignmentScope) { $allowed.transition += 'condition' }
    # Step 17j: inside the exact date-criteria spike scope, transitions may carry a days-to criterion.
    $dateScope = Test-DateCriteriaPlanScope $Plan $Blueprint
    if ($dateScope) { $allowed.transition += 'condition' }
    foreach ($workflow in @($Blueprint.workflows)) {
        $wfName = [string]$workflow.name
        $wfItem = @($Plan.items | Where-Object { $_.kind -ceq 'workflow' -and $_.key -ceq $wfName -and $_.action -cne 'implicit' })
        $wfCreated = $wfItem.Count -eq 1 -and $wfItem[0].action -ceq 'create'
        $children = @(@($workflow.states | ForEach-Object { [pscustomobject]@{ kind = 'state'; entry = $_ } }) +
            @($workflow.transitions | ForEach-Object { [pscustomobject]@{ kind = 'transition'; entry = $_ } }))
        if ($workflow -is [System.Collections.IDictionary] -and $workflow.Contains('entryTransition')) {
            $children += [pscustomobject]@{ kind = 'transition'; entry = $workflow.entryTransition }
        }
        $anyCreate = $wfCreated
        foreach ($child in $children) {
            $key = "$wfName/$($child.entry.name)"
            $childItem = @($Plan.items | Where-Object { $_.kind -ceq $child.kind -and $_.key -ceq $key })
            if ($childItem.Count -ne 1 -or $childItem[0].action -cne 'create') { continue }
            $anyCreate = $true
            if (-not $wfCreated) {
                Add-Error 'E_UNSUPPORTED' "Adding a $($child.kind) to an existing workflow changes an item the bridge did not create; not supported in 8c." "$($child.kind).$key"
            }
        }
        if (-not $anyCreate) { continue }
        $checks = @([pscustomobject]@{ kind = 'workflow'; key = $wfName; entry = $workflow }) +
            @($children | ForEach-Object { [pscustomobject]@{ kind = $_.kind; key = "$wfName/$($_.entry.name)"; entry = $_.entry } })
        foreach ($check in $checks) {
            foreach ($field in @($check.entry.Keys)) {
                if ($allowed[$check.kind] -cnotcontains $field) {
                    Add-Error 'E_UNSUPPORTED' "Field '$field' on a $($check.kind) is outside the 8c scope (workflow, state, manual transition: name, from, to)." "$($check.kind).$($check.key)"
                }
            }
            if ($check.kind -ceq 'transition' -and $check.entry.Contains('automatic') -and [bool]$check.entry.automatic -and
                -not (($criteriaScope -or $assignmentScope -or $dateScope) -and $check.entry.Contains('condition'))) {
                Add-Error 'E_UNSUPPORTED' 'Automatic transitions are not proven; only manual transitions are supported in 8c.' "transition.$($check.key)"
            }
        }
    }
}

function Get-PlanItem($Plan, [string]$Kind, [string]$Key) {
    $found = @($Plan.items | Where-Object { $_.kind -ceq $Kind -and $_.key -ceq $Key -and $_.action -cne 'implicit' })
    if ($found.Count -ne 1) { throw (New-BridgeError 'E_PLAN_STALE' "Plan item $Kind '$Key' is missing or ambiguous.") }
    return $found[0]
}

function New-Work([int]$Order, [string]$Kind, [string]$Key, $Entry, $PlanItem, [string]$Parent = '', [bool]$IsEntryTransition = $false) {
    return [pscustomobject]@{ order = $Order; kind = $Kind; key = $Key; name = ([string]$Entry.name).Trim(); entry = $Entry; planItem = $PlanItem; parent = $Parent; entryTransition = $IsEntryTransition }
}

# Apply order: value lists, values, object types, property definitions, workflows, states, transitions, classes.
function Get-WorkList($Plan, $Blueprint) {
    $Blueprint = Normalize-BridgeBlueprintNames $Blueprint
    $work = [System.Collections.Generic.List[object]]::new()
    foreach ($list in $Blueprint.valueLists) {
        $work.Add((New-Work 1 'valueList' ([string]$list.name) $list (Get-PlanItem $Plan 'valueList' ([string]$list.name))))
    }
    foreach ($list in $Blueprint.valueLists) {
        foreach ($value in $list.values) {
            $key = "$($list.name)/$($value.name)"
            $work.Add((New-Work 2 'value' $key $value (Get-PlanItem $Plan 'value' $key) $list.name.Trim()))
        }
    }
    foreach ($type in $Blueprint.objectTypes) {
        $work.Add((New-Work 3 'objectType' ([string]$type.name) $type (Get-PlanItem $Plan 'objectType' ([string]$type.name))))
    }
    foreach ($property in $Blueprint.propertyDefs) {
        $work.Add((New-Work 4 'propertyDef' ([string]$property.name) $property (Get-PlanItem $Plan 'propertyDef' ([string]$property.name))))
    }
    foreach ($type in $Blueprint.objectTypes) {
        if ($type -isnot [System.Collections.IDictionary] -or -not $type.Contains('implicitClassProperties')) { continue }
        $associations = $type['implicitClassProperties']
        if ($associations -isnot [array]) {
            throw (New-BridgeError 'E_SCHEMA' 'implicitClassProperties must be an array.')
        }
        foreach ($association in $associations) {
            if ($association -isnot [System.Collections.IDictionary]) {
                throw (New-BridgeError 'E_SCHEMA' 'Each implicitClassProperties entry must be an object.')
            }
            $key = "$($type.name)/$($association.name)"
            $work.Add((New-Work 5 'implicitClassAssociation' $key $association (Get-PlanItem $Plan 'implicitClassAssociation' $key) $type.name.Trim()))
        }
    }
    foreach ($declaration in @($Blueprint.usersAndGroups)) {
        if ($declaration -isnot [System.Collections.IDictionary]) { continue }
        $groupName = Normalize-BridgeName ([string]$declaration.group)
        $groupEntry = [ordered]@{ name = $groupName }
        $work.Add((New-Work 5 'userGroup' $groupName $groupEntry (Get-PlanItem $Plan 'userGroup' $groupName)))
    }
    foreach ($workflow in $Blueprint.workflows) {
        $work.Add((New-Work 6 'workflow' ([string]$workflow.name) $workflow (Get-PlanItem $Plan 'workflow' ([string]$workflow.name))))
    }
    foreach ($workflow in $Blueprint.workflows) {
        foreach ($state in $workflow.states) {
            $key = "$($workflow.name)/$($state.name)"
            $work.Add((New-Work 7 'state' $key $state (Get-PlanItem $Plan 'state' $key) $workflow.name.Trim()))
        }
    }
    foreach ($workflow in $Blueprint.workflows) {
        foreach ($transition in $workflow.transitions) {
            $key = "$($workflow.name)/$($transition.name)"
            $work.Add((New-Work 8 'transition' $key $transition (Get-PlanItem $Plan 'transition' $key) $workflow.name.Trim()))
        }
        if ($workflow -is [System.Collections.IDictionary] -and $workflow.Contains('entryTransition')) {
            $entry = $workflow.entryTransition
            if ($entry -isnot [System.Collections.IDictionary]) {
                throw (New-BridgeError 'E_ENTRY_TRANSITION_INVALID' 'entryTransition must be an object with name and to fields.')
            }
            $targetKey = Get-BridgeNameKey ([string]$entry.to)
            $targets = @($workflow.states | Where-Object { (Get-BridgeNameKey ([string]$_.name)) -ceq $targetKey })
            if ($targets.Count -ne 1) {
                throw (New-BridgeError 'E_ENTRY_TRANSITION_INVALID' "Entry transition target '$($entry.to)' is not a unique state in workflow '$($workflow.name)'.")
            }
            $entryWork = [ordered]@{
                name = [string]$entry.name
                from = [int]$EntryTransitionNoStateIdUnverified
                to = [string]$targets[0].id
            }
            $key = "$($workflow.name)/$($entry.name)"
            $work.Add((New-Work 8 'transition' $key $entryWork (Get-PlanItem $Plan 'transition' $key) $workflow.name.Trim() $true))
        }
    }
    foreach ($class in $Blueprint.classes) {
        $work.Add((New-Work 9 'class' ([string]$class.name) $class (Get-PlanItem $Plan 'class' ([string]$class.name))))
    }
    # Step 17k: views last, after everything they refer to.
    foreach ($view in @($Blueprint.views | Where-Object { $null -ne $_ })) {
        $work.Add((New-Work 10 'view' ([string]$view.name) $view (Get-PlanItem $Plan 'view' ([string]$view.name))))
    }
    return $work
}

$ChildKinds = @('value', 'state', 'transition')

function Get-KnownIds($Work, $Journal) {
    $ids = @{}
    foreach ($w in $Work) {
        if ($ChildKinds -cnotcontains $w.kind -and
            ($w.planItem.action -ceq 'reuse' -or ($w.kind -ceq 'userGroup' -and $w.planItem.action -ceq 'skip')) -and
            $w.planItem.Contains('vaultId')) {
            $ids["$($w.kind):$($w.name)"] = [int]$w.planItem.vaultId
        }
    }
    if ($null -ne $Journal) {
        foreach ($entry in $Journal.entries) {
            if ($entry.rollback -and $ChildKinds -cnotcontains $entry.kind) { $ids["$($entry.kind):$($entry.name)"] = [int]$entry.vaultId }
        }
    }
    return $ids
}

function New-WorkflowNotificationComObject([string]$TypeName) {
    $assemblyPath = Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\IngestionPropertyDeploy\Interop.MFilesAPI.dll')
    $assembly = [Reflection.Assembly]::LoadFrom($assemblyPath.ProviderPath)
    # Unary comma: an empty COM collection (UserOrUserGroupIDsClass) would otherwise unroll to $null.
    # Write-Output -NoEnumerate is not used: in PowerShell 7 it wraps the object in a List.
    return , ([Activator]::CreateInstance($assembly.GetType("MFilesAPI.$TypeName", $true)))
}

function New-WorkflowPermissionAcl($Permissions) {
    if ($Permissions -isnot [array] -or $Permissions.Count -eq 0) {
        throw (New-BridgeError 'E_PERMISSION_GUARD_CLOSED' 'Permission entries are missing or malformed.')
    }
    $assemblyPath = Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\IngestionPropertyDeploy\Interop.MFilesAPI.dll')
    $assembly = [Reflection.Assembly]::LoadFrom($assemblyPath.ProviderPath)
    $enumType = $assembly.GetType('MFilesAPI.MFPermission', $true)
    $acl = New-WorkflowNotificationComObject 'AccessControlListClass'
    $component = New-WorkflowNotificationComObject 'AccessControlListComponentClass'
    $entries = New-WorkflowNotificationComObject 'AccessControlEntryContainerClass'
    foreach ($permission in $Permissions) {
        $key = New-WorkflowNotificationComObject 'AccessControlEntryKeyClass'
        $key.SetUserOrGroupID([int]$permission.vaultId, $true)
        $data = New-WorkflowNotificationComObject 'AccessControlEntryDataClass'
        $data.SetAllPermissions([Enum]::Parse($enumType, 'MFPermissionNotSet'))
        $data.ReadPermission = [Enum]::Parse($enumType, "MFPermission$($permission.read)")
        $data.EditPermission = [Enum]::Parse($enumType, "MFPermission$($permission.edit)")
        $data.DeletePermission = [Enum]::Parse($enumType, "MFPermission$($permission.delete)")
        $data.ChangePermissionsPermission = [Enum]::Parse($enumType, "MFPermission$($permission.changePermissions)")
        $entries.Add($key, $data)
    }
    $component.AccessControlEntries = $entries
    $acl.CustomComponent = $component
    # Server acceptance and effective permissions are not verified.
    return ,$acl
}

function Get-WorkflowPermissionSnapshot($Acl) {
    if ($null -eq $Acl -or $null -eq $Acl.CustomComponent -or
        $null -eq $Acl.CustomComponent.AccessControlEntries) {
        throw (New-BridgeError 'E_READBACK' 'Permission ACL is unavailable.')
    }
    $entries = $Acl.CustomComponent.AccessControlEntries
    $keys = $entries.GetKeys()
    if ($null -eq $keys) { throw (New-BridgeError 'E_READBACK' 'Permission ACL keys are unavailable.') }
    $resultEntries = [System.Collections.Generic.List[object]]::new()
    foreach ($key in $keys) {
        if ($null -eq $key -or $key.IsPseudoUser -or -not $key.IsGroup) {
            throw (New-BridgeError 'E_READBACK' 'Permission ACL has an unsupported principal.')
        }
        $data = $entries.At($key)
        if ($null -eq $data) { throw (New-BridgeError 'E_READBACK' 'Permission ACL entry is unavailable.') }
        $resultEntries.Add([ordered]@{
            vaultId = [int]$key.UserOrGroupID
            read = [int]$data.ReadPermission; edit = [int]$data.EditPermission
            delete = [int]$data.DeletePermission; changePermissions = [int]$data.ChangePermissionsPermission
        })
    }
    return ,@($resultEntries)
}

function Test-WorkflowPermissionReadback($Acl, $Expected) {
    if ($Expected -isnot [array] -or $Expected.Count -eq 0) { return 'journal permissions are malformed' }
    $actual = Get-WorkflowPermissionSnapshot $Acl
    if ($actual.Count -ne $Expected.Count) { return 'permission entry count differs' }
    $values = @{ Deny = 0; Allow = 1; NotSet = 2 }
    $seen = @{}
    foreach ($entry in $Expected) {
        if ($entry -isnot [System.Collections.IDictionary] -or -not $entry.Contains('vaultId')) {
            return 'journal permission entry is malformed'
        }
        if ([int]$entry.vaultId -le 0 -or $seen.ContainsKey([int]$entry.vaultId)) { return 'journal permission principal is invalid or duplicated' }
        $seen[[int]$entry.vaultId] = $true
        $matches = @($actual | Where-Object { $_.vaultId -eq [int]$entry.vaultId })
        if ($matches.Count -ne 1) { return 'permission principal differs' }
        foreach ($field in @('read', 'edit', 'delete', 'changePermissions')) {
            if (-not $values.ContainsKey([string]$entry[$field]) -or $matches[0][$field] -ne $values[[string]$entry[$field]]) {
                return "permission $field differs"
            }
        }
    }
    return ''
}

function Get-StateNotificationSnapshot($State) {
    $enabled = [bool]$State.ActionSendNotification
    $definition = $State.ActionSendNotificationDefinition
    $recipients = @()
    if ($enabled -and $null -ne $definition -and $null -ne $definition.Recipients) {
        $recipients = @($definition.Recipients | ForEach-Object {
            $recipientType = switch ([int]$_.UserOrGroupType) {
                1 { 'user' }
                2 { 'group' }
                default { 'unknown' }
            }
            [ordered]@{ recipientType = $recipientType; vaultId = [int]$_.UserOrGroupID }
        })
    }
    return [pscustomobject]@{
        enabled = $enabled
        subject = if ($enabled -and $null -ne $definition) { [string]$definition.Subject } else { '' }
        message = if ($enabled -and $null -ne $definition) { [string]$definition.Message } else { '' }
        recipients = @($recipients)
    }
}

function Set-WorkflowStateNotification($Vault, [int]$WorkflowId, [string]$StateName, $Notification) {
    $admin = $Vault.WorkflowOperations.GetWorkflowAdmin($WorkflowId)
    $states = @($admin.States | Where-Object {
        Test-BridgeNameEqual ([string]$_.Name) $StateName
    })
    if ($states.Count -ne 1) {
        throw (New-BridgeError 'E_NAME_CHECK' "State '$StateName' was not found exactly once in workflow '$($admin.Workflow.Name)'.")
    }
    if ([bool]$states[0].ActionSendNotification) {
        throw (New-BridgeError 'E_PLAN_STALE' "State '$StateName' already has a send-notification action.")
    }
    $assemblyPath = Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\IngestionPropertyDeploy\Interop.MFilesAPI.dll')
    $assembly = [Reflection.Assembly]::LoadFrom($assemblyPath.ProviderPath)
    $definition = New-WorkflowNotificationComObject 'ActionSendNotificationClass'
    $definition.Subject = [string]$Notification.subject
    $definition.Message = [string]$Notification.message
    $recipients = New-WorkflowNotificationComObject 'UserOrUserGroupIDsClass'
    $enumType = $assembly.GetType('MFilesAPI.MFUserOrUserGroupType', $true)
    foreach ($recipientPlan in @($Notification.recipients)) {
        $recipientId = [int]$recipientPlan.vaultId
        if ($recipientId -le 0) { throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Recipient '$($recipientPlan.name)' has no resolved vault identity.") }
        $enumName = switch ([string]$recipientPlan.recipientType) {
            'user' { 'MFUserOrUserGroupTypeUserAccount' }
            'group' { 'MFUserOrUserGroupTypeUserGroup' }
            default { '' }
        }
        if (-not $enumName) {
            throw (New-BridgeError 'E_UNSUPPORTED' "Recipient type for '$($recipientPlan.name)' is not supported.")
        }
        $recipient = New-WorkflowNotificationComObject 'UserOrUserGroupIDClass'
        $recipient.UserOrGroupType = [Enum]::Parse($enumType, $enumName)
        $recipient.UserOrGroupID = $recipientId
        $recipients.Add(-1, $recipient)
    }
    $definition.Recipients = $recipients
    $states[0].ActionSendNotificationDefinition = $definition
    $states[0].ActionSendNotification = $true
    [void]$Vault.WorkflowOperations.UpdateWorkflowAdmin($admin)
}

# Step 17f (PRD D52): the planned "Set permissions" action of one state, checked against the blueprint.
function Get-ResolvedStateSetPermissions($Work) {
    $actions = @($Work.entry.actions | Where-Object { $_ -is [System.Collections.IDictionary] -and $_['type'] -ceq 'setPermissions' })
    $planned = $null
    if ($Work.planItem -is [System.Collections.IDictionary] -and $Work.planItem.Contains('setPermissions')) { $planned = $Work.planItem.setPermissions }
    if ($actions.Count -eq 0 -and $null -eq $planned) { return $null }
    if ($actions.Count -ne 1 -or $planned -isnot [System.Collections.IDictionary] -or $planned.permissions -isnot [array]) {
        throw (New-BridgeError 'E_PLAN_STALE' "Set-permissions plan for state '$($Work.key)' does not match the blueprint.")
    }
    $blueprintPermissions = @($actions[0].permissions)
    if ($blueprintPermissions.Count -eq 0 -or $blueprintPermissions.Count -ne $planned.permissions.Count) {
        throw (New-BridgeError 'E_PLAN_STALE' "Set-permissions entries for state '$($Work.key)' do not match the plan.")
    }
    $discard = $actions[0].Contains('discardAutomaticPermissions') -and [bool]$actions[0].discardAutomaticPermissions
    if ($planned.discardAutomaticPermissions -isnot [bool] -or $planned.discardAutomaticPermissions -ne $discard) {
        throw (New-BridgeError 'E_PLAN_STALE' "Set-permissions discard flag for state '$($Work.key)' does not match the plan.")
    }
    $resolved = [System.Collections.Generic.List[object]]::new()
    foreach ($permission in $blueprintPermissions) {
        $name = Normalize-BridgeName ([string]$permission.group)
        $match = @($planned.permissions | Where-Object { $_ -is [System.Collections.IDictionary] -and (Test-BridgeNameEqual ([string]$_.group) $name) })
        if ($match.Count -ne 1 -or [int]$match[0].vaultId -le 0) {
            throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Set-permissions group '$name' has no resolved vault identity.")
        }
        foreach ($field in @('read', 'edit', 'delete', 'changePermissions')) {
            if ([string]$match[0][$field] -cne [string]$permission[$field]) {
                throw (New-BridgeError 'E_PLAN_STALE' "Set-permissions $field for group '$name' does not match the plan.")
            }
        }
        $resolved.Add([ordered]@{
            group = $name; vaultId = [int]$match[0].vaultId
            read = [string]$permission.read; edit = [string]$permission.edit
            delete = [string]$permission.delete; changePermissions = [string]$permission.changePermissions
        })
    }
    return [ordered]@{ type = 'setPermissions'; permissions = @($resolved); discardAutomaticPermissions = $discard }
}

# Written after the state exists, in its own workflow update (the proven Step 15a notification pattern).
function Set-WorkflowStateSetPermissions($Vault, [int]$WorkflowId, [string]$StateName, $Action) {
    Assert-SetPermissionsApplyGuard $script:setPermissionsScopePlan $script:setPermissionsScopeBlueprint
    $admin = $Vault.WorkflowOperations.GetWorkflowAdmin($WorkflowId)
    $states = @($admin.States | Where-Object { Test-BridgeNameEqual ([string]$_.Name) $StateName })
    if ($states.Count -ne 1) {
        throw (New-BridgeError 'E_NAME_CHECK' "State '$StateName' was not found exactly once in workflow '$($admin.Workflow.Name)'.")
    }
    $state = $states[0]
    if ([bool]$state.ActionSetPermissions) {
        throw (New-BridgeError 'E_PLAN_STALE' "State '$StateName' already has a set-permissions action.")
    }
    $definition = New-WorkflowNotificationComObject 'ActionSetPermissionsClass'
    $definition.Permissions = New-WorkflowPermissionAcl @($Action.permissions)
    $definition.DiscardsAutomaticPermissions = [bool]$Action.discardAutomaticPermissions
    $state.ActionSetPermissionsDetailedDefinition = $definition
    $state.ActionSetPermissions = $true
    [void]$Vault.WorkflowOperations.UpdateWorkflowAdmin($admin)
}

# Readback of the action from the server. Every COM value is taken by direct assignment (Step 17e-fix).
function Test-StateSetPermissionsReadback($Vault, [int]$WorkflowId, [int]$StateId, $Entry, $SetActions) {
    if (@($SetActions).Count -ne 1 -or -not $Entry.Contains('setPermissions') -or $Entry.setPermissions -isnot [System.Collections.IDictionary]) {
        return 'blueprint and journal set-permissions actions differ'
    }
    $journalAction = $Entry.setPermissions
    $blueprintAction = @($SetActions)[0]
    $journalPermissions = @($journalAction.permissions | Where-Object { $null -ne $_ })
    if (@($blueprintAction.permissions).Count -ne $journalPermissions.Count) { return 'blueprint and journal set-permissions entries differ' }
    foreach ($permission in @($blueprintAction.permissions)) {
        $match = @($journalPermissions | Where-Object { $_ -is [System.Collections.IDictionary] -and (Test-BridgeNameEqual ([string]$_.group) ([string]$permission.group)) })
        if ($match.Count -ne 1) { return 'blueprint and journal set-permissions principals differ' }
        foreach ($field in @('read', 'edit', 'delete', 'changePermissions')) {
            if ([string]$match[0][$field] -cne [string]$permission[$field]) { return 'blueprint and journal set-permissions values differ' }
        }
    }
    $blueprintDiscard = $blueprintAction.Contains('discardAutomaticPermissions') -and [bool]$blueprintAction.discardAutomaticPermissions
    if ([bool]$journalAction.discardAutomaticPermissions -ne $blueprintDiscard) { return 'blueprint and journal discard flags differ' }
    $admin = $Vault.WorkflowOperations.GetWorkflowAdmin($WorkflowId)
    $states = @($admin.States | Where-Object { [int]$_.ID -eq $StateId })
    if ($states.Count -ne 1) { return 'state not found for set-permissions readback' }
    $state = $states[0]
    if (-not [bool]$state.ActionSetPermissions) { return 'set-permissions action is disabled' }
    $definition = $null
    $definition = $state.ActionSetPermissionsDetailedDefinition
    if ($null -eq $definition) { return 'set-permissions definition is unavailable' }
    if ([bool]$definition.DiscardsAutomaticPermissions -ne [bool]$journalAction.discardAutomaticPermissions) {
        return 'set-permissions discard flag differs'
    }
    $acl = $null
    $acl = $definition.Permissions
    $reason = Test-WorkflowPermissionReadback $acl $journalPermissions
    if ($reason) { return "set-permissions $reason" }
    # Record, without judging, what the older simple definition holds after the detailed one was written.
    $observation = [ordered]@{ question = 'set-permissions simple definition'; stateId = $StateId }
    try {
        $simple = $null
        $simple = $state.ActionSetPermissionsDefinition
        $observation.entries = @(Get-WorkflowPermissionSnapshot $simple)
    } catch { $observation.error = ([string]$_.Exception.Message).Substring(0, [Math]::Min(120, ([string]$_.Exception.Message).Length)) }
    $result.observations.Add($observation)
    return ''
}

function Get-ResolvedWorkflowNotification($Work, $Ids) {
    # Step 17f: set-permissions actions are resolved by Get-ResolvedStateSetPermissions.
    $actions = @($Work.entry.actions | Where-Object { $null -ne $_ -and -not ($_ -is [System.Collections.IDictionary] -and $_['type'] -cin @('setPermissions', 'createAssignment')) })
    $plannedActions = @($Work.planItem.notificationActions | Where-Object { $null -ne $_ })
    if ($actions.Count -eq 0 -and $plannedActions.Count -eq 0) { return $null }
    if ($actions.Count -ne 1 -or $plannedActions.Count -ne 1 -or
        $actions[0].type -cne 'notification' -or $plannedActions[0].type -cne 'notification' -or
        [string]$actions[0].subject -cne [string]$plannedActions[0].subject -or
        [string]$actions[0].message -cne [string]$plannedActions[0].message) {
        throw (New-BridgeError 'E_PLAN_STALE' "Notification plan for state '$($Work.key)' does not match the blueprint.")
    }
    $blueprintRecipients = @($actions[0].recipients | ForEach-Object { Normalize-BridgeName ([string]$_) })
    $plannedRecipients = @($plannedActions[0].recipients)
    if ($blueprintRecipients.Count -ne $plannedRecipients.Count) {
        throw (New-BridgeError 'E_PLAN_STALE' "Notification recipients for state '$($Work.key)' do not match the plan.")
    }
    $recipients = [System.Collections.Generic.List[object]]::new()
    foreach ($plannedRecipient in $plannedRecipients) {
        $name = Normalize-BridgeName ([string]$plannedRecipient.name)
        if (@($blueprintRecipients | Where-Object { Test-BridgeNameEqual $_ $name }).Count -ne 1) {
            throw (New-BridgeError 'E_PLAN_STALE' "Notification recipient '$name' does not match the blueprint.")
        }
        $recipientId = if ($plannedRecipient.Contains('vaultId')) {
            [int]$plannedRecipient.vaultId
        } elseif ($plannedRecipient.recipientType -ceq 'group' -and $Ids.ContainsKey("userGroup:$name")) {
            [int]$Ids["userGroup:$name"]
        } else { 0 }
        if ($recipientId -le 0) {
            throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Recipient '$name' has no resolved vault identity.")
        }
        $recipients.Add([ordered]@{
            name = $name; recipientType = [string]$plannedRecipient.recipientType; vaultId = $recipientId
        })
    }
    return [ordered]@{
        type = 'notification'
        subject = [string]$plannedActions[0].subject
        message = [string]$plannedActions[0].message
        recipients = @($recipients)
    }
}

# Workflow snapshot by ID: states and transitions with IDs. Reads the workflow admin only, never built-in list items.
function Get-WorkflowSnapshot($Vault, [int]$Id) {
    $found = @($Vault.WorkflowOperations.GetWorkflowsAdmin() | Where-Object { [int]$_.Workflow.ID -eq $Id })
    if ($found.Count -ne 1) { return $null }
    $admin = $Vault.WorkflowOperations.GetWorkflowAdmin($Id)
    return [pscustomobject]@{
        id = $Id; name = [string]$admin.Workflow.Name; aliases = @(Get-Aliases $admin)
        states = @($admin.States | ForEach-Object {
            [pscustomobject]@{
                id = [int]$_.ID; name = [string]$_.Name
                notification = Get-StateNotificationSnapshot $_
            }
        })
        transitions = @($admin.StateTransitions | ForEach-Object {
            [pscustomobject]@{ id = [int]$_.ID; name = [string]$_.Name; from = [int]$_.FromState; to = [int]$_.ToState; triggerMode = [int]$_.TriggerMode }
        })
    }
}

function Get-AllWorkflowSnapshots($Vault) {
    return @($Vault.WorkflowOperations.GetWorkflowsAdmin() | ForEach-Object { Get-WorkflowSnapshot $Vault ([int]$_.Workflow.ID) } | Where-Object { $null -ne $_ })
}

function Find-VaultMatches($Vault, [string]$Kind, [string]$Name, [string]$Alias, [int]$ListId = 0) {
    $records = switch ($Kind) {
        { $_ -in @('valueList', 'objectType') } {
            foreach ($admin in $Vault.ValueListOperations.GetValueListsAdmin()) {
                [pscustomobject]@{ id = [int]$admin.ObjectType.ID; name = [string]$admin.ObjectType.NameSingular; aliases = @(Get-Aliases $admin) }
            }
        }
        'propertyDef' {
            foreach ($admin in $Vault.PropertyDefOperations.GetPropertyDefsAdmin()) {
                [pscustomobject]@{ id = [int]$admin.PropertyDef.ID; name = [string]$admin.PropertyDef.Name; aliases = @(Get-Aliases $admin) }
            }
        }
        'value' {
            foreach ($value in $Vault.ValueListItemOperations.GetValueListItems($ListId, $true, 0)) {
                [pscustomobject]@{ id = [int]$value.ID; name = [string]$value.Name; aliases = @() }
            }
        }
        'workflow' {
            foreach ($admin in $Vault.WorkflowOperations.GetWorkflowsAdmin()) {
                [pscustomobject]@{ id = [int]$admin.Workflow.ID; name = [string]$admin.Workflow.Name; aliases = @(Get-Aliases $admin) }
            }
        }
        'userGroup' {
            foreach ($pair in $Vault.UserGroupOperations.GetUserGroupList()) {
                [pscustomobject]@{ id = [int]$pair.Key; name = [string]$pair.Name; aliases = @() }
            }
        }
        'class' {
            # Same enumeration as the planner inventory: classes per object type, names and aliases.
            foreach ($type in $Vault.ObjectTypeOperations.GetObjectTypesAdmin()) {
                foreach ($admin in $Vault.ClassOperations.GetObjectClassesAdmin([int]$type.ObjectType.ID)) {
                    [pscustomobject]@{ id = [int]$admin.ID; name = [string]$admin.Name; aliases = @(Get-Aliases $admin) }
                }
            }
        }
        'view' {
            foreach ($view in @(Get-VaultViewList $Vault)) { [pscustomobject]@{ id = $view.id; name = $view.name; aliases = @() } }
        }
        { $_ -in @('state', 'transition') } {
            # $ListId carries the workflow ID for workflow children.
            $snapshot = Get-WorkflowSnapshot $Vault $ListId
            if ($null -ne $snapshot) {
                $children = if ($Kind -ceq 'state') { $snapshot.states } else { $snapshot.transitions }
                foreach ($child in $children) { [pscustomobject]@{ id = $child.id; name = $child.name; aliases = @() } }
            }
        }
    }
    $name = Normalize-BridgeName $Name
    $alias = Normalize-BridgeName $Alias
    return @($records | Where-Object { $null -ne $_ } | Where-Object {
        (Test-BridgeNameEqual ([string]$_.name) $name -IgnoreCase) -or
        @($_.aliases | Where-Object { Test-BridgeNameEqual ([string]$_) $name -IgnoreCase }).Count -gt 0 -or
        ($alias -and ((Test-BridgeNameEqual ([string]$_.name) $alias -IgnoreCase) -or
            @($_.aliases | Where-Object { Test-BridgeNameEqual ([string]$_) $alias -IgnoreCase }).Count -gt 0))
    })
}

function Invoke-Create($Vault, $Work, [int]$ParentId, [int]$TargetId, [int]$SecondId = 0) {
    $entry = $Work.entry
    $name = Normalize-BridgeName ([string]$Work.name)
    $alias = Get-EntryAlias $entry
    switch ($Work.kind) {
        'valueList' {
            $admin = New-Object -ComObject MFilesAPI.ObjTypeAdmin
            $admin.ObjectType.NameSingular = $name
            $admin.ObjectType.NamePlural = $name
            $admin.ObjectType.RealObjectType = $false
            if ($alias) { $admin.SemanticAliases.Value = $alias }
            return [int]$Vault.ValueListOperations.AddValueListAdmin($admin).ObjectType.ID
        }
        'value' {
            $item = New-Object -ComObject MFilesAPI.ValueListItem
            $item.Name = $name
            $item.ValueListID = $ParentId
            return [int]$Vault.ValueListItemOperations.AddValueListItem($ParentId, $item, $true).ID
        }
        'objectType' {
            $admin = New-Object -ComObject MFilesAPI.ObjTypeAdmin
            $admin.ObjectType.NameSingular = $name
            $admin.ObjectType.NamePlural = Normalize-BridgeName ([string]$entry.plural)
            $admin.ObjectType.RealObjectType = $true
            $admin.ObjectType.External = $false
            $admin.ObjectType.CanHaveFiles = $false
            $admin.ObjectType.Hierarchical = $false
            if ($alias) { $admin.SemanticAliases.Value = $alias }
            return [int]$Vault.ObjectTypeOperations.AddObjectTypeAdmin($admin).ObjectType.ID
        }
        'propertyDef' {
            $admin = New-Object -ComObject MFilesAPI.PropertyDefAdmin
            $admin.PropertyDef.Name = $name
            $admin.PropertyDef.DataType = $DataTypes[[string]$entry.dataType]
            # Step 17k-fix (PRD D52 amendment, 2026-11-22): searchable like the M-Files Admin default, so views and
            # searches can use the property.
            $admin.PropertyDef.ObjectsSearchableByThisProperty = $true
            # Step 17l: automatic value only with its own switch, the accepted scope and the planned value.
            if ($entry.Contains('automaticValue')) {
                if (-not $OpenAutoValueGuard -or -not $script:autoValueScopeOpen) {
                    throw (New-BridgeError 'E_AUTO_VALUE_GUARD_CLOSED' 'Automatic-value apply requires -OpenAutoValueGuard and the exact Step 17l spike scope.')
                }
                $plannedValue = if ($Work.planItem -is [System.Collections.IDictionary]) { $Work.planItem.automaticValue } else { $null }
                if ($plannedValue -isnot [System.Collections.IDictionary] -or [string]$plannedValue.type -cne [string]$entry.automaticValue.type) {
                    throw (New-BridgeError 'E_PLAN_STALE' "Property '$($Work.key)' has no planned automatic value; nothing written.")
                }
                $automatic = New-Object -ComObject MFilesAPI.AutomaticValue
                if ([string]$plannedValue.type -ceq 'autoNumber') {
                    $admin.PropertyDef.AutomaticValueType = 3
                    $automatic.ANSIncrement = [int]$plannedValue.increment
                } else {
                    if ($null -eq $Work.PSObject.Properties['autoValueExpression']) {
                        throw (New-BridgeError 'E_PLAN_STALE' "Property '$($Work.key)' has no resolved placeholder expression; nothing written.")
                    }
                    $admin.PropertyDef.AutomaticValueType = 1
                    $automatic.CVSExpression = [string]$Work.autoValueExpression
                }
                $admin.AutomaticValue = $automatic
            }
            if ($entry.Contains('lookupTarget')) {
                $admin.PropertyDef.BasedOnValueList = $true
                $admin.PropertyDef.ValueList = $TargetId
            }
            if ($alias) { $admin.SemanticAliases.Value = $alias }
            return [int]$Vault.PropertyDefOperations.AddPropertyDefAdmin($admin, $null).PropertyDef.ID
        }
        'view' {
            if (-not $OpenViewGuard -or -not $script:viewScopeOpen) {
                throw (New-BridgeError 'E_VIEW_GUARD_CLOSED' 'View apply requires -OpenViewGuard and the exact Step 17k spike scope.')
            }
            if ($Work.planItem -isnot [System.Collections.IDictionary] -or $Work.planItem.view -isnot [System.Collections.IDictionary] -or
                $null -eq $Work.PSObject.Properties['viewStateIds'] -or @($Work.viewStateIds).Count -ne @($Work.planItem.view.conditions).Count -or
                @($Work.viewStateIds).Count -eq 0) {
                throw (New-BridgeError 'E_PLAN_STALE' "View '$($Work.key)' has no planned shape or resolved states; nothing written.")
            }
            $view = New-ViewDefinition $Work
            return [int]$Vault.ViewOperations.AddView($view).ID
        }
        'workflow' {
            $admin = New-Object -ComObject MFilesAPI.WorkflowAdmin
            $admin.Workflow.Name = $name
            if ($alias) { $admin.SemanticAliases.Value = $alias }
            return [int]$Vault.WorkflowOperations.AddWorkflowAdmin($admin).Workflow.ID
        }
        'userGroup' {
            $assemblyPath = Join-Path $PSScriptRoot '..\IngestionPropertyDeploy\Interop.MFilesAPI.dll'
            $admin = New-ProvisioningUserGroupObject $name $assemblyPath
            [void]$Vault.UserGroupOperations.AddUserGroupAdmin($admin)
            $matches = @(Find-VaultMatches $Vault 'userGroup' $name '' 0)
            if ($matches.Count -ne 1) {
                throw (New-BridgeError 'E_READBACK' "Group '$name' was not found exactly once by name after creation.")
            }
            $current = $Vault.UserGroupOperations.GetUserGroupAdmin([int]$matches[0].id)
            if (-not (Test-BridgeNameEqual ([string]$current.UserGroup.Name) $name) -or
                @($current.UserGroup.Members).Count -ne 0) {
                throw (New-BridgeError 'E_READBACK' "Group '$name' did not read back with its expected name and empty membership.")
            }
            return [int]$matches[0].id
        }
        'state' {
            if ($entry.Contains('permissions')) { Assert-PermissionApplyGuard $script:permissionScopePlan $script:permissionScopeBlueprint }
            # Step 17h: preconditions only with the switch, the accepted scope, the plan and resolved property IDs.
            $preconditionWrite = $entry.Contains('preconditions')
            if ($preconditionWrite -and (-not $OpenPreconditionGuard -or -not $script:preconditionScopeOpen)) {
                throw (New-BridgeError 'E_PRECONDITION_GUARD_CLOSED' 'State-precondition apply requires -OpenPreconditionGuard and the exact Step 17h spike scope.')
            }
            if ($preconditionWrite -and ($Work.planItem -isnot [System.Collections.IDictionary] -or -not $Work.planItem.Contains('preconditions') -or
                $null -eq $Work.PSObject.Properties['preconditionPropertyIds'] -or
                @($Work.preconditionPropertyIds).Count -ne @($Work.planItem.preconditions).Count)) {
                throw (New-BridgeError 'E_PLAN_STALE' "State '$($Work.key)' has no planned preconditions or resolved properties; nothing written.")
            }
            $admin = $Vault.WorkflowOperations.GetWorkflowAdmin($ParentId)
            $before = @($admin.States | ForEach-Object { [int]$_.ID })
            $state = New-Object -ComObject MFilesAPI.StateAdmin
            $state.Name = $name
            if ($preconditionWrite) { $state.Preconditions = New-StatePreconditions $Work.planItem.preconditions @($Work.preconditionPropertyIds) }
            if ($entry.Contains('permissions')) {
                $state.StateACL = New-WorkflowPermissionAcl $Work.planItem.permissions
            }
            if ($alias) { $state.SemanticAliases.Value = $alias }
            $admin.States.Add(-1, $state)
            [void]$Vault.WorkflowOperations.UpdateWorkflowAdmin($admin)
            $new = @((Get-WorkflowSnapshot $Vault $ParentId).states | Where-Object { $before -notcontains $_.id -and (Test-BridgeNameEqual ([string]$_.name) $name) })
            if ($new.Count -ne 1) { throw (New-BridgeError 'E_READBACK' "State '$($Work.key)' was not found exactly once after the update.") }
            return [int]$new[0].id
        }
        'transition' {
            # Step 17g: inside the opened criteria scope the Step 17d permission writer is reused unchanged.
            # Step 17i: an assignment trigger (mode 6) only with its own switch, scope and planned trigger.
            $triggerWrite = $entry.Contains('condition') -and $entry.condition -is [System.Collections.IDictionary] -and $entry.condition.Contains('trigger')
            if ($triggerWrite -and (-not $OpenAssignmentGuard -or -not $script:assignmentScopeOpen)) {
                throw (New-BridgeError 'E_ASSIGNMENT_GUARD_CLOSED' 'Assignment apply requires -OpenAssignmentGuard and the exact Step 17i spike scope.')
            }
            if ($triggerWrite -and ($Work.planItem -isnot [System.Collections.IDictionary] -or -not $Work.planItem.Contains('trigger') -or
                [int]$Work.planItem.trigger.triggerMode -ne 6 -or $entry.Contains('permissions'))) {
                throw (New-BridgeError 'E_PLAN_STALE' "Transition '$($Work.key)' has no planned assignment trigger; nothing written.")
            }
            # Step 17j: a days-to criterion only with its own switch, scope, planned criterion and resolved property.
            $dateWrite = (-not $triggerWrite) -and $entry.Contains('condition') -and $entry.condition -is [System.Collections.IDictionary] -and
                $entry.condition.Contains('function')
            if ($dateWrite -and (-not $OpenDateCriteriaGuard -or -not $script:dateCriteriaScopeOpen)) {
                throw (New-BridgeError 'E_DATE_CRITERIA_GUARD_CLOSED' 'Date-criteria apply requires -OpenDateCriteriaGuard and the exact Step 17j spike scope.')
            }
            if ($dateWrite -and ($Work.planItem -isnot [System.Collections.IDictionary] -or -not $Work.planItem.Contains('condition') -or
                [string]$Work.planItem.condition.function -cne 'daysTo' -or $null -eq $Work.PSObject.Properties['criteriaPropertyId'] -or
                [int]$Work.criteriaPropertyId -le 0 -or $entry.Contains('permissions'))) {
                throw (New-BridgeError 'E_PLAN_STALE' "Transition '$($Work.key)' has no planned days-to criterion or resolved property; nothing written.")
            }
            $criteriaWrite = (-not $triggerWrite) -and (-not $dateWrite) -and ($entry.Contains('condition') -or ($entry.Contains('automatic') -and $entry.automatic -eq $true))
            if ($criteriaWrite -and (-not $OpenTransitionCriteriaGuard -or -not $script:criteriaScopeOpen)) {
                throw (New-BridgeError 'E_TRANSITION_CRITERIA_GUARD_CLOSED' 'Transition-criteria apply requires -OpenTransitionCriteriaGuard and the exact Step 17g spike scope.')
            }
            if ($criteriaWrite -and ($Work.planItem -isnot [System.Collections.IDictionary] -or -not $Work.planItem.Contains('condition') -or
                $null -eq $Work.PSObject.Properties['criteriaPropertyId'] -or [int]$Work.criteriaPropertyId -le 0 -or $entry.Contains('permissions'))) {
                throw (New-BridgeError 'E_PLAN_STALE' "Transition '$($Work.key)' has no planned criterion or resolved property; nothing written.")
            }
            if ($entry.Contains('permissions') -and -not ($OpenTransitionCriteriaGuard -and $script:criteriaScopeOpen)) {
                Assert-PermissionApplyGuard $script:permissionScopePlan $script:permissionScopeBlueprint
            }
            if ($Work.entryTransition) {
                # Independent check: the switch, the scope accepted by the apply guard, and the observed marker.
                if (-not $OpenEntryTransitionGuard -or -not $script:entryTransitionScopeOpen) {
                    throw (New-BridgeError 'E_ENTRY_TRANSITION_GUARD_CLOSED' 'Entry-transition apply requires -OpenEntryTransitionGuard and the exact Step 18b spike scope.')
                }
                if ($TargetId -ne [int]$EntryTransitionNoStateIdUnverified -or $SecondId -le 0 -or $entry.Contains('permissions')) {
                    throw (New-BridgeError 'E_ENTRY_TRANSITION_INVALID' 'Entry transition must come from the no-state marker into one created state, without permissions.')
                }
            }
            $admin = $Vault.WorkflowOperations.GetWorkflowAdmin($ParentId)
            $before = @($admin.StateTransitions | ForEach-Object { [int]$_.ID })
            $transition = New-Object -ComObject MFilesAPI.StateTransition
            if ($entry.Contains('permissions')) {
                $transition.AccessControlList = New-WorkflowPermissionAcl $Work.planItem.permissions
            }
            $transition.FromState = $TargetId
            $transition.ToState = $SecondId
            $transition.Name = $name
            if ($criteriaWrite) {
                $transition.TriggerMode = 4
                $transition.TriggerCriteria = New-TransitionCriteria $Work.planItem.condition ([int]$Work.criteriaPropertyId)
            }
            if ($dateWrite) {
                $transition.TriggerMode = 4
                $transition.TriggerCriteria = New-DateTransitionCriteria $Work.planItem.condition ([int]$Work.criteriaPropertyId)
            }
            if ($triggerWrite) { $transition.TriggerMode = 6 }
            $admin.StateTransitions.Add(-1, $transition)
            [void]$Vault.WorkflowOperations.UpdateWorkflowAdmin($admin)
            $new = @((Get-WorkflowSnapshot $Vault $ParentId).transitions | Where-Object { $before -notcontains $_.id -and (Test-BridgeNameEqual ([string]$_.name) $name) })
            if ($new.Count -ne 1) { throw (New-BridgeError 'E_READBACK' "Transition '$($Work.key)' was not found exactly once after the update.") }
            return [int]$new[0].id
        }
        'class' {
            # Proven pattern (spike-custom-class.ps1, spike-structure.ps1): name property first and required,
            # then the blueprint associations in blueprint order; workflow and forced flag set at creation.
            $binding = $Work.binding
            $admin = New-Object -ComObject MFilesAPI.ObjectClassAdmin
            $admin.Name = $name
            if ($alias) { $admin.SemanticAliases.Value = $alias }
            $admin.ObjectType = $binding.objectTypeId
            $admin.NamePropertyDef = $binding.namePropertyDef
            if ($binding.workflowId -gt 0) {
                $admin.Workflow = $binding.workflowId
                $admin.ForceWorkflow = $binding.forceWorkflow
            }
            $associations = New-Object -ComObject MFilesAPI.AssociatedPropertyDefs
            foreach ($pair in @(@([ordered]@{ propertyId = $binding.namePropertyDef; required = $true }) + @($binding.associations))) {
                $association = New-Object -ComObject MFilesAPI.AssociatedPropertyDef
                $association.PropertyDef = [int]$pair.propertyId
                $association.Required = [bool]$pair.required
                $associations.Add(-1, $association)
            }
            $admin.AssociatedPropertyDefs = $associations
            return [int]$Vault.ClassOperations.AddObjectClassAdmin($admin).ID
        }
    }
    throw (New-BridgeError 'E_UNSUPPORTED' "Create of $($Work.kind) is not supported.")
}

# The class name property, looked up by name ('Name or title'); exactly one match is required.
function Get-NamePropertyId($Vault) {
    $found = @($Vault.PropertyDefOperations.GetPropertyDefsAdmin() | ForEach-Object { $_.PropertyDef } |
        Where-Object { ([string]$_.Name).Trim() -ieq $NamePropertyName })
    if ($found.Count -ne 1) { throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Property '$NamePropertyName' was found $($found.Count) times; exactly one is required.") }
    return [int]$found[0].ID
}

function Get-TypeDefaultProperty($Vault, [int]$TypeId) {
    return ConvertTo-PropertySummary $Vault ([int]$Vault.ObjectTypeOperations.GetObjectTypeAdmin($TypeId).ObjectType.DefaultPropertyDef)
}

# Resolves the IDs a class needs, right before its create. Associations resolve, in this order, to: a property
# declared, created or reused in this plan; a plan propertyDef item reused with a vault ID (planner-verified implicit
# property of a reused type); or the implicit property of an object type created in this run, by its verified
# DefaultPropertyDef ID (multi-select, on that type, equal to the journal implicitPropertyDef entry). Never by name alone.
function Resolve-ClassBinding($Vault, $Work, $Plan, $Ids, $Journal) {
    $entry = $Work.entry
    $typeName = ([string]$entry.objectType).Trim()
    if (-not $Ids.ContainsKey("objectType:$typeName")) { throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Object type '$typeName' of class '$($Work.key)' has no ID.") }
    $workflowId = 0
    $workflowName = if ($entry.Contains('workflow') -and $null -ne $entry.workflow) { ([string]$entry.workflow).Trim() } else { '' }
    if ($workflowName) {
        if (-not $Ids.ContainsKey("workflow:$workflowName")) { throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Workflow '$workflowName' of class '$($Work.key)' has no ID.") }
        $workflowId = [int]$Ids["workflow:$workflowName"]
    }
    $force = $workflowId -gt 0 -and $entry.Contains('workflowMode') -and [string]$entry.workflowMode -ceq 'forced'
    $associations = [System.Collections.Generic.List[object]]::new()
    foreach ($association in @($entry.properties)) {
        $name = ([string]$association.name).Trim()
        $required = $association.Contains('required') -and [bool]$association.required
        $propertyId = $null
        $source = ''
        if ($Ids.ContainsKey("propertyDef:$name")) {
            $propertyId = [int]$Ids["propertyDef:$name"]; $source = 'propertyDef'
        } else {
            $reused = @($Plan.items | Where-Object { $_.kind -ceq 'propertyDef' -and $_.key -ceq $name -and $_.action -ceq 'reuse' -and $_.Contains('vaultId') })
            $implicit = @($Plan.items | Where-Object { $_.kind -ceq 'propertyDef' -and $_.key -ceq $name -and $_.action -ceq 'implicit' })
            if ($reused.Count -eq 1) {
                $propertyId = [int]$reused[0].vaultId; $source = 'reuse'
            } elseif ($implicit.Count -eq 1) {
                $typeEntry = @($Journal.entries | Where-Object { $_.kind -ceq 'objectType' -and $_.rollback -and [string]$_.name -ceq $name })
                if ($typeEntry.Count -ne 1) { throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Implicit property '$name' of class '$($Work.key)': object type '$name' was not created in this run.") }
                $typeId = [int]$typeEntry[0].vaultId
                $default = Get-TypeDefaultProperty $Vault $typeId
                $journaled = @($Journal.entries | Where-Object { $_.kind -ceq 'implicitPropertyDef' -and $_.parentKind -ceq 'objectType' -and [int]$_.parentId -eq $typeId })
                if ($null -eq $default -or $default.id -le 0 -or $default.dataType -ne 10 -or $default.valueList -ne $typeId -or
                    $journaled.Count -ne 1 -or [int]$journaled[0].vaultId -ne $default.id) {
                    throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Implicit property '$name' of class '$($Work.key)' could not be verified as the DefaultPropertyDef of object type $typeId.")
                }
                $propertyId = $default.id; $source = 'implicit'
            }
        }
        if ($null -eq $propertyId) { throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Property '$name' of class '$($Work.key)' has no ID.") }
        $associations.Add([ordered]@{ name = $name; propertyId = $propertyId; required = $required; source = $source })
    }
    return [pscustomobject]@{
        objectTypeId = [int]$Ids["objectType:$typeName"]; workflowId = $workflowId; forceWorkflow = [bool]$force
        namePropertyDef = Get-ClassNamePropertyId $Vault $entry $Ids; associations = @($associations)
    }
}

function Get-PropertyIds($Vault) {
    return @($Vault.PropertyDefOperations.GetPropertyDefsAdmin() | ForEach-Object { [int]$_.PropertyDef.ID })
}

function Get-PropertyName($Vault, [int]$PropertyId) {
    return [string]$Vault.PropertyDefOperations.GetPropertyDefAdmin($PropertyId).PropertyDef.Name
}

function ConvertTo-PropertySummary($Vault, [int]$PropertyId) {
    if ($PropertyId -le 0) { return $null }
    $property = $Vault.PropertyDefOperations.GetPropertyDefAdmin($PropertyId).PropertyDef
    return [pscustomobject]@{ id = [int]$property.ID; name = [string]$property.Name; dataType = [int]$property.DataType; valueList = [int]$property.ValueList }
}

# A created object type brings an implicit class, an implicit multi-select property (DefaultPropertyDef)
# and an automatic 'Owner (<type>)' property (OwnerPropertyDef). None of them is created or removed by the bridge.
function Get-ImplicitItems($Vault, [int]$TypeId, [string]$TypeName) {
    $classes = @($Vault.ClassOperations.GetObjectClassesAdmin($TypeId) | Where-Object {
        Test-BridgeNameEqual ([string]$_.Name) $TypeName -IgnoreCase
    })
    $type = $Vault.ObjectTypeOperations.GetObjectTypeAdmin($TypeId).ObjectType
    return [pscustomobject]@{
        classes = @($classes | ForEach-Object { [pscustomobject]@{ id = [int]$_.ID; name = [string]$_.Name } })
        property = ConvertTo-PropertySummary $Vault ([int]$type.DefaultPropertyDef)
        owner = ConvertTo-PropertySummary $Vault ([int]$type.OwnerPropertyDef)
    }
}

function Get-Counts($Vault) {
    return [ordered]@{
        valueLists = @($Vault.ValueListOperations.GetValueListsAdmin()).Count
        objectTypes = @($Vault.ObjectTypeOperations.GetObjectTypesAdmin()).Count
        properties = @($Vault.PropertyDefOperations.GetPropertyDefsAdmin()).Count
        classes = @($Vault.ClassOperations.GetAllObjectClasses()).Count
        workflows = @($Vault.WorkflowOperations.GetWorkflowsAdmin()).Count
        metadataVersion = [int]$Vault.GetMetadataStructureVersionID()
    }
}

function Test-AliasReadback($Admin, $Work) {
    if ($null -eq $Work) { return 'blueprint entry not found' }
    $alias = Get-EntryAlias $Work.entry
    if ($alias -and @((Get-Aliases $Admin) | Where-Object { Test-BridgeNameEqual ([string]$_) $alias -IgnoreCase }).Count -eq 0) { return "alias '$alias' not read back" }
    return ''
}

function Test-Readback($Vault, $Entry, $Work, $Ids, $Journal = $null) {
    $id = [int]$Entry.vaultId
    switch ($Entry.kind) {
        'valueList' {
            $admin = $Vault.ValueListOperations.GetValueListAdmin($id)
            if (-not (Test-BridgeNameEqual ([string]$admin.ObjectType.NameSingular) ([string]$Entry.name))) { return "name is '$($admin.ObjectType.NameSingular)'" }
            if ($admin.ObjectType.RealObjectType) { return 'read back as a real object type' }
            return (Test-AliasReadback $admin $Work)
        }
        { $_ -in @('group', 'userGroup') } {
            $matches = @($Vault.UserGroupOperations.GetUserGroupList() | Where-Object {
                Test-BridgeNameEqual ([string]$_.Name) ([string]$Entry.name) -IgnoreCase
            })
            if ($matches.Count -ne 1) { return 'group is absent or not unique by name' }
            if ([int]$matches[0].Key -ne $id) { return 'group name now resolves to a different vault identity' }
            $admin = $Vault.UserGroupOperations.GetUserGroupAdmin($id)
            if (-not (Test-BridgeNameEqual ([string]$admin.UserGroup.Name) ([string]$Entry.name))) {
                return "name is '$($admin.UserGroup.Name)'"
            }
            if (@($admin.UserGroup.Members).Count -ne 0) { return 'group membership is not empty' }
            return ''
        }
        'value' {
            $found = @($Vault.ValueListItemOperations.GetValueListItems([int]$Entry.listId, $true, 0) | Where-Object { [int]$_.ID -eq $id })
            if ($found.Count -ne 1) { return 'value not found in its list' }
            if (-not (Test-BridgeNameEqual ([string]$found[0].Name) ([string]$Entry.name))) { return "name is '$($found[0].Name)'" }
            return ''
        }
        'objectType' {
            $admin = $Vault.ObjectTypeOperations.GetObjectTypeAdmin($id)
            $type = $admin.ObjectType
            if (-not (Test-BridgeNameEqual ([string]$type.NameSingular) ([string]$Entry.name))) { return "name is '$($type.NameSingular)'" }
            if (-not $type.RealObjectType -or $type.External) { return 'not a real, internal object type' }
            if ($null -ne $Work -and -not (Test-BridgeNameEqual ([string]$type.NamePlural) ([string]$Work.entry.plural))) { return "plural is '$($type.NamePlural)'" }
            return (Test-AliasReadback $admin $Work)
        }
        'propertyDef' {
            $admin = $Vault.PropertyDefOperations.GetPropertyDefAdmin($id)
            $property = $admin.PropertyDef
            if (-not (Test-BridgeNameEqual ([string]$property.Name) ([string]$Entry.name))) { return "name is '$($property.Name)'" }
            if ($null -eq $Work) { return 'blueprint entry not found' }
            if ([int]$property.DataType -ne $DataTypes[[string]$Work.entry.dataType]) { return "data type is $([int]$property.DataType)" }
            # Step 17k-fix: a property the bridge created must be searchable (journal entries are bridge-created).
            # A test fake without the member is not checked; the COM object always has it.
            $searchable = $property.PSObject.Properties['ObjectsSearchableByThisProperty']
            if ($null -ne $searchable -and -not [bool]$searchable.Value) { return 'property is not searchable' }
            # Step 17l: the automatic value journaled and declared must agree, then match what the server stores.
            $journalAutomatic = $Entry -is [System.Collections.IDictionary] -and $Entry.Contains('automaticValue')
            $blueprintAutomatic = $Work.entry -is [System.Collections.IDictionary] -and $Work.entry.Contains('automaticValue')
            if ($journalAutomatic -ne $blueprintAutomatic) { return 'blueprint and journal differ on the automatic value' }
            if ($journalAutomatic) {
                $expectedValue = $Entry.automaticValue
                $expectedType = if ([string]$expectedValue.type -ceq 'autoNumber') { 3 } else { 1 }
                if ([int]$property.AutomaticValueType -ne $expectedType) { return "automatic value type is $([int]$property.AutomaticValueType), expected $expectedType" }
                $automaticValue = $null
                $automaticValue = $admin.AutomaticValue
                if ($null -eq $automaticValue) { return 'automatic value is missing' }
                if ($expectedType -eq 3) {
                    if ([int]$automaticValue.ANSIncrement -ne [int]$expectedValue.increment) { return "auto-number increment is $([int]$automaticValue.ANSIncrement), expected $($expectedValue.increment)" }
                } elseif ([string]$automaticValue.CVSExpression -cne [string]$expectedValue.expression) {
                    return "placeholder expression is '$($automaticValue.CVSExpression)'"
                }
                $result.observations.Add([ordered]@{ question = 'automatic value update type'; propertyId = $id; updateType = [int]$property.UpdateType })
            }
            if ($Work.entry.Contains('lookupTarget')) {
                $target = $Ids["$($Work.entry.lookupTarget.kind):$($Work.entry.lookupTarget.name.Trim())"]
                if (-not $property.BasedOnValueList -or $null -eq $target -or [int]$property.ValueList -ne [int]$target) {
                    return "lookup target is $([int]$property.ValueList), expected $target"
                }
            }
            return (Test-AliasReadback $admin $Work)
        }
        'implicitClass' {
            $found = @($Vault.ClassOperations.GetAllObjectClasses() | Where-Object { [int]$_.ID -eq $id })
            if ($found.Count -ne 1) { return 'implicit class not found' }
            if ([int]$found[0].ObjectType -ne [int]$Entry.parentId) { return "implicit class is on object type $([int]$found[0].ObjectType)" }
            if ($null -ne $Journal -and @($Journal.entries | Where-Object { $_.kind -ceq 'class' -and $_.rollback -and [int]$_.vaultId -eq $id }).Count -gt 0) {
                return 'implicit class is also journaled as created by the bridge'
            }
            return ''
        }
        'implicitPropertyDef' {
            $found = @($Vault.PropertyDefOperations.GetPropertyDefsAdmin() | ForEach-Object { $_.PropertyDef } | Where-Object { [int]$_.ID -eq $id })
            if ($found.Count -ne 1) { return 'implicit property not found' }
            if ($Entry.parentKind -ceq 'objectType' -and ([int]$found[0].DataType -ne 10 -or [int]$found[0].ValueList -ne [int]$Entry.parentId)) {
                return "implicit property is type $([int]$found[0].DataType) on list $([int]$found[0].ValueList)"
            }
            return ''
        }
        'implicitClassAssociation' {
            $added = Get-JournalAssociationList $Entry 'associationsAdded'
            $before = Get-JournalAssociationList $Entry 'associationsBefore'
            if ($added.Count -ne 1) { return 'journal does not contain exactly one added association' }
            $snapshot = Get-ClassSnapshot $Vault ([int]$Entry.vaultId)
            if ($null -eq $snapshot) { return 'implicit class not found' }
            if ($snapshot.objectType -ne [int]$Entry.parentId) { return "implicit class is on object type $($snapshot.objectType)" }
            $expected = @($before) + @($added)
            if (-not (Test-ClassAssociationListsEqual $snapshot.associations $expected)) {
                return 'implicit class associations differ from the before snapshot plus the bridge-added association'
            }
            return ''
        }
        'ownerPropertyDef' {
            $found = @($Vault.PropertyDefOperations.GetPropertyDefsAdmin() | ForEach-Object { $_.PropertyDef } | Where-Object { [int]$_.ID -eq $id })
            if ($found.Count -ne 1) { return 'owner property not found' }
            if ([int]$found[0].DataType -ne 9 -or [int]$found[0].ValueList -ne [int]$Entry.parentId) {
                return "owner property is type $([int]$found[0].DataType) on list $([int]$found[0].ValueList)"
            }
            return ''
        }
    }
    return "unknown journal kind '$($Entry.kind)'"
}

$WorkflowKinds = @('workflow', 'state', 'transition', 'automaticState', 'automaticTransition')

# Effective class definition by ID (GetObjectClass; GetObjectClassAdmin lists only property 0 on this server).
# The alias is read from GetObjectClassAdmin.
function Get-ClassSnapshot($Vault, [int]$Id) {
    $found = @($Vault.ClassOperations.GetAllObjectClasses() | Where-Object { [int]$_.ID -eq $Id })
    if ($found.Count -ne 1) { return $null }
    $class = $Vault.ClassOperations.GetObjectClass($Id)
    return [pscustomobject]@{
        id = $Id; name = [string]$class.Name; objectType = [int]$class.ObjectType; workflow = [int]$class.Workflow
        forceWorkflow = [bool]$class.ForceWorkflow; namePropertyDef = [int]$class.NamePropertyDef
        aliases = @(Get-Aliases $Vault.ClassOperations.GetObjectClassAdmin($Id))
        associations = @($class.AssociatedPropertyDefs | ForEach-Object { [pscustomobject]@{ propertyId = [int]$_.PropertyDef; required = [bool]$_.Required } })
    }
}

function Test-ClassAssociationListsEqual($Actual, $Expected) {
    if (-not (Test-ClassAssociationListShape $Actual $false) -or
        -not (Test-ClassAssociationListShape $Expected $false)) { return $false }
    $actualList = @($Actual)
    $expectedList = @($Expected)
    if ($actualList.Count -ne $expectedList.Count) { return $false }
    foreach ($association in $expectedList) {
        $matches = @($actualList | Where-Object { [int]$_.propertyId -eq [int]$association.propertyId })
        if ($matches.Count -ne 1 -or [bool]$matches[0].required -ne [bool]$association.required) { return $false }
    }
    return $true
}

function Test-ClassAssociationListShape($List, [bool]$RequireName) {
    if ($List -isnot [array]) { return $false }
    foreach ($association in $List) {
        if ($null -eq $association -or
            ($association -isnot [System.Collections.IDictionary] -and $association -isnot [pscustomobject])) { return $false }
        $fields = if ($association -is [System.Collections.IDictionary]) { @($association.Keys) } else { @($association.PSObject.Properties.Name) }
        if ($fields -notcontains 'propertyId' -or $fields -notcontains 'required' -or
            ($association.propertyId -isnot [int] -and $association.propertyId -isnot [long]) -or
            $association.propertyId -lt 0 -or
            $association.required -isnot [bool]) { return $false }
        if ($RequireName -and ($fields -notcontains 'name' -or $association.name -isnot [string] -or
            [string]::IsNullOrWhiteSpace($association.name))) { return $false }
    }
    return $true
}

function Get-JournalAssociationList($Entry, [string]$Field) {
    if ($Entry -isnot [System.Collections.IDictionary] -or -not $Entry.Contains($Field)) {
        throw (New-BridgeError 'E_NAME_CHECK' "Journal entry '$($Entry.key)' is missing '$Field'.")
    }
    $associations = $Entry[$Field]
    if ($associations -isnot [array]) {
        throw (New-BridgeError 'E_NAME_CHECK' "Journal field '$Field' on '$($Entry.key)' is not an array.")
    }
    foreach ($association in $associations) {
        if ($association -isnot [System.Collections.IDictionary]) {
            throw (New-BridgeError 'E_NAME_CHECK' "Journal field '$Field' on '$($Entry.key)' contains a non-object entry.")
        }
    }
    return ,$associations
}

function Get-CreatedImplicitClassSnapshot($Vault, $Journal, [int]$ObjectTypeId) {
    $typeEntry = @($Journal.entries | Where-Object {
        $_.kind -ceq 'objectType' -and $_.rollback -and [int]$_.vaultId -eq $ObjectTypeId
    })
    if ($typeEntry.Count -ne 1) {
        throw (New-BridgeError 'E_NOT_OURS' "Object type id $ObjectTypeId was not created by this plan.")
    }
    $classEntry = @($Journal.entries | Where-Object {
        $_.kind -ceq 'implicitClass' -and $_.parentKind -ceq 'objectType' -and
        [int]$_.parentId -eq $ObjectTypeId -and -not $_.rollback
    })
    if ($classEntry.Count -ne 1) {
        throw (New-BridgeError 'E_NAME_CHECK' "Object type id $ObjectTypeId does not have exactly one journaled implicit class.")
    }
    $snapshot = Get-ClassSnapshot $Vault ([int]$classEntry[0].vaultId)
    if ($null -eq $snapshot -or $snapshot.objectType -ne $ObjectTypeId -or
        -not (Test-BridgeNameEqual ([string]$snapshot.name) ([string]$classEntry[0].name))) {
        throw (New-BridgeError 'E_NAME_CHECK' "Journaled implicit class for object type id $ObjectTypeId did not match readback.")
    }
    return $snapshot
}

# The explicit (admin) association list that turns the effective list $CurrentEffective into $Desired.
# GetObjectClass returns the effective list, which includes the built-in properties M-Files adds itself;
# writing those back through ObjectClassAdmin is rejected by the server (0x80070057, Step 13b live apply).
# Only the difference is applied to the admin list: a property may be added only if it is not effective yet,
# removed only if it is an explicit admin association, and a kept property must keep its required flag.
function Get-ClassAdminAssociationTarget($AdminList, $CurrentEffective, $Desired) {
    $admin = @($AdminList)
    $current = @($CurrentEffective)
    $wanted = @($Desired)
    $toAdd = [System.Collections.Generic.List[object]]::new()
    foreach ($association in $wanted) {
        $match = @($current | Where-Object { [int]$_.propertyId -eq [int]$association.propertyId })
        if ($match.Count -eq 0) { $toAdd.Add($association); continue }
        if ([bool]$match[0].required -ne [bool]$association.required) {
            throw (New-BridgeError 'E_UNSUPPORTED' "Changing the required flag of property id $([int]$association.propertyId) on an implicit class is not supported.")
        }
    }
    $removeIds = [System.Collections.Generic.List[int]]::new()
    foreach ($association in $current) {
        if (@($wanted | Where-Object { [int]$_.propertyId -eq [int]$association.propertyId }).Count -gt 0) { continue }
        $explicit = @($admin | Where-Object { [int]$_.propertyId -eq [int]$association.propertyId })
        if ($explicit.Count -ne 1) {
            throw (New-BridgeError 'E_UNSUPPORTED' "Property id $([int]$association.propertyId) is not exactly one explicit association of the class; it is not removed.")
        }
        $removeIds.Add([int]$association.propertyId)
    }
    foreach ($association in $toAdd) {
        if (@($admin | Where-Object { [int]$_.propertyId -eq [int]$association.propertyId }).Count -gt 0) {
            throw (New-BridgeError 'E_PLAN_STALE' "Property id $([int]$association.propertyId) is already an explicit association of the class.")
        }
    }
    $target = @($admin | Where-Object { $removeIds -notcontains [int]$_.propertyId } | ForEach-Object {
        [ordered]@{ propertyId = [int]$_.propertyId; required = [bool]$_.required }
    }) + @($toAdd | ForEach-Object { [ordered]@{ propertyId = [int]$_.propertyId; required = [bool]$_.required } })
    return ,@($target)
}

function New-AssociatedPropertyDefsFromPairs($Pairs) {
    $collection = New-Object -ComObject MFilesAPI.AssociatedPropertyDefs
    foreach ($pair in @($Pairs)) {
        $association = New-Object -ComObject MFilesAPI.AssociatedPropertyDef
        $association.PropertyDef = [int]$pair.propertyId
        $association.Required = [bool]$pair.required
        $collection.Add(-1, $association)
    }
    return ,$collection
}

# Makes the effective association list of a journal-created implicit class equal $Associations
# by editing only its explicit admin list (see Get-ClassAdminAssociationTarget).
function Set-ImplicitClassAssociations($Vault, [int]$ObjectTypeId, [int]$ClassId, $Associations) {
    $admins = @($Vault.ClassOperations.GetObjectClassesAdmin($ObjectTypeId) | Where-Object { [int]$_.ID -eq $ClassId })
    if ($admins.Count -ne 1) {
        throw (New-BridgeError 'E_NAME_CHECK' "Implicit class id $ClassId was not found exactly once on object type id $ObjectTypeId.")
    }
    $current = Get-ClassSnapshot $Vault $ClassId
    if ($null -eq $current) { throw (New-BridgeError 'E_NAME_CHECK' "Implicit class id $ClassId was not found before the association update.") }
    $adminList = @($admins[0].AssociatedPropertyDefs | ForEach-Object {
        [pscustomobject]@{ propertyId = [int]$_.PropertyDef; required = [bool]$_.Required }
    })
    $target = Get-ClassAdminAssociationTarget $adminList $current.associations $Associations
    $admins[0].AssociatedPropertyDefs = New-AssociatedPropertyDefsFromPairs $target
    [void]$Vault.ClassOperations.UpdateObjectClassAdmin($admins[0])
}

# Class readback: name, alias, object type, workflow and forced flag, name property, and each journal association
# with its required flag. Property 0 and the 11 system properties are ignored; any other unlisted property is
# reported as W_EXTRA_PROPERTY (decision G), not as a mismatch.
function Test-ClassReadback($Vault, $Entry, $Work) {
    $snapshot = Get-ClassSnapshot $Vault ([int]$Entry.vaultId)
    if ($null -eq $snapshot) { return 'class not found' }
    if (-not (Test-BridgeNameEqual ([string]$snapshot.name) ([string]$Entry.name))) { return "name is '$($snapshot.name)'" }
    if ($null -eq $Work) { return 'blueprint entry not found' }
    $alias = Get-EntryAlias $Work.entry
    if ($alias -and $snapshot.aliases -inotcontains $alias) { return "alias '$alias' not read back" }
    if ($snapshot.objectType -ne [int]$Entry.objectTypeId) { return "object type is $($snapshot.objectType), expected $($Entry.objectTypeId)" }
    if ($snapshot.workflow -ne [int]$Entry.workflowId) { return "workflow is $($snapshot.workflow), expected $($Entry.workflowId)" }
    if ($snapshot.forceWorkflow -ne [bool]$Entry.forceWorkflow) { return "ForceWorkflow is $($snapshot.forceWorkflow), expected $([bool]$Entry.forceWorkflow)" }
    if ($snapshot.namePropertyDef -ne [int]$Entry.namePropertyDef) { return "name property is $($snapshot.namePropertyDef), expected $($Entry.namePropertyDef)" }
    if ($Entry -isnot [System.Collections.IDictionary] -or -not $Entry.Contains('associations') -or
        -not (Test-ClassAssociationListShape $Entry.associations $true)) { return 'journal associations are malformed' }
    if ($Work.entry -isnot [System.Collections.IDictionary] -or -not $Work.entry.Contains('properties') -or
        $Work.entry.properties -isnot [array]) { return 'blueprint properties are malformed' }
    foreach ($declared in $Work.entry.properties) {
        if ($declared -isnot [System.Collections.IDictionary] -or
            -not $declared.Contains('name') -or $declared.name -isnot [string] -or
            [string]::IsNullOrWhiteSpace($declared.name) -or
            ($declared.Contains('required') -and $declared.required -isnot [bool])) { return 'blueprint properties are malformed' }
    }
    if (-not (Test-ClassAssociationListShape $snapshot.associations $false)) { return 'class associations are malformed' }
    $journalAssociations = $Entry.associations
    $blueprintAssociations = $Work.entry.properties
    if ($blueprintAssociations.Count -ne $journalAssociations.Count) { return 'blueprint properties differ from the journal' }
    for ($i = 0; $i -lt $journalAssociations.Count; $i++) {
        $declared = $blueprintAssociations[$i]
        $declaredRequired = $declared.Contains('required') -and [bool]$declared.required
        if (-not (Test-BridgeNameEqual ([string]$declared.name) ([string]$journalAssociations[$i].name)) -or $declaredRequired -ne [bool]$journalAssociations[$i].required) {
            return "blueprint property $($i + 1) differs from the journal"
        }
    }
    foreach ($association in $journalAssociations) {
        $found = @($snapshot.associations | Where-Object { $_.propertyId -eq [int]$association.propertyId })
        if ($found.Count -ne 1) { return "property '$($association.name)' (id $($association.propertyId)) not associated" }
        if ($found[0].required -ne [bool]$association.required) { return "property '$($association.name)' required is $($found[0].required), expected $([bool]$association.required)" }
    }
    $listed = @($journalAssociations | ForEach-Object { [int]$_.propertyId }) + @([int]$Entry.namePropertyDef)
    foreach ($extra in @($snapshot.associations | Where-Object { $SystemPropertyIds -notcontains $_.propertyId -and $listed -notcontains $_.propertyId })) {
        Add-Warning 'W_EXTRA_PROPERTY' "Class '$($Entry.name)' has unlisted property id $($extra.propertyId)." "class.$($Entry.key)"
    }
    return ''
}

function Test-WorkflowReadback($Vault, $Entry, $Work, $Journal) {
    $id = [int]$Entry.vaultId
    if ($Entry.kind -ceq 'workflow') {
        $snapshot = Get-WorkflowSnapshot $Vault $id
        if ($null -eq $snapshot) { return 'workflow not found' }
        if (-not (Test-BridgeNameEqual ([string]$snapshot.name) ([string]$Entry.name))) { return "name is '$($snapshot.name)'" }
        # Alias check only when the blueprint declares one (existing helper, admin object).
        if ($null -ne $Work -and $Work.entry -is [System.Collections.IDictionary] -and $Work.entry.Contains('alias')) {
            return (Test-AliasReadback ($Vault.WorkflowOperations.GetWorkflowAdmin($id)) $Work)
        }
        return ''
    }
    $workflowId = if ($Entry.Contains('workflowId')) { [int]$Entry.workflowId } else { [int]$Entry.parentId }
    $snapshot = Get-WorkflowSnapshot $Vault $workflowId
    if ($null -eq $snapshot) { return "parent workflow $workflowId not found" }
    $isState = $Entry.kind -in @('state', 'automaticState')
    $children = if ($isState) { $snapshot.states } else { $snapshot.transitions }
    $found = @($children | Where-Object { $_.id -eq $id })
    if ($found.Count -ne 1) { return "not found in workflow $workflowId" }
    if ($Entry.kind -in @('automaticState', 'automaticTransition')) { return '' }
    if (-not (Test-BridgeNameEqual ([string]$found[0].name) ([string]$Entry.name))) { return "name is '$($found[0].name)'" }
    $hasPermissions = $null -ne $Work -and $Work.entry -is [System.Collections.IDictionary] -and $Work.entry.Contains('permissions')
    if ($hasPermissions -or $Entry.Contains('permissions')) {
        if (-not $hasPermissions -or -not $Entry.Contains('permissions') -or
            $Work.entry.permissions -isnot [array] -or $Entry.permissions -isnot [array] -or
            $Work.entry.permissions.Count -eq 0 -or $Work.entry.permissions.Count -ne $Entry.permissions.Count) {
            return 'blueprint and journal permissions differ'
        }
        foreach ($permission in $Work.entry.permissions) {
            if ($permission -isnot [System.Collections.IDictionary]) { return 'blueprint permissions are malformed' }
            $matches = @($Entry.permissions | Where-Object {
                $_ -is [System.Collections.IDictionary] -and (Test-BridgeNameEqual ([string]$_.group) ([string]$permission.group))
            })
            if ($matches.Count -ne 1) { return 'blueprint and journal principals differ' }
            foreach ($field in @('read', 'edit', 'delete', 'changePermissions')) {
                if ($matches[0][$field] -cne $permission[$field]) { return 'blueprint and journal permissions differ' }
            }
        }
        $admin = $Vault.WorkflowOperations.GetWorkflowAdmin($workflowId)
        # Step 17e-fix: @() around the if-expression. Without it a one-element result is unrolled to the single
        # COM object, and $objects[0] then calls its missing default member (DISPID 0), proven live 2026-11-21.
        $objects = @(if ($isState) { $admin.States | Where-Object { [int]$_.ID -eq $id } } else {
            $admin.StateTransitions | Where-Object { [int]$_.ID -eq $id }
        })
        if ($objects.Count -ne 1) { return 'permission object not found exactly once' }
        # Step 17e-fix: assign directly. An AccessControlList is enumerable; sent out of an if-expression it is
        # unrolled into its single AccessControlEntry (proven live by diag-workflow-acl.ps1).
        $acl = $null
        if ($isState) { $acl = $objects[0].StateACL } else { $acl = $objects[0].AccessControlList }
        $permissionReason = Test-WorkflowPermissionReadback $acl $Entry.permissions
        if ($permissionReason) { return $permissionReason }
    }
    if ($Entry.kind -ceq 'state') {
        if ($null -ne $Work -and $Work.entry -is [System.Collections.IDictionary] -and $Work.entry.Contains('alias')) {
            $stateAdmin = @($Vault.WorkflowOperations.GetWorkflowAdmin($workflowId).States | Where-Object { [int]$_.ID -eq $id })
            if ($stateAdmin.Count -ne 1) { return "state $id not found for alias readback" }
            $aliasReason = Test-AliasReadback $stateAdmin[0] $Work
            if ($aliasReason) { return $aliasReason }
        }
        # Step 17h: preconditions journaled and declared must agree, then match what the server stores.
        $journalPreconditions = $Entry -is [System.Collections.IDictionary] -and $Entry.Contains('preconditions')
        $blueprintPreconditions = $null -ne $Work -and $Work.entry -is [System.Collections.IDictionary] -and $Work.entry.Contains('preconditions')
        if ($journalPreconditions -ne $blueprintPreconditions) { return 'blueprint and journal differ on state preconditions' }
        if ($journalPreconditions) {
            $declared = @($Work.entry.preconditions)
            $journaled = @($Entry.preconditions)
            if ($declared.Count -ne $journaled.Count) { return 'blueprint and journal preconditions differ' }
            for ($i = 0; $i -lt $declared.Count; $i++) {
                if (-not (Test-BridgeNameEqual ([string]$declared[$i].property) ([string]$journaled[$i].property))) { return 'blueprint and journal preconditions differ' }
            }
            $preconditionReason = Test-StatePreconditionReadback $Vault $workflowId $id $journaled
            if ($preconditionReason) { return $preconditionReason }
        }
        $allActions = @()
        if ($null -ne $Work) { $allActions = @($Work.entry.actions | Where-Object { $null -ne $_ }) }
        # Step 17f: the set-permissions action is read back on its own; the notification check below is unchanged.
        $setActions = @($allActions | Where-Object { $_ -is [System.Collections.IDictionary] -and $_['type'] -ceq 'setPermissions' })
        if ($setActions.Count -gt 0 -or $Entry.Contains('setPermissions')) {
            $setReason = Test-StateSetPermissionsReadback $Vault $workflowId $id $Entry $setActions
            if ($setReason) { return $setReason }
        }
        # Step 17i: the create-assignment action is read back on its own.
        $assignActions = @($allActions | Where-Object { $_ -is [System.Collections.IDictionary] -and $_['type'] -ceq 'createAssignment' })
        if ($assignActions.Count -gt 0 -or $Entry.Contains('createAssignment')) {
            $assignReason = Test-StateAssignmentReadback $Vault $workflowId $id $Entry $assignActions
            if ($assignReason) { return $assignReason }
        }
        $expectedActions = @($allActions | Where-Object { -not ($_ -is [System.Collections.IDictionary] -and $_['type'] -cin @('setPermissions', 'createAssignment')) })
        if ($expectedActions.Count -eq 0) {
            if ($Entry.Contains('notification')) { return 'journal has a notification action but the blueprint does not' }
            return ''
        }
        if ($expectedActions.Count -ne 1 -or $expectedActions[0].type -cne 'notification') { return 'blueprint notification action is missing or unsupported' }
        if (-not $Entry.Contains('notification')) { return 'journal has no notification action' }
        $expected = $Entry.notification
        $actual = $found[0].notification
        if (-not $actual.enabled) { return 'send-notification action is disabled' }
        if ([string]$actual.subject -cne [string]$expected.subject) { return "notification subject is '$($actual.subject)'" }
        if ([string]$actual.message -cne [string]$expected.message) { return 'notification message differs' }
        if ([string]$expectedActions[0].subject -cne [string]$expected.subject -or
            [string]$expectedActions[0].message -cne [string]$expected.message) {
            return 'blueprint notification fields differ from the journal'
        }
        $blueprintRecipients = @($expectedActions[0].recipients | ForEach-Object { Normalize-BridgeName ([string]$_) })
        $journalRecipients = @($expected.recipients | ForEach-Object { Normalize-BridgeName ([string]$_.name) })
        if ($blueprintRecipients.Count -ne $journalRecipients.Count) { return 'blueprint notification recipients differ from the journal' }
        foreach ($name in $blueprintRecipients) {
            if (@($journalRecipients | Where-Object { Test-BridgeNameEqual $_ $name }).Count -ne 1) {
                return 'blueprint notification recipients differ from the journal'
            }
        }
        $expectedRecipients = @($expected.recipients)
        $actualRecipients = @($actual.recipients)
        if ($actualRecipients.Count -ne $expectedRecipients.Count) { return 'notification recipient count differs' }
        foreach ($recipient in $expectedRecipients) {
            $matches = @($actualRecipients | Where-Object {
                $_.recipientType -ceq $recipient.recipientType -and [int]$_.vaultId -eq [int]$recipient.vaultId
            })
            if ($matches.Count -ne 1) { return 'notification recipients differ' }
        }
        return ''
    }
    $transition = $found[0]
    if ($transition.from -ne [int]$Entry.fromStateId) { return "from state is $($transition.from), expected $($Entry.fromStateId)" }
    if ($transition.to -ne [int]$Entry.toStateId) { return "to state is $($transition.to), expected $($Entry.toStateId)" }
    # Step 17g: a transition journaled with a criterion is automatic (criteria fulfilled, 4); any other is manual.
    # Step 17i: a journaled assignment trigger means mode 6 (assignment completed).
    $blueprintTrigger = $null -ne $Work -and $Work.entry -is [System.Collections.IDictionary] -and
        $Work.entry.condition -is [System.Collections.IDictionary] -and $Work.entry.condition.Contains('trigger')
    $journalTrigger = $Entry -is [System.Collections.IDictionary] -and $Entry.Contains('trigger')
    if ($journalTrigger -ne $blueprintTrigger) { return 'blueprint and journal differ on the assignment trigger' }
    $journalCondition = $Entry -is [System.Collections.IDictionary] -and $Entry.Contains('condition')
    $blueprintCondition = (-not $blueprintTrigger) -and $null -ne $Work -and $Work.entry -is [System.Collections.IDictionary] -and $Work.entry.Contains('condition')
    if ($journalCondition -ne $blueprintCondition) { return 'blueprint and journal differ on the transition criterion' }
    $expectedMode = if ($journalTrigger) { [int]$Entry.trigger.triggerMode } elseif ($journalCondition) { 4 } else { 0 }
    if ($transition.triggerMode -ne $expectedMode) {
        if ($expectedMode -eq 0) { return "trigger mode is $($transition.triggerMode), expected 0 (manual)" }
        if ($expectedMode -eq 6) { return "trigger mode is $($transition.triggerMode), expected 6 (assignment completed)" }
        return "trigger mode is $($transition.triggerMode), expected 4 (criteria fulfilled)"
    }
    if ($journalCondition) {
        $c = $Work.entry.condition
        if (-not (Test-BridgeNameEqual ([string]$c.property) ([string]$Entry.condition.property)) -or
            [string]$c.operator -cne [string]$Entry.condition.operator -or [double]$c.value -ne [double]$Entry.condition.value -or
            [string]$c.function -cne [string]$Entry.condition.function) {
            return 'blueprint and journal criterion differ'
        }
        $criteriaReason = Test-TransitionCriteriaReadback $Vault $workflowId $id $Entry.condition
        if ($criteriaReason) { return $criteriaReason }
    }
    if ($null -eq $Work) { return 'blueprint entry not found' }
    if ([string]$Work.entry.from -cne [string]$Entry.fromRef -or [string]$Work.entry.to -cne [string]$Entry.toRef) { return 'blueprint from/to differ from the journal' }
    # Step 18b: an entry transition comes from the no-state marker, which is not a journal state.
    $journalEntry = $Entry -is [System.Collections.IDictionary] -and $Entry.Contains('entryTransition') -and $Entry.entryTransition -eq $true
    if ([bool]$Work.entryTransition -ne $journalEntry) { return 'blueprint and journal differ on entry transition' }
    $pairs = @(@($Entry.fromRef, $Entry.fromStateId), @($Entry.toRef, $Entry.toStateId))
    if ($journalEntry) {
        if ([int]$Entry.fromStateId -ne [int]$EntryTransitionNoStateIdUnverified) { return "entry transition journal source is $($Entry.fromStateId), expected $EntryTransitionNoStateIdUnverified" }
        $pairs = @(, @($Entry.toRef, $Entry.toStateId))
    }
    foreach ($pair in $pairs) {
        $stateEntry = @($Journal.entries | Where-Object { $_.kind -ceq 'state' -and [int]$_.workflowId -eq $workflowId -and [string]$_.stateRef -ceq [string]$pair[0] })
        if ($stateEntry.Count -ne 1 -or [int]$stateEntry[0].vaultId -ne [int]$pair[1]) { return "state '$($pair[0])' does not resolve to id $($pair[1]) in the journal" }
    }
    return ''
}

function Invoke-Readback($Vault, $Journal, $Work, $Ids) {
    foreach ($entry in $Journal.entries) {
        if ($Journal.status -ceq 'rolledBack') {
            $reason = try {
                if ($entry.kind -notin @(
                    'implicitClassAssociation', 'propertyDef', 'implicitPropertyDef', 'ownerPropertyDef',
                    'objectType', 'valueList', 'value', 'implicitClass', 'class', 'workflow', 'userGroup', 'view',
                    'state', 'transition', 'automaticState', 'automaticTransition'
                )) {
                    "journal kind '$($entry.kind)' cannot be checked for absence after rollback"
                } else {
                    $current = Get-CurrentRecord $Vault $entry
                    if ($null -ne $current) { 'item is still present after rollback' }
                    elseif (Test-ReadbackEntryRemovedWithParent $Journal $entry) { 'removed with parent' }
                    else { '' }
                }
            } catch { "read failed: $($_.Exception.Message)" }
            $status = if ($reason -ceq 'removed with parent') { 'removed with parent' }
                elseif ($reason) { 'mismatch' } else { 'match' }
            $detail = if ($reason) { $reason } else { 'not present after rollback' }
            $result.readback.Add([ordered]@{
                kind = $entry.kind; key = $entry.key; vaultId = [int]$entry.vaultId; status = $status; detail = $detail
            })
            if ($status -ceq 'mismatch') {
                Add-Error 'E_READBACK' "$($entry.kind) '$($entry.key)': $reason" "readback.$($entry.kind).$($entry.key)"
            }
            continue
        }
        if ($entry.Contains('removedAt') -and $entry.removedAt) { continue }
        $match = @($Work | Where-Object { $_.kind -ceq $entry.kind -and $_.key -ceq $entry.key })
        $workItem = if ($match.Count -eq 1) { $match[0] } else { $null }
        $reason = try {
            if ($WorkflowKinds -ccontains $entry.kind) { Test-WorkflowReadback $Vault $entry $workItem $Journal }
            elseif ($entry.kind -ceq 'view') { Test-ViewReadback $Vault $entry $workItem }
            elseif ($entry.kind -ceq 'class') { Test-ClassReadback $Vault $entry $workItem }
            else { Test-Readback $Vault $entry $workItem $Ids $Journal }
        } catch { "read failed: $($_.Exception.Message)" }
        $status = if ($reason) { 'mismatch' } else { 'match' }
        $result.readback.Add([ordered]@{ kind = $entry.kind; key = $entry.key; vaultId = [int]$entry.vaultId; status = $status; detail = $reason })
        if ($reason) { Add-Error 'E_READBACK' "$($entry.kind) '$($entry.key)': $reason" "readback.$($entry.kind).$($entry.key)" }
    }
}

function Get-ParentKey($Work) {
    switch ($Work.kind) {
        'value' { return "valueList:$($Work.parent)" }
        { $_ -in @('state', 'transition') } { return "workflow:$($Work.parent)" }
        'implicitClassAssociation' { return "objectType:$($Work.parent)" }
    }
    return ''
}

# Any state or transition in a created workflow that the journal does not list was added by M-Files.
# It is journaled with rollback false (same pattern as ownerPropertyDef) and identified by ID only.
function Add-AutomaticWorkflowItems($Vault, $Journal, [int]$WorkflowId, $Work, [bool]$IsShell) {
    $snapshot = Get-WorkflowSnapshot $Vault $WorkflowId
    if ($null -eq $snapshot) { throw (New-BridgeError 'E_READBACK' "Workflow $WorkflowId not found after the create.") }
    if ($IsShell) {
        $observation = [ordered]@{ question = 'workflow automatic items'; workflow = $Work.name; workflowId = $WorkflowId
            statesAfterShell = @($snapshot.states).Count; transitionsAfterShell = @($snapshot.transitions).Count }
        $Journal.observations.Add($observation)
        $result.observations.Add($observation)
    }
    $known = @($Journal.entries | Where-Object {
        $_.kind -in @('state', 'transition', 'automaticState', 'automaticTransition') -and
        ([int]$(if ($_.Contains('workflowId')) { $_.workflowId } else { $_.parentId })) -eq $WorkflowId
    } | ForEach-Object { "$($_.kind -replace '^automatic', '')".ToLowerInvariant() + ":$([int]$_.vaultId)" })
    foreach ($pair in @(@('state', $snapshot.states), @('transition', $snapshot.transitions))) {
        foreach ($child in @($pair[1])) {
            if ($known -contains "$($pair[0]):$($child.id)") { continue }
            $kind = if ($pair[0] -ceq 'state') { 'automaticState' } else { 'automaticTransition' }
            [void](Add-JournalEntry $Journal $kind $Work.key $child.name $child.id $false @{ parentKind = 'workflow'; parentId = $WorkflowId })
            $observation = [ordered]@{ question = 'automatic workflow item'; kind = $kind; id = $child.id; name = $child.name; workflowId = $WorkflowId; after = "$($Work.kind) '$($Work.key)'" }
            $Journal.observations.Add($observation)
            $result.observations.Add($observation)
            Add-Warning 'W_AUTOMATIC_ITEM' "M-Files added $kind '$($child.name)' (id $($child.id)) to workflow $WorkflowId." "$($Work.kind).$($Work.key)"
        }
    }
    [void](Save-Journal $Journal)
}

function Read-ProvisioningHumanAnswer([string]$Prompt) {
    $answer = (Read-Host $Prompt).Trim().ToLowerInvariant()
    if ($answer -notin @('yes', 'no')) {
        throw (New-BridgeError 'E_PREFLIGHT_ANSWER' 'Type yes or no for each human pre-flight answer.')
    }
    return [ordered]@{ answer = $answer; at = [DateTime]::UtcNow.ToString('o') }
}

function Get-ProvisioningLiveEvidenceSource($Vault, $Snapshot) {
    $usersById = @{}
    foreach ($user in @($Snapshot.users)) {
        $usersById[[string]$user.id] = if (Test-BridgeDetachedUser $user) {
            "a detached vault user (ID $($user.id))"
        } else { [string]$user.name }
    }
    $groups = @(
        foreach ($group in @($Snapshot.userGroups)) {
            $property = ([pscustomobject]$group).PSObject.Properties['memberIds']
            $memberIds = if ($null -ne $property) { ,$property.Value }
            $known = $memberIds -is [Collections.IEnumerable] -and $memberIds -isnot [string]
            $names = @(
                foreach ($id in $memberIds) {
                    if ($usersById.ContainsKey([string]$id)) { $usersById[[string]$id] } else { $known = $false }
                }
            )
            $value = [ordered]@{
                name = [string]$group.name
                memberNames = $names
            }
            if (-not $known) { $value.membersKnown = $false }
            $value
        }
    )
    return [ordered]@{
        vaultName = [string]$Vault.Name
        vaultGuid = [string]$Vault.GetGUID()
        counts = Get-Counts $Vault
        metadataVersion = [int]$Vault.GetMetadataStructureVersionID()
        users = @($Snapshot.users)
        loginAccounts = @($Snapshot.loginAccounts)
        userGroups = $groups
    }
}

function Add-ProvisioningRecoveryResult($Recovery, [string]$Command) {
    $result.provisioning = [ordered]@{
        command = $Command
        ok = [bool]$Recovery.ok
        status = [string]$Recovery.status
        summary = $Recovery.summary
        items = @($Recovery.items | ForEach-Object {
            $value = [ordered]@{ kind = [string]$_.kind; status = [string]$_.status; code = [string]$_.code; message = [string]$_.message }
            if (Test-BridgeDetachedUser $_) {
                $value['detached'] = $true
                $value['association'] = $null
            }
            $value
        })
    }
    foreach ($errorItem in @($Recovery.errors)) {
        Add-Error ([string]$errorItem.code) ([string]$errorItem.message) $Command
    }
    foreach ($warning in @($Recovery.warnings)) {
        Add-Warning ([string]$warning.code) ([string]$warning.message) $Command
    }
}

function Invoke-ProvisioningLiveApply([string]$Id, $Plan) {
    $result.command = 'apply'
    $result.dryRun = $false
    $result.planId = ConvertTo-PlanGuid $Id
    if (Get-Journal $Id) {
        Add-Error 'E_PLAN_STALE' 'This plan was already applied; nothing written. Make a fresh plan.' 'journal'
        return
    }
    $scopeError = Test-ProvisioningFirstPassPlanShape $Plan $ProvisioningProfile
    if ($null -ne $scopeError) {
        Add-Error $scopeError.code $scopeError.message 'securityChanges'
        return
    }
    $items = @(Get-ProvisioningPlanItems $Plan)
    $apiFields = Get-ProvisioningFirstPassApiFields
    if ($ProvisioningProfile -ceq 'PersonGroup') { $apiFields = Get-PersonGroupApiFields }
    $fieldsValid = if ($ProvisioningProfile -ceq 'PersonGroup') {
        Test-PersonGroupApiFields $apiFields $items
    } else { Test-ProvisioningFirstPassApiFields $apiFields $items }
    if (-not $fieldsValid) {
        Add-Error 'E_UNVERIFIED_PROVISIONING_FIELDS' 'First-pass provisioning fields contain a placeholder or an unsupported value.' 'unverifiedApiFields'
        return
    }
    $blueprint = Get-PlanBlueprint $Plan
    if ($null -eq $blueprint) { return }
    if ($ProvisioningProfile -ceq 'PersonGroup' -and -not (Test-PersonGroupBlueprint $blueprint $Plan)) {
        Add-Error 'E_PROVISIONING_PERSON_GROUP_SCOPE' 'PersonGroup requires exactly the declared person and complete one-member group.' 'blueprint'
        return
    }
    if (-not [bool]$Plan.designApproved -or -not [bool]$blueprint.approval.design) {
        Add-Error 'E_NOT_APPROVED' 'Design approval is not true; apply refused.' 'approval.design'
        return
    }
    if (-not (Test-ConsoleAvailable)) {
        Add-Error 'E_PROVISIONING_GUARD_INTERACTIVE' 'The first pass requires an interactive PowerShell 7 console.' 'preflight'
        return
    }
    $humanAnswers = [ordered]@{
        d55h = Read-ProvisioningHumanAnswer 'Has Harry approved the Stop B design? Type yes or no.'
        adminOnline = Read-ProvisioningHumanAnswer 'Are the M-Files Admin tools online? Type yes or no.'
    }
    $docsDirectory = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\docs'))
    $attemptPaths = New-ProvisioningAttemptPaths $docsDirectory $result.planId
    $runRecordPath = $attemptPaths.runRecord
    try {
        [void](Write-ProvisioningRunRecord $Plan $humanAnswers $runRecordPath)
    } catch {
        Add-Error 'E_RUN_RECORD' 'The docs run record could not be written. No vault call was made.' 'preflight'
        return
    }
    $answerError = Get-ProvisioningHumanAnswerError $humanAnswers
    if ($null -ne $answerError) {
        Add-Error $answerError.code $answerError.message 'preflight'
        return
    }

    $verification = Invoke-PlanVerify $Id
    $result.blueprintVersion = [string]$blueprint.version
    Test-ApplyGates $Plan $blueprint $verification
    if ($result.errors.Count -gt 0) { return }

    $connection = Connect-BridgeVault
    $vault = $connection.Vault
    if (-not (Test-ConnectedVault $vault 'target')) { return }
    $realAdapter = New-ProvisioningMFilesAdapter $connection.Server $vault
    if ($ProvisioningProfile -ceq 'PersonGroup') {
        $realAdapter = New-ProvisioningMFilesAdapter $connection.Server $vault -ProvisioningProfile PersonGroup
    }
    $adapter = New-ProvisioningApplyAdapter $realAdapter $apiFields `
        (Join-Path $PSScriptRoot '..\..\IngestionPropertiesMfiles\Interop.MFilesAPI.dll')
    if ($ProvisioningProfile -ceq 'PersonGroup') {
        $adapter = New-ProvisioningApplyAdapter $realAdapter $apiFields `
            (Join-Path $PSScriptRoot '..\..\IngestionPropertiesMfiles\Interop.MFilesAPI.dll') -PersonGroup
        $adapter['RecordCheckpoint'] = {
            param($CurrentJournal)
            $CurrentJournal.vaultName = [string]$vault.Name
            $CurrentJournal.vaultGuid = [string]$vault.GetGUID()
            $CurrentJournal.evidencePath = $evidencePath
            [void](Save-Journal $CurrentJournal)
        }
    }
    $snapshot = $null
    try {
        $snapshot = Get-ProvisioningSnapshot $adapter
    } catch {
        Add-Error 'E_API_READ' 'The provisioning adapter could not read the before-state.' 'securityChanges'
        return
    }
    $preflightError = Get-ProvisioningFirstPassError $Plan $snapshot $apiFields $ExpectedVaultName $script:BoundVaultGuid.ToString() $ProvisioningProfile
    if ($null -ne $preflightError) {
        Add-Error $preflightError.code $preflightError.message $preflightError.where
        return
    }
    $evidenceSource = Get-ProvisioningLiveEvidenceSource $vault $snapshot
    $evidencePath = $attemptPaths.evidence
    try {
        [void](Write-ProvisioningEvidenceFile $evidencePath $evidenceSource)
    } catch {
        Add-Error 'E_EVIDENCE_WRITE' 'The before-apply evidence could not be written. No provisioning write was made.' 'evidence'
        return
    }
    if (-not $ApprovalFile) {
        Add-Error 'E_NOT_APPROVED' 'A valid bridge-approve.ps1 apply approval is required.' 'approval'
        return
    }
    $approval = Use-ApprovalFile 'apply' $result.planId ([string]$Plan.fingerprint)
    if ($null -eq $approval) { return }

    $applyResult = if ($ProvisioningProfile -ceq 'PersonGroup') {
        Invoke-PersonGroupApplyWithAdapter $Plan $adapter $apiFields
    } else { Invoke-ProvisioningApplyWithAdapter $Plan $adapter $apiFields }
    $journal = $applyResult.journal
    $journal.vaultName = [string]$vault.Name
    $journal.vaultGuid = [string]$vault.GetGUID()
    $journal.evidencePath = $evidencePath
    if ($journal.entries.Count -gt 0) { [void](Save-Journal $journal) }
    $result.provisioning = [ordered]@{
        ok = [bool]$applyResult.ok
        status = [string]$journal.status
        writtenCount = @($applyResult.written).Count
        errors = @($applyResult.errors | ForEach-Object {
            [ordered]@{ code = [string]$_.code; message = [string]$_.message; where = [string]$_.where }
        })
    }
    $result.summary = [ordered]@{
        loginCreatedCount = @($journal.entries | Where-Object {
            $_.kind -ceq 'login' -and $_.action -ceq 'create' -and $_.bridgeCreated -eq $true
        }).Count
        vaultUserCreatedCount = @($journal.entries | Where-Object {
            $_.kind -ceq 'vaultUser' -and $_.action -ceq 'create' -and $_.bridgeCreated -eq $true
        }).Count
        status = [string]$journal.status
        evidenceFile = [IO.Path]::GetFileName($evidencePath)
    }
    if ($ProvisioningProfile -ceq 'PersonGroup') {
        $result.summary['groupCreatedCount'] = @($journal.entries | Where-Object {
            $_.kind -ceq 'group' -and $_.action -ceq 'create' -and $_.bridgeCreated -eq $true
        }).Count
        $result.summary['membershipAddedCount'] = @($journal.entries | Where-Object {
            $_.kind -ceq 'membership' -and $_.action -ceq 'add' -and $_.bridgeCreated -eq $true
        }).Count
    }
    foreach ($errorItem in @($applyResult.errors)) {
        Add-Error ([string]$errorItem.code) ([string]$errorItem.message) ([string]$errorItem.where)
    }
    $result.auditFolder = [IO.Path]::GetDirectoryName((Get-JournalPath $Id))
}

function Invoke-ApplyPlan([string]$Id, [bool]$DoApply) {
    $result.command = 'apply'
    $result.dryRun = -not $DoApply
    $result.planId = ConvertTo-PlanGuid $Id
    $plan = Get-StoredPlan $Id
    $result.vault = [string]$plan.target.vaultName
    if (-not (Test-PlanTarget $plan)) { return }
    $securityItems = @(Get-ProvisioningPlanItems $plan)
    $blueprint = $null
    $notificationGroupPlan = $false
    $permissionPlan = $false
    $groupsOnlyPlan = $false
    $setPermissionsPlan = $false
    $criteriaPlan = $false
    $assignmentPlan = $false
    $script:assignmentScopeOpen = $false
    $script:dateCriteriaScopeOpen = $false
    $script:viewScopeOpen = $false
    $script:autoValueScopeOpen = $false
    $script:criteriaScopeOpen = $false
    $script:permissionScopePlan = $null
    $script:permissionScopeBlueprint = $null
    $script:setPermissionsScopePlan = $null
    $script:setPermissionsScopeBlueprint = $null
    $script:entryTransitionScopeOpen = $false
    if ($securityItems.Count -gt 0) {
        $blueprint = Get-PlanBlueprint $plan
        if ($null -eq $blueprint) { return }
        $notificationGroupPlan = Test-NotificationGroupPlanScope $plan $blueprint
        # Step 17e-prep2: the dry run is read-only and needs no switch; a write needs -OpenGroupGuard.
        $groupsOnlyPlan = Test-GroupsOnlyPlanScope $plan $blueprint
        if ($groupsOnlyPlan -and $DoApply) { Assert-GroupsOnlyApplyGuard $plan $blueprint }
        # Step 17f: the dry run is read-only and needs no switch; a write needs -OpenSetPermissionsGuard.
        $setPermissionsPlan = Test-SetPermissionsPlanScope $plan $blueprint
        if ($setPermissionsPlan -and $DoApply) { Assert-SetPermissionsApplyGuard $plan $blueprint }
        if ($setPermissionsPlan) {
            $script:setPermissionsScopePlan = $plan
            $script:setPermissionsScopeBlueprint = $blueprint
        }
        # Step 17g: the dry run is read-only and needs no switch; a write needs -OpenTransitionCriteriaGuard.
        $criteriaPlan = Test-TransitionCriteriaPlanScope $plan $blueprint
        if ($criteriaPlan -and $DoApply) { Assert-TransitionCriteriaApplyGuard $plan $blueprint }
        # Step 17i: the dry run is read-only and needs no switch; a write needs -OpenAssignmentGuard.
        $assignmentPlan = Test-AssignmentPlanScope $plan $blueprint
        if ($assignmentPlan -and $DoApply) { Assert-AssignmentApplyGuard $plan $blueprint }
        $permissionChildren = @(
            foreach ($workflow in @($blueprint.workflows)) {
                if ($workflow -isnot [System.Collections.IDictionary]) { continue }
                foreach ($child in @($workflow.states) + @($workflow.transitions)) {
                    if ($child -is [System.Collections.IDictionary] -and $child.Contains('permissions')) { $child }
                }
            }
        )
        if ($permissionChildren.Count -gt 0) { $permissionPlan = Test-PermissionPlanScope $plan $blueprint }
        if ($permissionPlan -and $DoApply) { Assert-PermissionApplyGuard $plan $blueprint }
        if ($permissionPlan) {
            $script:permissionScopePlan = $plan
            $script:permissionScopeBlueprint = $blueprint
        }
        if (-not $notificationGroupPlan -and -not $permissionPlan -and -not $groupsOnlyPlan -and -not $setPermissionsPlan -and -not $criteriaPlan -and -not $assignmentPlan) {
            Assert-UserGroupApplyGuard $plan
            if (-not $DoApply) {
                Add-Error 'E_PROVISIONING_APPLY_REQUIRED' 'The guarded first pass requires -Apply and a bridge-approve.ps1 approval.' 'apply'
                return
            }
            Invoke-ProvisioningLiveApply $Id $plan
            return
        }
    }
    if (-not $notificationGroupPlan -and -not $permissionPlan -and -not $groupsOnlyPlan -and -not $setPermissionsPlan -and -not $criteriaPlan -and -not $assignmentPlan) { Assert-UserGroupApplyGuard $plan }
    if ($null -ne (Get-Journal $Id)) {
        Add-Error 'E_PLAN_STALE' 'This plan was already applied (journal exists); nothing written. Make a fresh plan.' 'journal'
        return
    }
    if ($null -eq $blueprint) { $blueprint = Get-PlanBlueprint $plan }
    if ($null -eq $blueprint) { return }
    if ($DoApply -and $null -ne $blueprint) { Assert-EntryTransitionApplyGuard $blueprint $plan }
    if ($DoApply -and $null -ne $blueprint) { Assert-PreconditionApplyGuard $blueprint $plan }
    if ($DoApply -and $null -ne $blueprint) { Assert-DateCriteriaApplyGuard $blueprint $plan }
    if ($DoApply -and $null -ne $blueprint) { Assert-ViewApplyGuard $blueprint $plan }
    if ($DoApply -and $null -ne $blueprint) { Assert-AutoValueApplyGuard $blueprint $plan }
    $verification = Invoke-PlanVerify $Id
    if ($null -ne $blueprint) { $result.blueprintVersion = [string]$blueprint.version }
    Test-ApplyGates $plan $blueprint $verification
    if ($null -eq $blueprint) { return }
    $vault = (Connect-BridgeVault).Vault
    if (-not (Test-ConnectedVault $vault 'target')) { return }
    $work = @(Get-WorkList $plan $blueprint)
    $ids = Get-KnownIds $work $null
    foreach ($item in @($plan.items | Where-Object { $_.action -ceq 'create' -and $SupportedKinds -ccontains $_.kind })) {
        if (@($work | Where-Object { $_.kind -ceq $item.kind -and $_.key -ceq $item.key }).Count -eq 0) {
            Add-Error 'E_PLAN_STALE' 'Plan create item has no entry in the blueprint; apply refused.' "$($item.kind).$($item.key)"
            Add-Item $item.kind $item.key $item.name 'refuse' 'no blueprint entry'
        }
    }
    $creates = @($work | Where-Object { $_.planItem.action -ceq 'create' })
    foreach ($w in @($work | Where-Object { $_.planItem.action -cne 'create' })) {
        $id = if ($w.planItem.Contains('vaultId')) { $w.planItem.vaultId } else { $null }
        Add-Item $w.kind $w.key $w.name 'none' "$($w.planItem.action): not written" $id
    }
    foreach ($item in @($plan.items | Where-Object { $_.action -ceq 'implicit' })) {
        Add-Item $item.kind $item.key $item.name 'none' 'implicit: made by M-Files with the object type, never written or removed by the bridge'
    }
    foreach ($item in @($plan.items | Where-Object { $_.action -ceq 'reuse' })) {
        if (@($work | Where-Object { $_.kind -ceq $item.kind -and $_.key -ceq $item.key }).Count -eq 0) {
            Add-Item $item.kind $item.key $item.name 'none' 'reuse: not written' $item.vaultId
        }
    }
    foreach ($item in @($plan.items | Where-Object { $_.action -ceq 'create' -and $SupportedKinds -cnotcontains $_.kind })) {
        Add-Item $item.kind $item.key $item.name 'refuse' 'not supported'
    }
    $result.counts.before = Get-Counts $vault

    if (-not $DoApply) {
        foreach ($w in $creates) {
            if ($w.kind -ceq 'implicitClassAssociation') {
                Add-Item $w.kind $w.key $w.name 'create' 'dry run: would add association to the new implicit class'
                continue
            }
            $parentKey = Get-ParentKey $w
            $parentCreated = $parentKey -and -not $ids.ContainsKey($parentKey)
            $hits = if ($parentCreated) { @() } else {
                @(Find-VaultMatches $vault $w.kind $w.name (Get-EntryAlias $w.entry) $(if ($parentKey) { [int]$ids[$parentKey] } else { 0 }))
            }
            if ($hits.Count -gt 0) {
                Add-Error 'E_PLAN_STALE' "An item with this name or alias now exists (id $($hits[0].id))." "$($w.kind).$($w.key)"
                Add-Item $w.kind $w.key $w.name 'refuse' 'exists in the vault since the plan was made'
            } else {
                Add-Item $w.kind $w.key $w.name 'create' 'dry run: would create'
            }
        }
        Add-Warning 'W_DRY_RUN' 'Dry run: nothing was written. Use -Apply and type testVault to write.' 'apply'
        return
    }

    if ($result.errors.Count -gt 0) {
        Add-Warning 'W_NOTHING_WRITTEN' 'Apply refused before any write.' 'apply'
        return
    }
    $approval = Confirm-Write 'apply' $result.planId ([string]$plan.fingerprint)
    if ($null -eq $approval) { return }
    $journal = [ordered]@{
        planId = $result.planId; vaultName = [string]$vault.Name; vaultGuid = [string]$vault.GetGUID()
        blueprintPath = [string]$plan.blueprintPath; blueprintSha256 = [string]$plan.blueprintSha256
        status = 'running'; startedAt = [DateTime]::UtcNow.ToString('o'); finishedAt = ''
        approval = $approval
        countsBefore = $result.counts.before; countsAfter = $null
        entries = [System.Collections.Generic.List[object]]::new()
        observations = [System.Collections.Generic.List[object]]::new()
    }
    $result.auditFolder = Save-Journal $journal
    $stateIds = @{}
    try {
        foreach ($w in $creates) {
            $parentId = 0
            $targetId = 0
            $secondId = 0
            $parentKey = Get-ParentKey $w
            if ($parentKey) {
                if (-not $ids.ContainsKey($parentKey)) { throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Parent '$parentKey' has no ID.") }
                $parentId = [int]$ids[$parentKey]
            }
            # Step 17l: placeholder names become server placeholders for properties of this run.
            if ($w.kind -ceq 'propertyDef' -and $w.planItem -is [System.Collections.IDictionary] -and
                $w.planItem.automaticValue -is [System.Collections.IDictionary] -and [string]$w.planItem.automaticValue.type -ceq 'placeholders') {
                $w | Add-Member -NotePropertyName autoValueExpression -NotePropertyValue (ConvertTo-PlaceholderExpression ([string]$w.planItem.automaticValue.expression) $ids) -Force
            }
            # Step 17k: view states and grouping property are items of this run, resolved to their new IDs.
            if ($w.kind -ceq 'view') {
                $plannedView = $w.planItem.view
                $viewStates = [System.Collections.Generic.List[int]]::new()
                foreach ($c in @($plannedView.conditions)) {
                    $stateKey = "$($c.workflow)|$($c.stateRef)"
                    if (-not $stateIds.ContainsKey($stateKey)) {
                        throw (New-BridgeError 'E_MISSING_DEPENDENCY' "View state '$($c.state)' of view '$($w.key)' has no ID.")
                    }
                    $viewStates.Add([int]$stateIds[$stateKey])
                }
                $groupId = 0
                if ([string]$plannedView.groupBy) {
                    $groupKey = "propertyDef:$($plannedView.groupBy)"
                    if (-not $ids.ContainsKey($groupKey)) { throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Grouping property '$($plannedView.groupBy)' has no ID.") }
                    $groupId = [int]$ids[$groupKey]
                }
                $w | Add-Member -NotePropertyName viewStateIds -NotePropertyValue @($viewStates) -Force
                $w | Add-Member -NotePropertyName viewGroupById -NotePropertyValue $groupId -Force
            }
            # Step 17h: precondition properties are propertyDefs of this run, resolved by name to their new IDs.
            if ($w.kind -ceq 'state' -and $w.entry -is [System.Collections.IDictionary] -and $w.entry.Contains('preconditions') -and
                $w.planItem -is [System.Collections.IDictionary] -and $w.planItem.Contains('preconditions')) {
                $resolvedIds = [System.Collections.Generic.List[int]]::new()
                foreach ($precondition in @($w.planItem.preconditions)) {
                    $propertyWork = @($work | Where-Object {
                        $_.kind -ceq 'propertyDef' -and (Test-BridgeNameEqual ([string]$_.name) ([string]$precondition.property))
                    })
                    $propertyKey = if ($propertyWork.Count -eq 1) { "propertyDef:$($propertyWork[0].name)" } else { '' }
                    if (-not $propertyKey -or -not $ids.ContainsKey($propertyKey)) {
                        throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Precondition property '$($precondition.property)' of state '$($w.key)' has no ID.")
                    }
                    $resolvedIds.Add([int]$ids[$propertyKey])
                }
                $w | Add-Member -NotePropertyName preconditionPropertyIds -NotePropertyValue @($resolvedIds) -Force
            }
            if ($w.kind -ceq 'transition') {
                if ($w.entryTransition) {
                    $targetId = [int]$EntryTransitionNoStateIdUnverified
                    $stateRef = [string]$w.entry.to
                    if (-not $stateIds.ContainsKey("$($w.parent)|$stateRef")) {
                        throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Entry target state '$stateRef' of workflow '$($w.parent)' has no ID.")
                    }
                    $secondId = [int]$stateIds["$($w.parent)|$stateRef"]
                } else {
                    foreach ($ref in @([string]$w.entry.from, [string]$w.entry.to)) {
                        if (-not $stateIds.ContainsKey("$($w.parent)|$ref")) { throw (New-BridgeError 'E_MISSING_DEPENDENCY' "State '$ref' of workflow '$($w.parent)' has no ID.") }
                    }
                    $targetId = [int]$stateIds["$($w.parent)|$($w.entry.from)"]
                    $secondId = [int]$stateIds["$($w.parent)|$($w.entry.to)"]
                }
                # Step 17g: the criterion property is a propertyDef of this run, resolved by name to its new ID.
                if ($w.entry -is [System.Collections.IDictionary] -and $w.entry.Contains('condition') -and
                    $w.planItem -is [System.Collections.IDictionary] -and $w.planItem.Contains('condition')) {
                    $propertyWork = @($work | Where-Object {
                        $_.kind -ceq 'propertyDef' -and (Test-BridgeNameEqual ([string]$_.name) ([string]$w.planItem.condition.property))
                    })
                    $propertyKey = if ($propertyWork.Count -eq 1) { "propertyDef:$($propertyWork[0].name)" } else { '' }
                    if (-not $propertyKey -or -not $ids.ContainsKey($propertyKey)) {
                        throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Criterion property '$($w.planItem.condition.property)' of transition '$($w.key)' has no ID.")
                    }
                    $w | Add-Member -NotePropertyName criteriaPropertyId -NotePropertyValue ([int]$ids[$propertyKey]) -Force
                }
            }
            if ($w.kind -ceq 'propertyDef' -and $w.entry.Contains('lookupTarget')) {
                $targetKey = "$($w.entry.lookupTarget.kind):$($w.entry.lookupTarget.name.Trim())"
                if (-not $ids.ContainsKey($targetKey)) { throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Lookup target '$targetKey' has no ID.") }
                $targetId = [int]$ids[$targetKey]
            }
            if ($w.kind -ceq 'implicitClassAssociation') {
                $propertyKey = "propertyDef:$($w.name)"
                if (-not $ids.ContainsKey($propertyKey)) {
                    throw (New-BridgeError 'E_MISSING_DEPENDENCY' "Property '$($w.name)' has no ID.")
                }
                $snapshot = Get-CreatedImplicitClassSnapshot $vault $journal $parentId
                $propertyId = [int]$ids[$propertyKey]
                if (@($snapshot.associations | Where-Object { [int]$_.propertyId -eq $propertyId }).Count -gt 0) {
                    throw (New-BridgeError 'E_PLAN_STALE' "Property '$($w.name)' is already associated with implicit class id $($snapshot.id).")
                }
                $required = $w.entry.Contains('required') -and [bool]$w.entry.required
                $before = @($snapshot.associations | ForEach-Object {
                    [ordered]@{ propertyId = [int]$_.propertyId; required = [bool]$_.required }
                })
                $added = @([ordered]@{ propertyId = $propertyId; required = $required })
                $journalEntry = Add-JournalEntry $journal $w.kind $w.key $w.name $snapshot.id $true @{
                    parentKind = 'objectType'; parentId = $parentId; propertyId = $propertyId; required = $required
                    associationsAdded = $added; associationsBefore = $before
                }
                [void](Save-Journal $journal)
                $expected = @($before) + @($added)
                Set-ImplicitClassAssociations $vault $parentId $snapshot.id $expected
                $after = Get-ClassSnapshot $vault $snapshot.id
                if ($null -eq $after -or -not (Test-ClassAssociationListsEqual $after.associations $expected)) {
                    throw (New-BridgeError 'E_READBACK' "Implicit class association '$($w.key)' did not read back with its complete prior association list.")
                }
                Add-Item $w.kind $w.key $w.name 'create' 'associated' $propertyId
                [void](Save-Journal $journal)
                continue
            }
            if ($w.kind -ceq 'class') {
                $w | Add-Member -NotePropertyName binding -NotePropertyValue (Resolve-ClassBinding $vault $w $plan $ids $journal) -Force
            }
            # Idempotence: re-check name and alias right before the create.
            $hits = @(Find-VaultMatches $vault $w.kind $w.name (Get-EntryAlias $w.entry) $parentId)
            if ($hits.Count -gt 0) {
                throw (New-BridgeError 'E_PLAN_STALE' "$($w.kind) '$($w.key)' now matches existing id $($hits[0].id); stopped before writing it.")
            }
            $notification = if ($w.kind -ceq 'state') { Get-ResolvedWorkflowNotification $w $ids } else { $null }
            $setPermissions = $null
            if ($w.kind -ceq 'state') { $setPermissions = Get-ResolvedStateSetPermissions $w }
            $assignment = $null
            if ($w.kind -ceq 'state') { $assignment = Get-ResolvedStateAssignment $w }
            $propertiesBefore = if ($w.kind -ceq 'valueList') { @(Get-PropertyIds $vault) } else { @() }
            $newId = Invoke-Create $vault $w $parentId $targetId $secondId
            $extra = switch ($w.kind) {
                'value' { @{ listId = $parentId } }
                'state' {
                    $stateExtra = @{ workflowId = $parentId; stateRef = [string]$w.entry.id }
                    if ($null -ne $notification) { $stateExtra.notification = $notification }
                    if ($null -ne $setPermissions) { $stateExtra.setPermissions = $setPermissions }
                    if ($null -ne $assignment) { $stateExtra.createAssignment = $assignment }
                    if ($w.entry.Contains('permissions')) { $stateExtra.permissions = @($w.planItem.permissions) }
                    if ($null -ne $w.PSObject.Properties['preconditionPropertyIds']) {
                        $planned = @($w.planItem.preconditions)
                        $stateExtra.preconditions = @(for ($i = 0; $i -lt $planned.Count; $i++) {
                            [ordered]@{
                                property = [string]$planned[$i].property; propertyId = [int]$w.preconditionPropertyIds[$i]
                                operator = 'isNotMissing'; conditionType = 14; dataType = [string]$planned[$i].dataType
                            }
                        })
                    }
                    $stateExtra
                }
                'transition' {
                    $transitionExtra = @{ workflowId = $parentId; fromRef = [string]$w.entry.from; toRef = [string]$w.entry.to; fromStateId = $targetId; toStateId = $secondId }
                    if ($w.entry.Contains('permissions')) { $transitionExtra.permissions = @($w.planItem.permissions) }
                    if ($w.entryTransition) { $transitionExtra.entryTransition = $true }
                    if ($w.planItem -is [System.Collections.IDictionary] -and $w.planItem.Contains('trigger')) {
                        $transitionExtra.trigger = [ordered]@{ name = [string]$w.planItem.trigger.name; triggerMode = [int]$w.planItem.trigger.triggerMode }
                    }
                    if ($null -ne $w.PSObject.Properties['criteriaPropertyId']) {
                        $c = $w.planItem.condition
                        $transitionExtra.condition = [ordered]@{
                            property = [string]$c.property; propertyId = [int]$w.criteriaPropertyId; operator = [string]$c.operator
                            conditionType = [int]$c.conditionType; dataType = [string]$c.dataType; value = $c.value
                        }
                        if ($c -is [System.Collections.IDictionary] -and $c.Contains('function')) {
                            $transitionExtra.condition.function = [string]$c.function
                            $transitionExtra.condition.dataFunction = [int]$c.dataFunction
                        }
                    }
                    $transitionExtra
                }
                'propertyDef' {
                    if ($w.planItem -is [System.Collections.IDictionary] -and $w.planItem.automaticValue -is [System.Collections.IDictionary]) {
                        $av = [ordered]@{ type = [string]$w.planItem.automaticValue.type }
                        if ($av.type -ceq 'autoNumber') { $av.increment = [int]$w.planItem.automaticValue.increment }
                        else { $av.expression = [string]$w.autoValueExpression; $av.source = [string]$w.planItem.automaticValue.expression }
                        @{ automaticValue = $av }
                    } else { @{} }
                }
                'view' {
                    $plannedConditions = @($w.planItem.view.conditions)
                    @{
                        common = $true; groupBy = [string]$w.planItem.view.groupBy; groupByPropertyId = [int]$w.viewGroupById
                        conditions = @(for ($i = 0; $i -lt $plannedConditions.Count; $i++) {
                            [ordered]@{ state = [string]$plannedConditions[$i].state; stateId = [int]$w.viewStateIds[$i]; conditionType = [int]$plannedConditions[$i].conditionType }
                        })
                    }
                }
                'class' {
                    @{ objectTypeId = $w.binding.objectTypeId; workflowId = $w.binding.workflowId; forceWorkflow = $w.binding.forceWorkflow
                        namePropertyDef = $w.binding.namePropertyDef; associations = @($w.binding.associations) }
                }
                default { @{} }
            }
            [void](Add-JournalEntry $journal $w.kind $w.key $w.name $newId $true $extra)
            [void](Save-Journal $journal)
            if ($ChildKinds -cnotcontains $w.kind) { $ids["$($w.kind):$($w.name)"] = $newId }
            if ($w.kind -ceq 'state') { $stateIds["$($w.parent)|$($w.entry.id)"] = $newId }
            Add-Item $w.kind $w.key $w.name 'create' 'created' $newId
            if ($w.kind -ceq 'state' -and $null -ne $notification) {
                Set-WorkflowStateNotification $vault $parentId $w.name $notification
            }
            if ($w.kind -ceq 'state' -and $null -ne $setPermissions) {
                Set-WorkflowStateSetPermissions $vault $parentId $w.name $setPermissions
            }
            if ($w.kind -ceq 'state' -and $null -ne $assignment) {
                Set-WorkflowStateAssignment $vault $parentId $w.name $assignment
            }
            if ($w.kind -in @('workflow', 'state', 'transition')) {
                $workflowId = if ($w.kind -ceq 'workflow') { $newId } else { $parentId }
                Add-AutomaticWorkflowItems $vault $journal $workflowId $w ($w.kind -ceq 'workflow')
            }
            if ($w.kind -ceq 'valueList') {
                $propertiesAfter = @(Get-PropertyIds $vault)
                $newProperties = @($propertiesAfter | Where-Object { $propertiesBefore -notcontains $_ })
                $observation = [ordered]@{ question = 'value list implicit property'; valueList = $w.name; valueListId = $newId
                    propertyCountBefore = $propertiesBefore.Count; propertyCountAfter = $propertiesAfter.Count; newPropertyIds = $newProperties }
                $journal.observations.Add($observation)
                $result.observations.Add($observation)
                foreach ($propertyId in $newProperties) {
                    [void](Add-JournalEntry $journal 'implicitPropertyDef' $w.key (Get-PropertyName $vault $propertyId) $propertyId $false @{ parentKind = 'valueList'; parentId = $newId })
                    Add-Warning 'W_VALUELIST_PROPERTY' "Value list '$($w.name)' brought property $propertyId." "valueList.$($w.key)"
                }
                [void](Save-Journal $journal)
            }
            if ($w.kind -ceq 'objectType') {
                $implicit = Get-ImplicitItems $vault $newId $w.name
                foreach ($class in $implicit.classes) {
                    [void](Add-JournalEntry $journal 'implicitClass' $w.key $class.name $class.id $false @{ parentKind = 'objectType'; parentId = $newId })
                }
                if ($null -ne $implicit.property) {
                    [void](Add-JournalEntry $journal 'implicitPropertyDef' $w.key $implicit.property.name $implicit.property.id $false @{ parentKind = 'objectType'; parentId = $newId })
                }
                if ($null -ne $implicit.owner) {
                    [void](Add-JournalEntry $journal 'ownerPropertyDef' $w.key $implicit.owner.name $implicit.owner.id $false @{ parentKind = 'objectType'; parentId = $newId })
                }
                $observation = [ordered]@{ question = 'object type implicit items'; objectType = $w.name; objectTypeId = $newId
                    implicitClassIds = @($implicit.classes | ForEach-Object { $_.id }); implicitProperty = $implicit.property; ownerProperty = $implicit.owner }
                $journal.observations.Add($observation)
                $result.observations.Add($observation)
                if (@($implicit.classes).Count -ne 1 -or $null -eq $implicit.property -or $null -eq $implicit.owner) {
                    Add-Warning 'W_IMPLICIT_MISSING' "Object type '$($w.name)' did not show exactly one implicit class, one implicit property and one owner property." "objectType.$($w.key)"
                }
                [void](Save-Journal $journal)
            }
        }
        $journal.status = 'complete'
    } catch {
        $journal.status = 'failed'
        $code = $_.Exception.Data['Code']
        if (-not $code) { $code = 'E_API' }
        Add-Error $code $_.Exception.Message 'apply'
    } finally {
        try { Invoke-Readback $vault $journal $work (Get-KnownIds $work $journal) }
        catch { Add-Error 'E_READBACK' "Readback failed: $($_.Exception.Message)" 'readback' }
        try { $result.counts.after = Get-Counts $vault; $journal.countsAfter = $result.counts.after }
        catch { Add-Error 'E_API' "Counts after apply failed: $($_.Exception.Message)" 'counts' }
        $journal.finishedAt = [DateTime]::UtcNow.ToString('o')
        $result.auditFolder = Save-Journal $journal
    }
}

function Get-CurrentRecord($Vault, $Entry) {
    $id = [int]$Entry.vaultId
    $found = @()
    if ($Entry.kind -ceq 'implicitClassAssociation') {
        $added = Get-JournalAssociationList $Entry 'associationsAdded'
        if ($added.Count -ne 1) { throw (New-BridgeError 'E_NAME_CHECK' "Journal entry for implicit class association '$($Entry.key)' is malformed.") }
        $snapshot = Get-ClassSnapshot $Vault $id
        if ($null -eq $snapshot -or $snapshot.objectType -ne [int]$Entry.parentId) { return $null }
        $matches = @($snapshot.associations | Where-Object { [int]$_.propertyId -eq [int]$added[0].propertyId })
        if ($matches.Count -gt 1) {
            throw (New-BridgeError 'E_NAME_CHECK' "Property id $($added[0].propertyId) is associated more than once with implicit class id $id.")
        }
        if ($matches.Count -eq 1) { return [pscustomobject]@{ id = $id; name = [string]$Entry.name } }
        return $null
    }
    switch ($Entry.kind) {
        { $_ -in @('propertyDef', 'implicitPropertyDef', 'ownerPropertyDef') } {
            $found = @($Vault.PropertyDefOperations.GetPropertyDefsAdmin() | ForEach-Object { $_.PropertyDef } |
                Where-Object { [int]$_.ID -eq $id } | ForEach-Object { [pscustomobject]@{ id = $id; name = [string]$_.Name } })
        }
        'objectType' {
            $found = @($Vault.ObjectTypeOperations.GetObjectTypesAdmin() | ForEach-Object { $_.ObjectType } |
                Where-Object { [int]$_.ID -eq $id } | ForEach-Object { [pscustomobject]@{ id = $id; name = [string]$_.NameSingular } })
        }
        'valueList' {
            $found = @($Vault.ValueListOperations.GetValueListsAdmin() | ForEach-Object { $_.ObjectType } |
                Where-Object { [int]$_.ID -eq $id -and -not $_.RealObjectType } | ForEach-Object { [pscustomobject]@{ id = $id; name = [string]$_.NameSingular } })
        }
        'value' {
            $listId = [int]$Entry.listId
            $lists = @($Vault.ValueListOperations.GetValueListsAdmin() | Where-Object { [int]$_.ObjectType.ID -eq $listId })
            if ($lists.Count -eq 1) {
                $found = @($Vault.ValueListItemOperations.GetValueListItems($listId, $true, 0) |
                    Where-Object { [int]$_.ID -eq $id } | ForEach-Object { [pscustomobject]@{ id = $id; name = [string]$_.Name } })
            }
        }
        { $_ -in @('implicitClass', 'class') } {
            $found = @($Vault.ClassOperations.GetAllObjectClasses() | Where-Object { [int]$_.ID -eq $id } |
                ForEach-Object { [pscustomobject]@{ id = $id; name = [string]$_.Name } })
        }
        'workflow' {
            $snapshot = Get-WorkflowSnapshot $Vault $id
            if ($null -ne $snapshot) { $found = @([pscustomobject]@{ id = $id; name = $snapshot.name }) }
        }
        'userGroup' {
            $matches = @($Vault.UserGroupOperations.GetUserGroupList() | Where-Object { [int]$_.Key -eq $id })
            if ($matches.Count -eq 1) { $found = @([pscustomobject]@{ id = $id; name = [string]$matches[0].Name }) }
        }
        'view' {
            $found = @(Get-VaultViewList $Vault | Where-Object { $_.id -eq $id })
        }
        { $_ -in @('state', 'transition', 'automaticState', 'automaticTransition') } {
            # Search every workflow by ID: a child must not be reported absent only because its parent ID moved.
            $isState = $_ -in @('state', 'automaticState')
            $found = @(Get-AllWorkflowSnapshots $Vault | ForEach-Object { if ($isState) { $_.states } else { $_.transitions } } |
                Where-Object { $_.id -eq $id } | ForEach-Object { [pscustomobject]@{ id = $id; name = [string]$_.name } })
        }
    }
    if ($found.Count -eq 0) { return $null }
    return $found[0]
}

function Test-ReadbackEntryRemovedWithParent($Journal, $Entry) {
    if ($Entry.kind -notin @('implicitClass', 'implicitPropertyDef', 'ownerPropertyDef') -or
        $Entry.parentKind -cne 'objectType' -or
        $Entry -isnot [System.Collections.IDictionary] -or
        -not $Entry.Contains('parentId')) { return $false }
    $parentId = [int]$Entry.parentId
    $parents = @($Journal.entries | Where-Object {
        $_ -is [System.Collections.IDictionary] -and $_.kind -ceq 'objectType' -and
        [int]$_.vaultId -eq $parentId -and
        $_.Contains('removedAt') -and -not [string]::IsNullOrWhiteSpace([string]$_.removedAt)
    })
    return $parents.Count -eq 1
}

function Get-ClassesUsingProperty($Vault, [int]$PropertyId) {
    $users = foreach ($class in $Vault.ClassOperations.GetAllObjectClasses()) {
        $effective = $Vault.ClassOperations.GetObjectClass([int]$class.ID)
        if (@($effective.AssociatedPropertyDefs | Where-Object { [int]$_.PropertyDef -eq $PropertyId }).Count -gt 0) {
            [pscustomobject]@{ id = [int]$class.ID; name = [string]$class.Name }
        }
    }
    return @($users)
}

function Get-TypeClasses($Vault, [int]$TypeId) {
    return @($Vault.ClassOperations.GetObjectClassesAdmin($TypeId) | ForEach-Object { [pscustomobject]@{ id = [int]$_.ID; name = [string]$_.Name } })
}

function Get-LookupProperties($Vault, [int]$ListId) {
    return @($Vault.PropertyDefOperations.GetPropertyDefsAdmin() | ForEach-Object { $_.PropertyDef } |
        Where-Object { $_.BasedOnValueList -and [int]$_.ValueList -eq $ListId } |
        ForEach-Object { [pscustomobject]@{ id = [int]$_.ID; name = [string]$_.Name } })
}

# IDs of the automatic properties M-Files keeps for a list or type (OwnerPropertyDef, and DefaultPropertyDef for a type).
function Get-AutomaticPropertyIds($Vault, [string]$Kind, [int]$Id) {
    $type = if ($Kind -ceq 'objectType') { $Vault.ObjectTypeOperations.GetObjectTypeAdmin($Id).ObjectType } else { $Vault.ValueListOperations.GetValueListAdmin($Id).ObjectType }
    return @(@([int]$type.OwnerPropertyDef, [int]$type.DefaultPropertyDef) | Where-Object { $_ -gt 0 })
}

function Test-InUse($Vault, $Entry, $Journal) {
    $id = [int]$Entry.vaultId
    $children = @($Journal.entries | Where-Object { -not $_.rollback -and [int]$_.parentId -eq $id -and $_.parentKind -ceq $Entry.kind })
    $exemptClasses = @($children | Where-Object { $_.kind -ceq 'implicitClass' } | ForEach-Object { [int]$_.vaultId })
    $exemptProperties = @($children | Where-Object { $_.kind -in @('implicitPropertyDef', 'ownerPropertyDef') } | ForEach-Object { [int]$_.vaultId })
    switch ($Entry.kind) {
        'propertyDef' {
            $users = @(Get-ClassesUsingProperty $Vault $id)
            if ($users.Count -gt 0) { return "used by class '$($users[0].name)' (id $($users[0].id))" }
        }
        { $_ -in @('objectType', 'valueList') } {
            # Exempt by ID only: a foreign property that merely carries the name 'Owner (<type>)' still counts as in use.
            $exemptProperties += @(Get-AutomaticPropertyIds $Vault $Entry.kind $id)
            if ($Entry.kind -ceq 'objectType') {
                $classes = @(Get-TypeClasses $Vault $id | Where-Object { $exemptClasses -notcontains $_.id })
                if ($classes.Count -gt 0) { return "has class '$($classes[0].name)' (id $($classes[0].id)) not created with it" }
            }
            $lookups = @(Get-LookupProperties $Vault $id | Where-Object { $exemptProperties -notcontains $_.id })
            if ($lookups.Count -gt 0) { return "property '$($lookups[0].name)' (id $($lookups[0].id)) points to it" }
        }
        'workflow' {
            $users = @(Get-ClassesUsingWorkflow $Vault $id)
            if ($users.Count -gt 0) { return "used by class '$($users[0].name)' (id $($users[0].id))" }
            # The workflow is removed whole, so every state and transition in it must be a journal item (by ID).
            $journalChildren = @($Journal.entries | Where-Object { $_.kind -in @('state', 'transition', 'automaticState', 'automaticTransition') } | ForEach-Object { [int]$_.vaultId })
            $snapshot = Get-WorkflowSnapshot $Vault $id
            if ($null -ne $snapshot) {
                $foreignStates = @($snapshot.states | Where-Object { $journalChildren -notcontains [int]$_.id })
                if ($foreignStates.Count -gt 0) { return "has state '$($foreignStates[0].name)' (id $($foreignStates[0].id)) not created by this plan" }
                $foreignTransitions = @($snapshot.transitions | Where-Object { $journalChildren -notcontains [int]$_.id })
                if ($foreignTransitions.Count -gt 0) { return "has transition '$($foreignTransitions[0].name)' (id $($foreignTransitions[0].id)) not created by this plan" }
            }
        }
        'state' {
            $users = @(Get-ClassesUsingWorkflow $Vault ([int]$Entry.workflowId))
            if ($users.Count -gt 0) { return "its workflow $($Entry.workflowId) is used by class '$($users[0].name)' (id $($users[0].id))" }
            # A transition that is not in the journal and still points at this state.
            $journalTransitions = @($Journal.entries | Where-Object { $_.kind -in @('transition', 'automaticTransition') } | ForEach-Object { [int]$_.vaultId })
            $refs = @(Get-StateReferences $Vault $id | Where-Object { $journalTransitions -notcontains $_.id })
            if ($refs.Count -gt 0) { return "transition '$($refs[0].name)' (id $($refs[0].id)) not created by this plan references it" }
        }
        'transition' {
            $users = @(Get-ClassesUsingWorkflow $Vault ([int]$Entry.workflowId))
            if ($users.Count -gt 0) { return "its workflow $($Entry.workflowId) is used by class '$($users[0].name)' (id $($users[0].id))" }
        }
        'userGroup' {
            $admin = $Vault.UserGroupOperations.GetUserGroupAdmin($id)
            if (@($admin.UserGroup.Members).Count -gt 0) { return 'has members not created by this plan' }
        }
        'class' {
            # No API member reports the object count of a class; objects are not searched (testVault has none).
            Add-Warning 'W_OBJECTS_NOT_CHECKED' "Objects of class id $id were not checked (no API member reports them); removal relies on the server refusing a class in use." "class.$($Entry.key)"
        }
    }
    return ''
}

function Get-ClassesUsingWorkflow($Vault, [int]$WorkflowId) {
    return @($Vault.ClassOperations.GetAllObjectClasses() | Where-Object { [int]$_.Workflow -eq $WorkflowId } |
        ForEach-Object { [pscustomobject]@{ id = [int]$_.ID; name = [string]$_.Name } })
}

function Get-StateReferences($Vault, [int]$StateId) {
    return @(Get-AllWorkflowSnapshots $Vault | ForEach-Object { $_.transitions } | Where-Object { $_.from -eq $StateId -or $_.to -eq $StateId } |
        ForEach-Object { [pscustomobject]@{ id = $_.id; name = $_.name } })
}

# Fallback only: removes one state or transition by ID from the workflow that holds it; every other child must stay
# before the update is sent.
function Remove-WorkflowChild($Vault, $Entry) {
    $id = [int]$Entry.vaultId
    $isState = $Entry.kind -ceq 'state'
    $holders = @(Get-AllWorkflowSnapshots $Vault | Where-Object {
        @($(if ($isState) { $_.states } else { $_.transitions }) | Where-Object { [int]$_.id -eq $id }).Count -gt 0 })
    if ($holders.Count -ne 1) { throw (New-BridgeError 'E_NAME_CHECK' "$($Entry.kind) id $id is not found in exactly one workflow.") }
    $workflowId = [int]$holders[0].id
    $admin = $Vault.WorkflowOperations.GetWorkflowAdmin($workflowId)
    $collection = if ($Entry.kind -ceq 'state') { $admin.States } else { $admin.StateTransitions }
    $before = @($collection | ForEach-Object { [int]$_.ID })
    $index = 0
    for ($i = 1; $i -le $collection.Count; $i++) {
        if ([int]$collection.Item($i).ID -eq $id) { $index = $i; break }
    }
    if ($index -eq 0) { throw (New-BridgeError 'E_NAME_CHECK' "$($Entry.kind) id $id is not in workflow $workflowId.") }
    $collection.Remove($index)
    $after = @($collection | ForEach-Object { [int]$_.ID })
    $expected = @($before | Where-Object { $_ -ne $id })
    if ($after.Count -ne $expected.Count -or @($expected | Where-Object { $after -notcontains $_ }).Count -gt 0 -or $after -contains $id) {
        throw (New-BridgeError 'E_API' "Local removal of $($Entry.kind) id $id did not remove exactly that item; nothing sent.")
    }
    [void]$Vault.WorkflowOperations.UpdateWorkflowAdmin($admin)
}

function Restore-ImplicitClassAssociation($Vault, $Journal, $Entry) {
    $id = [int]$Entry.vaultId
    $typeId = [int]$Entry.parentId
    $added = Get-JournalAssociationList $Entry 'associationsAdded'
    $before = Get-JournalAssociationList $Entry 'associationsBefore'
    $typeEntry = @($Journal.entries | Where-Object {
        $_.kind -ceq 'objectType' -and $_.rollback -and [int]$_.vaultId -eq $typeId
    })
    if ($typeEntry.Count -ne 1) {
        throw (New-BridgeError 'E_NOT_OURS' "Object type id $typeId was not created by this plan.")
    }
    $classEntry = @($Journal.entries | Where-Object {
        $_.kind -ceq 'implicitClass' -and $_.parentKind -ceq 'objectType' -and
        [int]$_.parentId -eq $typeId -and [int]$_.vaultId -eq $id -and -not $_.rollback
    })
    if ($classEntry.Count -ne 1) {
        throw (New-BridgeError 'E_NOT_OURS' "Class id $id is not the journaled implicit class of object type id $typeId.")
    }
    $snapshot = Get-ClassSnapshot $Vault $id
    if ($null -eq $snapshot -or $snapshot.objectType -ne $typeId) {
        throw (New-BridgeError 'E_NAME_CHECK' "Implicit class id $id changed before association rollback.")
    }
    if ($added.Count -ne 1) { throw (New-BridgeError 'E_NAME_CHECK' "Journal entry for implicit class association '$($Entry.key)' is malformed.") }
    $expected = @($before) + @($added)
    if (-not (Test-ClassAssociationListsEqual $snapshot.associations $expected)) {
        throw (New-BridgeError 'E_PLAN_STALE' "Implicit class id $id changed after apply; its prior associations were not restored.")
    }
    Set-ImplicitClassAssociations $Vault $typeId $id $before
    $restored = Get-ClassSnapshot $Vault $id
    if ($null -eq $restored -or -not (Test-ClassAssociationListsEqual $restored.associations $before)) {
        throw (New-BridgeError 'E_READBACK' "Implicit class id $id did not read back with its prior association snapshot.")
    }
}

function Invoke-Remove($Vault, $Entry) {
    $id = [int]$Entry.vaultId
    switch ($Entry.kind) {
        'implicitClassAssociation' {
            Restore-ImplicitClassAssociation $Vault $script:rollbackJournal $Entry
            return
        }
        'propertyDef' { $Vault.PropertyDefOperations.RemovePropertyDefAdmin($id, $false, 0, $false, $false); return }
        'objectType' { $Vault.ObjectTypeOperations.RemoveObjectTypeAdmin($id); return }
        'value' { $Vault.ValueListItemOperations.RemoveValueListItem([int]$Entry.listId, $id); return }
        'valueList' { $Vault.ValueListOperations.RemoveValueListAdmin($id); return }
        'workflow' { $Vault.WorkflowOperations.RemoveWorkflowAdmin($id); return }
        'userGroup' { $Vault.UserGroupOperations.RemoveUserGroupAdmin($id); return }
        'class' { $Vault.ClassOperations.RemoveObjectClassAdmin($id); return }
        'view' { $Vault.ViewOperations.RemoveView($id); return }
        { $_ -in @('state', 'transition') } { Remove-WorkflowChild $Vault $Entry; return }
    }
    throw (New-BridgeError 'E_NOT_OURS' "Journal kind '$($Entry.kind)' is never removed by the bridge.")
}

# Rollback order: explicit classes, workflows (removed whole with RemoveWorkflowAdmin), transitions and states
# (checked gone; removed by ID only as a fallback), implicit-class associations, property definitions, object types,
# values, and value lists. When a journal-owned implicit class and object type are removed together, the object type
# moves before its associated property definition; the association goes with the parent type.
function Get-RollbackTargets($Journal) {
    $targets = [System.Collections.Generic.List[object]]::new()
    foreach ($kind in @('view', 'class', 'workflow', 'userGroup', 'transition', 'state', 'implicitClassAssociation', 'propertyDef', 'objectType', 'value', 'valueList')) {
        foreach ($entry in @($Journal.entries | Where-Object { $_.kind -ceq $kind -and $_.rollback -and -not ($_.Contains('removedAt') -and $_.removedAt) } | Sort-Object { [int]$_.seq } -Descending)) {
            $targets.Add($entry)
        }
    }
    foreach ($association in @($targets | Where-Object { $_.kind -ceq 'implicitClassAssociation' })) {
        $added = Get-JournalAssociationList $association 'associationsAdded'
        if ($added.Count -ne 1) { continue }
        $typeEntries = @($targets | Where-Object {
            $_.kind -ceq 'objectType' -and [int]$_.vaultId -eq [int]$association.parentId
        })
        $classEntries = @($Journal.entries | Where-Object {
            $_.kind -ceq 'implicitClass' -and $_.parentKind -ceq 'objectType' -and
            [int]$_.parentId -eq [int]$association.parentId -and
            [int]$_.vaultId -eq [int]$association.vaultId -and -not $_.rollback
        })
        $propertyEntries = @($targets | Where-Object {
            $_.kind -ceq 'propertyDef' -and [int]$_.vaultId -eq [int]$added[0].propertyId
        })
        if ($typeEntries.Count -ne 1 -or $classEntries.Count -ne 1 -or $propertyEntries.Count -ne 1) { continue }
        $typeIndex = -1
        $propertyIndex = -1
        for ($index = 0; $index -lt $targets.Count; $index++) {
            if ([object]::ReferenceEquals($targets[$index], $typeEntries[0])) { $typeIndex = $index }
            if ([object]::ReferenceEquals($targets[$index], $propertyEntries[0])) { $propertyIndex = $index }
        }
        if ($typeIndex -lt 0 -or $propertyIndex -lt 0 -or $typeIndex -lt $propertyIndex) { continue }
        $typeTarget = $targets[$typeIndex]
        $targets.RemoveAt($typeIndex)
        $propertyIndex = -1
        for ($index = 0; $index -lt $targets.Count; $index++) {
            if ([object]::ReferenceEquals($targets[$index], $propertyEntries[0])) { $propertyIndex = $index; break }
        }
        if ($propertyIndex -lt 0) { throw (New-BridgeError 'E_NAME_CHECK' 'The journaled property target disappeared during rollback ordering.') }
        $targets.Insert($propertyIndex, $typeTarget)
    }
    return $targets
}

function Test-ImplicitClassAssociationGoesWithParentObjectType($Vault, $Journal, $Entry) {
    $id = [int]$Entry.vaultId
    $typeId = [int]$Entry.parentId
    $added = Get-JournalAssociationList $Entry 'associationsAdded'
    $before = Get-JournalAssociationList $Entry 'associationsBefore'
    if ($added.Count -ne 1) {
        throw (New-BridgeError 'E_NAME_CHECK' "Journal entry for implicit class association '$($Entry.key)' is malformed.")
    }
    $typeEntries = @($Journal.entries | Where-Object {
        $_.kind -ceq 'objectType' -and $_.rollback -and [int]$_.vaultId -eq $typeId
    })
    if ($typeEntries.Count -ne 1) {
        throw (New-BridgeError 'E_NOT_OURS' "Object type id $typeId is not scheduled for removal by this journal.")
    }
    $parentAlreadyRemoved = $typeEntries[0].Contains('removedAt') -and $typeEntries[0].removedAt
    $classEntries = @($Journal.entries | Where-Object {
        $_.kind -ceq 'implicitClass' -and $_.parentKind -ceq 'objectType' -and
        [int]$_.parentId -eq $typeId -and [int]$_.vaultId -eq $id -and -not $_.rollback
    })
    if ($classEntries.Count -ne 1) {
        throw (New-BridgeError 'E_NOT_OURS' "Class id $id is not the journaled implicit class of object type id $typeId.")
    }
    $propertyId = [int]$added[0].propertyId
    if ($script:SystemPropertyIds -contains $propertyId -or
        @($before | Where-Object { [int]$_.propertyId -eq $propertyId }).Count -gt 0) {
        throw (New-BridgeError 'E_UNSUPPORTED' "Property id $propertyId is a built-in or pre-existing association and is not removed.")
    }
    $propertyEntries = @($Journal.entries | Where-Object {
        $_.kind -ceq 'propertyDef' -and $_.rollback -and [int]$_.vaultId -eq $propertyId
    })
    if ($propertyEntries.Count -ne 1) {
        throw (New-BridgeError 'E_NOT_OURS' "Property id $propertyId is not scheduled for removal by this journal.")
    }
    if (-not (Test-BridgeNameEqual ([string]$propertyEntries[0].name) ([string]$Entry.name))) {
        throw (New-BridgeError 'E_NAME_CHECK' "Journaled property id $propertyId does not match the implicit class association name.")
    }
    $snapshot = Get-ClassSnapshot $Vault $id
    if ($null -eq $snapshot) {
        if ($parentAlreadyRemoved) { return $false }
        throw (New-BridgeError 'E_NAME_CHECK' "Implicit class id $id changed before association rollback.")
    }
    if ($snapshot.objectType -ne $typeId -or
        -not (Test-BridgeNameEqual ([string]$snapshot.name) ([string]$classEntries[0].name))) {
        throw (New-BridgeError 'E_NAME_CHECK' "Implicit class id $id changed before association rollback.")
    }
    $matches = @($snapshot.associations | Where-Object { [int]$_.propertyId -eq $propertyId })
    if ($parentAlreadyRemoved) {
        if ($matches.Count -eq 0) { return $false }
        throw (New-BridgeError 'E_PLAN_STALE' "Object type id $typeId is journaled as removed but its implicit class still has property id $propertyId.")
    }
    if ($matches.Count -eq 0) { return $false }
    if ($matches.Count -ne 1) {
        throw (New-BridgeError 'E_NAME_CHECK' "Property id $propertyId is associated more than once with implicit class id $id.")
    }
    if ([bool]$matches[0].required -ne [bool]$added[0].required) {
        throw (New-BridgeError 'E_PLAN_STALE' "Required flag for property id $propertyId changed after apply.")
    }
    $expected = @($before) + @($added)
    if (-not (Test-ClassAssociationListsEqual $snapshot.associations $expected)) {
        throw (New-BridgeError 'E_PLAN_STALE' "Implicit class id $id changed after apply; its prior associations were not restored.")
    }
    return $true
}

function Invoke-RollbackPlan([string]$Id, [bool]$DoApply) {
    $result.command = 'rollback'
    $result.dryRun = -not $DoApply
    $result.planId = ConvertTo-PlanGuid $Id
    $journal = Get-Journal $Id
    if ($null -eq $journal) {
        Add-Error 'E_NOT_OURS' 'No journal for this plan; the bridge removes only what its journal lists.' 'journal'
        return
    }
    $result.vault = [string]$journal.vaultName
    $guid = [guid]::Empty
    if ([string]$journal.vaultName -cne $ExpectedVaultName -or -not (Test-BoundVaultGuid ([string]$journal.vaultGuid))) {
        Add-Error 'E_VAULT_NOT_ALLOWED' "The journal target must be $ExpectedVaultName with its recorded GUID." 'journal'
        return
    }
    if (@(Get-ProvisioningJournalEntries $journal | Where-Object { $_.kind -in @('login', 'vaultUser') }).Count -gt 0) {
        Invoke-ProvisioningLiveRollback $Id $journal $DoApply
        return
    }
    Assert-UserGroupRollbackGuard $journal
    if ($DoApply -and -not $OpenGroupGuard -and (Test-GroupsOnlyJournalScope $journal)) {
        Add-Error 'E_GROUP_GUARD_CLOSED' 'Groups-only rollback requires -OpenGroupGuard.' 'rollback'
        return
    }
    $vault = (Connect-BridgeVault).Vault
    if (-not (Test-ConnectedVault $vault 'target')) { return }
    $result.counts.before = Get-Counts $vault
    $targets = @(Get-RollbackTargets $journal)
    $live = [System.Collections.Generic.List[object]]::new()
    $goesWithParentObjectType = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in $targets) {
        if ($entry.kind -ceq 'implicitClassAssociation') {
            try {
                if (Test-ImplicitClassAssociationGoesWithParentObjectType $vault $journal $entry) {
                    $goesWithParentObjectType.Add($entry)
                    Add-Item $entry.kind $entry.key $entry.name 'delete' 'goes with parent object type' $entry.vaultId
                    continue
                }
            } catch {
                $code = $_.Exception.Data['Code']
                if (-not $code) { $code = 'E_API' }
                Add-Error $code $_.Exception.Message "implicitClassAssociation.$($entry.key)"
                Add-Item $entry.kind $entry.key $entry.name 'refuse' $_.Exception.Message $entry.vaultId
                continue
            }
        }
        $current = Get-CurrentRecord $vault $entry
        if ($null -eq $current) {
            Add-Item $entry.kind $entry.key $entry.name 'none' 'already absent' $entry.vaultId
            Add-Warning 'W_ALREADY_ABSENT' "$($entry.kind) id $($entry.vaultId) is already absent." "$($entry.kind).$($entry.key)"
        } elseif (-not (Test-BridgeNameEqual ([string]$current.name) ([string]$entry.name))) {
            Add-Error 'E_NAME_CHECK' "id $($entry.vaultId) is now named '$($current.name)', journal says '$($entry.name)'." "$($entry.kind).$($entry.key)"
            Add-Item $entry.kind $entry.key $entry.name 'refuse' 'name check failed' $entry.vaultId
        } else {
            $live.Add($entry)
        }
    }
    if (-not $DoApply) {
        $wholeWorkflows = @($live | Where-Object { $_.kind -ceq 'workflow' } | ForEach-Object { [int]$_.vaultId })
        foreach ($entry in $live) {
            $reason = if ($entry.kind -in @('state', 'transition') -and $wholeWorkflows -contains [int]$entry.workflowId) { 'dry run: would go with its workflow' } else { 'dry run: would remove' }
            Add-Item $entry.kind $entry.key $entry.name 'delete' $reason $entry.vaultId
        }
        Add-RollbackSummary $vault $journal $null
        Add-Warning 'W_DRY_RUN' 'Dry run: nothing was removed. Use -Rollback <planId> -Apply and type testVault to remove.' 'rollback'
        return
    }
    if ($result.errors.Count -gt 0) {
        Add-RollbackSummary $vault $journal $null
        Add-Warning 'W_NOTHING_WRITTEN' 'Rollback refused before any removal.' 'rollback'
        return
    }
    if ($live.Count -eq 0) {
        Add-RollbackSummary $vault $journal $null
        Add-Warning 'W_NOTHING_TO_DO' 'Every journal item is already removed; nothing written.' 'rollback'
        return
    }
    $approval = Confirm-Write 'rollback' $result.planId (Get-JournalSha256 $result.planId)
    if ($null -eq $approval) { return }
    $journal.rollbackApproval = $approval
    $journal.status = 'rollingBack'
    $script:rollbackJournal = $journal
    $result.auditFolder = Save-Journal $journal
    $stop = $null
    try {
        foreach ($entry in $live) {
            $stop = $entry
            $reason = 'removed'
            if ($entry.kind -in @('state', 'transition')) {
                $parent = @($journal.entries | Where-Object { $_.kind -ceq 'workflow' -and $_.rollback -and [int]$_.vaultId -eq [int]$entry.workflowId -and $_.Contains('removedAt') -and $_.removedAt })
                if ($parent.Count -gt 0) {
                    if ($null -eq (Get-CurrentRecord $vault $entry)) {
                        $entry.removedAt = [DateTime]::UtcNow.ToString('o')
                        $entry.removedRun = $result.startedAt
                        $entry.removedWith = 'workflow'
                        [void](Save-Journal $journal)
                        Add-Item $entry.kind $entry.key $entry.name 'delete' 'removed with its workflow' $entry.vaultId
                        continue
                    }
                    Add-Warning 'W_IMPLICIT_REMAINS' "$($entry.kind) id $($entry.vaultId) is still found after workflow $($entry.workflowId) was removed; removing it by ID (fallback)." "$($entry.kind).$($entry.key)"
                    $reason = 'removed by ID (fallback)'
                }
            }
            $current = Get-CurrentRecord $vault $entry
            if ($null -eq $current -or -not (Test-BridgeNameEqual ([string]$current.name) ([string]$entry.name))) {
                throw (New-BridgeError 'E_NAME_CHECK' "$($entry.kind) id $($entry.vaultId) changed before removal.")
            }
            $inUse = Test-InUse $vault $entry $journal
            if ($inUse) { throw (New-BridgeError 'E_IN_USE' "$($entry.kind) '$($entry.key)' $inUse.") }
            Invoke-Remove $vault $entry
            $entry.removedAt = [DateTime]::UtcNow.ToString('o')
            $entry.removedRun = $result.startedAt
            [void](Save-Journal $journal)
            Add-Item $entry.kind $entry.key $entry.name 'delete' $reason $entry.vaultId
            if ($entry.kind -ceq 'objectType') {
                $coupledAssociations = @($goesWithParentObjectType | Where-Object { [int]$_.parentId -eq [int]$entry.vaultId })
                foreach ($association in $coupledAssociations) {
                    $association.removedAt = $entry.removedAt
                    $association.removedRun = $entry.removedRun
                }
                if ($coupledAssociations.Count -gt 0) { [void](Save-Journal $journal) }
            }
            if ($entry.kind -ceq 'workflow') {
                $workflowChildren = @($journal.entries | Where-Object { $_.kind -in @('state', 'transition') -and [int]$_.workflowId -eq [int]$entry.vaultId })
                $stillFound = @($workflowChildren | Where-Object { $null -ne (Get-CurrentRecord $vault $_) })
                $result.observations.Add([ordered]@{ question = 'workflow children gone after workflow removal'; workflowId = [int]$entry.vaultId; journalChildren = $workflowChildren.Count; stillFound = $stillFound.Count })
            }
        }
        $stop = $null
        $journal.status = 'rolledBack'
    } catch {
        $journal.status = 'rollbackFailed'
        $code = $_.Exception.Data['Code']
        if (-not $code) { $code = 'E_API' }
        Add-Error $code $_.Exception.Message 'rollback'
        if ($null -ne $stop) { $stop = [pscustomobject]@{ entry = $stop; reason = "$code $($_.Exception.Message)" } }
    } finally {
        foreach ($entry in @($journal.entries | Where-Object { -not $_.rollback })) {
            $parentRemoved = @($journal.entries | Where-Object { $_.rollback -and [int]$_.vaultId -eq [int]$entry.parentId -and $_.kind -ceq $entry.parentKind -and $_.Contains('removedAt') -and $_.removedAt }).Count -gt 0
            if (-not $parentRemoved) { continue }
            $stillThere = $null -ne (Get-CurrentRecord $vault $entry)
            $observation = [ordered]@{ question = 'implicit item removed with its parent'; kind = $entry.kind; id = [int]$entry.vaultId; parentKind = $entry.parentKind; parentId = [int]$entry.parentId; removedWithParent = -not $stillThere }
            $result.observations.Add($observation)
            if ($stillThere) { Add-Warning 'W_IMPLICIT_REMAINS' "$($entry.kind) id $($entry.vaultId) remains after its $($entry.parentKind) was removed; the bridge does not remove it separately." "$($entry.kind).$($entry.key)" }
        }
        Add-RollbackSummary $vault $journal $stop
        $journal.rolledBackAt = [DateTime]::UtcNow.ToString('o')
        $result.auditFolder = Save-Journal $journal
    }
}

# Rollback report: removed (with IDs), remaining (with the reason), counts now against countsBefore of the journal.
function Add-RollbackSummary($Vault, $Journal, $Stop) {
    foreach ($entry in $Journal.entries) {
        $removed = $entry.Contains('removedAt') -and $entry.removedAt
        $present = $null -ne (Get-CurrentRecord $Vault $entry)
        $line = [ordered]@{ kind = $entry.kind; key = $entry.key; name = $entry.name; vaultId = [int]$entry.vaultId; reason = '' }
        if ($entry.rollback) {
            if ($removed) {
                $parentRemoved = $entry.kind -ceq 'implicitClassAssociation' -and
                    @($Journal.entries | Where-Object {
                        $_.kind -ceq 'objectType' -and [int]$_.vaultId -eq [int]$entry.parentId -and
                        $_.Contains('removedAt') -and $_.removedAt
                    }).Count -gt 0
                $line.reason = if ($parentRemoved) { 'goes with parent object type' }
                    elseif ($entry.Contains('removedRun') -and $entry.removedRun -ceq $result.startedAt) { 'removed by this run' }
                    else { 'removed by an earlier run' }
                $result.rollbackRemoved.Add($line)
            } elseif (-not $present) {
                $line.reason = 'already absent from the vault'
                $result.rollbackRemoved.Add($line)
            } else {
                $line.reason = if ($null -ne $Stop -and [int]$Stop.entry.vaultId -eq [int]$entry.vaultId -and $Stop.entry.kind -ceq $entry.kind) { "stopped here: $($Stop.reason)" }
                    elseif ($null -ne $Stop) { 'not reached: rollback stopped earlier' }
                    elseif ($result.dryRun) { 'dry run: would remove' }
                    else { 'not removed' }
                $result.rollbackRemaining.Add($line)
            }
        } elseif ($present) {
            $line.reason = "automatic item of $($entry.parentKind) $($entry.parentId); never removed separately; goes with its parent"
            $result.rollbackRemaining.Add($line)
        } else {
            $line.reason = "automatic item; gone with $($entry.parentKind) $($entry.parentId)"
            $result.rollbackRemoved.Add($line)
        }
    }
    $result.counts.after = Get-Counts $Vault
    $Journal.countsAfterRollback = $result.counts.after
    if ($null -ne $Journal.countsBefore) {
        $delta = [ordered]@{}
        foreach ($field in @('valueLists', 'objectTypes', 'properties', 'classes', 'workflows')) {
            $difference = [int]$result.counts.after[$field] - [int]$Journal.countsBefore[$field]
            if ($difference -ne 0) { $delta[$field] = $difference }
        }
        $same = $delta.Count -eq 0
        $result.countsCheck = [ordered]@{ against = 'journal countsBefore'; match = $same; delta = $delta }
        $result.observations.Add([ordered]@{ question = 'counts back to the pre-apply state'; match = $same })
        if (-not $same) {
            $text = ($delta.Keys | ForEach-Object { '{0} {1:+0;-0}' -f $_, $delta[$_] }) -join ', '
            Add-Warning 'W_COUNTS_DIFFER' "Counts differ from the counts before apply: $text." 'counts'
        }
    }
}

function Invoke-ProvisioningLiveReadback([string]$Id, $Journal) {
    Assert-UserGroupReadbackGuard $Journal
    $result.command = 'readback'
    $result.planId = ConvertTo-PlanGuid $Id
    $result.vault = [string]$Journal.vaultName
    $guid = [guid]::Empty
    if ($Journal.vaultName -cne $ExpectedVaultName -or
        -not (Test-BoundVaultGuid ([string]$Journal.vaultGuid))) {
        Add-Error 'E_VAULT_NOT_ALLOWED' 'The journal target does not match testVault and its recorded GUID.' 'journal'
        return
    }
    $docsDirectory = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\docs'))
    $evidencePath = Get-ProvisioningLatestEvidencePath $docsDirectory $result.planId
    $connection = Connect-BridgeVault
    if (-not (Test-ConnectedVault $connection.Vault 'target')) { return }
    $adapter = New-ProvisioningRecoveryAdapter (New-ProvisioningMFilesAdapter $connection.Server $connection.Vault)
    $recovery = if ($Journal.rollbackOperation -cin @('disable', 'deleteFirst') -or
        @($Journal.entries | Where-Object { $_.rollbackStatus -in @('disabled', 'alreadyDisabled', 'deleted', 'disabledFallback') }).Count -gt 0) {
        if ($ProvisioningProfile -ceq 'PersonGroup') {
            Invoke-PersonGroupDisabledReadback $Journal $adapter
        } else { Invoke-ProvisioningDisabledReadbackWithAdapter $Journal $adapter }
    } else { Invoke-ProvisioningReadbackWithAdapter $Journal $adapter }
    Add-ProvisioningRecoveryResult $recovery 'readback'
    $result.provisioning.evidenceFile = [IO.Path]::GetFileName($evidencePath)
    $result.dryRun = $true
}

function Invoke-ProvisioningLegacyLiveRollback([string]$Id, $Journal, [bool]$DoApply) {
    Assert-UserGroupRollbackGuard $Journal
    $result.command = 'rollback'
    $result.planId = ConvertTo-PlanGuid $Id
    $result.vault = [string]$Journal.vaultName
    $docsDirectory = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\docs'))
    $evidencePath = Get-ProvisioningLatestEvidencePath $docsDirectory $result.planId
    if (-not $DoApply) {
        $result.dryRun = $true
        $result.provisioning = [ordered]@{
            status = 'dryRun'
            entries = @(Get-ProvisioningJournalEntries $Journal | Where-Object {
                $_.rollbackOwned -eq $true -and -not (Get-ProvisioningField $_ 'removedAt' '')
            }).Count
            evidenceFile = [IO.Path]::GetFileName($evidencePath)
        }
        Add-Warning 'W_DRY_RUN' 'Dry run: nothing was removed. Use bridge-approve.ps1 -Rollback and -Apply for the approved rollback.' 'rollback'
        return
    }
    if (-not $ApprovalFile) {
        Add-Error 'E_NOT_APPROVED' 'A valid bridge-approve.ps1 rollback approval is required.' 'approval'
        return
    }
    $approval = Use-ApprovalFile 'rollback' $result.planId (Get-JournalSha256 $result.planId)
    if ($null -eq $approval) { return }
    $connection = Connect-BridgeVault
    if (-not (Test-ConnectedVault $connection.Vault 'target')) { return }
    $realAdapter = New-ProvisioningMFilesAdapter $connection.Server $connection.Vault
    $recoveryAdapter = New-ProvisioningRecoveryAdapter $realAdapter
    $recovery = Invoke-ProvisioningRollbackWithAdapter $Journal $recoveryAdapter
    Add-ProvisioningRecoveryResult $recovery 'rollback'
    $result.provisioning.evidenceFile = [IO.Path]::GetFileName($evidencePath)
    $Journal.rollbackApproval = $approval
    $Journal.status = [string]$recovery.status
    $Journal.rollbackFinishedAt = [DateTime]::UtcNow.ToString('o')
    foreach ($item in @($recovery.items | Where-Object { $_.status -in @('removed', 'alreadyAbsent') })) {
        foreach ($entry in @($Journal.entries | Where-Object {
            $_.kind -ceq $item.kind -and $_.sequence -eq $item.sequence
        })) {
            $entry.status = 'removed'
            $entry.rollbackStatus = [string]$item.status
            $entry.removedAt = $Journal.rollbackFinishedAt
        }
    }
    [void](Save-Journal $Journal)
    try {
        $snapshotAdapter = New-ProvisioningApplyAdapter $realAdapter (Get-ProvisioningFirstPassApiFields) `
            (Join-Path $PSScriptRoot '..\..\IngestionPropertiesMfiles\Interop.MFilesAPI.dll')
        $snapshot = Get-ProvisioningSnapshot $snapshotAdapter
        if ($null -eq $snapshot) { throw (New-BridgeError 'E_API_READ' 'The after-rollback snapshot is incomplete.') }
        $source = Get-ProvisioningLiveEvidenceSource $connection.Vault $snapshot
        $evidence = Write-ProvisioningEvidenceFile $evidencePath $null $source
        $result.provisioning.evidenceComparison = $evidence.comparison
        if ($evidence.evidenceFile) { $result.provisioning.evidenceFile = [string]$evidence.evidenceFile }
    } catch {
        Add-Error 'E_EVIDENCE_WRITE' 'After-rollback evidence could not be written.' 'evidence'
    }
    $result.dryRun = $false
    $result.auditFolder = [IO.Path]::GetDirectoryName((Get-JournalPath $Id))
}

function Invoke-ProvisioningLiveRollback([string]$Id, $Journal, [bool]$DoApply) {
    Assert-UserGroupRollbackGuard $Journal
    $result.command = 'rollback'
    $result.planId = ConvertTo-PlanGuid $Id
    $result.vault = [string]$Journal.vaultName
    $docsDirectory = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\docs'))
    $evidencePath = Get-ProvisioningLatestEvidencePath $docsDirectory $result.planId
    if (-not $DoApply) {
        $result.dryRun = $true
        $result.provisioning = @{
            status = 'dryRun'
            operation = 'disable'
            entries = @($Journal.entries | Where-Object { $_.rollbackOwned -eq $true -and $_.rollbackStatus -notin @('disabled', 'alreadyDisabled') }).Count
            evidenceFile = [IO.Path]::GetFileName($evidencePath)
        }
        if ($ProvisioningProfile -ceq 'PersonGroup') {
            $result.provisioning.operation = 'personGroup'
            $result.provisioning['membershipsToRemove'] = @($Journal.entries | Where-Object {
                $_.kind -ceq 'membership' -and $_.rollbackOwned -eq $true -and $_.rollbackStatus -cne 'removed'
            }).Count
            $result.provisioning['groupsToRetain'] = @($Journal.entries | Where-Object kind -CEQ 'group').Count
            $result.provisioning['accountsToDisable'] = @($Journal.entries | Where-Object {
                $_.kind -in @('login', 'vaultUser') -and $_.rollbackOwned -eq $true -and
                $_.rollbackStatus -notin @('disabled', 'alreadyDisabled')
            }).Count
        }
        if ($DeleteOwnedAccounts) {
            # PRD D62: previously disabled owned accounts may also be deleted; deleted ones are not counted again.
            $toDelete = @($Journal.entries | Where-Object {
                $_.kind -in @('login', 'vaultUser') -and $_.rollbackOwned -eq $true -and
                $_.rollbackStatus -cnotin @('deleted', 'alreadyDeleted')
            }).Count
            $result.provisioning['deleteFirst'] = $true
            $result.provisioning['accountsToDelete'] = $toDelete
            $result.provisioning['fallback'] = 'disable'
            if ($ProvisioningProfile -cne 'PersonGroup') {
                $result.provisioning.operation = 'deleteFirst'
                $result.provisioning.entries = $toDelete
            }
            Add-Warning 'W_DRY_RUN' 'Dry run: owned person accounts would be deleted when every D62 condition holds (memberships, vault user, login, validated after each step); otherwise disabled.' 'rollback'
            return
        }
        Add-Warning 'W_DRY_RUN' 'Dry run: owned person accounts would be disabled, never deleted.' 'rollback'
        return
    }
    if (-not $ApprovalFile) { Add-Error 'E_NOT_APPROVED' 'A rollback approval is required.' 'approval'; return }
    $approval = Use-ApprovalFile 'rollback' $result.planId (Get-JournalSha256 $result.planId)
    if ($null -eq $approval) { return }
    $connection = Connect-BridgeVault
    if (-not (Test-ConnectedVault $connection.Vault 'target')) { return }
    $realAdapter = New-ProvisioningMFilesAdapter $connection.Server $connection.Vault
    $adapter = New-ProvisioningDisableAdapter $realAdapter -DeleteFirst:([bool]$DeleteOwnedAccounts)
    if ($ProvisioningProfile -ceq 'PersonGroup') {
        $realAdapter = New-ProvisioningMFilesAdapter $connection.Server $connection.Vault -ProvisioningProfile PersonGroup
        $adapter = New-ProvisioningDisableAdapter $realAdapter -PersonGroup -DeleteFirst:([bool]$DeleteOwnedAccounts)
    }
    $adapter['RecordCompletion'] = {
        param($Entry, [string]$Status, $Detail)
        $Entry.rollbackStatus = $Status
        if ($Status -in @('disabled', 'alreadyDisabled', 'disabledFallback')) {
            if (-not (Get-ProvisioningField $Entry 'disabledAt')) { $Entry.disabledAt = [DateTime]::UtcNow.ToString('o') }
            if ($Status -ceq 'disabledFallback' -and $null -ne $Detail) {
                $Entry.fallbackStep = [string]$Detail.failedStep
                $Entry.fallbackReason = [string]$Detail.reason
            }
        } elseif ($Status -in @('removed', 'deleted')) {
            $Entry.removedAt = [DateTime]::UtcNow.ToString('o')
        }
        [void](Save-Journal $Journal)
    }
    if ($ProvisioningProfile -ceq 'PersonGroup') {
        $journalToCheckpoint = $Journal
        $saveCheckpoint = ${function:Save-Journal}
        $adapter['RecordCompletion'] = {
            param($Entry, [string]$Status, $Detail)
            $Entry.rollbackStatus = $Status
            if ($Status -in @('disabled', 'alreadyDisabled', 'disabledFallback')) {
                if (-not (Get-ProvisioningField $Entry 'disabledAt')) { $Entry.disabledAt = [DateTime]::UtcNow.ToString('o') }
                if ($Status -ceq 'disabledFallback' -and $null -ne $Detail) {
                    $Entry.fallbackStep = [string]$Detail.failedStep
                    $Entry.fallbackReason = [string]$Detail.reason
                }
            } elseif ($Status -in @('removed', 'deleted')) { $Entry.removedAt = [DateTime]::UtcNow.ToString('o') }
            [void](& $saveCheckpoint $journalToCheckpoint)
        }.GetNewClosure()
    }
    $Journal.rollbackOperation = if ($DeleteOwnedAccounts) { 'deleteFirst' } else { 'disable' }
    $recovery = Invoke-ProvisioningDeleteGateScope ([bool]$DeleteOwnedAccounts) {
        if ($ProvisioningProfile -ceq 'PersonGroup') {
            Invoke-PersonGroupRollbackWithAdapter $Journal $adapter
        } elseif ($DeleteOwnedAccounts) {
            Invoke-ProvisioningDeleteFirstRollbackWithAdapter $Journal $adapter
        } else { Invoke-ProvisioningDisableRollbackWithAdapter $Journal $adapter }
    }
    Add-ProvisioningRecoveryResult $recovery 'rollback'
    $result.provisioning.evidenceFile = [IO.Path]::GetFileName($evidencePath)
    $Journal.rollbackApproval = $approval
    $Journal.status = $recovery.status
    $Journal.rollbackFinishedAt = [DateTime]::UtcNow.ToString('o')
    foreach ($item in @($recovery.items | Where-Object { $_.status -in @('disabled', 'alreadyDisabled', 'disabledFallback', 'deleted') })) {
        foreach ($entry in @($Journal.entries | Where-Object { $_.kind -ceq $item.kind -and $_.sequence -eq $item.sequence })) {
            $entry.rollbackStatus = $item.status
            if ($item.status -ceq 'deleted') {
                if (-not (Get-ProvisioningField $entry 'removedAt')) { $entry.removedAt = $Journal.rollbackFinishedAt }
            } elseif (-not (Get-ProvisioningField $entry 'disabledAt')) { $entry.disabledAt = $Journal.rollbackFinishedAt }
        }
    }
    [void](Save-Journal $Journal)
    try {
        $snapshotAdapter = New-ProvisioningApplyAdapter $realAdapter (Get-ProvisioningFirstPassApiFields) `
            (Join-Path $PSScriptRoot '..\..\IngestionPropertiesMfiles\Interop.MFilesAPI.dll')
        $snapshot = Get-ProvisioningSnapshot $snapshotAdapter
        if ($null -eq $snapshot) { throw 'Snapshot is incomplete.' }
        $source = Get-ProvisioningLiveEvidenceSource $connection.Vault $snapshot
        $evidence = Write-ProvisioningEvidenceFile $evidencePath $null $source $Journal
        $result.provisioning.evidenceComparison = $evidence.comparison
        if ($evidence.evidenceFile) { $result.provisioning.evidenceFile = [string]$evidence.evidenceFile }
        if ($evidence.comparison.different -gt 0) {
            Add-Error 'E_EVIDENCE_DIFFERENT' 'After-rollback evidence differs from the baseline and the owned disabled or deleted identities.' 'evidence'
        }
    } catch { Add-Error 'E_EVIDENCE_WRITE' 'After-rollback evidence could not be written.' 'evidence' }
    $result.dryRun = $false
}

function Invoke-ReadbackPlan([string]$Id) {
    $result.command = 'readback'
    $result.dryRun = $true
    $result.planId = ConvertTo-PlanGuid $Id
    $journal = Get-Journal $Id
    if ($null -eq $journal) { Add-Error 'E_NOT_OURS' 'No journal for this plan.' 'journal'; return }
    if (@(Get-ProvisioningJournalEntries $journal | Where-Object { $_.kind -in @('login', 'vaultUser') }).Count -gt 0) {
        Invoke-ProvisioningLiveReadback $Id $journal
        return
    }
    Assert-UserGroupReadbackGuard $journal
    $result.vault = [string]$journal.vaultName
    $plan = Get-StoredPlan $Id
    if (-not (Test-PlanTarget $plan)) { return }
    $blueprint = Get-PlanBlueprint $plan
    if ($null -eq $blueprint) { return }
    $result.blueprintVersion = [string]$blueprint.version
    $vault = (Connect-BridgeVault).Vault
    if (-not (Test-ConnectedVault $vault 'target')) { return }
    $work = @(Get-WorkList $plan $blueprint)
    Invoke-Readback $vault $journal $work (Get-KnownIds $work $journal)
    $result.counts.now = Get-Counts $vault
    $result.observations.Add([ordered]@{ question = 'journal status'; status = [string]$journal.status })
}

# Read-only vault counts for vault_status and bridge-approve.ps1; never writes.
function Invoke-StatusCheck {
    $result.command = 'status'
    $result.dryRun = $true
    $result.vault = $ExpectedVaultName
    $vault = (Connect-BridgeVault).Vault
    if (-not (Test-ConnectedVault $vault 'target')) { return }
    $result.counts.now = Get-Counts $vault
}

function Invoke-Main {
    if ($PSVersionTable.PSVersion.Major -lt 7) { throw (New-BridgeError 'E_API' 'PowerShell 7 is required.') }
    if ($ProvisioningProfile -ceq 'PersonGroup' -and (-not $OpenProvisioningGuard -or $Status)) {
        throw (New-BridgeError 'E_PROVISIONING_GUARD_REQUIRED' 'PersonGroup requires -OpenProvisioningGuard and an apply, readback or rollback mode.')
    }
    if ($OpenProvisioningGuard -and -not (Test-ProvisioningInteractiveConsole)) {
        throw (New-BridgeError 'E_PROVISIONING_GUARD_INTERACTIVE' 'The provisioning guard requires an interactive PowerShell 7 console.')
    }
    $modes = @(@($PlanId, $Rollback, $Readback) | Where-Object { $_ })
    if ($OpenGroupGuard -and ($Status -or $Readback)) {
        throw (New-BridgeError 'E_SCHEMA' '-OpenGroupGuard is used only with -PlanId or -Rollback.')
    }
    if ($OpenSetPermissionsGuard -and -not $PlanId) {
        throw (New-BridgeError 'E_SCHEMA' '-OpenSetPermissionsGuard is used only with -PlanId.')
    }
    if ($OpenAutoValueGuard -and -not $PlanId) {
        throw (New-BridgeError 'E_SCHEMA' '-OpenAutoValueGuard is used only with -PlanId.')
    }
    if ($OpenViewGuard -and -not $PlanId) {
        throw (New-BridgeError 'E_SCHEMA' '-OpenViewGuard is used only with -PlanId.')
    }
    if ($OpenDateCriteriaGuard -and -not $PlanId) {
        throw (New-BridgeError 'E_SCHEMA' '-OpenDateCriteriaGuard is used only with -PlanId.')
    }
    if ($OpenAssignmentGuard -and -not $PlanId) {
        throw (New-BridgeError 'E_SCHEMA' '-OpenAssignmentGuard is used only with -PlanId.')
    }
    if ($OpenPreconditionGuard -and -not $PlanId) {
        throw (New-BridgeError 'E_SCHEMA' '-OpenPreconditionGuard is used only with -PlanId.')
    }
    if ($OpenTransitionCriteriaGuard -and -not $PlanId) {
        throw (New-BridgeError 'E_SCHEMA' '-OpenTransitionCriteriaGuard is used only with -PlanId.')
    }
    if ($OpenEntryTransitionGuard -and -not $PlanId) {
        throw (New-BridgeError 'E_SCHEMA' '-OpenEntryTransitionGuard is used only with -PlanId.')
    }
    if ($Status) {
        if ($modes.Count -gt 0 -or $Apply -or $ApprovalFile) { throw (New-BridgeError 'E_SCHEMA' '-Status is read-only and takes no other mode, -Apply or -ApprovalFile.') }
        Invoke-StatusCheck
        return
    }
    if ($modes.Count -ne 1) { throw (New-BridgeError 'E_SCHEMA' 'Use exactly one of -PlanId, -Rollback, -Readback or -Status.') }
    if ($Readback -and ($Apply -or $ApprovalFile)) { throw (New-BridgeError 'E_SCHEMA' 'Readback is read-only; -Apply and -ApprovalFile are not allowed with it.') }
    if ($ApprovalFile -and -not $Apply) { throw (New-BridgeError 'E_SCHEMA' '-ApprovalFile is used only with -Apply.') }
    if ($DeleteOwnedAccounts -and (-not $Rollback -or -not $OpenProvisioningGuard)) {
        throw (New-BridgeError 'E_SCHEMA' '-DeleteOwnedAccounts is used only with -Rollback and -OpenProvisioningGuard (PRD D62).')
    }
    if ($PlanId) { Invoke-ApplyPlan $PlanId $Apply.IsPresent }
    elseif ($Rollback) { Invoke-RollbackPlan $Rollback $Apply.IsPresent }
    else { Invoke-ReadbackPlan $Readback }
}

try {
    $typedGuardVault = ''
    if ($OpenProvisioningGuard) {
        if (-not (Test-ProvisioningInteractiveConsole)) {
            throw (New-BridgeError 'E_PROVISIONING_GUARD_INTERACTIVE' 'The provisioning guard requires an interactive PowerShell 7 console.')
        }
        $typedGuardVault = Read-Host 'Type testVault to open the provisioning guard for this command'
    }
    Invoke-ProvisioningGuardScope $OpenProvisioningGuard.IsPresent (Test-ProvisioningInteractiveConsole) $typedGuardVault {
        Invoke-Main
    }
} catch {
    $code = $_.Exception.Data['Code']
    if (-not $code) { $code = 'E_API' }
    Add-Error $code $_.Exception.Message $result.command
} finally {
    $script:ProvisioningGuardOpen = $false
    Complete-Approval ($result.errors.Count -eq 0)
}
Finish-Result
