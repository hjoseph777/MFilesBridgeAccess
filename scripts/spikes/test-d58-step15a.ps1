$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:testScriptRoot = Join-Path $repoRoot 'scripts'
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-apply.ps1')
$script:checks = 0

function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

function Import-ProductionFunctions([string]$Path, [string[]]$Names) {
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) { throw "Syntax errors in $Path." }
    $functions = [System.Collections.Generic.List[scriptblock]]::new()
    foreach ($name in $Names) {
        $found = @($ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($found.Count -ne 1) { throw "Expected one production function named $name in $Path." }
        $source = $found[0].Extent.Text.Replace('$PSScriptRoot', '$script:testScriptRoot')
        $functions.Add([scriptblock]::Create($source))
    }
    return $functions
}

$planPath = Join-Path $repoRoot 'scripts\bridge-plan.ps1'
$applyPath = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$planFunctions = Import-ProductionFunctions $planPath @('Add-WorkflowNotificationPlans', 'Get-Fingerprint')
$applyFunctions = Import-ProductionFunctions $applyPath @(
    'New-BridgeError', 'ConvertTo-PlanGuid', 'Get-StoredPlan', 'Get-PlanBlueprint',
    'Test-NotificationGroupPlanScope', 'Get-Aliases', 'Get-StateNotificationSnapshot', 'Get-WorkflowSnapshot',
    'Set-WorkflowStateNotification', 'Get-ResolvedWorkflowNotification', 'Test-WorkflowReadback',
    'Get-UserGroupJournalEntries', 'Test-NotificationGroupJournalScope', 'Assert-UserGroupReadbackGuard',
    'Assert-UserGroupRollbackGuard', 'Get-RollbackTargets', 'Invoke-Remove',
    'Get-GroupsOnlySpikeNames', 'Test-GroupsOnlyJournalScope'
)
foreach ($function in @($planFunctions) + @($applyFunctions)) { . $function }

$script:result = [ordered]@{ errors = [System.Collections.Generic.List[object]]::new() }
function Add-Error([string]$Code, [string]$Message, [string]$Where) {
    $script:result.errors.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

$fixturePath = Join-Path $repoRoot 'blueprints\spikes\state-action-notify.json'
$schemaPath = Join-Path $repoRoot 'schema\blueprint-1.0.schema.json'
$fixtureRaw = [IO.File]::ReadAllText($fixturePath)
$fixture = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
Assert-Test 'notification blueprint passes JSON schema' (Test-Json -Json $fixtureRaw -SchemaFile $schemaPath)

$checkScript = Join-Path $repoRoot 'scripts\bridge-check.ps1'
$tempDirectory = Join-Path ([IO.Path]::GetTempPath()) ("d58-step15a-" + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $tempDirectory -Force)
try {
    $script:PlanDirectory = $tempDirectory
    $testPlanId = '11111111-1111-1111-1111-111111111111'
    $blueprintHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData(
        [IO.File]::ReadAllBytes($fixturePath))).ToLowerInvariant()
    $planJson = @'
{
  "planId": "11111111-1111-1111-1111-111111111111",
  "createdAt": "2026-11-19T23:56:14Z",
  "blueprintPath": "__BLUEPRINT_PATH__",
  "blueprintSha256": "__BLUEPRINT_HASH__",
  "target": { "vaultName": "testVault" },
  "fingerprint": "fixture",
  "metadataVersion": 534,
  "summary": { "create": 5, "reuse": 0, "implicit": 0, "conflict": 0 },
  "items": [
    { "kind": "workflow", "key": "ZZ_SPIKE_WF_Notification", "name": "ZZ_SPIKE_WF_Notification", "action": "create" },
    { "kind": "state", "key": "ZZ_SPIKE_WF_Notification/ZZ_SPIKE_Draft", "name": "ZZ_SPIKE_Draft", "action": "create" },
    { "kind": "state", "key": "ZZ_SPIKE_WF_Notification/ZZ_SPIKE_Ready", "name": "ZZ_SPIKE_Ready", "action": "create" },
    { "kind": "transition", "key": "ZZ_SPIKE_WF_Notification/ZZ_SPIKE_Submit", "name": "ZZ_SPIKE_Submit", "action": "create" },
    { "kind": "userGroup", "key": "ZZ_SPIKE_Notification_Recipients", "name": "ZZ_SPIKE_Notification_Recipients", "action": "create" }
  ],
  "designApproved": true,
  "planApproval": {},
  "securityChanges": { "items": [
    { "kind": "userGroup", "key": "ZZ_SPIKE_Notification_Recipients", "name": "ZZ_SPIKE_Notification_Recipients", "action": "create", "reason": "fixture", "rollback": "yes" }
  ] }
}
'@
    $planJson = $planJson.Replace('"__BLUEPRINT_PATH__"', (ConvertTo-Json -InputObject $fixturePath -Compress)).
        Replace('__BLUEPRINT_HASH__', $blueprintHash)
    [IO.File]::WriteAllText((Join-Path $tempDirectory "$testPlanId.json"), $planJson, [Text.UTF8Encoding]::new($false))
    $scopePlan = Get-StoredPlan $testPlanId
    $scopeBlueprint = Get-PlanBlueprint $scopePlan
    Assert-Test 'converted stored plan accepts notification group with omitted draft actions' (
        $scopePlan -is [System.Collections.IDictionary] -and
        $scopeBlueprint -is [System.Collections.IDictionary] -and
        -not $scopeBlueprint.workflows[0].states[0].Contains('actions') -and
        (Test-NotificationGroupPlanScope $scopePlan $scopeBlueprint))

    $emptyActions = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
    $emptyActions.workflows[0].states[0].actions = @()
    Assert-Test 'notification group scope accepts an explicit empty draft actions list' (
        Test-NotificationGroupPlanScope $scopePlan $emptyActions)

    $secondGroup = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
    $secondGroup.usersAndGroups += @(@{ group = 'ZZ_SPIKE_Second'; members = @() })
    Assert-Test 'notification group scope refuses a second group' (
        -not (Test-NotificationGroupPlanScope $scopePlan $secondGroup))
    $foreignName = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
    $foreignName.workflows[0].name = 'Foreign_Workflow'
    Assert-Test 'notification group scope refuses a non-spike name' (
        -not (Test-NotificationGroupPlanScope $scopePlan $foreignName))
    $groupMembers = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
    $groupMembers.usersAndGroups[0].members = @('ZZ_SPIKE_Member')
    Assert-Test 'notification group scope refuses a group with members' (
        -not (Test-NotificationGroupPlanScope $scopePlan $groupMembers))
    $extraItem = ConvertFrom-Json -InputObject $planJson -AsHashtable
    $extraItem.items += @(@{ kind = 'userGroup'; name = 'ZZ_SPIKE_Extra'; action = 'skip' })
    Assert-Test 'notification group scope refuses an extra non-create plan item' (
        -not (Test-NotificationGroupPlanScope $extraItem $scopeBlueprint))
    $wrongPlanItem = ConvertFrom-Json -InputObject $planJson -AsHashtable
    $wrongPlanItem.items[4].name = 'ZZ_SPIKE_Other'
    Assert-Test 'notification group scope refuses a plan item outside the blueprint' (
        -not (Test-NotificationGroupPlanScope $wrongPlanItem $scopeBlueprint))
    $wrongRecipient = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
    $wrongRecipient.workflows[0].states[1].actions[0].recipients = @('ZZ_SPIKE_Other')
    Assert-Test 'notification group scope refuses a different recipient' (
        -not (Test-NotificationGroupPlanScope $scopePlan $wrongRecipient))
    $extraAction = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
    $extraAction.workflows[0].states[0].actions = @(@{ type = 'other' })
    Assert-Test 'notification group scope refuses an extra action' (
        -not (Test-NotificationGroupPlanScope $scopePlan $extraAction))
    $nullAction = ConvertFrom-Json -InputObject $fixtureRaw -AsHashtable
    $nullAction.workflows[0].states[0].actions = $null
    Assert-Test 'notification group scope refuses a null actions list' (
        -not (Test-NotificationGroupPlanScope $scopePlan $nullAction))

    function Invoke-BlueprintCheck($Blueprint) {
        $path = Join-Path $tempDirectory 'check.json'
        $Blueprint | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $path -Encoding utf8NoBOM
        $output = & (Get-Command pwsh).Source -NoProfile -File $checkScript -BlueprintPath $path 2>&1
        $exitCode = $LASTEXITCODE
        return [pscustomobject]@{
            exitCode = $exitCode
            result = (($output -join "`n") | ConvertFrom-Json -AsHashtable)
        }
    }

    $accepted = Invoke-BlueprintCheck $fixture
    Assert-Test 'checker accepts the notification blueprint' (
        $accepted.exitCode -eq 0 -and $accepted.result.ok -and @($accepted.result.errors).Count -eq 0)

    $emptyRecipients = ConvertFrom-Json -InputObject ($fixture | ConvertTo-Json -Depth 100 -Compress) -AsHashtable
    $emptyRecipients.workflows[0].states[1].actions[0].recipients = @()
    $emptyResult = Invoke-BlueprintCheck $emptyRecipients
    Assert-Test 'checker refuses an empty notification recipient list' (
        $emptyResult.exitCode -ne 0 -and @($emptyResult.result.errors | Where-Object {
            $_.code -ceq 'E_SCHEMA' -and $_.message -match 'at least 1 items'
        }).Count -eq 1)

    $unknownRecipient = ConvertFrom-Json -InputObject ($fixture | ConvertTo-Json -Depth 100 -Compress) -AsHashtable
    $unknownRecipient.workflows[0].states[1].actions[0].recipients = @('ZZ_SPIKE_Unknown_Recipient')
    $unknownResult = Invoke-BlueprintCheck $unknownRecipient
    Assert-Test 'checker refuses an unknown notification recipient' (
        $unknownResult.exitCode -ne 0 -and @($unknownResult.result.errors | Where-Object code -CEQ 'E_NOTIFICATION_RECIPIENT_UNKNOWN').Count -eq 1)

    $unknownAction = ConvertFrom-Json -InputObject ($fixture | ConvertTo-Json -Depth 100 -Compress) -AsHashtable
    $unknownAction.workflows[0].states[1].actions[0].type = 'runScript'
    $actionResult = Invoke-BlueprintCheck $unknownAction
    Assert-Test 'checker refuses an unsupported action with configured-by-hand guidance' (
        $actionResult.exitCode -ne 0 -and
        @($actionResult.result.errors | Where-Object {
            $_.code -ceq 'E_UNSUPPORTED' -and $_.message -match 'configured by hand'
        }).Count -eq 1)
} finally {
    Remove-Item -LiteralPath $tempDirectory -Recurse -Force
}

$workflow = $fixture.workflows[0]
$state = $workflow.states[1]
$groupName = [string]$fixture.usersAndGroups[0].group
$decisions = @(
    [pscustomobject]@{
        item = [ordered]@{ kind = 'state'; key = "$($workflow.name)/$($state.name)"; action = 'create' }
        candidates = @()
    }
)
$securityChanges = [ordered]@{
    items = @([ordered]@{ kind = 'userGroup'; name = $groupName; action = 'create' })
}
$inventory = @{
    valueList = @(); objectType = @(); propertyDef = @(); workflow = @(); class = @()
    user = @(); userGroup = @()
}
$peopleByName = @{}
$planArguments = @($fixture, $inventory, $securityChanges, $peopleByName, $decisions)
Add-WorkflowNotificationPlans @planArguments
$plannedAction = @($decisions[0].item.notificationActions)
Assert-Test 'plan resolves the declared group recipient and includes notification text' (
    $plannedAction.Count -eq 1 -and $plannedAction[0].subject -ceq 'Review is ready' -and
    $plannedAction[0].recipients.Count -eq 1 -and $plannedAction[0].recipients[0].name -ceq $groupName)

$fingerprintInventory = @{
    valueList = @(); objectType = @(); propertyDef = @(); workflow = @(); class = @()
    user = @(); userGroup = @()
}
$fingerprintOne = Get-Fingerprint $null $fingerprintInventory $decisions
$decisions[0].item.notificationActions[0].subject = 'Changed subject'
$fingerprintTwo = Get-Fingerprint $null $fingerprintInventory $decisions
Assert-Test 'notification subject changes the plan fingerprint' ($fingerprintOne -cne $fingerprintTwo)
$decisions[0].item.notificationActions[0].subject = 'Review is ready'

$workflowTwo = Get-Content -LiteralPath (Join-Path $repoRoot 'blueprints\spikes\workflow-two.json') -Raw |
    ConvertFrom-Json -AsHashtable
$workflowTwoDecisions = [System.Collections.Generic.List[object]]::new()
foreach ($workflowEntry in $workflowTwo.workflows) {
    foreach ($stateEntry in $workflowEntry.states) {
        $workflowTwoDecisions.Add([pscustomobject]@{
            item = [ordered]@{
                kind = 'state'; key = "$($workflowEntry.name)/$($stateEntry.name)"
                name = [string]$stateEntry.name; action = 'create'; reason = 'create'
            }
            candidates = @()
        })
    }
}
$workflowTwoBefore = ConvertTo-Json -InputObject @($workflowTwoDecisions) -Depth 40 -Compress
$workflowTwoFingerprintBefore = Get-Fingerprint $null $fingerprintInventory $workflowTwoDecisions
$workflowTwoArguments = @($workflowTwo, $inventory, $null, $peopleByName, $workflowTwoDecisions)
Add-WorkflowNotificationPlans @workflowTwoArguments
$workflowTwoAfter = ConvertTo-Json -InputObject @($workflowTwoDecisions) -Depth 40 -Compress
$workflowTwoFingerprintAfter = Get-Fingerprint $null $fingerprintInventory $workflowTwoDecisions
Assert-Test 'workflow-two plan items and fingerprint are unchanged by notification planning' (
    $workflowTwo.workflows.Count -eq 2 -and $workflowTwoBefore -ceq $workflowTwoAfter -and
    $workflowTwoFingerprintBefore -ceq $workflowTwoFingerprintAfter)

$script:workflowAdmin = [pscustomobject]@{
    Workflow = [pscustomobject]@{ ID = 701; Name = [string]$workflow.name }
    SemanticAliases = [pscustomobject]@{ Value = '' }
    States = @(
        [pscustomobject]@{ ID = 702; Name = [string]$workflow.states[0].name; ActionSendNotification = $false; ActionSendNotificationDefinition = $null },
        [pscustomobject]@{ ID = 703; Name = [string]$state.name; ActionSendNotification = $false; ActionSendNotificationDefinition = $null }
    )
    StateTransitions = @(
        [pscustomobject]@{ ID = 704; Name = [string]$workflow.transitions[0].name; FromState = 702; ToState = 703; TriggerMode = 0 }
    )
}
$script:workflowUpdates = 0
$script:rollbackCalls = [System.Collections.Generic.List[string]]::new()
Add-Type -TypeDefinition @'
using System.Collections.Generic;
public sealed class D58Step15aRecipientCollection : List<object>
{
    public void Add(int index, object value) { base.Add(value); }
}
'@
$workflowOperations = [pscustomobject]@{}
$workflowOperations | Add-Member ScriptMethod GetWorkflowAdmin {
    param($Id)
    if ($Id -ne 701) { throw 'Unexpected workflow ID.' }
    return $script:workflowAdmin
}
$workflowOperations | Add-Member ScriptMethod GetWorkflowsAdmin {
    return ,@($script:workflowAdmin)
}
$workflowOperations | Add-Member ScriptMethod UpdateWorkflowAdmin {
    param($Admin)
    $script:workflowUpdates++
}
$workflowOperations | Add-Member ScriptMethod RemoveWorkflowAdmin {
    param($Id)
    $script:rollbackCalls.Add("workflow:$Id")
}
$groupOperations = [pscustomobject]@{}
$groupOperations | Add-Member ScriptMethod RemoveUserGroupAdmin {
    param($Id)
    $script:rollbackCalls.Add("userGroup:$Id")
}
$vault = [pscustomobject]@{ WorkflowOperations = $workflowOperations; UserGroupOperations = $groupOperations }

function New-WorkflowNotificationComObject([string]$TypeName) {
    if ($TypeName -ceq 'ActionSendNotificationClass') {
        return [pscustomobject]@{ Subject = ''; Message = ''; Recipients = $null }
    }
    if ($TypeName -ceq 'UserOrUserGroupIDsClass') {
        return ,([D58Step15aRecipientCollection]::new())
    }
    if ($TypeName -ceq 'UserOrUserGroupIDClass') {
        return [pscustomobject]@{ UserOrGroupType = $null; UserOrGroupID = 0 }
    }
    throw "Unexpected notification COM class: $TypeName"
}

$work = [pscustomobject]@{
    kind = 'state'; key = "$($workflow.name)/$($state.name)"; name = [string]$state.name
    entry = $state
    planItem = [ordered]@{ notificationActions = @([ordered]@{
        type = 'notification'; subject = 'Review is ready'; message = 'A document is ready for review.'
        recipients = @([ordered]@{ name = $groupName; recipientType = 'group'; planAction = 'create' })
    }) }
}
$ids = @{ "userGroup:$groupName" = 705 }
$resolved = Get-ResolvedWorkflowNotification $work $ids
Assert-Test 'apply resolves a newly created group by its planned name' (
    $resolved.recipients.Count -eq 1 -and $resolved.recipients[0].vaultId -eq 705)
Set-WorkflowStateNotification $vault 701 ([string]$state.name) $resolved
Assert-Test 'apply writes the notification definition and enables the fake state action' (
    $script:workflowUpdates -eq 1 -and
    $script:workflowAdmin.States[1].ActionSendNotification -and
    $script:workflowAdmin.States[1].ActionSendNotificationDefinition.Subject -ceq 'Review is ready' -and
    $script:workflowAdmin.States[1].ActionSendNotificationDefinition.Recipients.Count -eq 1)

$entry = [ordered]@{
    kind = 'state'; key = $work.key; name = [string]$state.name; vaultId = 703; workflowId = 701
    notification = $resolved
}
$journal = [ordered]@{
    entries = @(
        [ordered]@{ seq = 1; kind = 'userGroup'; name = $groupName; vaultId = 705; rollback = $true },
        [ordered]@{ seq = 2; kind = 'workflow'; name = [string]$workflow.name; vaultId = 701; rollback = $true },
        [ordered]@{ seq = 3; kind = 'state'; name = [string]$workflow.states[0].name; vaultId = 702; workflowId = 701; rollback = $true },
        $entry,
        [ordered]@{ seq = 5; kind = 'transition'; name = [string]$workflow.transitions[0].name; vaultId = 704; workflowId = 701; rollback = $true }
    )
}
$readbackReason = Test-WorkflowReadback $vault $entry $work $journal
if ($readbackReason) { Write-Output "Readback reason: $readbackReason" }
Assert-Test 'readback matches the notification flag, text, and recipient identity' ($readbackReason -ceq '')
$script:workflowAdmin.States[1].ActionSendNotificationDefinition.Subject = 'Wrong subject'
Assert-Test 'readback reports a notification subject mismatch' (
    (Test-WorkflowReadback $vault $entry $work $journal) -match 'subject')
$script:workflowAdmin.States[1].ActionSendNotificationDefinition.Subject = 'Review is ready'

$orderedJournal = [ordered]@{
    entries = @(
        [ordered]@{ seq = 1; kind = 'userGroup'; name = $groupName; vaultId = 705; rollback = $true },
        [ordered]@{ seq = 2; kind = 'workflow'; name = [string]$workflow.name; vaultId = 701; rollback = $true },
        [ordered]@{ seq = 3; kind = 'state'; name = [string]$workflow.states[0].name; vaultId = 702; workflowId = 701; rollback = $true },
        [ordered]@{ seq = 4; kind = 'state'; name = [string]$state.name; vaultId = 703; workflowId = 701; rollback = $true; notification = $resolved },
        [ordered]@{ seq = 5; kind = 'transition'; name = [string]$workflow.transitions[0].name; vaultId = 704; workflowId = 701; rollback = $true }
    )
}
Assert-Test 'user-group readback and rollback exceptions accept only the composite notification journal' (
    (Test-NotificationGroupJournalScope $orderedJournal) -and
    ((Assert-UserGroupReadbackGuard $orderedJournal) -eq $null) -and
    ((Assert-UserGroupRollbackGuard $orderedJournal) -eq $null))
$targets = @(Get-RollbackTargets $orderedJournal)
Assert-Test 'rollback schedules the workflow before its notification group' (
    $targets.Count -eq 5 -and $targets[0].kind -ceq 'workflow' -and $targets[1].kind -ceq 'userGroup')
$script:rollbackCalls.Clear()
Invoke-Remove $vault $targets[0]
Invoke-Remove $vault $targets[1]
Assert-Test 'rollback removes the workflow before the group' (
    ($script:rollbackCalls -join ',') -ceq 'workflow:701,userGroup:705')

$outsideScope = [ordered]@{ entries = @([ordered]@{ kind = 'userGroup'; name = 'ZZ_SPIKE_Other'; vaultId = 706; rollback = $true }) }
$guardCode = ''
try { Assert-UserGroupRollbackGuard $outsideScope } catch { $guardCode = [string]$_.Exception.Data['Code'] }
Assert-Test 'other group journals remain behind the existing rollback guard' ($guardCode -ceq 'E_USER_GROUP_ROLLBACK_GUARD_CLOSED')

Write-Output "D58 step 15a: $script:checks checks passed. Offline only."
