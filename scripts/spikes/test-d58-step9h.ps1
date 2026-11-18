$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-apply.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-recovery.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-disable.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-live.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-real-adapter.ps1')
$script:checks = 0
function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}
function Copy-Value($Value) { return ,(ConvertTo-Json -InputObject $Value -Depth 50 | ConvertFrom-Json -AsHashtable -NoEnumerate) }
function Read-Ast([string]$Path) {
    $tokens = $null; $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    if ($errors.Count) { throw 'Source has parser errors.' }
    return $ast
}
$planner = Read-Ast (Join-Path $repoRoot 'scripts\bridge-plan.ps1')
foreach ($name in @('Add-Error', 'Add-Warning', 'Add-DetachedUserWarnings', 'Add-PeopleToProvision', 'Add-SecurityChanges')) {
    $node = @($planner.EndBlock.Statements | Where-Object {
        $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name
    })[0]
    . ([scriptblock]::Create($node.Extent.Text))
}
$result = @{ items = [Collections.Generic.List[object]]::new(); errors = [Collections.Generic.List[object]]::new() }
$blueprint = Get-Content -LiteralPath (Join-Path $repoRoot 'blueprints\spikes\provision-person-group.json') -Raw |
    ConvertFrom-Json -AsHashtable
$people = Add-PeopleToProvision $blueprint.peopleToProvision @{ loginAccount = @(); user = @(); userGroup = @() }
$security = Add-SecurityChanges $blueprint.usersAndGroups @{ user = @(); userGroup = @() } $people.peopleByName
$security.items = @($people.items) + @($security.items)
$plan = @{
    planId = 'cce0d4c8-6782-4ac4-8021-b944b665ae42'; items = @($result.items)
    securityChanges = $security; designApproved = $true
}
Assert-Test 'real planner resolves the requested person, group and membership' (
    $result.errors.Count -eq 0 -and $security.items.Count -eq 3 -and $null -eq (Test-PersonGroupPlanShape $plan)
)
Assert-Test 'default profile still rejects groups' ($null -ne (Test-ProvisioningFirstPassPlanShape $plan))
Assert-Test 'explicit profile accepts the complete blueprint' (Test-PersonGroupBlueprint $blueprint $plan)
$changed = Copy-Value $blueprint
$changed.usersAndGroups[0].membersComplete = $false
Assert-Test 'incomplete membership declaration is refused' (-not (Test-PersonGroupBlueprint $changed $plan))
foreach ($action in @('skip', 'remove', 'retain')) {
    $changed = Copy-Value $plan
    $changed.securityChanges.items[2].action = $action
    Assert-Test "profile refuses membership $action" ($null -ne (Test-PersonGroupPlanShape $changed))
}
$changed = Copy-Value $plan
$changed.securityChanges.items[1].name = 'ZZ_OTHER_Group'
Assert-Test 'profile refuses a non-spike group' ($null -ne (Test-PersonGroupPlanShape $changed))
foreach ($kind in @('userGroup', 'userGroupMember')) {
    $changed = Copy-Value $plan
    $changed.securityChanges.items += Copy-Value @($plan.securityChanges.items | Where-Object kind -CEQ $kind)[0]
    Assert-Test "profile refuses a second $kind" ($null -ne (Test-PersonGroupPlanShape $changed))
}
$result.warnings = [Collections.Generic.List[object]]::new()
$privateName = [string]$people.items[0].loginName
Add-DetachedUserWarnings @(@{ id = 703; name = $privateName; detached = $true })
Assert-Test 'detached warning contains only a generic identity and numeric ID' (
    $result.warnings[0].code -ceq 'W_DETACHED_USER_PRESENT' -and
    $result.warnings[0].message -cmatch '^a detached vault user \(ID 703\)' -and
    $result.warnings[0].message -cnotmatch ('\b' + [regex]::Escape($privateName) + '\b')
)
$privateSnapshot = @{ users = @(@{ id = 703; name = $privateName; detached = $true; disabled = $true }) }
$privateEvidence = New-ProvisioningEvidence $privateSnapshot
Assert-Test 'detached evidence stores a generic name and numeric ID instead of the old identifier' (
    $privateEvidence.users[0].name -ceq 'a detached vault user' -and $privateEvidence.users[0].id -eq 703 -and
    ($privateEvidence | ConvertTo-Json -Depth 20 -Compress) -cnotmatch ('\b' + [regex]::Escape($privateName) + '\b')
)
$diagnostic = Read-Ast (Join-Path $PSScriptRoot 'diag-detached-user.ps1')
foreach ($node in $diagnostic.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst]
}) { . ([scriptblock]::Create($node.Extent.Text)) }
& {
    param($PrivateName)
    $ops = [pscustomobject]@{}
    $ops | Add-Member ScriptMethod GetUserAccounts { return @{ ID = 703 } }
    $ops | Add-Member ScriptMethod GetUserList { throw 'Names must not be read by the diagnostic.' }
    $ops | Add-Member ScriptMethod GetLoginAccountOfUser {
        param($Id)
        throw [Runtime.InteropServices.COMException]::new('Not found (0x8004000B)', [int]0x80040001)
    }
    function Connect-BridgeVault { return @{ Vault = @{ Name = 'testVault'; UserOperations = $ops } } }
    $json = Invoke-DetachedUserDiagnostic 'testVault'
    $value = $json | ConvertFrom-Json -AsHashtable
    Assert-Test 'diagnostic masks detached display names without reading a name list' (
        $value.userId -eq 703 -and $value.displayName -ceq 'a detached vault user' -and
        $json -cnotmatch ('\b' + [regex]::Escape($PrivateName) + '\b')
    )
} $privateName

$bridge = Read-Ast (Join-Path $repoRoot 'scripts\bridge-apply.ps1')
& {
    $sourceNode = @($bridge.EndBlock.Statements | Where-Object {
        $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Get-ProvisioningLiveEvidenceSource'
    })[0]
    . ([scriptblock]::Create($sourceNode.Extent.Text))
    function Get-Counts($Vault) { return @{} }
    $fakeVault = [pscustomobject]@{ Name = 'testVault' }
    $fakeVault | Add-Member ScriptMethod GetGUID { return 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' }
    $fakeVault | Add-Member ScriptMethod GetMetadataStructureVersionID { return 487 }
    $privateSnapshot.userGroups = @(@{ name = 'ZZ_SPIKE_Existing Group'; memberIds = @(703) })
    $source = Get-ProvisioningLiveEvidenceSource $fakeVault $privateSnapshot
    $evidence = New-ProvisioningEvidence $source
    Assert-Test 'existing group evidence masks detached member names and preserves numeric identity' (
        $evidence.userGroups[0].members[0] -ceq 'a detached vault user (ID 703)' -and
        ($evidence | ConvertTo-Json -Depth 20 -Compress) -cnotmatch ('\b' + [regex]::Escape($privateName) + '\b')
    )
}
foreach ($name in @('New-BridgeError', 'Assert-UserGroupApplyGuard', 'Get-ProvisioningJournalEntries',
    'Test-ProvisioningFirstPassJournal', 'Get-UserGroupJournalEntries',
    'Assert-UserGroupReadbackGuard', 'Assert-UserGroupRollbackGuard')) {
    $node = @($bridge.EndBlock.Statements | Where-Object {
        $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name
    })[0]
    . ([scriptblock]::Create($node.Extent.Text))
}
$ProvisioningProfile = 'PersonGroup'
$failed = $false
try { Assert-UserGroupApplyGuard $plan } catch { $failed = $_.Exception.Data['Code'] -ceq 'E_USER_PROVISIONING_APPLY_GUARD_CLOSED' }
Assert-Test 'explicit profile does not open the production guard' ($failed -and -not (Test-ProvisioningGuardOpen))
$main = @($bridge.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Invoke-Main'
})[0]
$profileGuard = @($main.Body.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.IfStatementAst] -and $_.Extent.Text.Contains('PersonGroup requires -OpenProvisioningGuard')
})[0]
$failed = $false
try { $OpenProvisioningGuard = $false; . ([scriptblock]::Create($profileGuard.Extent.Text)) }
catch { $failed = $_.Exception.Data['Code'] -ceq 'E_PROVISIONING_GUARD_REQUIRED' }
Assert-Test 'console profile switch without the guard is refused before command work' $failed
Invoke-ProvisioningGuardScope $true $true 'testVault' { Assert-UserGroupApplyGuard $plan }
Assert-Test 'test guard scope closes after the explicit profile check' (-not (Test-ProvisioningGuardOpen))
$fields = Get-PersonGroupApiFields
Assert-Test 'profile fields keep account roles and license defaults fixed' (Test-PersonGroupApiFields $fields $security.items)

$approver = Read-Ast (Join-Path $repoRoot 'scripts\bridge-approve.ps1')
$transport = @($approver.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Invoke-BridgeJson'
})[0].Extent.Text
$transport = $transport.Replace('& (Join-Path $PSScriptRoot $Script) @guardedParameters',
    'Invoke-MemoryGuardedCommand @guardedParameters')
function Invoke-MemoryGuardedCommand(
    [string]$Rollback, [switch]$OpenProvisioningGuard, [switch]$Json,
    [string]$ProvisioningProfile = 'FirstPass'
) {
    return (@{ ok = $true; plan = $Rollback; guard = [bool]$OpenProvisioningGuard
        json = [bool]$Json; profile = $ProvisioningProfile } | ConvertTo-Json -Compress)
}
function Stop-Approval([string]$Code, [string]$Message) { throw $Code }
. ([scriptblock]::Create($transport))
foreach ($profile in @('FirstPass', 'PersonGroup')) {
    $arguments = @('-Rollback', $plan.planId, '-OpenProvisioningGuard')
    if ($profile -ceq 'PersonGroup') { $arguments += @('-ProvisioningProfile', $profile) }
    $bound = Invoke-BridgeJson 'bridge-apply.ps1' $arguments
    Assert-Test "approval transport binds $profile by name without a script or file call" (
        $bound.ok -and $bound.plan -ceq $plan.planId -and $bound.guard -and $bound.json -and $bound.profile -ceq $profile
    )
}

function New-ProvisioningLoginAccountObject($Fields, [string]$Identifier, [string]$FullName, [string]$AssemblyPath) {
    return [pscustomobject]@{ AccountName = $Identifier; FullName = $FullName; Enabled = $true }
}
function New-ProvisioningUserAccountObject($Fields, [string]$LoginName, [string]$AssemblyPath) {
    return [pscustomobject]@{ ID = 0; LoginName = $LoginName; Enabled = $true }
}
function New-ProvisioningUserGroupObject([string]$Name, [string]$AssemblyPath) {
    return @{ UserGroup = [pscustomobject]@{ ID = 0; Name = $Name; Members = @() } }
}
function Reset-State {
    $script:logins = @([pscustomobject]@{ AccountName = '{{ZZ_SPIKE_OPERATOR}}'; FullName = 'ZZ_SPIKE_Existing Caller'; Enabled = $true })
    $script:users = @([pscustomobject]@{ ID = 900; LoginName = '{{ZZ_SPIKE_OPERATOR}}'; Enabled = $true })
    $script:groups = @()
    $script:changes = [Collections.Generic.List[string]]::new()
    $script:saved = $null
    $script:checkpointKinds = [Collections.Generic.List[string]]::new()
    $script:failCheckpoint = $false
    $script:failMembership = $false
}
function Assert-Checkpoint {
    if ($null -eq $script:saved -or $script:saved.entries[-1].status -cne 'attempted' -or
        @($script:saved.entries | Select-Object -SkipLast 1 | Where-Object status -CNE 'complete').Count -ne 0) {
        throw 'Prior completed write or current intent was not checkpointed.'
    }
}
Reset-State
$userOps = [pscustomobject]@{}
$userOps | Add-Member ScriptMethod GetUserAccounts { return $script:users }
$userOps | Add-Member ScriptMethod GetUserList {
    foreach ($u in $script:users) {
        $l = @($script:logins | Where-Object AccountName -CEQ $u.LoginName)[0]
        @{ Key = $u.ID; Name = $l.FullName }
    }
}
$userOps | Add-Member ScriptMethod GetLoginAccountOfUser {
    param($Id)
    $u = @($script:users | Where-Object ID -EQ $Id)[0]
    return @($script:logins | Where-Object AccountName -CEQ $u.LoginName)[0]
}
$userOps | Add-Member ScriptMethod AddUserAccount {
    param($Account)
    Assert-Checkpoint
    $script:changes.Add('vaultUser')
    $Account.ID = 701; $script:users += $Account
    return $Account
}
$userOps | Add-Member ScriptMethod ModifyUserAccount {
    param($Account)
    if ($script:saved.entries[3].rollbackStatus -cnotin @('removed', 'alreadyAbsent') -or
        $script:saved.entries[2].rollbackStatus -cne 'retained') { throw 'Group recovery was not checkpointed.' }
    $script:changes.Add('disableUser')
}
$loginOps = [pscustomobject]@{}
$loginOps | Add-Member ScriptMethod GetLoginAccounts { return $script:logins }
$loginOps | Add-Member ScriptMethod AddLoginAccount {
    param($Account, $Password)
    Assert-Checkpoint
    $script:changes.Add('login'); $script:logins += $Account
}
$loginOps | Add-Member ScriptMethod ModifyLoginAccount {
    param($Account)
    if ($script:saved.entries[1].rollbackStatus -cne 'disabled') { throw 'User disable was not checkpointed.' }
    $script:changes.Add('disableLogin')
}
$groupOps = [pscustomobject]@{}
$groupOps | Add-Member ScriptMethod GetUserGroupList {
    foreach ($g in $script:groups) { @{ Key = $g.ID; Name = $g.Name } }
}
$groupOps | Add-Member ScriptMethod GetUserGroupAdmin { param($Id) return @{ UserGroup = @($script:groups | Where-Object ID -EQ $Id)[0] } }
$groupOps | Add-Member ScriptMethod AddUserGroupAdmin {
    param($Admin)
    Assert-Checkpoint
    $script:changes.Add('group'); $Admin.UserGroup.ID = 801; $script:groups += $Admin.UserGroup
    return $Admin
}
$groupOps | Add-Member ScriptMethod RemoveUserGroupAdmin { throw 'Group deletion is forbidden in this test.' }
$exOps = [pscustomobject]@{}
$exOps | Add-Member ScriptMethod AddMemberToUserGroup {
    param($GroupId, $MemberId)
    Assert-Checkpoint
    if ($GroupId -ne 801 -or $MemberId -ne 701) { throw 'Unexpected membership identity.' }
    if ($script:failMembership) { throw 'Simulated membership failure after group creation.' }
    $script:changes.Add('membership'); $script:groups[0].Members += $MemberId
}
$exOps | Add-Member ScriptMethod RemoveMemberFromUserGroup {
    param($GroupId, $MemberId)
    if ($GroupId -ne 801 -or $MemberId -ne 701) { throw 'Unexpected membership identity.' }
    $script:changes.Add('removeMembership')
    $script:groups[0].Members = @($script:groups[0].Members | Where-Object { $_ -ne $MemberId })
}
$vault = [pscustomobject]@{
    Name = 'testVault'; CurrentLoggedInUserID = 900; UserOperations = $userOps
    UserGroupOperations = $groupOps; UserOperationsEx = $exOps
}
$vault | Add-Member ScriptMethod GetGUID { return 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' }
$server = [pscustomobject]@{ LoginAccountOperations = $loginOps }
$server | Add-Member ScriptMethod GetVaults { return @{ GUID = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' } }
$server | Add-Member ScriptMethod GetOnlineVaults { return @{ GUID = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' } }
foreach ($profile in @('FirstPass', 'PersonGroup')) {
    $probe = New-ProvisioningMFilesAdapter $server $vault -ProvisioningProfile $profile
    foreach ($method in @('CreateGroup', 'AddMembership', 'RemoveMembership')) {
        $blocked = $false
        try { & $probe[$method] 801 701 } catch {
            $blocked = $_.Exception.Data['Code'] -ceq 'E_USER_GROUP_APPLY_GUARD_CLOSED'
        }
        Assert-Test "native $method stays closed for $profile without an open guard" $blocked
    }
}
Invoke-ProvisioningGuardScope $true $true 'testVault' {
$probe = New-ProvisioningMFilesAdapter $server $vault
$blocked = $false
try { & $probe.CreateGroup $null } catch { $blocked = $_.Exception.Data['Code'] -ceq 'E_USER_GROUP_APPLY_GUARD_CLOSED' }
Assert-Test 'native group create stays closed with only an open guard' $blocked
$raw = New-ProvisioningMFilesAdapter $server $vault -ProvisioningProfile PersonGroup
$adapter = New-ProvisioningApplyAdapter $raw $fields '' -PersonGroup
$adapter['RecordCheckpoint'] = {
    param($Journal)
    if ($script:failCheckpoint -and @($Journal.entries | Where-Object status -CEQ 'complete').Count -eq 1) {
        throw 'Simulated checkpoint failure.'
    }
    $script:saved = Copy-Value $Journal
    if ($Journal.entries[-1].status -ceq 'complete') { $script:checkpointKinds.Add($Journal.entries[-1].kind) }
}
$before = Get-ProvisioningSnapshot $adapter
$applied = Invoke-PersonGroupApplyWithAdapter $plan $adapter $fields
Assert-Test 'real engine and real adapter wrappers apply in the required order' (
    $applied.ok -and ($changes -join ',') -ceq 'login,vaultUser,group,membership'
)
Assert-Test 'each completed operation is checkpointed before the next write' (
    ($checkpointKinds -join ',') -ceq 'login,vaultUser,group,membership' -and $saved.entries.Count -eq 4
)
$script:journal = $applied.journal
$appliedState = @{ logins = Copy-Value $logins; users = Copy-Value $users; groups = Copy-Value $groups }
& {
    $snapshot = Get-ProvisioningSnapshot $adapter
    $inventory = @{
        loginAccount = @($snapshot.loginAccounts | ForEach-Object { [pscustomobject]$_ })
        user = @($snapshot.users | ForEach-Object { [pscustomobject]$_ })
        userGroup = @($snapshot.userGroups | ForEach-Object { [pscustomobject]$_ })
    }
    $result = @{ items = [Collections.Generic.List[object]]::new(); errors = [Collections.Generic.List[object]]::new()
        warnings = [Collections.Generic.List[object]]::new() }
    $secondPeople = Add-PeopleToProvision $blueprint.peopleToProvision $inventory
    $secondGroups = Add-SecurityChanges $blueprint.usersAndGroups $inventory $secondPeople.peopleByName
    Assert-Test 'second real planner pass gives account and group Skip with membership Retain' (
        $result.errors.Count -eq 0 -and $secondPeople.items[0].loginAction -ceq 'skip' -and
        $secondPeople.items[0].vaultUserAction -ceq 'skip' -and $secondGroups.items[0].action -ceq 'skip' -and
        $secondGroups.items[1].action -ceq 'retain'
    )
}
$baseJournal = Copy-Value $journal
$recovery = New-ProvisioningRecoveryAdapter $raw
$readback = Invoke-ProvisioningReadbackWithAdapter $journal $recovery
Assert-Test 'real readback verifies group, member and accounts after apply' $readback.ok
$disable = New-ProvisioningDisableAdapter $raw -PersonGroup
$disable['RecordCompletion'] = {
    param($Entry, $Status)
    $Entry.rollbackStatus = $Status
    if ($Status -in @('disabled', 'alreadyDisabled')) { $Entry.disabledAt = [DateTime]::UtcNow.ToString('o') }
    if ($Status -ceq 'removed') { $Entry.removedAt = [DateTime]::UtcNow.ToString('o') }
    $script:saved = Copy-Value $script:journal
}
$rolled = Invoke-PersonGroupRollbackWithAdapter $journal $disable
Assert-Test 'login rollback output keeps the required space' (
    @($rolled.items | Where-Object { $_.kind -ceq 'login' -and $_.message -ceq 'Owned account disabled and verified.' }).Count -eq 1
)
Assert-Test 'rollback removes membership, retains group, then disables user and login' (
    $rolled.ok -and ($changes -join ',') -ceq 'login,vaultUser,group,membership,removeMembership,disableUser,disableLogin' -and
    $groups.Count -eq 1 -and $groups[0].Members.Count -eq 0
)
Assert-Test 'journal keeps group and account entries and records each rollback outcome' (
    $journal.entries.Count -eq 4 -and $journal.entries[2].rollbackStatus -ceq 'retained' -and
    $journal.entries[3].rollbackStatus -ceq 'removed' -and $saved.entries.Count -eq 4
)
Assert-Test 'rollback readback verifies disabled accounts and retained empty group' (
    (Invoke-PersonGroupDisabledReadback $journal $recovery).ok
)
$after = Get-ProvisioningSnapshot $adapter
$comparison = Compare-ProvisioningDisabledEvidence $before $after $journal
Assert-Test 'evidence explains retained group, disabled accounts and unchanged pre-existing objects' (
    $comparison.different -eq 0 -and @($comparison.items | Where-Object status -CEQ 'retainedByBridge').Count -eq 1 -and
    @($comparison.items | Where-Object status -CEQ 'disabledByBridge').Count -eq 2
)
$again = Invoke-PersonGroupRollbackWithAdapter $journal $disable
Assert-Test 'repeat rollback writes no membership or account change' ($again.ok -and $changes.Count -eq 7)
$unownedJournal = Copy-Value $journal
$unownedJournal.entries[3].rollbackOwned = $false
Assert-Test 'rollback readback rejects an unowned membership journal' (
    -not (Invoke-PersonGroupDisabledReadback $unownedJournal $recovery).ok
)
Assert-Test 'evidence does not explain an unowned membership as bridge rollback' (
    (Compare-ProvisioningDisabledEvidence $before $after $unownedJournal).different -gt 0
)
$liveRollback = @($bridge.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Invoke-ProvisioningLiveRollback'
})[0]
$checkpointBlock = @($liveRollback.Body.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.IfStatementAst] -and $_.Extent.Text.Contains('$journalToCheckpoint = $Journal')
})[0]
$completion = & {
    param($Journal, $Block)
    function Save-Journal($CurrentJournal) { $script:checkpointedFullJournal = Copy-Value $CurrentJournal }
    $adapter = @{}
    $ProvisioningProfile = 'PersonGroup'
    . ([scriptblock]::Create($Block))
    return $adapter.RecordCompletion
} $journal $checkpointBlock.Extent.Text
& {
    param($Journal, $Completion)
    & $Completion $Journal.entries[0] 'alreadyDisabled'
} @{ entries = @($journal.entries[0]) } $completion
Assert-Test 'live completion closure checkpoints the full journal from an account-only engine scope' (
    $checkpointedFullJournal.entries.Count -eq 4 -and $checkpointedFullJournal.provisioningProfile -ceq 'PersonGroup'
)
$ProvisioningProfile = 'FirstPass'
Assert-Test 'default journal guard refuses the PersonGroup journal' (-not (Test-ProvisioningFirstPassJournal $journal))
$ProvisioningProfile = 'PersonGroup'
Assert-Test 'explicit journal profile accepts the matching journal' (Test-ProvisioningFirstPassJournal $journal)
foreach ($mode in @('unownedMember', 'unownedGroup', 'unownedUser', 'unownedLogin', 'changedBeforeMember', 'renamedGroup', 'replacementGroup', 'otherMember', 'unknownOperator', 'failedGroupRead')) {
    $script:journal = Copy-Value $baseJournal
    $script:logins = Copy-Value $appliedState.logins
    $script:users = Copy-Value $appliedState.users
    $script:groups = Copy-Value $appliedState.groups
    $script:changes.Clear()
    $caseAdapter = $disable.Clone()
    switch ($mode) {
        'unownedMember' { $journal.entries[3].bridgeCreated = $false }
        'unownedGroup' { $journal.entries[2].priorAbsence = $false }
        'unownedUser' { $journal.entries[1].bridgeCreated = $false }
        'unownedLogin' { $journal.entries[0].priorAbsence = $false }
        'changedBeforeMember' { $journal.entries[3].beforeState.member = $true }
        'renamedGroup' { $groups[0].Name = 'ZZ_SPIKE_Renamed' }
        'replacementGroup' { $groups[0].ID = 802 }
        'otherMember' { $groups[0].Members += 900 }
        'unknownOperator' { $caseAdapter.GetOperator = { return @{ known = $false } } }
        'failedGroupRead' { $caseAdapter.GetUserGroupList = { throw 'Simulated group read failure.' } }
    }
    $answer = Invoke-PersonGroupRollbackWithAdapter $journal $caseAdapter
    Assert-Test "$mode keeps protected accounts enabled and reports failure" (
        $(if ($mode -eq 'unownedLogin') {
            -not $answer.ok -and $logins[1].Enabled -and -not ($changes -contains 'disableLogin')
        } else {
        -not $answer.ok -and @($users | Where-Object { $_.ID -eq 701 -and -not $_.Enabled }).Count -eq 0 -and
        $logins[1].Enabled -and -not ($changes -contains 'disableUser')
        })
    )
    if ($mode -eq 'otherMember') {
        Assert-Test 'unowned group member is never removed' (900 -in $groups[0].Members -and 701 -notin $groups[0].Members)
    } elseif ($mode -ne 'unownedLogin') { Assert-Test "$mode performs no write" ($changes.Count -eq 0) }
}
Reset-State
$script:failMembership = $true
$partial = Invoke-PersonGroupApplyWithAdapter $plan $adapter $fields
$script:failMembership = $false
$script:journal = $partial.journal
Assert-Test 'failed membership leaves a complete owned group and an uncreated membership intent' (
    -not $partial.ok -and $journal.entries.Count -eq 4 -and $journal.entries[2].bridgeCreated -and
    -not $journal.entries[3].bridgeCreated -and $groups.Count -eq 1
)
$recovered = Invoke-PersonGroupRollbackWithAdapter $journal $disable
Assert-Test 'partial journal safely retains the group and disables accounts without removing an unowned membership' (
    $recovered.ok -and $groups[0].Members.Count -eq 0 -and $journal.entries[3].rollbackStatus -ceq 'alreadyAbsent' -and
    ($changes -join ',') -ceq 'login,vaultUser,group,disableUser,disableLogin' -and
    (Invoke-PersonGroupDisabledReadback $journal $recovery).ok
)
Assert-Test 'partial recovery evidence explains an absent uncreated membership without claiming ownership' (
    (Compare-ProvisioningDisabledEvidence $before (Get-ProvisioningSnapshot $adapter) $journal).different -eq 0 -and
    -not $journal.entries[3].bridgeCreated
)
Reset-State
$script:failCheckpoint = $true
$answer = Invoke-PersonGroupApplyWithAdapter $plan $adapter $fields
Assert-Test 'checkpoint failure stops after the first write' (-not $answer.ok -and ($changes -join ',') -ceq 'login')
Reset-State
$script:groups = @(@{ ID = 801; Name = 'ZZ_SPIKE_Reviewers'; Members = @() })
$answer = Invoke-PersonGroupApplyWithAdapter $plan $adapter $fields
Assert-Test 'pre-existing group is refused before any write' (-not $answer.ok -and $changes.Count -eq 0)
$safeEvidence = New-ProvisioningEvidence $after | ConvertTo-Json -Depth 30 -Compress
$identifier = [string]$people.items[0].loginName
Assert-Test 'evidence output contains no calculated identifier or temporary value' (
    $safeEvidence -notmatch ('(?<![A-Za-z0-9])' + [regex]::Escape($identifier) + '(?![A-Za-z0-9])')
)
}
Assert-Test 'production guard remains closed after offline checks' (-not (Test-ProvisioningGuardOpen))

& {
    $script:fixtureRoot = $PSScriptRoot
    $fixture = Read-Ast (Join-Path $PSScriptRoot 'test-d58-step9b.ps1')
    foreach ($node in $fixture.EndBlock.Statements) {
        if ($node -is [Management.Automation.Language.AssignmentStatementAst] -and
            $node.Left.Extent.Text -ceq '$tempRoot') { break }
        $text = $node.Extent.Text
        foreach ($variable in @($node.FindAll({
            param($item)
            $item -is [Management.Automation.Language.VariableExpressionAst] -and
                $item.VariablePath.UserPath -ceq 'PSScriptRoot'
        }, $true) | Sort-Object { $_.Extent.StartOffset } -Descending)) {
            $offset = $variable.Extent.StartOffset - $node.Extent.StartOffset
            $text = $text.Remove($offset, $variable.Extent.Text.Length).Insert($offset, '$script:fixtureRoot')
        }
        . ([scriptblock]::Create($text))
    }
    $builder = @($helpers.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'New-RealPlannerPlan'
    }, $true))[0].Extent.Text.Replace('provision-one-person.json', 'provision-person-group.json')
    . ([scriptblock]::Create($builder))
    $definition = @($bridgeAst.EndBlock.Statements | Where-Object {
        $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Invoke-ProvisioningLiveRollback'
    })[0]
    . ([scriptblock]::Create($definition.Extent.Text.Replace('$PSScriptRoot', '$script:commandRoot')))
    $approvalRunner = ${function:Invoke-TestApproval}.ToString().Replace(
        "default { throw 'ZZ_SPIKE unexpected command argument' }",
        "'-ProvisioningProfile' { `$parameters.ProvisioningProfile = `$Arguments[++`$i] }`n" +
        "default { throw 'ZZ_SPIKE unexpected command argument' }")
    ${function:Invoke-TestApproval} = [scriptblock]::Create($approvalRunner)
    function Invoke-TestApplyCommand {
        param([string]$PlanId, [string]$Rollback, [string]$Readback, [switch]$Status,
            [switch]$Apply, [string]$ApprovalFile, [switch]$OpenProvisioningGuard,
            [string]$ProvisioningProfile = 'FirstPass')
        . $applyResultCode
        . $applyMainCode
        $Json = $true
        $script:lastCommand = $result
        . $jsonCode
    }
    function New-ProvisioningApplyAdapter($RealAdapter, $Fields, [string]$AssemblyPath, [switch]$PersonGroup) {
        return @{
            GetSnapshot = { return $script:state }
            AddLoginAccount = {
                param($Payload, $Password)
                $script:flowWrites.Add('login')
                $script:state.loginAccounts += @{ name = $Payload.plannedIdentifier; fullName = $Payload.fullName; disabled = $false }
            }
            AddUserAccount = {
                param($Payload)
                $script:flowWrites.Add('vaultUser')
                $script:state.users += @{ id = 701; name = $Payload.plannedName; loginName = $Payload.LoginName; disabled = $false }
                return @{ ID = 701 }
            }
            AddUserGroupAdmin = {
                param($Payload)
                $script:flowWrites.Add('group')
                $script:state.userGroups += @{ id = 801; name = $Payload.name; memberIds = @() }
                return @{ ID = 801 }
            }
            AddMemberToUserGroup = {
                param($GroupId, $MemberId)
                $script:flowWrites.Add('membership')
                $script:state.userGroups[0].memberIds += $MemberId
            }
            GetLoginAccountOfUser = { param($Id) return @{ AccountName = $script:identifier } }
        }
    }
    function New-ProvisioningRecoveryAdapter($RealAdapter) {
        return @{
            GetLoginAccounts = {
                $script:state.loginAccounts | ForEach-Object { @{ AccountName = $_.name; FullName = $_.fullName; Enabled = -not $_.disabled } }
            }
            GetUserAccounts = { $script:state.users | ForEach-Object { @{ ID = $_.id; Enabled = -not $_.disabled } } }
            GetLoginAccountOfUser = {
                param($Id)
                return @{ AccountName = $script:identifier; FullName = $script:personName }
            }
            GetUserGroupList = { $script:state.userGroups | ForEach-Object { @{ Key = $_.id; Name = $_.name } } }
            GetUserGroupAdmin = {
                param($Id)
                $g = $script:state.userGroups[0]
                return @{ UserGroup = @{ ID = $g.id; Name = $g.name; Members = @($g.memberIds) } }
            }
            GetOperator = { return @{ known = $true; id = 900; loginName = '{{ZZ_SPIKE_OPERATOR}}' } }
            GetLoginUse = { return @{ known = $true; otherEnabledUsers = @() } }
            RemoveMemberFromUserGroup = {
                param($GroupId, $MemberId)
                $script:flowWrites.Add('removeMembership')
                $script:state.userGroups[0].memberIds = @()
            }
            DisableUser = {
                param($Account)
                $script:flowWrites.Add('disableUser')
                $script:state.users[0].disabled = $true
            }
            DisableLogin = {
                param($Account)
                $script:flowWrites.Add('disableLogin')
                $script:state.loginAccounts[0].disabled = $true
            }
            RemoveUserAccount = { throw 'User deletion is forbidden.' }
            RemoveLoginAccount = { throw 'Login deletion is forbidden.' }
            RemoveUserGroupAdmin = { throw 'Group deletion is forbidden.' }
        }
    }
    function New-ProvisioningDisableAdapter($RealAdapter, [switch]$PersonGroup) {
        return (New-ProvisioningRecoveryAdapter $RealAdapter)
    }
    $tempRoot = Join-Path ([IO.Path]::GetTempPath()) "ZZ_SPIKE_D58_STEP9H_$([guid]::NewGuid().ToString('N'))"
    $script:commandRoot = Join-Path $tempRoot 'scripts'
    $PlanDirectory = Join-Path $tempRoot 'local\plans'
    $JournalDirectory = Join-Path $tempRoot 'local\applied'
    $ApprovalDirectory = Join-Path $tempRoot 'local\approvals'
    foreach ($directory in @($commandRoot, $PlanDirectory, $JournalDirectory, $ApprovalDirectory, (Join-Path $tempRoot 'docs'))) {
        [void][IO.Directory]::CreateDirectory($directory)
    }
    try {
        $ProvisioningProfile = 'PersonGroup'
        $script:interactive = $true
        $script:approvalText = 'testVault'; $script:guardText = 'testVault'
        $script:transport = [Collections.Generic.List[string]]::new()
        $script:prompts = [Collections.Generic.List[string]]::new()
        $script:flowWrites = [Collections.Generic.List[string]]::new()
        $script:connections = 0
        $script:state = @{ loginAccounts = @(); users = @(); userGroups = @() }
        $script:memoryPlan = New-RealPlannerPlan
        $script:id = [string]$memoryPlan.planId
        $script:identifier = [string]$memoryPlan.securityChanges.items[0].loginName
        $script:personName = [string]$memoryPlan.securityChanges.items[0].name
        $script:planFile = Join-Path $PlanDirectory "$id.json"
        $script:journalFile = Join-Path $JournalDirectory "$id.json"
        $applyApproval = Join-Path $ApprovalDirectory "$id.apply.json"
        $rollbackApproval = Join-Path $ApprovalDirectory "$id.rollback.json"
        Write-SafeFixture $planFile $memoryPlan
        $approvalOutput = @(Invoke-TestApproval -Open) -join "`n"
        Assert-Test 'real PersonGroup apply approval flow succeeds with the explicit switch' (
            $script:approvalExit -eq 0 -and
            (Microsoft.PowerShell.Management\Get-Content -LiteralPath $applyApproval -Raw | ConvertFrom-Json).provisioningProfile -ceq 'PersonGroup'
        )
        Assert-Safe 'apply approval output contains no private value' $approvalOutput
        $json = Invoke-TestApplyCommand -PlanId $id -Apply -ApprovalFile $applyApproval -OpenProvisioningGuard -ProvisioningProfile PersonGroup
        $answer = $json | ConvertFrom-Json -AsHashtable
        if (-not $answer.ok) { throw ('Mock profile apply failed: ' + ($answer.errors.code -join ',')) }
        Assert-Test 'real guarded apply consumes the profile approval and uses the new engine' (
            $answer.ok -and ($flowWrites -join ',') -ceq 'login,vaultUser,group,membership' -and
            $memoryJournal.entries.Count -eq 4
        )
        Assert-Safe 'live wrapper apply JSON contains no private value' $json
        $read = Invoke-TestApplyCommand -Readback $id -OpenProvisioningGuard -ProvisioningProfile PersonGroup | ConvertFrom-Json -AsHashtable
        if (-not $read.ok -or $read.provisioning.summary.matched -ne 5) {
            throw ('Mock profile readback: ' + ($read.errors.code -join ',') + '; ' +
                (($read.provisioning.items | ForEach-Object { "$($_.kind):$($_.status)" }) -join ','))
        }
        Assert-Test 'real profile readback wrapper verifies four entries and the complete membership set' (
            $read.ok -and $read.provisioning.summary.matched -eq 5
        )
        $approvalOutput = @(Invoke-TestApproval -ForRollback -Open) -join "`n"
        Assert-Test 'real PersonGroup rollback approval flow carries the new switch' (
            $script:approvalExit -eq 0 -and
            @($transport | Where-Object { $_ -like '*-ProvisioningProfile PersonGroup' }).Count -eq 1
        )
        Assert-Safe 'rollback approval output contains no private value' $approvalOutput
        $json = Invoke-TestApplyCommand -Rollback $id -Apply -ApprovalFile $rollbackApproval -OpenProvisioningGuard -ProvisioningProfile PersonGroup
        $answer = $json | ConvertFrom-Json -AsHashtable
        Assert-Test 'real rollback wrapper removes the member, keeps the group and disables accounts' (
            $answer.ok -and ($flowWrites -join ',') -ceq 'login,vaultUser,group,membership,removeMembership,disableUser,disableLogin' -and
            $memoryJournal.entries.Count -eq 4 -and $memoryJournal.entries[2].rollbackStatus -ceq 'retained' -and
            $answer.provisioning.evidenceComparison.different -eq 0
        )
        Assert-Test 'real rollback JSON preserves the spaced login message' (
            @($answer.provisioning.items | Where-Object { $_.kind -ceq 'login' -and $_.message -ceq 'Owned account disabled and verified.' }).Count -eq 1
        )
        Assert-Safe 'live wrapper rollback JSON contains no private value' $json
        $read = Invoke-TestApplyCommand -Readback $id -OpenProvisioningGuard -ProvisioningProfile PersonGroup | ConvertFrom-Json -AsHashtable
        Assert-Test 'real rollback readback wrapper verifies disabled accounts and empty retained group' $read.ok
        $leak = $false
        foreach ($file in Get-ChildItem -LiteralPath $tempRoot -File -Recurse) {
            if ([IO.File]::ReadAllText($file.FullName) -match ('(?<![A-Za-z0-9])' + [regex]::Escape($identifier) + '(?![A-Za-z0-9])')) { $leak = $true }
        }
        Assert-Test 'all isolated storage fixtures omit the calculated private value' (-not $leak)
    } finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force
    }
}
Assert-Test 'production guard closes after the real approval and wrapper flow' (-not (Test-ProvisioningGuardOpen))
Write-Output "PASS: D58 step 9h completed offline ($checks checks; fake native calls; isolated redacted approval fixtures only)."
