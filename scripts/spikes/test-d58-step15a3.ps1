param([switch]$ReproduceBeforeFix)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:commandRoot = Join-Path $repoRoot 'scripts'
$script:checks = 0
. (Join-Path $script:commandRoot '_mfiles-common.ps1')
. (Join-Path $script:commandRoot 'lib\provisioning-apply.ps1')

function Get-TestAst([string]$Path) {
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    if ($errors.Count -ne 0) { throw "Cannot parse $Path." }
    return $ast
}
function Import-TestFunctions($Ast, [string[]]$Names) {
    foreach ($name in $Names) {
        $found = @($Ast.EndBlock.Statements | Where-Object {
            $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name
        })
        if ($found.Count -ne 1) { throw "Expected one function named $name." }
        . ([scriptblock]::Create($found[0].Extent.Text.Replace('$PSScriptRoot', '$script:commandRoot')))
    }
}
function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}
function Get-Assignment($Ast, [string]$Name) {
    $found = @($Ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $node.Left.Extent.Text -ceq $Name -and $node.Right.Extent.Text.StartsWith('[ordered]@{')
    }, $true))
    if ($found.Count -ne 1) { throw "Expected one assignment to $Name." }
    return [scriptblock]::Create($found[0].Extent.Text)
}

$plannerAst = Get-TestAst (Join-Path $script:commandRoot 'bridge-plan.ps1')
$applyAst = Get-TestAst (Join-Path $script:commandRoot 'bridge-apply.ps1')
$plannerNames = @($plannerAst.EndBlock.Statements | Where-Object {
    $_ -is [System.Management.Automation.Language.FunctionDefinitionAst]
} | ForEach-Object Name)
. Import-TestFunctions $plannerAst $plannerNames
$blueprintPath = Join-Path $repoRoot 'blueprints\spikes\state-action-notify.json'
$inventory = @{ valueList = @(); objectType = @(); propertyDef = @(); workflow = @(); class = @(); user = @(); userGroup = @() }
$vault = [pscustomobject]@{ Name = 'testVault' }
$vault | Add-Member ScriptMethod GetGUID { return '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }
$vault | Add-Member ScriptMethod GetMetadataStructureVersionID { return 1 }
$script:tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-15a3-" + [guid]::NewGuid().ToString('N'))
$script:PlanDirectory = Join-Path $tempRoot 'plans'
$script:JournalDirectory = Join-Path $tempRoot 'applied'
[void](New-Item -ItemType Directory -Path $PlanDirectory -Force)
function Connect-BridgeVault { return @{ Vault = $vault; Server = $null } }
function Get-Inventory($Vault, $HasSecurityChanges, $Server, $HasPeople) { return $inventory }
function Finish-Result { throw 'Unexpected early planner finish.' }
. (Get-Assignment $plannerAst '$result')
$Verify = ''
$plannerMain = @($plannerAst.EndBlock.Statements | Where-Object {
    $_ -is [System.Management.Automation.Language.TryStatementAst]
})
if ($plannerMain.Count -ne 1) { throw 'Expected one planner main block.' }
$plannerSource = $plannerMain[0].Extent.Text.Replace(
    '$planDirectory = Join-Path $PSScriptRoot ''..\local\plans''', '$planDirectory = $script:PlanDirectory').
    Replace('$PSScriptRoot', '$script:commandRoot')
if ($plannerSource -notmatch '\$planDirectory = \$script:PlanDirectory') { throw 'Cannot isolate the planner output folder.' }
. ([scriptblock]::Create($plannerSource))
if ($result.errors.Count -ne 0 -or -not $result.planId) {
    throw ("Offline production planner failed: {0}" -f (($result.errors | ForEach-Object { "$($_.code): $($_.message)" }) -join '; '))
}
$planId = [string]$result.planId
$finishNode = @($plannerAst.EndBlock.Statements | Where-Object {
    $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Finish-Result'
})[0]
$finishSource = $finishNode.Extent.Text.Replace('if ($result.ok) { exit 0 }', '').Replace('exit 1', '')
. ([scriptblock]::Create($finishSource))
$Json = $false
$display = @(Finish-Result)
$notificationLines = @($display | Where-Object { $_ -like 'notification:*' })
Assert-Test 'planner text prints only the real notification line' (
    $notificationLines.Count -eq 1 -and $notificationLines[0] -match 'ZZ_SPIKE_Ready' -and
    $notificationLines[0] -match 'Review is ready')

$applyNames = @($applyAst.EndBlock.Statements | Where-Object {
    $_ -is [System.Management.Automation.Language.FunctionDefinitionAst]
} | ForEach-Object Name)
. Import-TestFunctions $applyAst $applyNames
if ($ReproduceBeforeFix) {
    $resolver = @($applyAst.EndBlock.Statements | Where-Object {
        $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Get-ResolvedWorkflowNotification'
    })[0].Extent.Text
    $newHeader = @'
    $actions = @($Work.entry.actions | Where-Object { $null -ne $_ })
    $plannedActions = @($Work.planItem.notificationActions | Where-Object { $null -ne $_ })
    if ($actions.Count -eq 0 -and $plannedActions.Count -eq 0) { return $null }
'@
    $oldHeader = @'
    $actions = @($Work.entry.actions)
    if ($actions.Count -eq 0) { return $null }
    $plannedActions = @($Work.planItem.notificationActions)
'@
    if (-not $resolver.Contains($newHeader)) { throw 'Cannot reconstruct the pre-fix resolver.' }
    . ([scriptblock]::Create($resolver.Replace($newHeader, $oldHeader)))
}
$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
$SupportedKinds = @('valueList', 'value', 'objectType', 'propertyDef', 'implicitClassAssociation', 'workflow', 'state', 'transition', 'class', 'userGroup')
$ChildKinds = @('value', 'state', 'transition')
$WorkflowKinds = @('workflow', 'state', 'transition', 'automaticState', 'automaticTransition')
$ProvisioningProfile = 'FirstPass'
$script:ProvisioningGuardOpen = $false
$script:store = [System.Collections.Generic.List[object]]::new()
$script:removed = [System.Collections.Generic.List[string]]::new()
$script:nextId = 700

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
function Connect-BridgeVault { return @{ Vault = $vault } }
function Invoke-PlanVerify([string]$Id) { return @{ ok = $true; errors = @() } }
function Confirm-Write([string]$Action, [string]$Id, [string]$Fingerprint) { return @{ mock = $true } }
function Find-VaultMatches($Vault, [string]$Kind, [string]$Name, [string]$Alias, [int]$ParentId = 0) {
    return @($script:store | Where-Object { $_.kind -ceq $Kind -and $_.name -ceq $Name -and $_.parentId -eq $ParentId })
}
function Get-Counts($Vault) {
    return [ordered]@{
        valueLists = 0; objectTypes = 0; properties = 0; classes = 0
        workflows = @($script:store | Where-Object kind -CEQ 'workflow').Count; metadataVersion = 1
    }
}
function Invoke-Create($Vault, $Work, [int]$ParentId, [int]$TargetId, [int]$SecondId = 0) {
    $script:nextId++
    $record = [pscustomobject]@{
        kind = $Work.kind; id = $script:nextId; name = $Work.name; parentId = $ParentId
        from = $TargetId; to = $SecondId; notification = $null
    }
    $script:store.Add($record)
    return $record.id
}
function Get-WorkflowSnapshot($Vault, [int]$Id) {
    $workflow = @($script:store | Where-Object { $_.kind -ceq 'workflow' -and $_.id -eq $Id })
    if ($workflow.Count -ne 1) { return $null }
    return [pscustomobject]@{
        id = $Id; name = $workflow[0].name; aliases = @()
        states = @($script:store | Where-Object { $_.kind -ceq 'state' -and $_.parentId -eq $Id })
        transitions = @($script:store | Where-Object { $_.kind -ceq 'transition' -and $_.parentId -eq $Id } | ForEach-Object {
            [pscustomobject]@{ id = $_.id; name = $_.name; from = $_.from; to = $_.to; triggerMode = 0 }
        })
    }
}
function Set-WorkflowStateNotification($Vault, [int]$WorkflowId, [string]$StateName, $Notification) {
    $matches = @($script:store | Where-Object { $_.kind -ceq 'state' -and $_.parentId -eq $WorkflowId -and $_.name -ceq $StateName })
    if ($matches.Count -ne 1) { throw 'Fake state was not unique.' }
    $matches[0].notification = [pscustomobject]@{
        enabled = $true; subject = $Notification.subject; message = $Notification.message; recipients = $Notification.recipients
    }
}
function Test-Readback($Vault, $Entry, $Work, $Ids) {
    if ($Entry.kind -in @('workflow', 'state', 'transition')) {
        return Test-WorkflowReadback $Vault $Entry $Work $script:activeJournal
    }
    if ($null -eq (Get-CurrentRecord $Vault $Entry)) { return 'not found' }
    return ''
}
function Get-CurrentRecord($Vault, $Entry) {
    $found = @($script:store | Where-Object { $_.kind -ceq $Entry.kind -and $_.id -eq [int]$Entry.vaultId })
    if ($found.Count -eq 1) { return $found[0] }
    return $null
}
function Test-InUse($Vault, $Entry, $Journal) { return '' }
function Invoke-Remove($Vault, $Entry) {
    $script:removed.Add([string]$Entry.kind)
    foreach ($record in @($script:store | Where-Object {
        ($_.kind -ceq $Entry.kind -and $_.id -eq [int]$Entry.vaultId) -or
        ($Entry.kind -ceq 'workflow' -and $_.parentId -eq [int]$Entry.vaultId)
    })) { [void]$script:store.Remove($record) }
}
function Save-Journal($Journal) {
    $script:activeJournal = $Journal
    return $script:JournalDirectory
}
function Get-Journal([string]$Id) {
    if ($null -eq $script:activeJournal) { return $null }
    return (ConvertTo-Json -InputObject $script:activeJournal -Depth 100 | ConvertFrom-Json -AsHashtable)
}
function Get-JournalSha256([string]$Id) { return 'fixture' }

try {
    $script:activeJournal = $null
    $script:result = New-TestResult
    $loadedPlan = Get-StoredPlan $planId
    $loadedBlueprint = Get-PlanBlueprint $loadedPlan
    $blueprint = $loadedBlueprint
    Assert-Test 'real planner plan and production loaders preserve both state shapes' (
        @($loadedPlan.items).Count -eq 5 -and -not $loadedBlueprint.workflows[0].states[0].Contains('actions') -and
        -not $loadedPlan.items[1].Contains('notificationActions') -and
        @($loadedPlan.items[2].notificationActions).Count -eq 1)
    Invoke-ApplyPlan $planId $true
    if ($ReproduceBeforeFix) {
        Assert-Test 'pre-fix real apply reproduces the exact Draft stale-plan error' (
            $result.errors.Count -eq 1 -and $result.errors[0].code -ceq 'E_PLAN_STALE' -and
            $result.errors[0].message -ceq "Notification plan for state 'ZZ_SPIKE_WF_Notification/ZZ_SPIKE_Draft' does not match the blueprint." -and
            $script:activeJournal.status -ceq 'failed' -and
            ($script:store.kind -join ',') -ceq 'userGroup,workflow')
        return
    }
    if ($result.errors.Count -gt 0) {
        $firstError = $result.errors[0]
        throw ("Apply error {0}: {1}" -f $firstError.code, $firstError.message)
    }
    Assert-Test 'real apply completes with both fake states and the planned notification' (
        $script:activeJournal.status -ceq 'complete' -and
        @($script:store | Where-Object { $_.kind -ceq 'state' -and $_.name -ceq 'ZZ_SPIKE_Draft' -and $null -eq $_.notification }).Count -eq 1 -and
        @($script:store | Where-Object {
            $_.kind -ceq 'state' -and $_.name -ceq 'ZZ_SPIKE_Ready' -and $_.notification.enabled -and
            $_.notification.subject -ceq $blueprint.workflows[0].states[1].actions[0].subject -and
            $_.notification.message -ceq $blueprint.workflows[0].states[1].actions[0].message -and
            $_.notification.recipients[0].name -ceq $blueprint.usersAndGroups[0].group
        }).Count -eq 1 -and $result.readback.Count -eq 5 -and
        @($result.readback | Where-Object { $_.kind -ceq 'state' -and $_.status -ceq 'match' }).Count -eq 2 -and
        @($result.readback | Where-Object status -CNE 'match').Count -eq 0)
    $work = @(Get-WorkList $loadedPlan $loadedBlueprint)
    $draft = @($work | Where-Object { $_.kind -ceq 'state' -and $_.name -ceq 'ZZ_SPIKE_Draft' })[0]
    $ready = @($work | Where-Object { $_.kind -ceq 'state' -and $_.name -ceq 'ZZ_SPIKE_Ready' })[0]
    Assert-Test 'draft without actions resolves to no notification' ($null -eq (Get-ResolvedWorkflowNotification $draft @{}))
    $draft.entry.actions = @()
    Assert-Test 'draft with empty actions resolves to no notification' ($null -eq (Get-ResolvedWorkflowNotification $draft @{}))
    $draft.entry.actions = $null
    Assert-Test 'draft with null actions resolves to no notification' ($null -eq (Get-ResolvedWorkflowNotification $draft @{}))
    $draft.entry.actions = @($null)
    $draft.planItem.notificationActions = @($null)
    Assert-Test 'null elements are removed from action and plan lists' ($null -eq (Get-ResolvedWorkflowNotification $draft @{}))
    $ready.entry.actions[0].subject = 'Wrong subject'
    $errorCode = ''
    try { Get-ResolvedWorkflowNotification $ready @{} } catch { $errorCode = [string]$_.Exception.Data['Code'] }
    Assert-Test 'changed subject is refused' ($errorCode -ceq 'E_PLAN_STALE')
    $draft.planItem.notificationActions = $ready.planItem.notificationActions
    $errorCode = ''
    try { Get-ResolvedWorkflowNotification $draft @{} } catch { $errorCode = [string]$_.Exception.Data['Code'] }
    Assert-Test 'planned notification without blueprint action is refused' ($errorCode -ceq 'E_PLAN_STALE')
    $persistedJournal = Get-Journal $planId
    Assert-Test 'serialized fake journal passes the real notification rollback scope' (
        Test-NotificationGroupJournalScope $persistedJournal)
    $script:result = New-TestResult
    Invoke-RollbackPlan $planId $true
    Assert-Test 'real rollback removes workflow before group and both fake states' (
        $result.errors.Count -eq 0 -and $script:activeJournal.status -ceq 'rolledBack' -and
        ($script:removed -join ',') -ceq 'workflow,userGroup' -and $script:store.Count -eq 0)
    # Live failure of plan 5fa58242: the empty UserOrUserGroupIDsClass collection unrolled to null on return.
    & {
        . Import-TestFunctions $applyAst @('New-WorkflowNotificationComObject', 'Set-WorkflowStateNotification')
        $ids = New-WorkflowNotificationComObject 'UserOrUserGroupIDsClass'
        Assert-Test 'real COM factory returns the empty recipient collection, not null' (
            $null -ne $ids -and $ids.GetType().Name -ceq 'UserOrUserGroupIDsClass')
        $fakeState = [pscustomobject]@{ Name = 'ZZ_SPIKE_Ready'; ActionSendNotification = $false; ActionSendNotificationDefinition = $null }
        $fakeAdmin = [pscustomobject]@{ States = @($fakeState); Workflow = [pscustomobject]@{ Name = 'ZZ_SPIKE_WF_Notification' } }
        $fakeOps = [pscustomobject]@{ Updated = 0 }
        $fakeOps | Add-Member ScriptMethod GetWorkflowAdmin { param($Id) return $fakeAdmin }
        $fakeOps | Add-Member ScriptMethod UpdateWorkflowAdmin { param($Admin) $this.Updated++ }
        $fakeVault = [pscustomobject]@{ WorkflowOperations = $fakeOps }
        $setting = [ordered]@{ type = 'notification'; subject = 'Review is ready'; message = 'A document is ready for review.'
            recipients = @([ordered]@{ name = 'ZZ_SPIKE_Notification_Recipients'; recipientType = 'group'; vaultId = 104 }) }
        Set-WorkflowStateNotification $fakeVault 113 'ZZ_SPIKE_Ready' $setting
        $definition = $fakeState.ActionSendNotificationDefinition
        Assert-Test 'real notification setter builds the definition with real COM objects' (
            $fakeState.ActionSendNotification -and $fakeOps.Updated -eq 1 -and
            [string]$definition.Subject -ceq 'Review is ready' -and $definition.Recipients.Count -eq 1 -and
            [int]$definition.Recipients.Item(1).UserOrGroupID -eq 104)
    }
    Write-Output "D58 step 15a3: $script:checks checks passed. Offline only."
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}
