$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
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
function Copy-Value($Value) {
    return ,(ConvertTo-Json -InputObject $Value -Depth 30 | ConvertFrom-Json -AsHashtable -NoEnumerate)
}
$blueprint = Get-Content -LiteralPath (Join-Path $repoRoot 'blueprints\spikes\provision-person-group.json') -Raw |
    ConvertFrom-Json -AsHashtable
$script:person = [string]$blueprint.peopleToProvision[0].name
$script:groupName = [string]$blueprint.usersAndGroups[0].group
$parts = ($person -creplace '^ZZ_SPIKE_', '') -split '\s+'
$script:privateName = ($parts[0].Substring(0, 1) + $parts[-1].Substring(0, 1)).ToLowerInvariant()
$script:opaqueName = [guid]::NewGuid().ToString('N')
$tokens = $null; $parseErrors = $null
$bridge = [Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $repoRoot 'scripts\bridge-apply.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw 'Bridge source has parser errors.' }
$liveRollback = @($bridge.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Invoke-ProvisioningLiveRollback'
})[0]
$script:checkpointBlock = @($liveRollback.Body.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.IfStatementAst] -and $_.Extent.Text.Contains('$journalToCheckpoint = $Journal')
})[0].Extent.Text

function New-TestJournal([switch]$Loaded) {
    $journal = @{
        planId = 'cce0d4c8-6782-4ac4-8021-b944b665ae42'
        provisioningProfile = 'PersonGroup'; entries = [Collections.Generic.List[object]]::new()
    }
    $afterStates = @(
        @{ exists = $true; fullName = $person; identifier = $privateName },
        @{ exists = $true; id = 701; loginName = $privateName },
        @{ exists = $true; id = 801; name = $groupName; memberIds = @() },
        @{ member = $true; group = $groupName; groupId = 801; memberId = 701 }
    )
    $kinds = @('login', 'vaultUser', 'group', 'membership')
    for ($i = 0; $i -lt 4; $i++) {
        $name = if ($i -eq 0) { $privateName } elseif ($i -eq 2) { $groupName } else { $person }
        $before = if ($i -eq 3) { @{ member = $false; group = $groupName; groupId = 801; memberId = 701 } } else { @{ exists = $false } }
        $entry = Add-ProvisioningJournalEntry $journal $kinds[$i] $name $name `
            $(if ($i -eq 3) { 'add' } else { 'create' }) $true $before $afterStates[$i] $true
        $entry.bridgeCreated = $true
        $entry.status = 'complete'
    }
    if ($Loaded) {
        $journal = Copy-Value $journal
        $journal.entries = [Collections.Generic.List[object]]@($journal.entries)
    }
    return $journal
}
function New-TestFault {
    return [Runtime.InteropServices.COMException]::new(
        "Not found (0x80040001) $privateName $opaqueName <bin>ZZ_SPIKE_PAYLOAD</bin>`r`ncheckpoint failed",
        [int]0x80040001)
}
function Save-MemoryJournal($Journal) {
    $kind = $script:checkpointKind
    if (($script:fail -ceq 'checkpointMembership' -and $kind -ceq 'membership') -or
        ($script:fail -ceq 'checkpointGroup' -and $kind -ceq 'group') -or
        ($script:fail -ceq 'accountCheckpoint' -and $kind -ceq 'vaultUser')) { throw (New-TestFault) }
    $script:saved = Copy-Value $Journal
    $script:events.Add("checkpoint:$kind")
    $script:checkpointSizes.Add(@($Journal.entries).Count)
}
function New-TestCompletion($Journal) {
    function Save-Journal($CurrentJournal) { Save-MemoryJournal $CurrentJournal }
    $adapter = @{}
    $ProvisioningProfile = 'PersonGroup'
    . ([scriptblock]::Create($script:checkpointBlock))
    return $adapter.RecordCompletion
}
function Reset-State([bool]$MemberPresent = $false, [switch]$Loaded) {
    $script:members = [Collections.Generic.List[int]]::new()
    if ($MemberPresent) { $script:members.Add(701) }
    $script:userEnabled = $true
    $script:loginEnabled = $true
    $script:groupReads = 0
    $script:fail = ''
    $script:events = [Collections.Generic.List[string]]::new()
    $script:checkpointSizes = [Collections.Generic.List[int]]::new()
    $script:journal = New-TestJournal -Loaded:$Loaded
    $script:saved = Copy-Value $journal
    $script:completion = New-TestCompletion $journal
}
$userOps = [pscustomobject]@{}
$userOps | Add-Member ScriptMethod GetUserAccounts { return [pscustomobject]@{ ID = 701; Enabled = $script:userEnabled } }
$userOps | Add-Member ScriptMethod GetUserList { return @{ Key = 701; Name = $script:person } }
$userOps | Add-Member ScriptMethod GetLoginAccountOfUser {
    param($Id)
    if ($Id -eq 900) {
        return [pscustomobject]@{ AccountName = '{{ZZ_SPIKE_OPERATOR}}'; FullName = 'ZZ_SPIKE_Operator'; Enabled = $true }
    }
    return [pscustomobject]@{ AccountName = $script:privateName; FullName = $script:person; Enabled = $script:loginEnabled }
}
$userOps | Add-Member ScriptMethod ModifyUserAccount {
    param($Account)
    if ($script:fail -ceq 'accounts') { throw (New-TestFault) }
    if ($script:saved.entries[3].rollbackStatus -cnotin @('removed', 'alreadyAbsent') -or
        $script:saved.entries[2].rollbackStatus -cne 'retained') { throw 'Group checkpoints are missing.' }
    $script:events.Add('disableUser')
    $script:userEnabled = $Account.Enabled
}
$loginOps = [pscustomobject]@{}
$loginOps | Add-Member ScriptMethod GetLoginAccounts {
    return [pscustomobject]@{ AccountName = $script:privateName; FullName = $script:person; Enabled = $script:loginEnabled }
}
$loginOps | Add-Member ScriptMethod ModifyLoginAccount {
    param($Account)
    if ($script:saved.entries[1].rollbackStatus -cnotin @('disabled', 'alreadyDisabled')) { throw 'User checkpoint is missing.' }
    $script:events.Add('disableLogin')
    $script:loginEnabled = $Account.Enabled
}
$groupOps = [pscustomobject]@{}
$groupOps | Add-Member ScriptMethod GetUserGroupList {
    if ($script:fail -ceq 'ownership') { throw (New-TestFault) }
    return @{ Key = 801; Name = $script:groupName }
}
$groupOps | Add-Member ScriptMethod GetUserGroupAdmin {
    param($Id)
    $script:groupReads++
    if ($script:fail -ceq 'verifyRemoval' -and $script:groupReads -gt 1) { throw (New-TestFault) }
    $fresh = [Collections.Generic.List[int]]::new()
    foreach ($idValue in $script:members) { $fresh.Add($idValue) }
    if ($script:fail -ceq 'stale' -and $script:groupReads -gt 1) { $fresh.Add(701) }
    if ($script:fail -ceq 'missingMembers') { $fresh = $null }
    return @{ UserGroup = [pscustomobject]@{ ID = $Id; Name = $script:groupName; Members = $fresh } }
}
$extended = [pscustomobject]@{}
$extended | Add-Member ScriptMethod RemoveMemberFromUserGroup {
    param($GroupId, $MemberId)
    if ($script:fail -ceq 'removeMember') { throw (New-TestFault) }
    if ($GroupId -ne 801 -or $MemberId -ne 701 -or -not $script:members.Contains(701)) {
        throw 'Unexpected removal or double removal.'
    }
    $script:events.Add('removeMember')
    [void]$script:members.Remove($MemberId)
}
$vault = [pscustomobject]@{
    CurrentLoggedInUserID = 900; UserOperations = $userOps
    UserGroupOperations = $groupOps; UserOperationsEx = $extended
}
$vault | Add-Member ScriptMethod GetGUID { return 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' }
$server = [pscustomobject]@{ LoginAccountOperations = $loginOps }
$server | Add-Member ScriptMethod GetVaults { return @{ GUID = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' } }
$server | Add-Member ScriptMethod GetOnlineVaults { return @{ GUID = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' } }
function New-TestAdapter {
    $raw = New-ProvisioningMFilesAdapter $server $vault -ProvisioningProfile PersonGroup
    $adapter = New-ProvisioningDisableAdapter $raw -PersonGroup
    $adapter.RecordCompletion = {
        param($Entry, $Status)
        $script:checkpointKind = $Entry.kind
        & $script:completion $Entry $Status
    }
    return $adapter
}
function Invoke-TestRollback($Adapter) {
    return Invoke-ProvisioningGuardScope $true $true 'testVault' {
        Invoke-PersonGroupRollbackWithAdapter $script:journal $Adapter
    }
}
function Assert-PrivateOutput($Value) {
    $json = ConvertTo-Json -InputObject $Value -Depth 30 -Compress
    Assert-Test 'output excludes private values and encoded payload' (
        $json -cnotmatch ('\b' + [regex]::Escape($privateName) + '\b') -and
        -not $json.Contains($opaqueName) -and -not $json.Contains('ZZ_SPIKE_PAYLOAD') -and
        $json -notmatch '<bin'
    )
}

$empty = [Collections.Generic.List[int]]::new()
foreach ($object in @(@{ Members = $empty }, [pscustomobject]@{ Members = $empty })) {
    $value = Get-RecoveryField $object 'Members'
    Assert-Test 'empty non-array collection retains identity and is not null' (
        $null -ne $value -and [object]::ReferenceEquals($empty, $value)
    )
}
foreach ($loaded in @($false, $true)) {
    Reset-State -Loaded:$loaded
    $adapter = New-TestAdapter
    $rolled = Invoke-TestRollback $adapter
    Assert-Test "retry from absent membership succeeds with loaded journal=$loaded" (
        $rolled.ok -and -not $userEnabled -and -not $loginEnabled -and $members.Count -eq 0 -and
        ($events -join ',') -ceq 'checkpoint:membership,checkpoint:group,disableUser,checkpoint:vaultUser,disableLogin,checkpoint:login'
    )
    Assert-Test 'actual completion closure saves the full journal and membership flags' (
        $saved.entries.Count -eq 4 -and @($checkpointSizes | Where-Object { $_ -ne 4 }).Count -eq 0 -and
        $saved.entries[3].bridgeCreated -and $saved.entries[3].rollbackStatus -ceq 'removed' -and
        $saved.entries[3].removedAt -and $saved.entries[2].rollbackStatus -ceq 'retained'
    )
    Assert-Test 'disabled readback accepts native-like empty member collection' (
        (Invoke-PersonGroupDisabledReadback $journal $adapter).ok
    )
    $again = Invoke-TestRollback $adapter
    Assert-Test 'repeat recovery does not repeat removal or disable writes' (
        $again.ok -and @($events | Where-Object { $_ -in @('removeMember', 'disableUser', 'disableLogin') }).Count -eq 2
    )
    Assert-PrivateOutput $rolled
}
Reset-State $true
$rolled = Invoke-TestRollback (New-TestAdapter)
Assert-Test 'fresh post-removal read accepts an empty enumerable and completes' (
    $rolled.ok -and $groupReads -eq 2 -and $events[0] -ceq 'removeMember'
)
Assert-PrivateOutput $rolled

$cases = @(
    @{ failure = 'ownership'; stage = 'ownership'; code = 'E_ROLLBACK_STAGE'; events = '' },
    @{ failure = 'operator'; stage = 'operator'; code = 'E_ROLLBACK_STAGE'; events = '' },
    @{ failure = 'removeMember'; stage = 'removeMember'; code = 'E_ROLLBACK_STAGE'; events = '' },
    @{ failure = 'verifyRemoval'; stage = 'verifyRemoval'; code = 'E_ROLLBACK_STAGE'; events = 'removeMember' },
    @{ failure = 'stale'; stage = 'verifyRemoval'; code = 'E_ROLLBACK_STAGE'; events = 'removeMember' },
    @{ failure = 'checkpointMembership'; stage = 'checkpointMembership'; code = 'E_CHECKPOINT'; events = 'removeMember' },
    @{ failure = 'retainGroup'; stage = 'retainGroup'; code = 'E_IN_USE'; events = 'removeMember,checkpoint:membership' },
    @{ failure = 'checkpointGroup'; stage = 'checkpointGroup'; code = 'E_CHECKPOINT'; events = 'removeMember,checkpoint:membership' },
    @{ failure = 'accounts'; stage = 'accounts'; code = 'E_ROLLBACK_STAGE'; events = 'removeMember,checkpoint:membership,checkpoint:group' },
    @{ failure = 'accountCheckpoint'; stage = 'accounts'; code = 'E_CHECKPOINT'; events = 'removeMember,checkpoint:membership,checkpoint:group,disableUser' },
    @{ failure = 'missingMembers'; stage = 'ownership'; code = 'E_ROLLBACK_STAGE'; events = '' }
)
foreach ($case in $cases) {
    Reset-State $true
    $script:fail = $case.failure
    if ($fail -ceq 'retainGroup') { $members.Add(702) }
    $adapter = New-TestAdapter
    if ($fail -ceq 'operator') { $adapter.GetOperator = { throw (New-TestFault) } }
    $rolled = Invoke-TestRollback $adapter
    Assert-Test "stage $($case.failure) reports its code and stops later writes" (
        -not $rolled.ok -and $rolled.errors.Count -eq 1 -and $rolled.errors[0].stage -ceq $case.stage -and
        $rolled.errors[0].code -ceq $case.code -and ($events -join ',') -ceq $case.events -and $loginEnabled
    )
    Assert-Test 'failure detail has stage, exception type, hex HRESULT and bounded one-line preview' (
        $rolled.errors[0].message -match ('^Stage ' + $case.stage + ' failed; exception=[\w.]+; HRESULT=0x[0-9A-F]{8}; detail=[^\r\n]{0,120}$')
    )
    Assert-PrivateOutput $rolled
    if ($case.failure -in @('verifyRemoval', 'checkpointMembership', 'checkpointGroup', 'accountCheckpoint')) {
        $script:journal = Copy-Value $saved
        $script:completion = New-TestCompletion $journal
        $script:fail = ''
        $retry = Invoke-TestRollback (New-TestAdapter)
        Assert-Test 'retry uses the durable checkpoint without double removal and finishes accounts' (
            $retry.ok -and -not $userEnabled -and -not $loginEnabled -and
            @($events | Where-Object { $_ -ceq 'removeMember' }).Count -eq 1
        )
    }
}
Reset-State
$journal.entries[3].bridgeCreated = $false
$rolled = Invoke-TestRollback (New-TestAdapter)
Assert-Test 'absent uncreated intent records alreadyAbsent without ownership adoption' (
    $rolled.ok -and -not $saved.entries[3].bridgeCreated -and $saved.entries[3].rollbackStatus -ceq 'alreadyAbsent' -and
    @($events | Where-Object { $_ -ceq 'removeMember' }).Count -eq 0
)
Reset-State $true
$journal.entries[3].rollbackOwned = $false
$rolled = Invoke-TestRollback (New-TestAdapter)
Assert-Test 'ownership failure alone retains E_IN_USE and permits no writes' (
    -not $rolled.ok -and $rolled.errors[0].code -ceq 'E_IN_USE' -and $rolled.errors[0].stage -ceq 'ownership' -and $events.Count -eq 0
)
foreach ($known in @($true, $false)) {
    Reset-State
    $adapter = New-TestAdapter
    $adapter.GetLoginUse = { return @{ known = $known; otherEnabledUsers = @($true) } }.GetNewClosure()
    $rolled = Invoke-TestRollback $adapter
    Assert-Test "account dependency with known=$known has the correct stage code" (
        -not $rolled.ok -and -not $userEnabled -and $loginEnabled -and $rolled.errors[0].stage -ceq 'accounts' -and
        $rolled.errors[0].code -ceq $(if ($known) { 'E_IN_USE' } else { 'E_ROLLBACK_STAGE' })
    )
    Assert-PrivateOutput $rolled
}
Reset-State $true
$adapter = New-TestAdapter
$protectedLogin = $privateName
$adapter.GetOperator = { return @{ known = $true; id = 900; loginName = $protectedLogin } }.GetNewClosure()
$rolled = Invoke-TestRollback $adapter
Assert-Test 'operator login ownership is protected before any membership write' (
    -not $rolled.ok -and $rolled.errors[0].code -ceq 'E_IN_USE' -and
    $rolled.errors[0].stage -ceq 'operator' -and $events.Count -eq 0
)
Reset-State $true
$adapter = New-TestAdapter
$adapter.Remove('RecordCompletion')
$rolled = Invoke-TestRollback $adapter
Assert-Test 'missing checkpoint fails before membership removal' (
    -not $rolled.ok -and $rolled.errors[0].code -ceq 'E_CHECKPOINT' -and $events.Count -eq 0
)
$detail = Get-PersonGroupRollbackDetail ([Exception]::new(
    "Not found (0x8004000B) $privateName $opaqueName <bin>ZZ_SPIKE_PAYLOAD")) $journal
Assert-Test 'unclosed encoded block is removed and HRESULT token remains' (
    $detail.Contains('(0x8004000B)') -and -not $detail.Contains('ZZ_SPIKE_PAYLOAD') -and
    -not $detail.Contains($opaqueName)
)
$detail = Get-PersonGroupRollbackDetail ([Exception]::new(('checkpoint ' * 14) + 'membership')) $journal
Assert-Test 'preview excludes text beyond the first 120 message characters' (
    $detail -match '; detail=([^\r\n]{0,120})$' -and -not $detail.Contains('membership')
)
$detail = Get-PersonGroupRollbackDetail ([Exception]::new(('ZZQ ' * 12) + '(0x8004000B)')) $journal
Assert-Test 'masking does not push an in-range HRESULT token beyond the preview limit' (
    $detail.Contains('(0x8004000B)') -and -not $detail.Contains('ZZQ')
)
Assert-Test 'production guard is closed after all in-memory tests' (-not (Test-ProvisioningGuardOpen))
$named = New-ProvisioningEvidence @{ userGroups = @(@{ name = $groupName; memberNames = @($person) }) }
$normalized = New-ProvisioningEvidence $named
Assert-Test 'repeated evidence normalization preserves a known member' (
    $normalized.userGroups[0].members.Count -eq 1 -and $normalized.userGroups[0].members[0] -ceq $person
)
$unknown = New-ProvisioningEvidence @{ userGroups = @(@{ name = $groupName }) }
$facts = @(Get-PersonGroupRollbackFacts $unknown $journal)
Assert-Test 'missing member evidence never becomes proof of membership removal' (
    $unknown.userGroups[0].membersKnown -ceq $false -and
    @($facts | Where-Object { $_.kind -ceq 'membership' -and $_.outcome -ceq 'unknown' }).Count -eq 1
)
$emptyIds = New-ProvisioningEvidence @{ userGroups = @(@{ name = $groupName; memberIds = @() }) }
Assert-Test 'raw snapshot with a known empty ID list remains known empty evidence' (
    $emptyIds.userGroups[0].members.Count -eq 0 -and
    (Get-RecoveryField $emptyIds.userGroups[0] 'membersKnown' $true) -ceq $true
)
Assert-Test 'matching unknown member lists cannot prove unchanged pre-existing groups' (
    (Compare-ProvisioningEvidence $unknown $unknown).different -gt 0
)

& {
    . (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
    $script:fixtureRoot = $PSScriptRoot
    $fixture = [Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $PSScriptRoot 'test-d58-step9b.ps1'), [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count) { throw 'Approval fixture has parser errors.' }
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
    $personBuilder = @($helpers.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'New-RealPlannerPlan'
    }, $true))[0].Extent.Text
    $profileFixture = Read-TestAst (Join-Path $PSScriptRoot 'test-d58-step9h.ps1')
    foreach ($name in @('Invoke-TestApplyCommand', 'New-ProvisioningApplyAdapter', 'New-ProvisioningRecoveryAdapter')) {
        $definitions = @($profileFixture.FindAll({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($definitions.Count -ne 1) { throw 'Expected one profile fixture helper.' }
        . ([scriptblock]::Create($definitions[0].Extent.Text))
    }
    $definition = @($bridgeAst.EndBlock.Statements | Where-Object {
        $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Invoke-ProvisioningLiveRollback'
    })[0]
    . ([scriptblock]::Create($definition.Extent.Text.Replace('$PSScriptRoot', '$script:commandRoot')))
    $approvalRunner = ${function:Invoke-TestApproval}.ToString().Replace(
        "default { throw 'ZZ_SPIKE unexpected command argument' }",
        "'-ProvisioningProfile' { `$parameters.ProvisioningProfile = `$Arguments[++`$i] }`n" +
        "default { throw 'ZZ_SPIKE unexpected command argument' }")
    ${function:Invoke-TestApproval} = [scriptblock]::Create($approvalRunner)
    function Save-Journal($Journal) {
        $checkpointKind = if ($script:stageFault -ceq 'checkpointMembership') { 'membership' } else { 'group' }
        $checkpointStatus = if ($checkpointKind -ceq 'membership') { 'removed' } else { 'retained' }
        if ($script:stageFault -in @('checkpointMembership', 'checkpointGroup') -and -not $script:saveFaultThrown -and
            @($Journal.entries | Where-Object { $_.kind -ceq $checkpointKind -and $_.rollbackStatus -ceq $checkpointStatus }).Count) {
            $script:saveFaultThrown = $true
            throw (New-TestFault)
        }
        $script:memoryJournal = $Journal
        Write-SafeFixture $script:journalFile $Journal
        return $script:journalFile
    }
    function New-ProvisioningDisableAdapter($RealAdapter, [switch]$PersonGroup) {
        $adapter = New-ProvisioningRecoveryAdapter $RealAdapter
        $adapter.GetUserGroupList = {
            if ($script:stageFault -ceq 'ownership') { throw (New-TestFault) }
            $script:state.userGroups | ForEach-Object { @{ Key = $_.id; Name = $_.name } }
        }
        $adapter.GetOperator = {
            if ($script:stageFault -ceq 'operator') { throw (New-TestFault) }
            return @{ known = $true; id = 900; loginName = '{{ZZ_SPIKE_OPERATOR}}' }
        }
        $adapter.GetUserGroupAdmin = {
            param($Id)
            $script:rollbackGroupReads++
            if ($script:stageFault -ceq 'verifyRemoval' -and $script:rollbackGroupReads -gt 1) { throw (New-TestFault) }
            $g = $script:state.userGroups[0]
            $list = [Collections.Generic.List[int]]::new()
            foreach ($memberId in $g.memberIds) { $list.Add($memberId) }
            return @{ UserGroup = [pscustomobject]@{ ID = $g.id; Name = $g.name; Members = $list } }
        }
        $adapter.RemoveMemberFromUserGroup = {
            param($GroupId, $MemberId)
            if ($script:stageFault -ceq 'removeMember') { throw (New-TestFault) }
            if ($MemberId -notin $script:state.userGroups[0].memberIds) { throw 'Double removal is forbidden.' }
            $script:flowWrites.Add('removeMembership')
            $script:state.userGroups[0].memberIds = @($script:state.userGroups[0].memberIds | Where-Object { $_ -ne $MemberId })
        }
        $adapter.DisableUser = {
            param($Account)
            if ($script:stageFault -ceq 'accounts') { throw (New-TestFault) }
            $script:flowWrites.Add('disableUser')
            $script:state.users[0].disabled = $true
        }
        return $adapter
    }
    foreach ($scenario in @('complete', 'ownership', 'operator', 'removeMember', 'verifyRemoval',
        'checkpointMembership', 'retainGroup', 'checkpointGroup', 'accounts', 'retry', 'partialApply', 'default')) {
        $tempRoot = Join-Path ([IO.Path]::GetTempPath()) "ZZ_SPIKE_D58_STEP9I_$([guid]::NewGuid().ToString('N'))"
        $script:commandRoot = Join-Path $tempRoot 'scripts'
        $PlanDirectory = Join-Path $tempRoot 'local\plans'
        $JournalDirectory = Join-Path $tempRoot 'local\applied'
        $ApprovalDirectory = Join-Path $tempRoot 'local\approvals'
        foreach ($directory in @($commandRoot, $PlanDirectory, $JournalDirectory, $ApprovalDirectory, (Join-Path $tempRoot 'docs'))) {
            [void][IO.Directory]::CreateDirectory($directory)
        }
        try {
            $ProvisioningProfile = if ($scenario -ceq 'default') { 'FirstPass' } else { 'PersonGroup' }
            $builder = if ($scenario -ceq 'default') { $personBuilder } else {
                $personBuilder.Replace('provision-one-person.json', 'provision-person-group.json')
            }
            . ([scriptblock]::Create($builder))
            $script:interactive = $true
            $script:approvalText = 'testVault'; $script:guardText = 'testVault'
            $script:transport = [Collections.Generic.List[string]]::new()
            $script:prompts = [Collections.Generic.List[string]]::new()
            $script:flowWrites = [Collections.Generic.List[string]]::new()
            $script:connections = 0
            $script:state = @{ loginAccounts = @(); users = @(); userGroups = @() }
            $script:stageFault = ''; $script:saveFaultThrown = $false; $script:rollbackGroupReads = 0
            $script:memoryPlan = New-RealPlannerPlan
            $script:id = [string]$memoryPlan.planId
            $script:identifier = [string]$memoryPlan.securityChanges.items[0].loginName
            $script:personName = [string]$memoryPlan.securityChanges.items[0].name
            $script:planFile = Join-Path $PlanDirectory "$id.json"
            $script:journalFile = Join-Path $JournalDirectory "$id.json"
            $script:memoryJournal = $null
            $applyApproval = Join-Path $ApprovalDirectory "$id.apply.json"
            $rollbackApproval = Join-Path $ApprovalDirectory "$id.rollback.json"
            Write-SafeFixture $planFile $memoryPlan
            $output = @(Invoke-TestApproval -Open) -join "`n"
            Assert-Test "$scenario real apply approval succeeds" ($script:approvalExit -eq 0)
            Assert-Safe "$scenario approval output is private" $output
            if ($scenario -ceq 'partialApply') {
                $factory = ${function:New-ProvisioningApplyAdapter}
                function New-ProvisioningApplyAdapter($RealAdapter, $Fields, [string]$AssemblyPath, [switch]$PersonGroup) {
                    $value = & $factory $RealAdapter $Fields $AssemblyPath -PersonGroup:$PersonGroup
                    $value.AddMemberToUserGroup = { throw (New-TestFault) }
                    return $value
                }
            }
            $json = Invoke-TestApplyCommand -PlanId $id -Apply -ApprovalFile $applyApproval `
                -OpenProvisioningGuard -ProvisioningProfile $ProvisioningProfile
            $answer = $json | ConvertFrom-Json -AsHashtable
            Assert-Safe "$scenario apply JSON is private" $json
            if ($scenario -ceq 'partialApply') {
                ${function:New-ProvisioningApplyAdapter} = $factory
                Assert-Test 'partial apply counts the created group but not the failed membership' (
                    -not $answer.ok -and $answer.summary.groupCreatedCount -eq 1 -and $answer.summary.membershipAddedCount -eq 0 -and
                    $answer.summary.loginCreatedCount -eq 1 -and $answer.summary.vaultUserCreatedCount -eq 1
                )
                continue
            }
            Assert-Test "$scenario real apply engine reports all applicable counts" (
                $answer.ok -and $answer.summary.loginCreatedCount -eq 1 -and $answer.summary.vaultUserCreatedCount -eq 1 -and
                $(if ($scenario -ceq 'default') {
                    -not $answer.summary.Contains('groupCreatedCount') -and -not $answer.summary.Contains('membershipAddedCount')
                } else { $answer.summary.groupCreatedCount -eq 1 -and $answer.summary.membershipAddedCount -eq 1 })
            )
            $read = Invoke-TestApplyCommand -Readback $id -OpenProvisioningGuard -ProvisioningProfile $ProvisioningProfile
            Assert-Test "$scenario apply readback matches" (($read | ConvertFrom-Json).ok)
            if ($scenario -ceq 'retry') {
                $script:state.userGroups[0].memberIds = @()
                Assert-Test 'retry journal has no membership rollback marker and accounts are enabled' (
                    -not $memoryJournal.entries[3].rollbackStatus -and
                    -not $state.users[0].disabled -and -not $state.loginAccounts[0].disabled
                )
            } elseif ($scenario -ceq 'retainGroup') { $script:state.userGroups[0].memberIds += 900 }
            $output = @(Invoke-TestApproval -ForRollback -Open) -join "`n"
            Assert-Test "$scenario real rollback approval succeeds" ($script:approvalExit -eq 0)
            Assert-Safe "$scenario rollback approval output is private" $output
            $script:stageFault = if ($scenario -in @('complete', 'retry', 'default')) { '' } else { $scenario }
            $json = Invoke-TestApplyCommand -Rollback $id -Apply -ApprovalFile $rollbackApproval `
                -OpenProvisioningGuard -ProvisioningProfile $ProvisioningProfile
            $answer = $json | ConvertFrom-Json -AsHashtable
            Assert-Safe "$scenario rollback JSON is private" $json
            if ($scenario -in @('complete', 'retry', 'default')) {
                Assert-Test "$scenario real approval and rollback finish and preserve the group" (
                    $answer.ok -and $answer.provisioning.evidenceComparison.different -eq 0 -and
                    $state.users[0].disabled -and $state.loginAccounts[0].disabled -and
                    $(if ($scenario -ceq 'default') { $state.userGroups.Count -eq 0 } else {
                        $state.userGroups.Count -eq 1 -and $state.userGroups[0].memberIds.Count -eq 0
                    })
                )
                Assert-Test "$scenario disables the vault user before the login" (
                    ($flowWrites | Select-Object -Last 2) -join ',' -ceq 'disableUser,disableLogin'
                )
                if ($scenario -cne 'default') {
                    Assert-Test "$scenario successful comparison retains all observed facts" (
                        $answer.provisioning.evidenceComparison.facts.Count -eq 4 -and
                        @($answer.provisioning.evidenceComparison.facts | Where-Object outcome -CEQ 'unknown').Count -eq 0
                    )
                }
                if ($scenario -ceq 'retry') {
                    Assert-Test 'real approved retry does not remove an already absent membership' (
                        -not ($flowWrites -contains 'removeMembership') -and $memoryJournal.entries[3].rollbackStatus -ceq 'removed'
                    )
                }
                $read = Invoke-TestApplyCommand -Readback $id -OpenProvisioningGuard -ProvisioningProfile $ProvisioningProfile
                Assert-Test "$scenario rollback readback matches" (($read | ConvertFrom-Json).ok)
            } else {
                $removed = $scenario -notin @('ownership', 'operator', 'removeMember')
                $expected = 'login,vaultUser,group,membership' + $(if ($removed) { ',removeMembership' } else { '' })
                Assert-Test "$scenario stage is visible and no later account change occurs" (
                    -not $answer.ok -and @($answer.errors | Where-Object message -Like "Stage $scenario failed;*").Count -eq 1 -and
                    ($flowWrites -join ',') -ceq $expected -and -not $state.users[0].disabled -and -not $state.loginAccounts[0].disabled
                )
                $comparison = $answer.provisioning.evidenceComparison
                Assert-Test "$scenario keeps E_EVIDENCE_DIFFERENT and readable account outcomes" (
                    @($answer.errors | Where-Object code -CEQ 'E_EVIDENCE_DIFFERENT').Count -eq 1 -and $comparison.different -gt 0 -and
                    @($comparison.facts | Where-Object { $_.kind -in @('vaultUser', 'login') -and $_.outcome -ceq 'unchanged' -and $_.observed -ceq 'enabled' }).Count -eq 2 -and
                    @($comparison.items | Where-Object { [string]::IsNullOrWhiteSpace($_.outcome) }).Count -eq 0
                )
                Assert-Test "$scenario evidence states the observed membership and retained group" (
                    @($comparison.facts | Where-Object { $_.kind -ceq 'membership' -and $_.outcome -ceq $(if ($scenario -ceq 'retainGroup') {
                        'unknown'
                    } elseif ($removed) { 'removed' } else { 'unchanged' }) }).Count -eq 1 -and
                    @($comparison.facts | Where-Object { $_.kind -ceq 'group' -and $_.outcome -ceq 'retained' }).Count -eq 1
                )
                if ($scenario -ceq 'retainGroup') {
                    Assert-Test 'unmapped remaining member is not reported as an empty retained group' (
                        @($comparison.facts | Where-Object { $_.kind -ceq 'group' -and $_.observed -ceq 'membersUnknown' }).Count -eq 1
                    )
                }
            }
            foreach ($file in Get-ChildItem -LiteralPath $tempRoot -File -Recurse) {
                if ([IO.File]::ReadAllText($file.FullName) -match ('(?<![A-Za-z0-9])' + [regex]::Escape($identifier) + '(?![A-Za-z0-9])')) {
                    throw 'A temporary fixture contains a private value.'
                }
            }
            Assert-Test "$scenario temporary files contain no private identifier or D60 value" $true
        } finally {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force
        }
    }
}
Assert-Test 'production guard closes after the real approval integration tests' (-not (Test-ProvisioningGuardOpen))
Write-Output "D58 step 9i: $script:checks checks passed. Offline only; isolated redacted mock approvals."
