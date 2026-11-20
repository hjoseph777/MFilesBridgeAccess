function Test-PersonGroupPlanShape($Plan) {
    $items = @(Get-ProvisioningPlanItems $Plan)
    $people = @($items | Where-Object kind -CEQ 'personProvisioning')
    $groups = @($items | Where-Object kind -CEQ 'userGroup')
    $members = @($items | Where-Object kind -CEQ 'userGroupMember')
    $valid = $items.Count -eq 3 -and $people.Count -eq 1 -and $groups.Count -eq 1 -and $members.Count -eq 1
    if ($valid) {
        $p = $people[0]; $g = $groups[0]; $m = $members[0]
        $valid = $p.name -clike 'ZZ_SPIKE_*' -and $p.vaultUserName -ceq $p.name -and
            $g.name -clike 'ZZ_SPIKE_*' -and $p.loginAction -ceq 'create' -and
            $p.vaultUserAction -ceq 'create' -and $g.action -ceq 'create' -and $m.action -ceq 'add' -and
            $m.name -ceq $p.name -and $m.memberPersonName -ceq $p.name -and $m.group -ceq $g.name -and
            $m.before -is [bool] -and -not $m.before -and $m.after -is [bool] -and $m.after -and
            -not $m.Contains('memberVaultId') -and -not $g.Contains('vaultId')
        $top = @(Get-ProvisioningField $Plan 'items' @())
        if ($top.Count -gt 0) {
            $valid = $valid -and $top.Count -eq $items.Count
            foreach ($item in $top) {
                $match = @($items | Where-Object { $_.kind -ceq $item.kind -and $_.key -ceq $item.key })
                if ($match.Count -ne 1 -or
                    (ConvertTo-Json -InputObject $item -Depth 30 -Compress) -cne
                    (ConvertTo-Json -InputObject $match[0] -Depth 30 -Compress)) { $valid = $false }
            }
        }
    }
    if (-not $valid) {
        return @{ code = 'E_PROVISIONING_PERSON_GROUP_SCOPE'; message = 'PersonGroup requires one new spike person, one new spike group and its one new membership.' }
    }
    return $null
}

function Test-PersonGroupBlueprint($Blueprint, $Plan) {
    $people = @(Get-ProvisioningField $Blueprint 'peopleToProvision' @())
    $groups = @(Get-ProvisioningField $Blueprint 'usersAndGroups' @())
    if ($people.Count -ne 1 -or $groups.Count -ne 1) { return $false }
    $members = @(Get-ProvisioningField $groups[0] 'members' @())
    $complete = Get-ProvisioningField $groups[0] 'membersComplete'
    $items = @(Get-ProvisioningPlanItems $Plan)
    return $complete -is [bool] -and $complete -and $members.Count -eq 1 -and
        $people[0].name -ceq $members[0] -and
        @($items | Where-Object { $_.kind -ceq 'personProvisioning' -and $_.name -ceq $people[0].name }).Count -eq 1 -and
        @($items | Where-Object { $_.kind -ceq 'userGroup' -and $_.name -ceq $groups[0].group }).Count -eq 1
}

function Get-PersonGroupApiFields {
    $fields = Get-ProvisioningFirstPassApiFields
    $fields.UserGroupAdmin = @{ RequiredFields = 'Name and empty Members' }
    return $fields
}

function Test-PersonGroupApiFields($Fields, $Items) {
    $person = @($Items | Where-Object kind -CEQ 'personProvisioning')
    $copy = @{ LoginAccount = $Fields.LoginAccount; UserAccount = $Fields.UserAccount; UserGroupAdmin = 'not applicable' }
    return (Test-ProvisioningFirstPassApiFields $copy $person) -and
        $Fields.UserGroupAdmin -is [Collections.IDictionary] -and $Fields.UserGroupAdmin.Count -eq 1 -and
        $Fields.UserGroupAdmin.RequiredFields -ceq 'Name and empty Members'
}

function Test-PersonGroupJournal($Journal) {
    $entries = @(Get-RecoveryJournalEntries $Journal)
    if ((Get-ProvisioningField $Journal 'provisioningProfile') -cne 'PersonGroup' -or
        $entries.Count -lt 1 -or $entries.Count -gt 4 -or $entries.Count -ne @($Journal.entries).Count) { return $false }
    $kinds = @('login', 'vaultUser', 'group', 'membership')
    for ($i = 0; $i -lt $entries.Count; $i++) {
        if ($entries[$i].kind -cne $kinds[$i] -or $entries[$i].sequence -ne ($i + 1) -or
            $entries[$i].action -cne $(if ($i -eq 3) { 'add' } else { 'create' })) { return $false }
    }
    return $true
}

function Invoke-PersonGroupApplyWithAdapter($Plan, $Adapter, $Fields) {
    $result = @{
        ok = $false; errors = [Collections.Generic.List[object]]::new(); written = @()
        journal = @{
            planId = [string]$Plan.planId; provisioningProfile = 'PersonGroup'; status = 'running'
            entries = [Collections.Generic.List[object]]::new()
        }
    }
    try {
        $scope = Test-PersonGroupPlanShape $Plan
        if ($null -ne $scope -or -not (Test-PersonGroupApiFields $Fields (Get-ProvisioningPlanItems $Plan))) {
            throw 'PersonGroup plan or API fields are outside scope.'
        }
        if (-not (Test-ProvisioningAdapterMethods (Get-ProvisioningPlanItems $Plan) $Adapter) -or
            -not $Adapter.Contains('RecordCheckpoint')) { throw 'PersonGroup adapter or checkpoint is missing.' }
        $snapshot = Get-ProvisioningSnapshot $Adapter
        if ($null -eq $snapshot -or $null -ne (Get-ProvisioningPreflightError (Get-ProvisioningPlanItems $Plan) $snapshot)) {
            throw 'PersonGroup before-state is missing or stale.'
        }
        $items = @(Get-ProvisioningPlanItems $Plan)
        $person = @($items | Where-Object kind -CEQ 'personProvisioning')[0]
        $group = @($items | Where-Object kind -CEQ 'userGroup')[0]
        $userId = $null; $groupId = $null
        foreach ($kind in @('login', 'vaultUser', 'group', 'membership')) {
            $name = if ($kind -ceq 'login') { $person.loginName } elseif ($kind -ceq 'group') { $group.name } else { $person.name }
            $before = @{ exists = $false }
            $after = @{ status = 'pending' }
            if ($kind -ceq 'membership') {
                $before = @{ member = $false; group = $group.name; groupId = $groupId; memberId = $userId }
                $after = @{ member = $true; group = $group.name; groupId = $groupId; memberId = $userId }
            }
            $action = if ($kind -ceq 'membership') { 'add' } else { 'create' }
            $entry = Add-ProvisioningJournalEntry $result.journal $kind $name $name $action $true $before $after $true
            $entry.status = 'attempted'
            [void](Invoke-ProvisioningAdapter $Adapter 'RecordCheckpoint' @($result.journal))
            switch ($kind) {
                'login' {
                    $password = Get-ProvisioningD60Value $person.name $person.loginName
                    try {
                        [void](Invoke-ProvisioningAdapter $Adapter 'AddLoginAccount' @(
                            @{ plannedIdentifier = $person.loginName; fullName = $person.name }, $password))
                    } finally { $password = $null }
                    $entry.afterState = @{ exists = $true; fullName = $person.name; identifier = $person.loginName }
                }
                'vaultUser' {
                    $created = Invoke-ProvisioningAdapter $Adapter 'AddUserAccount' @(@{
                        plannedName = $person.name; LoginName = $person.loginName; VaultRoles = $Fields.UserAccount.VaultRoles
                    })
                    $userId = Get-ProvisioningCreatedId $created
                    if ($null -eq $userId) { throw 'Created user identity is unknown.' }
                    $entry.afterState = @{ exists = $true; id = $userId; loginName = $person.loginName }
                }
                'group' {
                    $created = Invoke-ProvisioningAdapter $Adapter 'AddUserGroupAdmin' @(@{ name = $group.name })
                    $groupId = Get-ProvisioningCreatedId $created
                    if ($null -eq $groupId) { throw 'Created group identity is unknown.' }
                    $entry.afterState = @{ exists = $true; id = $groupId; name = $group.name; memberIds = @() }
                }
                'membership' { [void](Invoke-ProvisioningAdapter $Adapter 'AddMemberToUserGroup' @($groupId, $userId)) }
            }
            $entry.bridgeCreated = $true
            $current = Get-ProvisioningSnapshot $Adapter
            if ($null -eq $current) { throw 'Post-write snapshot is unknown.' }
            $valid = switch ($kind) {
                'login' {
                    @($current.loginAccounts | Where-Object { $_.name -ceq $person.loginName -and $_.fullName -ceq $person.name }).Count -eq 1
                }
                'vaultUser' {
                    @($current.users | Where-Object { $_.id -eq $userId -and $_.name -ceq $person.name -and
                        $_.loginName -ceq $person.loginName -and -not (Test-BridgeDetachedUser $_) }).Count -eq 1
                }
                default {
                    $found = @($current.userGroups | Where-Object { $_.id -eq $groupId -and $_.name -ceq $group.name })
                    $expected = if ($kind -ceq 'membership') { @($userId) } else { @() }
                    $found.Count -eq 1 -and
                        (@($found[0].memberIds) -join ',') -ceq ($expected -join ',')
                }
            }
            if (-not $valid) { throw 'Written state could not be verified.' }
            $entry.status = 'complete'
            [void](Invoke-ProvisioningAdapter $Adapter 'RecordCheckpoint' @($result.journal))
        }
        $result.journal.status = 'complete'
        $result.ok = $true
    } catch {
        $result.journal.status = 'partial'
        Add-ProvisioningApplyError $result 'E_APPLY_FAILED' 'PersonGroup operation or checkpoint failed; no further write was attempted.' 'securityChanges'
    }
    $result.written = @($result.journal.entries | Where-Object bridgeCreated -EQ $true)
    return $result
}

function Get-PersonGroupOwnedState($Journal, $Adapter) {
    $groups = @($Journal.entries | Where-Object kind -CEQ 'group')
    if ($groups.Count -ne 1 -or -not (Test-RecoveryCreatedIdentity $groups[0]) -or
        -not (Test-RecoverySpikeIdentity $groups[0])) {
        throw (New-ProvisioningLiveError 'E_IN_USE' 'Group ownership is not proven.')
    }
    $entry = $groups[0]
    $state = Get-RecoveryGroupState $Adapter (Invoke-RecoveryAdapter $Adapter 'GetUserGroupList') $entry.name
    if ($state.status -ceq 'invalid') { throw 'Current group data is incomplete.' }
    if ($state.status -cne 'unique' -or $state.id -ne (Get-RecoveryId $entry.afterState) -or
        $state.name -cne $entry.name) {
        throw (New-ProvisioningLiveError 'E_IN_USE' 'Current group identity is unknown or changed.')
    }
    return $state
}

function Test-PersonGroupMembershipIdentity($Journal, [switch]$AllowAbsentIntent) {
    $members = @($Journal.entries | Where-Object kind -CEQ 'membership')
    if ($members.Count -eq 0) { return $true }
    $groups = @($Journal.entries | Where-Object kind -CEQ 'group')
    $users = @($Journal.entries | Where-Object kind -CEQ 'vaultUser')
    if ($members.Count -ne 1 -or $groups.Count -ne 1 -or $users.Count -ne 1 -or
        -not (Test-RecoveryCreatedIdentity $groups[0]) -or
        -not (Test-RecoveryCreatedIdentity $users[0]) -or
        -not (Test-RecoverySpikeIdentity $groups[0]) -or
        -not (Test-RecoverySpikeIdentity $users[0])) { return $false }
    $m = $members[0]
    foreach ($field in @('bridgeCreated', 'priorAbsence', 'rollbackOwned')) {
        if ($field -ceq 'bridgeCreated' -and $AllowAbsentIntent -and $m[$field] -is [bool] -and -not $m[$field]) { continue }
        if ($m[$field] -isnot [bool] -or -not $m[$field]) { return $false }
    }
    return $m.action -ceq 'add' -and $m.name -ceq $users[0].name -and
        $m.beforeState.member -is [bool] -and -not $m.beforeState.member -and
        $m.afterState.member -is [bool] -and $m.afterState.member -and
        $m.beforeState.group -ceq $groups[0].name -and $m.afterState.group -ceq $groups[0].name -and
        $m.beforeState.groupId -eq (Get-RecoveryId $groups[0].afterState) -and
        $m.afterState.groupId -eq (Get-RecoveryId $groups[0].afterState) -and
        $m.beforeState.memberId -eq (Get-RecoveryUserId $users[0]) -and
        $m.afterState.memberId -eq (Get-RecoveryUserId $users[0])
}

function Get-PersonGroupRollbackDetail([Exception]$Exception, $Journal) {
    $message = [regex]::Replace($Exception.Message, '(?is)<bin\b[^>]*>.*?(?:</bin\s*>|$)', '')
    $message = [regex]::Replace($message, '\s+', ' ').Trim()
    $message = $message.Substring(0, [Math]::Min(120, $message.Length))
    $private = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in @($Journal.entries)) {
        foreach ($value in @(
            $(if ($entry.kind -ceq 'login') { $entry.name }),
            (Get-RecoveryField $entry.afterState 'loginName'),
            (Get-RecoveryField $entry.afterState 'identifier')
        )) {
            if (-not [string]::IsNullOrWhiteSpace([string]$value)) { [void]$private.Add([string]$value) }
        }
    }
    # Native errors can contain identifiers not present in this journal.
    $words = 'the a an is are was were be been not found access denied file path property cannot could read write save failed failure invalid missing unknown membership group user login journal checkpoint member removal retained disk full timeout sharing violation unavailable error after current stale expected match state completion ownership identity operator protection incomplete unowned present absent contains remains verified returned result engine'
    $allowed = [Collections.Generic.HashSet[string]]::new([string[]]($words -split ' '), [StringComparer]::OrdinalIgnoreCase)
    $message = [regex]::Replace($message, '0x[0-9a-fA-F]{8}|[\p{L}\p{N}_][\p{L}\p{N}_.\\:/-]*', {
        param($Match)
        if ($Match.Value.Length -ne 2 -and -not $private.Contains($Match.Value) -and
            ($Match.Value -cmatch '^0x[0-9a-fA-F]{8}$' -or $allowed.Contains($Match.Value))) { return $Match.Value }
        return '*' * $Match.Length
    })
    $message = $message.Substring(0, [Math]::Min(120, $message.Length))
    return 'exception={0}; HRESULT=0x{1:X8}; detail={2}' -f $Exception.GetType().FullName, $Exception.HResult, $message
}

function Invoke-PersonGroupRollbackWithAdapter($Journal, $Adapter) {
    $result = New-RecoveryResult 'rollback'
    $stage = 'ownership'
    $failureCode = $null
    try {
        if (-not (Test-PersonGroupJournal $Journal)) {
            throw (New-ProvisioningLiveError 'E_IN_USE' 'PersonGroup journal ownership is invalid.')
        }
        $group = @($Journal.entries | Where-Object kind -CEQ 'group')
        $member = @($Journal.entries | Where-Object kind -CEQ 'membership')
        $accounts = @($Journal.entries | Where-Object { $_.kind -in @('login', 'vaultUser') })
        if (-not (Test-RecoveryAdapter $Adapter @('RecordCompletion'))) {
            $stage = if ($member.Count) { 'checkpointMembership' } elseif ($group.Count) { 'checkpointGroup' } else { 'accounts' }
            $failureCode = 'E_CHECKPOINT'
            throw 'Journal checkpoint is missing.'
        }
        if ($group.Count -gt 0) {
            $state = Get-PersonGroupOwnedState $Journal $Adapter
            if ($member.Count -eq 1) {
                $m = $member[0]
                if (-not (Test-PersonGroupMembershipIdentity $Journal -AllowAbsentIntent)) {
                    throw (New-ProvisioningLiveError 'E_IN_USE' 'Membership ownership or identity is not proven.')
                }
                if (-not $m.bridgeCreated -and $m.afterState.memberId -in $state.memberIds) {
                    throw (New-ProvisioningLiveError 'E_IN_USE' 'An unowned membership is present.')
                }
                $user = @($accounts | Where-Object kind -CEQ 'vaultUser')
                [void](Get-DisableAccount $user[0] $Adapter)
                $stage = 'operator'
                $operator = Invoke-RecoveryAdapter $Adapter 'GetOperator'
                if ($operator.known -isnot [bool] -or -not $operator.known -or
                    $null -eq (Get-RecoveryId $operator) -or
                    [string]::IsNullOrWhiteSpace([string]$operator.loginName)) {
                    throw 'Operator protection is incomplete.'
                }
                if ($operator.id -eq $m.afterState.memberId -or
                    [string]::Equals([string]$operator.loginName, [string]$user[0].afterState.loginName,
                        [StringComparison]::OrdinalIgnoreCase)) {
                    throw (New-ProvisioningLiveError 'E_IN_USE' 'Operator identity is protected.')
                }
                if ($m.afterState.memberId -in $state.memberIds) {
                    $stage = 'removeMember'
                    [void](Invoke-RecoveryAdapter $Adapter 'RemoveMemberFromUserGroup' @($state.id, $m.afterState.memberId))
                    $stage = 'verifyRemoval'
                    $state = Get-PersonGroupOwnedState $Journal $Adapter
                    if ($m.afterState.memberId -in $state.memberIds) { throw 'Membership removal was not verified.' }
                }
                $status = if ($m.bridgeCreated) { 'removed' } else { 'alreadyAbsent' }
                $stage = 'checkpointMembership'
                [void](Invoke-RecoveryAdapter $Adapter 'RecordCompletion' @($m, $status))
                Add-RecoveryRollbackItem $result $m $status '' 'Membership absence verified; no unowned membership was removed.'
            }
            $stage = 'retainGroup'
            if ($state.memberIds.Count -ne 0) {
                throw (New-ProvisioningLiveError 'E_IN_USE' 'Unowned members remain; group and accounts were kept.')
            }
            $stage = 'checkpointGroup'
            [void](Invoke-RecoveryAdapter $Adapter 'RecordCompletion' @($group[0], 'retained'))
            Add-RecoveryRollbackItem $result $group[0] 'retained' '' 'Owned empty group retained by design; no dependency proof or delete.'
        }
        $stage = 'accounts'
        $accountFailure = @{ exception = $null; method = ''; use = $null }
        $accountAdapter = @{}
        foreach ($key in $Adapter.Keys) { $accountAdapter[$key] = $Adapter[$key] }
        foreach ($method in @('GetUserAccounts', 'GetLoginAccounts', 'GetLoginAccountOfUser', 'GetOperator',
            'GetLoginUse', 'DisableUser', 'DisableLogin', 'RecordCompletion')) {
            if (-not $Adapter.Contains($method)) { continue }
            $invoke = $Adapter[$method]
            $methodName = $method
            $failure = $accountFailure
            $accountAdapter[$method] = {
                try {
                    $value = & $invoke @args
                    if ($methodName -ceq 'GetLoginUse') { $failure.use = $value }
                    return $value
                } catch {
                    $failure.exception = $_.Exception
                    $failure.method = $methodName
                    throw
                }
            }.GetNewClosure()
        }
        # PRD D62: with an approved delete-first rollback, accounts are deleted after the membership step;
        # otherwise, and as the fallback, they are disabled.
        $accountResult = if ($Adapter.Contains('DeleteFirst')) {
            Invoke-ProvisioningDeleteFirstRollbackWithAdapter @{ entries = $accounts } $accountAdapter
        } else { Invoke-ProvisioningDisableRollbackWithAdapter @{ entries = $accounts } $accountAdapter }
        foreach ($item in @($accountResult.items | Where-Object status -In @('disabled', 'alreadyDisabled', 'deleted', 'alreadyDeleted', 'disabledFallback'))) { $result.items.Add($item) }
        foreach ($warning in $accountResult.warnings) { $result.warnings.Add($warning) }
        foreach ($key in @('disabled', 'alreadyDisabled', 'deleted', 'alreadyDeleted', 'disabledFallback')) {
            if ($accountResult.summary.Contains($key)) { $result.summary[$key] = $accountResult.summary[$key] }
        }
        if (-not $accountResult.ok) {
            if ($null -ne $accountFailure.exception) {
                $failureCode = if ($accountFailure.method -ceq 'RecordCompletion') { 'E_CHECKPOINT' } else { 'E_ROLLBACK_STAGE' }
                throw $accountFailure.exception
            }
            if (@($accountResult.errors | Where-Object code -CEQ 'E_NOT_OURS').Count -gt 0) {
                throw (New-ProvisioningLiveError 'E_IN_USE' 'Account ownership is invalid.')
            }
            if ((Get-RecoveryField $accountFailure.use 'known') -ceq $true -and
                @(Get-RecoveryField $accountFailure.use 'otherEnabledUsers' @()).Count -gt 0) {
                throw (New-ProvisioningLiveError 'E_IN_USE' 'Another user requires the login.')
            }
            throw 'Account engine returned failure.'
        }
        $result.ok = $accountResult.ok
    } catch {
        $code = if ($failureCode) { $failureCode } elseif ($stage -like 'checkpoint*') { 'E_CHECKPOINT' }
            elseif ($_.Exception.Data['Code'] -ceq 'E_IN_USE') { 'E_IN_USE' } else { 'E_ROLLBACK_STAGE' }
        $message = 'Stage {0} failed; {1}' -f $stage, (Get-PersonGroupRollbackDetail $_.Exception $Journal)
        Add-RecoveryItem $result 0 'personGroup' 'kept' $code $message
        $result.items[$result.items.Count - 1]['stage'] = $stage
        $result.errors[$result.errors.Count - 1]['stage'] = $stage
    }
    $result.status = if ($result.ok) { 'rolledBack' } else { 'partiallyRolledBack' }
    return $result
}

function Invoke-PersonGroupDisabledReadback($Journal, $Adapter) {
    $accounts = @{ entries = @($Journal.entries | Where-Object { $_.kind -in @('login', 'vaultUser') }) }
    $result = Invoke-ProvisioningDisabledReadbackWithAdapter $accounts $Adapter
    try {
        $member = @($Journal.entries | Where-Object kind -CEQ 'membership')
        $absentIntent = $member.Count -eq 1 -and $member[0].rollbackStatus -ceq 'alreadyAbsent'
        if (-not (Test-PersonGroupJournal $Journal) -or
            -not (Test-PersonGroupMembershipIdentity $Journal -AllowAbsentIntent:$absentIntent)) { throw 'Invalid PersonGroup journal or membership ownership.' }
        $state = Get-PersonGroupOwnedState $Journal $Adapter
        $group = @($Journal.entries | Where-Object kind -CEQ 'group')[0]
        $member = @($Journal.entries | Where-Object kind -CEQ 'membership')
        if ($state.memberIds.Count -ne 0 -or $group.rollbackStatus -cne 'retained' -or
            ($member.Count -eq 1 -and $member[0].rollbackStatus -cnotin @('removed', 'alreadyAbsent'))) { throw 'Group rollback state differs.' }
        Add-RecoveryItem $result $group.sequence 'group' 'matched' '' 'Owned group exists and is empty; owned membership is absent.'
    } catch { Add-RecoveryItem $result 0 'personGroup' 'mismatched' 'E_READBACK' 'Retained empty group or removed membership could not be verified.' }
    $result.ok = $result.summary.mismatched -eq 0
    $result.status = if ($result.ok) { 'matched' } else { 'mismatched' }
    return $result
}

function Get-PersonGroupRollbackFacts($After, $Journal) {
    $entries = @(Get-RecoveryJournalEntries $Journal)
    $valid = Test-PersonGroupJournal $Journal
    $groups = @($entries | Where-Object kind -CEQ 'group')
    $group = @($After.userGroups | Where-Object { $groups.Count -eq 1 -and $_.name -ceq $groups[0].name })
    foreach ($kind in @('membership', 'group', 'vaultUser', 'login')) {
        $entry = @($entries | Where-Object kind -CEQ $kind)
        $fact = [ordered]@{
            kind = $kind; outcome = 'unknown'; observed = 'unknown'; changed = $null
            checkpoint = 'notRecorded'; message = 'Current state or journal identity is not verified.'
        }
        if ($entry.Count -eq 1) {
            $entry = $entry[0]
            $checkpoint = Get-RecoveryField $entry 'rollbackStatus'
            if ($checkpoint -cin @('removed', 'alreadyAbsent', 'retained', 'disabled', 'alreadyDisabled', 'deleted', 'disabledFallback')) {
                $fact.checkpoint = $checkpoint
            }
            if ($valid -and $groups.Count -eq 1 -and $group.Count -eq 1 -and
                (Test-RecoveryCreatedIdentity $groups[0]) -and (Test-RecoverySpikeIdentity $groups[0])) {
                $membersKnown = (Get-RecoveryField $group[0] 'membersKnown' $true) -ceq $true
                if ($kind -ceq 'group') {
                    $fact.outcome = 'retained'
                    $fact.changed = $false
                    $fact.observed = if (-not $membersKnown) { 'membersUnknown' } elseif ($group[0].members.Count) { 'nonempty' } else { 'empty' }
                    $fact.message = if ($fact.observed -ceq 'empty') {
                        'Group retained; current member list is empty.'
                    } else { 'Group retained; an empty member list is not verified.' }
                } elseif ($kind -ceq 'membership' -and $membersKnown -and
                    (Test-PersonGroupMembershipIdentity $Journal -AllowAbsentIntent)) {
                    $present = $entry.name -cin $group[0].members
                    $fact.observed = if ($present) { 'present' } else { 'absent' }
                    $fact.changed = $entry.bridgeCreated -and -not $present
                    $fact.outcome = if ($present) { 'unchanged' } elseif ($entry.bridgeCreated) { 'removed' } else { 'alreadyAbsent' }
                    $fact.message = if ($present) { 'Owned membership is still present.' } else { 'Membership is absent; no further removal is needed.' }
                }
            }
            if ($valid -and $kind -in @('vaultUser', 'login') -and
                (Test-RecoveryCreatedIdentity $entry) -and (Test-RecoverySpikeIdentity $entry)) {
                $field = if ($kind -ceq 'vaultUser') { 'users' } else { 'loginAccounts' }
                $nameField = if ($kind -ceq 'vaultUser') { 'name' } else { 'fullName' }
                $name = if ($kind -ceq 'vaultUser') { $entry.name } else { $entry.afterState.fullName }
                $found = @($After[$field] | Where-Object { $_[$nameField] -ceq $name })
                if ($found.Count -eq 0 -and $checkpoint -ceq 'deleted') {
                    $fact.observed = 'absent'
                    $fact.outcome = 'deleted'
                    $fact.changed = $true
                    $fact.message = 'Account is absent; deleted under D62.'
                } elseif ($found.Count -eq 1 -and -not (Test-BridgeDetachedUser $found[0])) {
                    $disabled = Get-RecoveryField $found[0] 'disabled'
                    if ($disabled -is [bool]) {
                        $fact.observed = if ($disabled) { 'disabled' } else { 'enabled' }
                        $fact.outcome = if ($disabled) { 'disabled' } else { 'unchanged' }
                        $fact.changed = $disabled
                        $fact.message = if ($disabled) { 'Account is disabled.' } else { 'Account remains enabled; disable is not complete.' }
                    }
                }
            }
        }
        $fact
    }
}

function Compare-PersonGroupEvidence($Before, $After, $Journal) {
    $afterValue = New-ProvisioningEvidence $After
    $beforeValue = New-ProvisioningEvidence $Before
    $facts = @(Get-PersonGroupRollbackFacts $afterValue $Journal)
    $groups = @($Journal.entries | Where-Object kind -CEQ 'group')
    $members = @($Journal.entries | Where-Object kind -CEQ 'membership')
    $absentIntent = $members.Count -eq 1 -and $members[0].rollbackStatus -ceq 'alreadyAbsent'
    $valid = $groups.Count -eq 1 -and (Test-PersonGroupJournal $Journal) -and
        (Test-PersonGroupMembershipIdentity $Journal -AllowAbsentIntent:$absentIntent) -and
        ($members.Count -eq 0 -or $members[0].rollbackStatus -cin @('removed', 'alreadyAbsent'))
    if ($valid) {
        $g = $groups[0]
        $found = @($afterValue.userGroups | Where-Object name -CEQ $g.name)
        $valid = (Test-RecoveryCreatedIdentity $g) -and (Test-RecoverySpikeIdentity $g) -and
            $g.rollbackStatus -ceq 'retained' -and $found.Count -eq 1 -and
            (Get-RecoveryField $found[0] 'membersKnown' $true) -ceq $true -and $found[0].members.Count -eq 0 -and
            @($beforeValue.userGroups | Where-Object name -CEQ $g.name).Count -eq 0
        if ($valid) { $afterValue.userGroups = @($afterValue.userGroups | Where-Object name -CNE $g.name) }
    }
    $comparison = Compare-ProvisioningDisabledEvidence $beforeValue $afterValue @{
        entries = @($Journal.entries | Where-Object { $_.kind -in @('login', 'vaultUser') })
    }
    $extra = @{ kind = 'group'; status = if ($valid) { 'retainedByBridge' } else { 'different' } }
    $comparison.items = @($comparison.items) + @($extra)
    if ($valid) { $comparison.matched++ } else { $comparison.different++ }
    $comparison['facts'] = $facts
    foreach ($item in $comparison.items) {
        $fact = @($comparison.facts | Where-Object kind -CEQ $item.kind)
        if ($fact.Count -eq 1) {
            foreach ($field in @('outcome', 'observed', 'changed', 'checkpoint', 'message')) { $item[$field] = $fact[0][$field] }
        } elseif ($item.kind -ceq 'preExisting') {
            $item['outcome'] = if ($item.status -ceq 'matched') { 'unchanged' } else { 'different' }
        }
    }
    return $comparison
}
