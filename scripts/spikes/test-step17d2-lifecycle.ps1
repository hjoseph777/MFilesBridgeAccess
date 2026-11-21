$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:commandRoot = Join-Path $root 'scripts'
. (Join-Path $script:commandRoot '_mfiles-common.ps1')
. (Join-Path $script:commandRoot 'lib\provisioning-apply.ps1')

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
$factoryNode = @($ast.EndBlock.Statements | Where-Object {
    $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
    $_.Name -ceq 'New-WorkflowNotificationComObject'
})[0]

function Assert-Test([string]$Name, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Name" }
    Write-Output "PASS: $Name"
}
function Copy-Object($Value) {
    return (ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Value -Depth 100) -AsHashtable)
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
function New-Object {
    param([string]$ComObject)
    switch ($ComObject) {
        'MFilesAPI.WorkflowAdmin' {
            return [pscustomobject]@{
                Workflow = [pscustomobject]@{ ID = 0; Name = '' }
                SemanticAliases = [pscustomobject]@{ Value = '' }
                States = [FakeChildren]::new(); StateTransitions = [FakeChildren]::new()
            }
        }
        'MFilesAPI.StateAdmin' {
            return [pscustomobject]@{
                ID = 0; Name = ''; StateACL = $null; ActionSendNotification = $false
                ActionSendNotificationDefinition = $null; SemanticAliases = [pscustomobject]@{ Value = '' }
            }
        }
        'MFilesAPI.StateTransition' {
            return [pscustomobject]@{ ID = 0; Name = ''; FromState = 0; ToState = 0; TriggerMode = 0; AccessControlList = $null }
        }
        default { throw "Unexpected fake object type: $ComObject" }
    }
}
function New-WorkflowNotificationComObject([string]$TypeName) {
    switch ($TypeName) {
        'AccessControlListClass' { return [pscustomobject]@{ CustomComponent = $null } }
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
            $container | Add-Member ScriptMethod GetKeys { return ,@($this.pairs | ForEach-Object { $_.key }) }
            $container | Add-Member ScriptMethod At { param($key) return @($this.pairs | Where-Object { $_.key.UserOrGroupID -eq $key.UserOrGroupID })[0].data }
            return $container
        }
        default { throw "Unexpected fake ACL object: $TypeName" }
    }
}
function Connect-BridgeVault { return @{ Vault = $script:fakeVault } }
function Invoke-PlanVerify([string]$Id) { return @{ ok = $true; errors = @() } }
function Confirm-Write([string]$Action, [string]$Id, [string]$Binding) { return @{ mock = $true } }
function Get-Counts($Vault) {
    return [ordered]@{ valueLists = 0; objectTypes = 0; properties = 0; classes = 0
        workflows = $script:fakeWorkflows.Count; metadataVersion = 1 }
}

$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
$SupportedKinds = @('valueList', 'value', 'objectType', 'propertyDef', 'implicitClassAssociation', 'workflow', 'state', 'transition', 'class', 'userGroup')
$ChildKinds = @('value', 'state', 'transition')
$WorkflowKinds = @('workflow', 'state', 'transition', 'automaticState', 'automaticTransition')
$ProvisioningProfile = 'FirstPass'
$OpenPermissionGuard = $true
$script:ProvisioningGuardOpen = $false
$script:fakeNextId = 700
$script:fakeWorkflows = [System.Collections.Generic.List[object]]::new()
$script:fakeGroups = @(
    [pscustomobject]@{ Key = 101; Name = 'ZZ_SPIKE_Permission_Readers' },
    [pscustomobject]@{ Key = 102; Name = 'ZZ_SPIKE_Permission_Editors' }
)
$ops = [pscustomobject]@{}
$ops | Add-Member ScriptMethod GetWorkflowsAdmin { return $script:fakeWorkflows.ToArray() }
$ops | Add-Member ScriptMethod AddWorkflowAdmin {
    param($admin)
    $script:fakeNextId++
    $admin.Workflow.ID = $script:fakeNextId
    $script:fakeWorkflows.Add($admin)
    return $admin
}
$ops | Add-Member ScriptMethod GetWorkflowAdmin {
    param($id)
    $matches = @($script:fakeWorkflows | Where-Object { $_.Workflow.ID -eq $id })
    if ($matches.Count -ne 1) { throw 'Fake workflow not found exactly once.' }
    return $matches[0]
}
$ops | Add-Member ScriptMethod UpdateWorkflowAdmin { param($admin) return $admin }
$ops | Add-Member ScriptMethod RemoveWorkflowAdmin {
    param($id)
    $matches = @($script:fakeWorkflows | Where-Object { $_.Workflow.ID -eq $id })
    if ($matches.Count -ne 1) { throw 'Fake workflow removal was not unique.' }
    [void]$script:fakeWorkflows.Remove($matches[0])
}
$groupOps = [pscustomobject]@{}
$groupOps | Add-Member ScriptMethod GetUserGroupList { return $script:fakeGroups }
$classOps = [pscustomobject]@{}
$classOps | Add-Member ScriptMethod GetAllObjectClasses { return @() }
$script:fakeVault = [pscustomobject]@{ Name = 'testVault'; WorkflowOperations = $ops; UserGroupOperations = $groupOps; ClassOperations = $classOps }
$script:fakeVault | Add-Member ScriptMethod GetGUID { return '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-17d2-" + [guid]::NewGuid().ToString('N'))
$PlanDirectory = Join-Path $tempRoot 'plans'
$JournalDirectory = Join-Path $tempRoot 'applied'
$planId = [guid]::NewGuid().ToString()
$blueprintPath = Join-Path $tempRoot 'blueprint.json'
$planPath = Join-Path $PlanDirectory "$planId.json"
$journalPath = Join-Path $JournalDirectory "$planId.json"
[void](New-Item -ItemType Directory -Path $PlanDirectory -Force)
try {
    $fixture = Get-Content -Raw -LiteralPath (Join-Path $root 'blueprints\spikes\state-permissions.json') | ConvertFrom-Json -AsHashtable
    $fixture.approval = @{ design = $true; approvedBy = 'offline fixture'; date = '2026-11-21' }
    [IO.File]::WriteAllText($blueprintPath, (ConvertTo-Json -InputObject $fixture -Depth 100), [Text.UTF8Encoding]::new($false))
    $groups = @(
        @{ kind = 'userGroup'; key = $script:fakeGroups[0].Name; name = $script:fakeGroups[0].Name; action = 'skip'; vaultId = 101 },
        @{ kind = 'userGroup'; key = $script:fakeGroups[1].Name; name = $script:fakeGroups[1].Name; action = 'skip'; vaultId = 102 }
    )
    $wf = $fixture.workflows[0]
    $items = [System.Collections.Generic.List[object]]::new()
    $items.Add(@{ kind = 'workflow'; key = $wf.name; name = $wf.name; action = 'create' })
    foreach ($group in $groups) { $items.Add($group) }
    foreach ($kind in @('state', 'transition')) {
        $children = if ($kind -ceq 'state') { $wf.states } else { $wf.transitions }
        foreach ($child in $children) {
            $permissions = @($child.permissions | ForEach-Object {
                $permission = $_
                $group = @($groups | Where-Object { $_.name -ceq $permission.group })[0]
                @{ group = $permission.group; vaultId = $group.vaultId; read = $permission.read; edit = $permission.edit
                    delete = $permission.delete; changePermissions = $permission.changePermissions }
            })
            $items.Add(@{ kind = $kind; key = "$($wf.name)/$($child.name)"; name = $child.name; action = 'create'; permissions = $permissions })
        }
    }
    $plan = @{
        planId = $planId; blueprintPath = $blueprintPath
        blueprintSha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($blueprintPath))).ToLowerInvariant()
        target = @{ vaultName = 'testVault'; vaultGuid = [string]$ExpectedVaultGuid }
        designApproved = $true; fingerprint = 'offline'; summary = @{ conflict = 0 }
        items = @($items); securityChanges = @{ items = $groups }
    }
    [IO.File]::WriteAllText($planPath, (ConvertTo-Json -InputObject $plan -Depth 100), [Text.UTF8Encoding]::new($false))
    $beforeGroups = ConvertTo-Json -InputObject $script:fakeGroups -Compress
    $script:result = New-TestResult
    Invoke-ApplyPlan $planId $true
    $journal = Get-Journal $planId
    Assert-Test 'production apply creates the permission workflow and serializes its journal' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'complete' -and
        @($journal.entries | Where-Object { $_.kind -in @('state', 'transition') -and $_.Contains('permissions') }).Count -eq 3 -and
        $script:result.readback.Count -eq 4 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)
    $admin = $script:fakeWorkflows[0]
    $state = @($admin.States)[0]
    $stateJournal = @($journal.entries | Where-Object { $_.kind -ceq 'state' -and $_.name -ceq $state.Name })[0]
    $originalAcl = $state.StateACL
    $expected = $stateJournal.permissions
    $script:result = New-TestResult
    Invoke-ReadbackPlan $planId
    Assert-Test 'production readback matches all serialized permission entries' (
        $script:result.errors.Count -eq 0 -and $script:result.readback.Count -eq 4 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)
    $missing = New-WorkflowPermissionAcl $expected
    $missing.CustomComponent.AccessControlEntries.pairs.Clear()
    $extra = New-WorkflowPermissionAcl $expected
    $extra.CustomComponent.AccessControlEntries.pairs.Add(@{
        key = [pscustomobject]@{ UserOrGroupID = 999; IsGroup = $true; IsPseudoUser = $false }
        data = $extra.CustomComponent.AccessControlEntries.pairs[0].data
    })
    $wrongValue = New-WorkflowPermissionAcl $expected
    $wrongValue.CustomComponent.AccessControlEntries.pairs[0].data.EditPermission = 0
    $wrongPrincipal = New-WorkflowPermissionAcl $expected
    $wrongPrincipal.CustomComponent.AccessControlEntries.pairs[0].key.UserOrGroupID = 999
    $duplicate = New-WorkflowPermissionAcl $expected
    $duplicate.CustomComponent.AccessControlEntries.pairs.Add($duplicate.CustomComponent.AccessControlEntries.pairs[0])
    foreach ($case in @(
        @{ name = 'missing ACL entry'; acl = $missing; reason = 'permission entry count differs' },
        @{ name = 'extra ACL entry'; acl = $extra; reason = 'permission entry count differs' },
        @{ name = 'duplicate ACL entry'; acl = $duplicate; reason = 'permission entry count differs' },
        @{ name = 'wrong permission value'; acl = $wrongValue; reason = 'permission edit differs' },
        @{ name = 'wrong principal'; acl = $wrongPrincipal; reason = 'permission principal differs' }
    )) {
        $state.StateACL = $case.acl
        $script:result = New-TestResult
        Invoke-ReadbackPlan $planId
        Assert-Test "production readback detects $($case.name)" (
            @($script:result.readback | Where-Object {
                $_.kind -ceq 'state' -and $_.key -ceq $stateJournal.key -and
                $_.status -ceq 'mismatch' -and $_.detail -ceq $case.reason
            }).Count -eq 1 -and @($script:result.errors | Where-Object { $_.code -ceq 'E_READBACK' }).Count -eq 1)
    }
    $state.StateACL = $originalAcl
    $transition = @($admin.StateTransitions)[0]
    $transitionJournal = @($journal.entries | Where-Object { $_.kind -ceq 'transition' })[0]
    $transitionOriginal = $transition.AccessControlList
    $transitionWrong = New-WorkflowPermissionAcl $transitionJournal.permissions
    $transitionWrong.CustomComponent.AccessControlEntries.pairs[0].data.EditPermission = 0
    $transition.AccessControlList = $transitionWrong
    $script:result = New-TestResult
    Invoke-ReadbackPlan $planId
    Assert-Test 'production transition readback detects a permission mismatch' (
        @($script:result.readback | Where-Object {
            $_.kind -ceq 'transition' -and $_.status -ceq 'mismatch' -and $_.detail -ceq 'permission edit differs'
        }).Count -eq 1)
    $transition.AccessControlList = $transitionOriginal
    $emptySnapshot = Get-WorkflowPermissionSnapshot $missing
    $singleSnapshot = Get-WorkflowPermissionSnapshot $originalAcl
    Assert-Test 'empty and singleton ACL snapshots retain their arrays at the caller' (
        $emptySnapshot -is [array] -and $emptySnapshot.Count -eq 0 -and
        $singleSnapshot -is [array] -and $singleSnapshot.Count -eq 1)

    foreach ($case in @('null-permission-element', 'null-planned-element', 'extra-planned-entry',
            'absent-groups', 'null-groups', 'empty-groups', 'one-group', 'extra-group', 'null-group-element', 'duplicate-group')) {
        $candidateBlueprint = Copy-Object $fixture
        $candidatePlan = Copy-Object $plan
        switch ($case) {
            'null-permission-element' { $candidateBlueprint.workflows[0].states[0].permissions = @($null) }
            'null-planned-element' { ($candidatePlan.items | Where-Object { $_.kind -ceq 'state' })[0].permissions = @($null) }
            'extra-planned-entry' {
                $plannedStates = @($candidatePlan.items | Where-Object { $_.kind -ceq 'state' })
                $plannedStates[0].permissions += @((Copy-Object $plannedStates[1].permissions[0]))
            }
            'absent-groups' { $candidateBlueprint.Remove('usersAndGroups') }
            'null-groups' { $candidateBlueprint.usersAndGroups = $null }
            'empty-groups' { $candidateBlueprint.usersAndGroups = @() }
            'one-group' { $candidateBlueprint.usersAndGroups = @($candidateBlueprint.usersAndGroups[0]) }
            'extra-group' { $candidateBlueprint.usersAndGroups += @((Copy-Object $candidateBlueprint.usersAndGroups[0])) }
            'null-group-element' { $candidateBlueprint.usersAndGroups[0] = $null }
            'duplicate-group' { $candidateBlueprint.usersAndGroups[1] = Copy-Object $candidateBlueprint.usersAndGroups[0] }
        }
        Assert-Test "permission scope rejects $case" (-not (Test-PermissionPlanScope $candidatePlan $candidateBlueprint))
    }
    foreach ($case in @(
        @{ name = 'null list'; value = $null },
        @{ name = 'empty list'; value = @() },
        @{ name = 'null element'; value = @($null) },
        @{ name = 'missing principal'; value = @(@{ read = 'Allow' }) }
    )) {
        Assert-Test "permission readback rejects $($case.name)" (
            (Test-WorkflowPermissionReadback $originalAcl $case.value) -ne '')
    }
    $nullKeyAcl = New-WorkflowPermissionAcl $expected
    $nullKeyAcl.CustomComponent.AccessControlEntries.pairs[0].key = $null
    $nullKeyRejected = $false
    try { Get-WorkflowPermissionSnapshot $nullKeyAcl } catch { $nullKeyRejected = $_.Exception.Data['Code'] -ceq 'E_READBACK' }
    Assert-Test 'permission snapshot rejects a null ACL key' $nullKeyRejected
    foreach ($case in @(
        @{ name = 'absent component'; acl = [pscustomobject]@{} },
        @{ name = 'null ACL'; acl = $null },
        @{ name = 'null component'; acl = [pscustomobject]@{ CustomComponent = $null } },
        @{ name = 'absent entries'; acl = [pscustomobject]@{ CustomComponent = [pscustomobject]@{} } },
        @{ name = 'null entries'; acl = [pscustomobject]@{ CustomComponent = [pscustomobject]@{ AccessControlEntries = $null } } }
    )) {
        $rejected = $false
        try { Get-WorkflowPermissionSnapshot $case.acl } catch { $rejected = $_.Exception.Data['Code'] -ceq 'E_READBACK' }
        Assert-Test "permission snapshot rejects $($case.name)" $rejected
    }
    $noKeys = [pscustomobject]@{}
    $noKeys | Add-Member ScriptMethod GetKeys { return $null }
    $noKeysAcl = [pscustomobject]@{ CustomComponent = [pscustomobject]@{ AccessControlEntries = $noKeys } }
    $rejected = $false
    try { Get-WorkflowPermissionSnapshot $noKeysAcl } catch { $rejected = $_.Exception.Data['Code'] -ceq 'E_READBACK' }
    Assert-Test 'permission snapshot rejects a null keys collection' $rejected

    $foreign = New-Object -ComObject 'MFilesAPI.StateAdmin'
    $foreign.Name = 'ZZ_SPIKE_Foreign'
    $admin.States.Add(-1, $foreign)
    $script:result = New-TestResult
    Invoke-RollbackPlan $planId $true
    Assert-Test 'production rollback refuses a foreign workflow child before removal' (
        @($script:result.errors | Where-Object { $_.code -ceq 'E_IN_USE' }).Count -eq 1 -and $script:fakeWorkflows.Count -eq 1)
    [void]$admin.States.Items.Remove($foreign)
    $script:result = New-TestResult
    Invoke-RollbackPlan $planId $true
    $journal = Get-Journal $planId
    Assert-Test 'production rollback removes owned workflow and children and keeps reused groups' (
        $script:result.errors.Count -eq 0 -and $journal.status -ceq 'rolledBack' -and
        $script:fakeWorkflows.Count -eq 0 -and
        (ConvertTo-Json -InputObject $script:fakeGroups -Compress) -ceq $beforeGroups -and
        $script:result.countsCheck.match)
    $script:result = New-TestResult
    Invoke-ReadbackPlan $planId
    Assert-Test 'production readback after rollback confirms the owned items are absent' (
        $script:result.errors.Count -eq 0 -and $script:result.readback.Count -eq 4 -and
        @($script:result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0)

    & {
        . ([scriptblock]::Create($factoryNode.Extent.Text.Replace('$PSScriptRoot', '$script:commandRoot')))
        $container = New-WorkflowNotificationComObject 'AccessControlEntryContainerClass'
        Assert-Test 'factory returns an empty detached ACL entry container at the caller' ($null -ne $container -and @($container.GetKeys()).Count -eq 0)
        $key = New-WorkflowNotificationComObject 'AccessControlEntryKeyClass'
        $key.SetUserOrGroupID(101, $true)
        $data = New-WorkflowNotificationComObject 'AccessControlEntryDataClass'
        $container.Add($key, $data)
        Assert-Test 'factory container holds a single detached ACL entry at the caller' (@($container.GetKeys()).Count -eq 1)
    }
} finally {
    foreach ($path in @($blueprintPath, $planPath, $journalPath, "$journalPath.tmp")) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    foreach ($path in @($JournalDirectory, $PlanDirectory, $tempRoot)) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
}
