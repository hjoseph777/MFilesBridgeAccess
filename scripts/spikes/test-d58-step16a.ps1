$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
# D58 step 16a (PRD D62): delete-first person rollback with disable fallback.
# Offline only: fake M-Files COM objects behind the real adapter; temporary approval files outside the repo.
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

$TargetGuid = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
$OtherGuid = '11111111-2222-3333-4444-555555555555'
$PersonName = 'ZZ_SPIKE_Dana Smith'
$LoginName = 'zs'

function New-FakeUser([int]$Id, [string]$Login, [bool]$Enabled = $true) {
    return [pscustomobject]@{ ID = $Id; LoginName = $Login; Enabled = $Enabled }
}

function Reset-Fixture {
    $script:calls = [Collections.Generic.List[string]]::new()
    $script:users = [Collections.Generic.List[object]]::new()
    $script:users.Add((New-FakeUser 900 'operator'))
    $script:users.Add((New-FakeUser 701 $LoginName))
    $script:logins = [Collections.Generic.List[object]]::new()
    $script:logins.Add([pscustomobject]@{ AccountName = 'operator'; FullName = 'Operator Person'; Enabled = $true })
    $script:logins.Add([pscustomobject]@{ AccountName = $LoginName; FullName = $PersonName; Enabled = $true })
    $script:groups = [Collections.Generic.List[object]]::new()
    $script:sessions = @()
    $script:sessionFail = $false
    $script:failUserDelete = $false
    $script:failLoginDelete = $false
    $script:softDelete = $false
    $script:otherVaultUsers = @()
    $script:groupReadFail = $false
}

function Find-FakeLogin([string]$Name) {
    return @($script:logins | Where-Object { [string]::Equals($_.AccountName, $Name, [StringComparison]::OrdinalIgnoreCase) })
}

$userOps = [pscustomobject]@{}
$userOps | Add-Member ScriptMethod GetUserAccounts { return @($script:users) }
$userOps | Add-Member ScriptMethod GetLoginAccountOfUser {
    param($Id)
    $user = @($script:users | Where-Object ID -EQ $Id)
    if ($user.Count -ne 1) { throw [Runtime.InteropServices.COMException]::new('ZZ_SPIKE not found', [int]0x8004000B) }
    $login = Find-FakeLogin $user[0].LoginName
    if ($login.Count -ne 1) { throw [Runtime.InteropServices.COMException]::new('ZZ_SPIKE not found', [int]0x8004000B) }
    return $login[0]
}
$userOps | Add-Member ScriptMethod GetUserList { foreach ($u in $script:users) { @{ Key = $u.ID; Name = $u.LoginName } } }
$userOps | Add-Member ScriptMethod ModifyUserAccount { param($Account) $script:calls.Add('disableUser') }
$userOps | Add-Member ScriptMethod RemoveUserAccount {
    param($Id)
    $script:calls.Add('deleteUser')
    if ($script:failUserDelete) { throw 'ZZ_SPIKE simulated user delete refusal.' }
    if (-not $script:softDelete) {
        $keep = @($script:users | Where-Object ID -NE $Id)
        $script:users.Clear(); foreach ($u in $keep) { $script:users.Add($u) }
    }
}
$loginOps = [pscustomobject]@{}
$loginOps | Add-Member ScriptMethod GetLoginAccounts { return @($script:logins) }
$loginOps | Add-Member ScriptMethod ModifyLoginAccount { param($Account) $script:calls.Add('disableLogin') }
$loginOps | Add-Member ScriptMethod RemoveLoginAccount {
    param($Name)
    $script:calls.Add('deleteLogin')
    if ($script:failLoginDelete) { throw 'ZZ_SPIKE simulated login delete refusal.' }
    $keep = @($script:logins | Where-Object { -not [string]::Equals($_.AccountName, $Name, [StringComparison]::OrdinalIgnoreCase) })
    $script:logins.Clear(); foreach ($l in $keep) { $script:logins.Add($l) }
}
$loginOps | Add-Member ScriptMethod GetLoginAccountsWithSessions {
    if ($script:sessionFail) { throw 'ZZ_SPIKE session read failed.' }
    foreach ($name in $script:sessions) { [pscustomobject]@{ AccountName = $name } }
}
$groupOps = [pscustomobject]@{}
$groupOps | Add-Member ScriptMethod GetUserGroupList {
    if ($script:groupReadFail) { throw 'ZZ_SPIKE group read failed.' }
    foreach ($g in $script:groups) { @{ Key = $g.ID; Name = $g.Name } }
}
$groupOps | Add-Member ScriptMethod GetUserGroupAdmin { param($Id) return @{ UserGroup = @($script:groups | Where-Object ID -EQ $Id)[0] } }
$exOps = [pscustomobject]@{}
$exOps | Add-Member ScriptMethod RemoveMemberFromUserGroup {
    param($GroupId, $MemberId)
    $script:calls.Add('removeMembership')
    $group = @($script:groups | Where-Object ID -EQ $GroupId)[0]
    $group.Members = @($group.Members | Where-Object { $_ -ne $MemberId })
}
$vault = [pscustomobject]@{
    Name = 'testVault'; CurrentLoggedInUserID = 900; UserOperations = $userOps
    UserGroupOperations = $groupOps; UserOperationsEx = $exOps
}
$vault | Add-Member ScriptMethod GetGUID { return $TargetGuid }
$otherUserOps = [pscustomobject]@{}
$otherUserOps | Add-Member ScriptMethod GetUserAccounts { return @($script:otherVaultUsers) }
$otherUserOps | Add-Member ScriptMethod GetLoginAccountOfUser { param($Id) return @{ AccountName = $LoginName; FullName = $PersonName } }
$otherVault = [pscustomobject]@{ UserOperations = $otherUserOps }
$server = [pscustomobject]@{ LoginAccountOperations = $loginOps }
$server | Add-Member ScriptMethod GetVaults {
    @{ GUID = $TargetGuid }
    if ($script:otherVaultUsers.Count) { @{ GUID = $OtherGuid } }
}
$server | Add-Member ScriptMethod GetOnlineVaults {
    @{ GUID = $TargetGuid }
    if ($script:otherVaultUsers.Count) { @{ GUID = $OtherGuid } }
}
$server | Add-Member ScriptMethod LogInToVault { param($Guid) return $otherVault }

function New-PersonJournal {
    return @{
        planId = '00000000-0000-0000-0000-000000000016'
        entries = @(
            @{ sequence = 1; kind = 'login'; action = 'create'; name = $LoginName
                bridgeCreated = $true; priorAbsence = $true; rollbackOwned = $true
                beforeState = @{ exists = $false }; afterState = @{ fullName = $PersonName } },
            @{ sequence = 2; kind = 'vaultUser'; action = 'create'; name = $PersonName
                bridgeCreated = $true; priorAbsence = $true; rollbackOwned = $true
                beforeState = @{ exists = $false }; afterState = @{ id = 701; loginName = $LoginName } }
        )
    }
}

function New-DeleteAdapter([switch]$PersonGroup) {
    $raw = if ($PersonGroup) { New-ProvisioningMFilesAdapter $server $vault -ProvisioningProfile PersonGroup } else { New-ProvisioningMFilesAdapter $server $vault }
    $adapter = New-ProvisioningDisableAdapter $raw -DeleteFirst -PersonGroup:$PersonGroup
    $script:completions = [Collections.Generic.List[string]]::new()
    $adapter['RecordCompletion'] = {
        param($Entry, [string]$Status, $Detail)
        $Entry.rollbackStatus = $Status
        if ($Status -ceq 'disabledFallback' -and $null -ne $Detail) {
            $Entry.fallbackStep = [string]$Detail.failedStep
            $Entry.fallbackReason = [string]$Detail.reason
        }
        $script:completions.Add("$($Entry.kind):$Status")
    }
    return $adapter
}

function Invoke-Open([scriptblock]$Body) {
    return (Invoke-ProvisioningGuardScope $true $true 'testVault' { Invoke-ProvisioningDeleteGateScope $true $Body })
}

# 1. Gates.
Reset-Fixture
$journal = New-PersonJournal
$adapter = New-DeleteAdapter
$answer = Invoke-ProvisioningDeleteFirstRollbackWithAdapter $journal $adapter
Assert-Test 'delete gate closed refuses before any write' (
    -not $answer.ok -and $answer.errors[0].code -ceq 'E_DELETE_GATE_CLOSED' -and $calls.Count -eq 0
)
$answer = Invoke-ProvisioningGuardScope $true $true 'testVault' { Invoke-ProvisioningDeleteFirstRollbackWithAdapter $journal $adapter }
Assert-Test 'open guard alone does not open the delete gate' ($answer.errors[0].code -ceq 'E_DELETE_GATE_CLOSED' -and $calls.Count -eq 0)
$raw = New-ProvisioningMFilesAdapter $server $vault
$blocked = $false
try { & $raw.DeleteOwnedUser 701 } catch { $blocked = $_.Exception.Data['Code'] -ceq 'E_DELETE_GATE_CLOSED' }
Assert-Test 'native user delete wrapper is closed without the gate' ($blocked -and $calls.Count -eq 0)
$blocked = $false
try { Invoke-ProvisioningDeleteGateScope $true { & $raw.DeleteOwnedLogin $LoginName } } catch { $blocked = $_.Exception.Data['Code'] -ceq 'E_DELETE_GATE_CLOSED' }
Assert-Test 'native login delete wrapper needs the provisioning guard as well' ($blocked -and $calls.Count -eq 0)
Assert-Test 'delete gate is closed again after its scope' (-not (Test-ProvisioningDeleteGateOpen))
$blocked = $false
try { & $raw.RemoveVaultUser 701 } catch { $blocked = $_.Exception.Data['Code'] -ceq 'E_USER_DELETE_GUARD_CLOSED' }
Assert-Test 'legacy recovery delete wrapper stays permanently closed' $blocked

# 2. Happy path, FirstPass: vault user then login, validated after each step.
Reset-Fixture
$journal = New-PersonJournal
$adapter = New-DeleteAdapter
$answer = Invoke-Open { Invoke-ProvisioningDeleteFirstRollbackWithAdapter $journal $adapter }
Assert-Test 'delete-first deletes the vault user before the login' (
    $answer.ok -and $answer.status -ceq 'rolledBack' -and ($calls -join ',') -ceq 'deleteUser,deleteLogin'
)
Assert-Test 'each deletion is checkpointed in order' (($completions -join ',') -ceq 'vaultUser:deleted,login:deleted')
Assert-Test 'summary reports two deletions and no fallback' ($answer.summary.deleted -eq 2 -and $answer.summary.disabledFallback -eq 0)
Assert-Test 'both owned accounts are absent afterwards' (
    @($users | Where-Object ID -EQ 701).Count -eq 0 -and (Find-FakeLogin $LoginName).Count -eq 0 -and
    @($users | Where-Object ID -EQ 900).Count -eq 1 -and (Find-FakeLogin 'operator').Count -eq 1
)
$recovery = New-ProvisioningRecoveryAdapter (New-ProvisioningMFilesAdapter $server $vault)
$readback = Invoke-ProvisioningDisabledReadbackWithAdapter $journal $recovery
Assert-Test 'readback matches deleted accounts as absent' ($readback.ok -and $readback.summary.matched -eq 2)
$rerun = Invoke-Open { Invoke-ProvisioningDeleteFirstRollbackWithAdapter $journal $adapter }
Assert-Test 'rerun keeps verified deletions and writes nothing' (
    $rerun.ok -and $rerun.summary.alreadyDeleted -eq 2 -and $calls.Count -eq 2
)

# 3. Evidence comparison: deletedByBridge, pre-existing unchanged.
Reset-Fixture
$journal = New-PersonJournal
$snapshotAdapter = New-ProvisioningApplyAdapter (New-ProvisioningMFilesAdapter $server $vault) @{} ''
$before = Get-ProvisioningSnapshot $snapshotAdapter
$keepUsers = @($users | Where-Object ID -NE 701); $users.Clear(); foreach ($u in $keepUsers) { $users.Add($u) }
$keepLogins = @($logins | Where-Object AccountName -NE $LoginName); $logins.Clear(); foreach ($l in $keepLogins) { $logins.Add($l) }
$beforeBaseline = Get-ProvisioningSnapshot $snapshotAdapter
$journal.entries[0].rollbackStatus = 'deleted'; $journal.entries[1].rollbackStatus = 'deleted'
$comparison = Compare-ProvisioningDisabledEvidence $beforeBaseline $beforeBaseline $journal
Assert-Test 'evidence classifies deleted owned accounts as deletedByBridge' (
    $comparison.different -eq 0 -and @($comparison.items | Where-Object status -CEQ 'deletedByBridge').Count -eq 2
)
$comparison = Compare-ProvisioningDisabledEvidence $beforeBaseline $before $journal
Assert-Test 'evidence flags a deleted-journal account that is still present' ($comparison.different -gt 0)

# 4. Fallbacks before any delete.
$cases = @(
    @{ label = 'remaining group membership'; step = 'memberships'; reason = 'membershipRemains'
        setup = { $script:groups.Add([pscustomobject]@{ ID = 5; Name = 'Existing Group'; Members = @(701) }) } },
    @{ label = 'unreadable group membership'; step = 'memberships'; reason = 'membershipUnknown'
        setup = { $script:groupReadFail = $true } },
    @{ label = 'active login session'; step = 'vaultUser'; reason = 'sessionActive'
        setup = { $script:sessions = @($LoginName) } },
    @{ label = 'unreadable sessions'; step = 'vaultUser'; reason = 'sessionUnknown'
        setup = { $script:sessionFail = $true } },
    @{ label = 'refused user delete'; step = 'vaultUser'; reason = 'deleteFailed'
        setup = { $script:failUserDelete = $true } },
    @{ label = 'user still listed after delete'; step = 'vaultUser'; reason = 'deleteUnverified'
        setup = { $script:softDelete = $true } }
)
foreach ($case in $cases) {
    Reset-Fixture
    & $case.setup
    $journal = New-PersonJournal
    $adapter = New-DeleteAdapter
    $answer = Invoke-Open { Invoke-ProvisioningDeleteFirstRollbackWithAdapter $journal $adapter }
    $fallback = @($answer.items | Where-Object status -CEQ 'disabledFallback')
    Assert-Test "$($case.label) falls back to disabling user and login" (
        $answer.ok -and $fallback.Count -eq 2 -and (@($fallback | Where-Object { $_.failedStep -cne $case.step -or $_.reason -cne $case.reason }).Count -eq 0) -and
        ($calls | Where-Object { $_ -ceq 'deleteLogin' }).Count -eq 0 -and
        (($calls | Where-Object { $_ -like 'disable*' }) -join ',') -ceq 'disableUser,disableLogin'
    )
    Assert-Test "$($case.label) records disabledFallback with step and reason in the journal" (
        ($completions -join ',') -ceq 'vaultUser:disabledFallback,login:disabledFallback' -and
        $journal.entries[1].fallbackStep -ceq $case.step -and $journal.entries[1].fallbackReason -ceq $case.reason
    )
    $expectedDeletes = if ($case.reason -in @('deleteFailed', 'deleteUnverified')) { 1 } else { 0 }
    Assert-Test "$($case.label) calls the user delete only when the delete step itself was reached" (
        @($calls | Where-Object { $_ -ceq 'deleteUser' }).Count -eq $expectedDeletes
    )
}

# 5. Fallbacks at the login step, after the vault user was deleted.
Reset-Fixture
$script:failLoginDelete = $true
$journal = New-PersonJournal
$adapter = New-DeleteAdapter
$answer = Invoke-Open { Invoke-ProvisioningDeleteFirstRollbackWithAdapter $journal $adapter }
Assert-Test 'refused login delete leaves the user deleted and disables the login' (
    $answer.ok -and ($calls -join ',') -ceq 'deleteUser,deleteLogin,disableLogin' -and
    ($completions -join ',') -ceq 'vaultUser:deleted,login:disabledFallback' -and
    $journal.entries[0].fallbackStep -ceq 'login' -and $journal.entries[0].fallbackReason -ceq 'deleteFailed'
)
Reset-Fixture
$script:otherVaultUsers = @((New-FakeUser 55 $LoginName $false))
$journal = New-PersonJournal
$adapter = New-DeleteAdapter
$answer = Invoke-Open { Invoke-ProvisioningDeleteFirstRollbackWithAdapter $journal $adapter }
Assert-Test 'login used by a disabled user in another vault is disabled, not deleted' (
    $answer.ok -and ($calls -join ',') -ceq 'deleteUser,disableLogin' -and $journal.entries[0].fallbackReason -ceq 'loginShared'
)
Reset-Fixture
$script:otherVaultUsers = @((New-FakeUser 56 $LoginName $true))
$journal = New-PersonJournal
$adapter = New-DeleteAdapter
$answer = Invoke-Open { Invoke-ProvisioningDeleteFirstRollbackWithAdapter $journal $adapter }
Assert-Test 'login used by an enabled user elsewhere is kept enabled and reported' (
    -not $answer.ok -and ($calls -join ',') -ceq 'deleteUser' -and
    @($answer.items | Where-Object { $_.kind -ceq 'login' -and $_.status -ceq 'kept' }).Count -eq 1
)

# 6. Ownership and operator protection.
Reset-Fixture
$journal = New-PersonJournal
$journal.entries[1].rollbackOwned = $false
$adapter = New-DeleteAdapter
$answer = Invoke-Open { Invoke-ProvisioningDeleteFirstRollbackWithAdapter $journal $adapter }
Assert-Test 'unowned journal entry is kept and nothing is written' (
    -not $answer.ok -and $calls.Count -eq 0 -and @($answer.errors | Where-Object code -CEQ 'E_NOT_OURS').Count -ge 1
)
Reset-Fixture
$journal = New-PersonJournal
$journal.entries[1].name = 'Dana Smith'
$adapter = New-DeleteAdapter
$answer = Invoke-Open { Invoke-ProvisioningDeleteFirstRollbackWithAdapter $journal $adapter }
Assert-Test 'non-ZZ_SPIKE_ name is never deleted' (-not $answer.ok -and $calls.Count -eq 0)
Reset-Fixture
$users.Add((New-FakeUser 702 'operator'))
$journal = New-PersonJournal
$journal.entries[1].afterState.id = 900
$journal.entries[1].afterState.loginName = 'operator'
$adapter = New-DeleteAdapter
$answer = Invoke-Open { Invoke-ProvisioningDeleteFirstRollbackWithAdapter $journal $adapter }
Assert-Test 'operator account is never deleted or disabled' (-not $answer.ok -and @($calls | Where-Object { $_ -like 'delete*' -or $_ -like 'disable*' }).Count -eq 0)

# 7. D61 residue: an owned account disabled earlier may be deleted.
Reset-Fixture
$users[1].Enabled = $false
$logins[1].Enabled = $false
$journal = New-PersonJournal
$journal.entries[0].rollbackStatus = 'disabled'; $journal.entries[1].rollbackStatus = 'disabled'
$adapter = New-DeleteAdapter
$answer = Invoke-Open { Invoke-ProvisioningDeleteFirstRollbackWithAdapter $journal $adapter }
Assert-Test 'previously disabled owned accounts are deleted under D62' (
    $answer.ok -and ($calls -join ',') -ceq 'deleteUser,deleteLogin' -and $answer.summary.deleted -eq 2
)

# 8. PersonGroup: memberships removed first, group retained, then user and login deleted.
Reset-Fixture
$groups.Add([pscustomobject]@{ ID = 801; Name = 'ZZ_SPIKE_Group'; Members = @(701) })
$journal = New-PersonJournal
$journal.provisioningProfile = 'PersonGroup'
$journal.entries = @(
    $journal.entries[0], $journal.entries[1],
    @{ sequence = 3; kind = 'group'; action = 'create'; name = 'ZZ_SPIKE_Group'
        bridgeCreated = $true; priorAbsence = $true; rollbackOwned = $true
        beforeState = @{ exists = $false }; afterState = @{ id = 801 } },
    @{ sequence = 4; kind = 'membership'; action = 'add'; name = $PersonName
        bridgeCreated = $true; priorAbsence = $true; rollbackOwned = $true
        beforeState = @{ member = $false; group = 'ZZ_SPIKE_Group'; groupId = 801; memberId = 701 }
        afterState = @{ member = $true; group = 'ZZ_SPIKE_Group'; groupId = 801; memberId = 701 } }
)
$adapter = New-DeleteAdapter -PersonGroup
$snapshotAdapter = New-ProvisioningApplyAdapter (New-ProvisioningMFilesAdapter $server $vault) @{} ''
$pgBefore = Get-ProvisioningSnapshot $snapshotAdapter
$answer = Invoke-Open { Invoke-PersonGroupRollbackWithAdapter $journal $adapter }
Assert-Test 'PersonGroup order is membership, vault user, login' (
    $answer.ok -and ($calls -join ',') -ceq 'removeMembership,deleteUser,deleteLogin'
)
Assert-Test 'PersonGroup retains the empty group and checkpoints every step' (
    $groups.Count -eq 1 -and $groups[0].Members.Count -eq 0 -and
    ($completions -join ',') -ceq 'membership:removed,group:retained,vaultUser:deleted,login:deleted'
)
$recovery = New-ProvisioningRecoveryAdapter (New-ProvisioningMFilesAdapter $server $vault -ProvisioningProfile PersonGroup)
Assert-Test 'PersonGroup readback verifies deleted accounts and the retained empty group' (
    (Invoke-PersonGroupDisabledReadback $journal $recovery).ok
)
$pgAfter = Get-ProvisioningSnapshot $snapshotAdapter
$facts = @(Get-PersonGroupRollbackFacts (New-ProvisioningEvidence $pgAfter) $journal)
Assert-Test 'PersonGroup facts report the deleted accounts as absent' (
    @($facts | Where-Object { $_.kind -in @('vaultUser', 'login') -and $_.outcome -ceq 'deleted' -and $_.observed -ceq 'absent' }).Count -eq 2
)
Reset-Fixture
$groups.Add([pscustomobject]@{ ID = 801; Name = 'ZZ_SPIKE_Group'; Members = @(701) })
$groups.Add([pscustomobject]@{ ID = 6; Name = 'Other Group'; Members = @(701) })
foreach ($entry in $journal.entries) { $entry.Remove('rollbackStatus'); $entry.Remove('fallbackStep'); $entry.Remove('fallbackReason') }
$adapter = New-DeleteAdapter -PersonGroup
$answer = Invoke-Open { Invoke-PersonGroupRollbackWithAdapter $journal $adapter }
Assert-Test 'PersonGroup with an unowned membership elsewhere disables instead of deleting' (
    $answer.ok -and ($calls -join ',') -ceq 'removeMembership,disableUser,disableLogin' -and
    $journal.entries[1].fallbackStep -ceq 'memberships' -and $journal.entries[1].fallbackReason -ceq 'membershipRemains'
)

# 9. Approval binding in bridge-apply.ps1 (real function, temporary files outside the repository).
$tokens = $null; $parseErrors = $null
$bridge = [Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'scripts\bridge-apply.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw 'bridge-apply.ps1 has syntax errors.' }
foreach ($name in @('Use-ApprovalFile', 'Get-CurrentUserName', 'Get-ApprovalTime', 'Test-ApprovalFileLink', 'ConvertTo-PlanGuid', 'Add-Error', 'Write-JsonAtomic')) {
    $node = @($bridge.EndBlock.Statements | Where-Object {
        $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name
    })
    if ($node.Count -ne 1) { throw "Expected one $name." }
    . ([scriptblock]::Create($node[0].Extent.Text))
}
$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]$TargetGuid
$ApprovalMinutes = 15
$ProvisioningProfile = 'FirstPass'
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('bridge-d62-approval-' + [guid]::NewGuid().ToString('N'))
if ($tempRoot.StartsWith($repoRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'Temporary folder must be outside the repository.' }
[void](New-Item -ItemType Directory -Path $tempRoot)
try {
    $ApprovalDirectory = $tempRoot
    $planId = '00000000-0000-0000-0000-000000000016'
    function Write-TestApproval([string]$Operation) {
        $now = [DateTime]::UtcNow
        $value = [ordered]@{
            approvalId = [guid]::NewGuid().ToString(); planId = $planId; action = 'rollback'
            vaultName = 'testVault'; vaultGuid = $TargetGuid; journalId = $planId; journalSha256 = 'abc'
            approvedBy = (Get-CurrentUserName); approvedAt = $now.ToString('o'); expiresAt = $now.AddMinutes(10).ToString('o'); used = $false
        }
        if ($Operation) { $value.rollbackOperation = $Operation }
        $path = Join-Path $tempRoot "$planId.rollback.json"
        [IO.File]::WriteAllText($path, ($value | ConvertTo-Json))
        return $path
    }
    foreach ($case in @(
        @{ label = 'disable approval cannot authorize a delete-first rollback'; operation = ''; delete = $true; ok = $false },
        @{ label = 'delete-first approval cannot run as a disable rollback'; operation = 'deleteFirst'; delete = $false; ok = $false },
        @{ label = 'delete-first approval authorizes a delete-first rollback'; operation = 'deleteFirst'; delete = $true; ok = $true },
        @{ label = 'disable approval still authorizes a disable rollback'; operation = ''; delete = $false; ok = $true }
    )) {
        $result = @{ errors = [Collections.Generic.List[object]]::new() }
        $ApprovalFile = Write-TestApproval $case.operation
        $DeleteOwnedAccounts = $case.delete
        $approval = Use-ApprovalFile 'rollback' $planId 'abc'
        $refused = $null -eq $approval -and @($result.errors | Where-Object { $_.code -ceq 'E_NOT_APPROVED' -and $_.message -like '*operation*' }).Count -eq 1
        Assert-Test $case.label $(if ($case.ok) { $null -ne $approval -and $result.errors.Count -eq 0 } else { $refused })
    }
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}

# 10. Command-line rules: the switch needs -Rollback and the provisioning guard (no vault connection).
$applyScript = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
foreach ($arguments in @(@('-PlanId', '00000000-0000-0000-0000-000000000016'), @('-Rollback', '00000000-0000-0000-0000-000000000016'))) {
    $output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -File $applyScript @arguments -DeleteOwnedAccounts -Json
    $value = ($output -join "`n") | ConvertFrom-Json -AsHashtable
    Assert-Test "bridge-apply refuses -DeleteOwnedAccounts with $($arguments[0]) and no guard" (
        -not $value.ok -and @($value.errors | Where-Object code -CEQ 'E_SCHEMA').Count -eq 1
    )
}
$approveScript = Get-Content -LiteralPath (Join-Path $repoRoot 'scripts\bridge-approve.ps1') -Raw
Assert-Test 'bridge-approve records the delete-first operation in the approval' (
    $approveScript.Contains("`$approval.rollbackOperation = 'deleteFirst'") -and $approveScript.Contains("`$dryArguments += '-DeleteOwnedAccounts'")
)

Write-Output "D58 step 16a: $checks checks passed. Offline only; fake M-Files objects; temporary approval files outside the repository."
