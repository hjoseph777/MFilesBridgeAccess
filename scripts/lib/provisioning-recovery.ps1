. (Join-Path $PSScriptRoot 'user-association.ps1')

function Get-RecoveryField($Object, [string]$Name, $Default = $null) {
    if ($Object -is [System.Collections.IDictionary] -and $Object.Contains($Name)) {
        $value = $Object[$Name]
        if ($value -is [System.Collections.IEnumerable]) { return ,$value }
        return $value
    }
    if ($null -ne $Object) {
        $property = $Object.PSObject.Properties[$Name]
        if ($null -ne $property) {
            $value = $property.Value
            if ($value -is [System.Collections.IEnumerable]) { return ,$value }
            return $value
        }
    }
    if ($Default -is [array]) { return ,$Default }
    return $Default
}

function New-RecoveryResult([string]$Command) {
    return [ordered]@{
        command = $Command
        ok = $false
        status = 'failed'
        items = [System.Collections.Generic.List[object]]::new()
        errors = [System.Collections.Generic.List[object]]::new()
        warnings = [System.Collections.Generic.List[object]]::new()
        summary = [ordered]@{ matched = 0; mismatched = 0; removed = 0; restored = 0; kept = 0 }
    }
}

function Add-RecoveryItem($Result, [int]$Sequence, [string]$Kind, [string]$Status,
    [string]$Code, [string]$Message) {
    $item = [ordered]@{
        sequence = $Sequence
        kind = $Kind
        status = $Status
        code = $Code
        message = $Message
    }
    $Result.items.Add($item)
    if ($Status -ceq 'matched') { $Result.summary.matched++ }
    if ($Status -ceq 'mismatched') { $Result.summary.mismatched++ }
    if ($Status -ceq 'removed') { $Result.summary.removed++ }
    if ($Status -ceq 'restored') { $Result.summary.restored++ }
    if ($Status -ceq 'kept') { $Result.summary.kept++ }
    if ($Code -and $Code -cne 'W_ALREADY_ABSENT') {
        $Result.errors.Add([ordered]@{ code = $Code; sequence = $Sequence; kind = $Kind; message = $Message })
    } elseif ($Code -ceq 'W_ALREADY_ABSENT') {
        $Result.warnings.Add([ordered]@{ code = $Code; sequence = $Sequence; kind = $Kind; message = $Message })
    }
}

function Invoke-RecoveryAdapter($Adapter, [string]$Method, [object[]]$Arguments = @()) {
    return & $Adapter[$Method] @Arguments
}

function Test-RecoveryAdapter($Adapter, [string[]]$Methods) {
    if ($Adapter -isnot [System.Collections.IDictionary]) { return $false }
    foreach ($method in $Methods) {
        if (-not $Adapter.Contains($method) -or $Adapter[$method] -isnot [scriptblock]) { return $false }
    }
    return $true
}

function Get-RecoveryNameMatches($Records, [string]$Field, [string]$Name) {
    return @($Records | Where-Object {
        [string]::Equals(
            [string](Get-RecoveryField $_ $Field (Get-RecoveryField $_ 'Name' '')),
            $Name,
            [StringComparison]::OrdinalIgnoreCase
        )
    })
}

function Get-RecoveryJournalEntries($Journal) {
    $entries = Get-RecoveryField $Journal 'entries'
    if ($null -eq $entries) { return @() }
    return @($entries | Where-Object { $_.kind -in @('login', 'vaultUser', 'group', 'membership') })
}

function Get-RecoverySequence($Entry) {
    $sequence = 0
    [void][int]::TryParse([string](Get-RecoveryField $Entry 'sequence' 0), [ref]$sequence)
    return $sequence
}

function Get-RecoveryId($Object, [string[]]$Fields = @('id', 'ID')) {
    foreach ($field in $Fields) {
        $value = Get-RecoveryField $Object $field
        $id = 0
        if ([int]::TryParse([string]$value, [ref]$id) -and $id -gt 0) { return $id }
    }
    return $null
}

function Get-RecoveryGroupState($Adapter, $GroupList, [string]$GroupName) {
    $matches = @($GroupList | Where-Object {
        [string]::Equals(
            [string](Get-RecoveryField $_ 'name' (Get-RecoveryField $_ 'Name' '')),
            $GroupName,
            [StringComparison]::OrdinalIgnoreCase
        )
    })
    if ($matches.Count -eq 0) {
        return [ordered]@{ status = 'absent'; id = $null; name = $GroupName; memberIds = @() }
    }
    if ($matches.Count -ne 1) {
        return [ordered]@{ status = 'ambiguous'; id = $null; name = $GroupName; memberIds = @() }
    }
    $id = Get-RecoveryId $matches[0] @('id', 'ID', 'Key')
    if ($null -eq $id) {
        return [ordered]@{ status = 'invalid'; id = $null; name = $GroupName; memberIds = @() }
    }
    $admin = Invoke-RecoveryAdapter $Adapter 'GetUserGroupAdmin' @([int]$id)
    $group = Get-RecoveryField $admin 'UserGroup' $admin
    $actualName = [string](Get-RecoveryField $group 'name' (Get-RecoveryField $group 'Name' ''))
    $members = Get-RecoveryField $group 'Members'
    if ([string]::IsNullOrWhiteSpace($actualName) -or $null -eq $members) {
        return [ordered]@{ status = 'invalid'; id = [int]$id; name = $actualName; memberIds = @() }
    }
    return [ordered]@{
        status = if ([string]::Equals($actualName, $GroupName, [StringComparison]::OrdinalIgnoreCase)) { 'unique' } else { 'mismatch' }
        id = [int]$id
        name = $actualName
        memberIds = @($members | ForEach-Object { [int]$_ })
    }
}

function Get-RecoveryAdapterSnapshot($Adapter) {
    return [ordered]@{
        logins = @(Invoke-RecoveryAdapter $Adapter 'GetLoginAccounts')
        users = @(Invoke-RecoveryAdapter $Adapter 'GetUserAccounts')
        groups = @(Invoke-RecoveryAdapter $Adapter 'GetUserGroupList')
    }
}

function Test-RecoveryJournalShape($Entries) {
    foreach ($entry in $Entries) {
        foreach ($field in @('kind', 'sequence', 'bridgeCreated', 'priorAbsence', 'rollbackOwned', 'beforeState', 'afterState')) {
            if ($null -eq (Get-RecoveryField $entry $field)) { return $false }
        }
        if ($entry.kind -notin @('login', 'vaultUser', 'group', 'membership')) { return $false }
        $allowedActions = switch ([string]$entry.kind) {
            { $_ -in @('login', 'vaultUser', 'group') } { @('create', 'skip'); break }
            'membership' { @('add', 'remove', 'retain'); break }
        }
        if ($entry.action -notin $allowedActions) { return $false }
    }
    return $true
}

function Add-RecoveryReadbackItem($Result, $Entry, [bool]$Matches, [string]$Message) {
    $status = if ($Matches) { 'matched' } else { 'mismatched' }
    $code = if ($Matches) { '' } else { 'E_READBACK' }
    [void](Add-RecoveryItem $Result (Get-RecoverySequence $Entry) ([string]$Entry.kind) $status $code $Message)
}

function Invoke-ProvisioningReadbackWithAdapter($Journal, $Adapter) {
    $result = New-RecoveryResult 'readback'
    $entries = @(Get-RecoveryJournalEntries $Journal)
    if ($entries.Count -eq 0 -or -not (Test-RecoveryJournalShape $entries)) {
        Add-RecoveryItem $result 0 'journal' 'mismatched' 'E_JOURNAL_INVALID' 'Journal entries are missing required recovery state.'
        return $result
    }
    if (-not (Test-RecoveryAdapter $Adapter @(
        'GetLoginAccounts', 'GetUserAccounts', 'GetUserGroupList',
        'GetUserGroupAdmin', 'GetLoginAccountOfUser'
    ))) {
        Add-RecoveryItem $result 0 'adapter' 'mismatched' 'E_API' 'The injected readback adapter is incomplete.'
        return $result
    }

    $snapshot = $null
    try {
        $snapshot = Get-RecoveryAdapterSnapshot $Adapter
    } catch {
        Add-RecoveryItem $result 0 'readback' 'mismatched' 'E_API_READ' 'The injected adapter could not read the journaled state.'
        return $result
    }
    $groupCache = [System.Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $entries) {
        $matches = $false
        $detached = $false
        $message = 'Journaled after-state matched.'
        try {
            switch ([string]$entry.kind) {
                'group' {
                    $groupName = [string]$entry.name
                    $state = Get-RecoveryGroupState $Adapter $snapshot.groups $groupName
                    $groupCache[$groupName] = $state
                    $expectedId = Get-RecoveryId $entry.afterState @('id', 'vaultId')
                    $matches = $state.status -ceq 'unique' -and
                        ($null -eq $expectedId -or [int]$state.id -eq [int]$expectedId)
                    if (-not $matches) { $message = 'Group is absent, ambiguous, or differs from its journaled identity.' }
                }
                'login' {
                    $identifier = [string]$entry.name
                    $loginMatches = @(Get-RecoveryNameMatches $snapshot.logins 'AccountName' $identifier)
                    if ($loginMatches.Count -eq 0) {
                        $loginMatches = @(Get-RecoveryNameMatches $snapshot.logins 'name' $identifier)
                    }
                    $matches = $loginMatches.Count -eq 1
                    if (-not $matches) { $message = 'Login is absent or not unique under its journaled identity.' }
                }
                'vaultUser' {
                    $userId = Get-RecoveryId $entry.afterState @('id', 'vaultId')
                    $userMatches = [System.Collections.Generic.List[object]]::new()
                    if ($null -ne $userId) {
                        foreach ($candidate in $snapshot.users) {
                            if ((Get-RecoveryId $candidate) -eq [int]$userId) {
                                $userMatches.Add($candidate)
                            }
                        }
                    }
                    $associationMatches = $false
                    if ($userMatches.Count -eq 1) {
                        $loginAccount = Invoke-BridgeUserLoginRead {
                            param($Value, $Id)
                            Invoke-RecoveryAdapter $Value 'GetLoginAccountOfUser' @($Id)
                        } @($Adapter, [int]$userId) -UserId ([int]$userId)
                        $detached = (Test-BridgeDetachedUser $userMatches[0]) -or (Test-BridgeDetachedUser $loginAccount)
                        $actualLogin = [string](Get-RecoveryField $loginAccount 'AccountName' (Get-RecoveryField $loginAccount 'name' ''))
                        $plannedLogin = [string](Get-RecoveryField $entry.afterState 'loginName' '')
                        $associationMatches = -not $detached -and -not [string]::IsNullOrWhiteSpace($plannedLogin) -and
                            [string]::Equals($actualLogin, $plannedLogin, [StringComparison]::OrdinalIgnoreCase)
                        $matches = $associationMatches
                    }
                    if (-not $matches) {
                        $message = 'Vault user is absent, ambiguous, or its login association differs from the journal.'
                    }
                }
                'membership' {
                    $groupName = [string](Get-RecoveryField $entry.afterState 'group' (Get-RecoveryField $entry.beforeState 'group' ''))
                    if ($groupCache.ContainsKey($groupName)) {
                        $state = $groupCache[$groupName]
                    } else {
                        $state = Get-RecoveryGroupState $Adapter $snapshot.groups $groupName
                        $groupCache[$groupName] = $state
                    }
                    $memberId = Get-RecoveryId $entry.afterState @('memberId') 
                    if ($null -eq $memberId) { $memberId = Get-RecoveryId $entry.beforeState @('memberId') }
                    $expectedMember = Get-RecoveryField $entry.afterState 'member'
                    $matches = $state.status -ceq 'unique' -and $null -ne $memberId -and
                        $null -ne $expectedMember -and
                        (([int]$memberId -in @($state.memberIds)) -eq [bool]$expectedMember)
                    if (-not $matches) { $message = 'Membership differs from its journaled after-state.' }
                }
            }
        } catch {
            $matches = $false
            $message = 'The injected adapter could not verify this journaled item.'
        }
        Add-RecoveryReadbackItem $result $entry $matches $message
        if ($detached) {
            $result.items[$result.items.Count - 1]['detached'] = $true
            $result.items[$result.items.Count - 1]['association'] = $null
        }
    }

    foreach ($groupEntry in @($entries | Where-Object { $_.kind -ceq 'group' })) {
        $groupName = [string]$groupEntry.name
        if (-not $groupCache.ContainsKey($groupName)) { continue }
        $state = $groupCache[$groupName]
        if ($state.status -cne 'unique') { continue }
        $baseMembers = Get-RecoveryField $groupEntry.beforeState 'memberIds' @()
        $expected = [System.Collections.Generic.HashSet[int]]::new()
        foreach ($memberId in @($baseMembers)) { [void]$expected.Add([int]$memberId) }
        foreach ($membership in @($entries | Where-Object {
            $_.kind -ceq 'membership' -and
            [string]::Equals(
                [string](Get-RecoveryField $_.afterState 'group' (Get-RecoveryField $_.beforeState 'group' '')),
                $groupName,
                [StringComparison]::OrdinalIgnoreCase
            )
        })) {
            $memberId = Get-RecoveryId $membership.afterState @('memberId')
            if ($null -eq $memberId) { $memberId = Get-RecoveryId $membership.beforeState @('memberId') }
            if ($null -eq $memberId) { continue }
            if ($membership.action -ceq 'add') { [void]$expected.Add([int]$memberId) }
            if ($membership.action -ceq 'remove') { [void]$expected.Remove([int]$memberId) }
        }
        $actual = [System.Collections.Generic.HashSet[int]]::new()
        foreach ($memberId in @($state.memberIds)) { [void]$actual.Add([int]$memberId) }
        $same = $expected.SetEquals($actual)
        $setEntry = [ordered]@{ kind = 'membershipSet'; sequence = (Get-RecoverySequence $groupEntry) }
        Add-RecoveryReadbackItem $result $setEntry $same $(if ($same) {
            'Group membership set matches its journaled before-state and declared changes.'
        } else {
            'Group membership set differs from its journaled before-state and declared changes.'
        })
    }

    $result.ok = $result.summary.mismatched -eq 0
    $result.status = if ($result.ok) { 'matched' } else { 'mismatched' }
    return $result
}

function Add-RecoveryRollbackItem($Result, $Entry, [string]$Status, [string]$Code, [string]$Message) {
    [void](Add-RecoveryItem $Result (Get-RecoverySequence $Entry) ([string]$Entry.kind) $Status $Code $Message)
}

function Stop-RecoveryRollback($Result, $Entry, [string]$Message) {
    Add-RecoveryRollbackItem $Result $Entry 'failed' 'E_ROLLBACK_FAILED' $Message
    $Result.status = if (($Result.summary.removed + $Result.summary.restored) -gt 0) {
        'partiallyRolledBack'
    } else {
        'failed'
    }
    $Result.ok = $false
    return $Result
}

function Get-RecoveryUserId($Entry) {
    return Get-RecoveryId $Entry.afterState @('id', 'vaultId')
}

function Test-RecoveryDependencyClear($Dependency, [string[]]$Fields) {
    $known = Get-RecoveryField $Dependency 'known'
    if ($known -isnot [bool] -or -not $known) { return $false }
    foreach ($field in $Fields) {
        $values = Get-RecoveryField $Dependency $field
        if ($values -isnot [array] -or $values.Count -ne 0) { return $false }
    }
    return $true
}

function Test-RecoveryCreatedIdentity($Entry) {
    foreach ($field in @('bridgeCreated', 'priorAbsence', 'rollbackOwned')) {
        $value = Get-RecoveryField $Entry $field
        if ($value -isnot [bool] -or -not $value) { return $false }
    }
    return [string]$Entry.action -ceq 'create'
}

function Test-RecoverySpikeIdentity($Entry) {
    $name = if ($Entry.kind -ceq 'login') {
        Get-RecoveryField $Entry.afterState 'fullName'
    } else {
        Get-RecoveryField $Entry 'name'
    }
    return $name -is [string] -and $name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal)
}

function Test-RecoveryLiveSpikeIdentity($Account, [string]$ExpectedName) {
    $name = Get-RecoveryField $Account 'FullName'
    return $name -is [string] -and $name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -and
        [string]::Equals($name, $ExpectedName, [StringComparison]::Ordinal)
}

function Invoke-ProvisioningRollbackWithAdapter($Journal, $Adapter) {
    $result = New-RecoveryResult 'rollback'
    $entries = @(Get-RecoveryJournalEntries $Journal)
    if ($entries.Count -eq 0 -or -not (Test-RecoveryJournalShape $entries)) {
        Add-RecoveryItem $result 0 'journal' 'failed' 'E_JOURNAL_INVALID' 'Journal entries are missing required recovery state.'
        return $result
    }
    $requiredMethods = @(
        'GetLoginAccounts', 'GetUserAccounts', 'GetUserGroupList', 'GetUserGroupAdmin',
        'GetLoginAccountOfUser', 'GetUserDependencies', 'GetGroupDependencies', 'GetLoginDependencies'
    )
    if (@($entries | Where-Object { $_.kind -ceq 'membership' -and $_.action -ceq 'add' }).Count -gt 0) {
        $requiredMethods += 'RemoveMemberFromUserGroup'
    }
    if (@($entries | Where-Object { $_.kind -ceq 'membership' -and $_.action -ceq 'remove' }).Count -gt 0) {
        $requiredMethods += 'AddMemberToUserGroup'
    }
    if (@($entries | Where-Object { $_.kind -ceq 'vaultUser' -and $_.bridgeCreated }).Count -gt 0) {
        $requiredMethods += 'RemoveUserAccount'
    }
    if (@($entries | Where-Object { $_.kind -ceq 'group' -and $_.bridgeCreated }).Count -gt 0) {
        $requiredMethods += 'RemoveUserGroupAdmin'
    }
    if (@($entries | Where-Object { $_.kind -ceq 'login' -and $_.bridgeCreated }).Count -gt 0) {
        $requiredMethods += 'RemoveLoginAccount'
    }
    if (-not (Test-RecoveryAdapter $Adapter $requiredMethods)) {
        Add-RecoveryItem $result 0 'adapter' 'failed' 'E_API' 'The injected rollback adapter is incomplete.'
        return $result
    }

    try {
        $snapshot = Get-RecoveryAdapterSnapshot $Adapter
    } catch {
        Add-RecoveryItem $result 0 'rollback' 'failed' 'E_API_READ' 'The injected adapter could not read the current state.'
        return $result
    }
    $partial = $false

    foreach ($entry in @($entries | Where-Object { $_.kind -ceq 'membership' } | Sort-Object { [int]$_.sequence } -Descending)) {
        $action = [string]$entry.action
        if ($action -ceq 'retain' -or
            ($action -ceq 'add' -and ($entry.bridgeCreated -ne $true -or $entry.priorAbsence -ne $true)) -or
            ($action -ceq 'remove' -and $entry.rollbackOwned -ne $true)) {
            Add-RecoveryRollbackItem $result $entry 'retained' '' 'Journal does not assign rollback ownership for this membership.'
            continue
        }
        $groupName = [string](Get-RecoveryField $entry.afterState 'group' (Get-RecoveryField $entry.beforeState 'group' ''))
        $memberId = Get-RecoveryId $entry.afterState @('memberId')
        if ($null -eq $memberId) { $memberId = Get-RecoveryId $entry.beforeState @('memberId') }
        try {
            $groupState = Get-RecoveryGroupState $Adapter $snapshot.groups $groupName
        } catch {
            return (Stop-RecoveryRollback $result $entry 'Membership group state could not be read; rollback stopped.')
        }
        if ($groupState.status -ceq 'absent' -and $action -ceq 'add') {
            Add-RecoveryRollbackItem $result $entry 'alreadyAbsent' 'W_ALREADY_ABSENT' 'Bridge-added membership is already absent.'
            continue
        }
        if ($groupState.status -cne 'unique' -or $null -eq $memberId) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Membership could not be uniquely resolved; it was kept.'
            continue
        }
        $expectedGroupId = Get-RecoveryId $entry.afterState @('groupId')
        if ($null -eq $expectedGroupId) { $expectedGroupId = Get-RecoveryId $entry.beforeState @('groupId') }
        if ($null -ne $expectedGroupId -and [int]$groupState.id -ne [int]$expectedGroupId) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Membership group identity differs from its journal; it was kept.'
            continue
        }
        $isMember = [int]$memberId -in @($groupState.memberIds)
        if ($action -ceq 'add' -and -not $isMember) {
            Add-RecoveryRollbackItem $result $entry 'alreadyAbsent' 'W_ALREADY_ABSENT' 'Bridge-added membership is already absent.'
            continue
        }
        if ($action -ceq 'remove' -and $isMember) {
            Add-RecoveryRollbackItem $result $entry 'alreadyRestored' '' 'Membership already matches its before-state.'
            continue
        }
        try {
            if ($action -ceq 'add') {
                [void](Invoke-RecoveryAdapter $Adapter 'RemoveMemberFromUserGroup' @([int]$groupState.id, [int]$memberId))
                Add-RecoveryRollbackItem $result $entry 'removed' '' 'Bridge-added membership removed.'
            } else {
                [void](Invoke-RecoveryAdapter $Adapter 'AddMemberToUserGroup' @([int]$groupState.id, [int]$memberId))
                Add-RecoveryRollbackItem $result $entry 'restored' '' 'Membership restored to its before-state.'
            }
        } catch {
            return (Stop-RecoveryRollback $result $entry 'Membership rollback failed; remaining writes were stopped.')
        }
    }

    foreach ($entry in @($entries | Where-Object { $_.kind -ceq 'vaultUser' } | Sort-Object { [int]$_.sequence } -Descending)) {
        if (-not (Test-RecoveryCreatedIdentity $entry)) {
            Add-RecoveryRollbackItem $result $entry 'retained' '' 'Journal does not mark this vault user as bridge-created.'
            continue
        }
        if (-not (Test-RecoverySpikeIdentity $entry)) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Vault-user journal identity is outside the ZZ_SPIKE_ scope or is unknown.'
            continue
        }
        $userId = Get-RecoveryUserId $entry
        if ($null -eq $userId) { return (Stop-RecoveryRollback $result $entry 'Journaled vault-user ID is missing; rollback stopped.') }
        try {
            $users = @(Invoke-RecoveryAdapter $Adapter 'GetUserAccounts')
        } catch {
            return (Stop-RecoveryRollback $result $entry 'Vault-user state could not be read; rollback stopped.')
        }
        $matches = @($users | Where-Object { (Get-RecoveryId $_) -eq $userId })
        if ($matches.Count -eq 0) {
            Add-RecoveryRollbackItem $result $entry 'alreadyAbsent' 'W_ALREADY_ABSENT' 'Bridge-created vault user is already absent.'
            continue
        }
        if ($matches.Count -ne 1) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Vault user is not uniquely resolvable; it was kept.'
            continue
        }
        if (Test-BridgeDetachedUser $matches[0]) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_NOT_OURS' 'A detached vault user is never rollback-owned.'
            $result.items[$result.items.Count - 1]['detached'] = $true
            $result.items[$result.items.Count - 1]['association'] = $null
            continue
        }
        $plannedLogin = [string](Get-RecoveryField $entry.afterState 'loginName' '')
        $actualLogin = ''
        try {
            $loginAccount = Invoke-BridgeUserLoginRead {
                param($Value, $Id)
                Invoke-RecoveryAdapter $Value 'GetLoginAccountOfUser' @($Id)
            } @($Adapter, [int]$userId) -UserId ([int]$userId)
            if ($null -eq $loginAccount) { throw 'User association is unknown.' }
            if (Test-BridgeDetachedUser $loginAccount) {
                $partial = $true
                Add-RecoveryRollbackItem $result $entry 'kept' 'E_NOT_OURS' 'A detached vault user is never rollback-owned.'
                $result.items[$result.items.Count - 1]['detached'] = $true
                $result.items[$result.items.Count - 1]['association'] = $null
                continue
            }
            $actualLogin = [string](Get-RecoveryField $loginAccount 'AccountName' (Get-RecoveryField $loginAccount 'name' ''))
        } catch {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Vault-user login association could not be verified; it was kept.'
            continue
        }
        if (-not [string]::Equals($actualLogin, $plannedLogin, [StringComparison]::OrdinalIgnoreCase)) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Vault-user login association differs from its journal; it was kept.'
            continue
        }
        $dependency = $null
        try {
            $dependency = Invoke-RecoveryAdapter $Adapter 'GetUserDependencies' @([int]$userId)
        } catch {
            $dependency = $null
        }
        if (-not (Test-RecoveryDependencyClear $dependency @('objects', 'createdObjects', 'memberships', 'references'))) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Vault user has an object or other dependency that could not be ruled out.'
            continue
        }
        $hasRemainingMembership = $false
        try {
            $groupList = @(Invoke-RecoveryAdapter $Adapter 'GetUserGroupList')
            foreach ($groupPair in $groupList) {
                $groupName = [string](Get-RecoveryField $groupPair 'name' (Get-RecoveryField $groupPair 'Name' ''))
                $state = Get-RecoveryGroupState $Adapter $groupList $groupName
                if ($state.status -cne 'unique' -or [int]$userId -in @($state.memberIds)) {
                    $hasRemainingMembership = $true
                    break
                }
            }
        } catch {
            $hasRemainingMembership = $true
        }
        if ($hasRemainingMembership) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Vault user still has a membership or its membership state is unknown.'
            continue
        }
        $journalLogins = @($entries | Where-Object {
            $_.kind -ceq 'login' -and [string]::Equals(
                [string]$_.name, $plannedLogin, [StringComparison]::OrdinalIgnoreCase
            )
        })
        if (@($journalLogins | Where-Object {
            -not (Test-RecoverySpikeIdentity $_) -or
            [string](Get-RecoveryField $_.afterState 'fullName') -cne [string]$entry.name
        }).Count -gt 0) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'The related login journal identity is outside scope, differs, or is unknown.'
            continue
        }
        try {
            $logins = @(Invoke-RecoveryAdapter $Adapter 'GetLoginAccounts')
            $loginMatches = @(Get-RecoveryNameMatches $logins 'AccountName' $plannedLogin)
            if ($loginMatches.Count -eq 0) {
                $loginMatches = @(Get-RecoveryNameMatches $logins 'name' $plannedLogin)
            }
        } catch {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Current login identity could not be read before vault-user removal.'
            continue
        }
        if ($loginMatches.Count -ne 1 -or
            -not (Test-RecoveryLiveSpikeIdentity $loginMatches[0] ([string]$entry.name))) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Current login Full name is unknown, differs from the journal, or is outside scope.'
            continue
        }
        try {
            $loginDependency = Invoke-RecoveryAdapter $Adapter 'GetLoginDependencies' @($plannedLogin)
        } catch {
            $loginDependency = $null
        }
        $linkedUsers = @($users | Where-Object {
            [string]::Equals(
                [string](Get-RecoveryField $_ 'LoginName' (Get-RecoveryField $_ 'loginName' '')),
                $plannedLogin,
                [StringComparison]::OrdinalIgnoreCase
            )
        })
        if ($linkedUsers.Count -ne 1 -or
            -not (Test-RecoveryDependencyClear $loginDependency @('otherVaultUsers', 'otherVaults', 'references'))) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Exclusive login use could not be proved before vault-user removal.'
            continue
        }
        try {
            [void](Invoke-RecoveryAdapter $Adapter 'RemoveUserAccount' @([int]$userId))
            Add-RecoveryRollbackItem $result $entry 'removed' '' 'Bridge-created vault user removed.'
        } catch {
            return (Stop-RecoveryRollback $result $entry 'Vault-user removal failed; remaining writes were stopped.')
        }
    }

    foreach ($entry in @($entries | Where-Object { $_.kind -ceq 'group' } | Sort-Object { [int]$_.sequence } -Descending)) {
        if ($entry.bridgeCreated -ne $true -or $entry.priorAbsence -ne $true -or $entry.rollbackOwned -ne $true) {
            Add-RecoveryRollbackItem $result $entry 'retained' '' 'Journal does not mark this group as bridge-created.'
            continue
        }
        $groupName = [string]$entry.name
        try {
            $groupList = @(Invoke-RecoveryAdapter $Adapter 'GetUserGroupList')
            $groupState = Get-RecoveryGroupState $Adapter $groupList $groupName
        } catch {
            return (Stop-RecoveryRollback $result $entry 'Group state could not be read; rollback stopped.')
        }
        if ($groupState.status -ceq 'absent') {
            Add-RecoveryRollbackItem $result $entry 'alreadyAbsent' 'W_ALREADY_ABSENT' 'Bridge-created group is already absent.'
            continue
        }
        if ($groupState.status -cne 'unique') {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Group is not uniquely resolvable; it was kept.'
            continue
        }
        $expectedGroupId = Get-RecoveryId $entry.afterState @('id', 'vaultId')
        if ($null -ne $expectedGroupId -and [int]$groupState.id -ne [int]$expectedGroupId) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Group identity differs from its journal; it was kept.'
            continue
        }
        $dependency = $null
        try {
            $dependency = Invoke-RecoveryAdapter $Adapter 'GetGroupDependencies' @([int]$groupState.id)
        } catch {
            $dependency = $null
        }
        if ($groupState.memberIds.Count -gt 0 -or
            -not (Test-RecoveryDependencyClear $dependency @('references', 'permissions', 'workflows', 'memberships'))) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Group has an unjournaled member or another dependency.'
            continue
        }
        try {
            [void](Invoke-RecoveryAdapter $Adapter 'RemoveUserGroupAdmin' @([int]$groupState.id))
            Add-RecoveryRollbackItem $result $entry 'removed' '' 'Bridge-created group removed.'
        } catch {
            return (Stop-RecoveryRollback $result $entry 'Group removal failed; remaining writes were stopped.')
        }
    }

    foreach ($entry in @($entries | Where-Object { $_.kind -ceq 'login' } | Sort-Object { [int]$_.sequence } -Descending)) {
        if (-not (Test-RecoveryCreatedIdentity $entry)) {
            Add-RecoveryRollbackItem $result $entry 'retained' '' 'Journal does not mark this login as bridge-created.'
            continue
        }
        if (-not (Test-RecoverySpikeIdentity $entry)) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Login journal Full name is outside the ZZ_SPIKE_ scope or is unknown.'
            continue
        }
        $accountName = [string]$entry.name
        $unrecoveredUsers = @(
            foreach ($userEntry in @($entries | Where-Object { $_.kind -ceq 'vaultUser' })) {
                if (-not [string]::Equals(
                    [string](Get-RecoveryField $userEntry.afterState 'loginName' ''),
                    $accountName, [StringComparison]::OrdinalIgnoreCase)) { continue }
                if (@($result.items | Where-Object {
                    $_.kind -ceq 'vaultUser' -and $_.sequence -eq (Get-RecoverySequence $userEntry) -and
                    $_.status -in @('removed', 'alreadyAbsent')
                }).Count -ne 1) { $userEntry }
            }
        )
        if ($unrecoveredUsers.Count -gt 0) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'A journaled vault user was kept or its removal is unverified.'
            continue
        }
        try {
            $logins = @(Invoke-RecoveryAdapter $Adapter 'GetLoginAccounts')
            $loginMatches = @(Get-RecoveryNameMatches $logins 'AccountName' $accountName)
            if ($loginMatches.Count -eq 0) {
                $loginMatches = @(Get-RecoveryNameMatches $logins 'name' $accountName)
            }
        } catch {
            return (Stop-RecoveryRollback $result $entry 'Login state could not be read; rollback stopped.')
        }
        if ($loginMatches.Count -eq 0) {
            Add-RecoveryRollbackItem $result $entry 'alreadyAbsent' 'W_ALREADY_ABSENT' 'Bridge-created login is already absent.'
            continue
        }
        if ($loginMatches.Count -ne 1) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Login is not uniquely resolvable; it was kept.'
            continue
        }
        if (-not (Test-RecoveryLiveSpikeIdentity $loginMatches[0] ([string]$entry.afterState.fullName))) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Current login Full name is unknown, differs from the journal, or is outside scope.'
            continue
        }
        try {
            $users = @(Invoke-RecoveryAdapter $Adapter 'GetUserAccounts')
        } catch {
            return (Stop-RecoveryRollback $result $entry 'Vault-user state for the login could not be read; rollback stopped.')
        }
        $linkedUsers = @($users | Where-Object {
            [string]::Equals(
                [string](Get-RecoveryField $_ 'LoginName' (Get-RecoveryField $_ 'loginName' '')),
                $accountName,
                [StringComparison]::OrdinalIgnoreCase
            )
        })
        $dependency = $null
        try {
            $dependency = Invoke-RecoveryAdapter $Adapter 'GetLoginDependencies' @($accountName)
        } catch {
            $dependency = $null
        }
        if ($linkedUsers.Count -gt 0 -or
            -not (Test-RecoveryDependencyClear $dependency @('otherVaultUsers', 'otherVaults', 'references'))) {
            $partial = $true
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' 'Login is still used by a vault user or another vault.'
            continue
        }
        try {
            [void](Invoke-RecoveryAdapter $Adapter 'RemoveLoginAccount' @($accountName))
            Add-RecoveryRollbackItem $result $entry 'removed' '' 'Bridge-created login removed by account name.'
        } catch {
            return (Stop-RecoveryRollback $result $entry 'Login removal failed; rollback stopped.')
        }
    }

    $result.ok = -not $partial
    $result.status = if ($partial) { 'partiallyRolledBack' } else { 'rolledBack' }
    return $result
}
