# PRD D62: person rollback, disable by default, delete when bridge-created and validated.
# Deletion order: memberships (removed by the caller and verified here), vault user, login.
# Validation runs after each step. Any failed condition or step falls back to the D61 disable engine.
# The delete gate is closed unless an approved delete-first rollback opens it for one command.

$script:ProvisioningDeleteGateOpen = $false

function Test-ProvisioningDeleteGateOpen {
    return [bool]$script:ProvisioningDeleteGateOpen -and (Test-ProvisioningGuardOpen)
}

function Assert-ProvisioningDeleteGate {
    if (-not (Test-ProvisioningDeleteGateOpen)) {
        throw (New-ProvisioningLiveError 'E_DELETE_GATE_CLOSED' 'Account deletion requires the provisioning guard and an approved delete-first rollback.')
    }
}

function Invoke-ProvisioningDeleteGateScope([bool]$Open, [scriptblock]$Body) {
    if ($Open) { $script:ProvisioningDeleteGateOpen = $true }
    try { return (& $Body) } finally { $script:ProvisioningDeleteGateOpen = $false }
}

function Test-ProvisioningDeletedAbsent($Entry, $Adapter) {
    if (-not (Test-RecoveryCreatedIdentity $Entry) -or -not (Test-RecoverySpikeIdentity $Entry)) { return $false }
    if ($Entry.kind -ceq 'vaultUser') {
        $userId = Get-RecoveryUserId $Entry
        if ($null -eq $userId) { return $false }
        foreach ($user in @(Invoke-RecoveryAdapter $Adapter 'GetUserAccounts')) {
            $id = Get-RecoveryId $user
            if ($null -eq $id) { return $false }
            if ($id -eq $userId) { return $false }
        }
        return $true
    }
    if ($Entry.kind -ceq 'login') {
        $name = [string]$Entry.name
        if ([string]::IsNullOrWhiteSpace($name)) { return $false }
        foreach ($login in @(Invoke-RecoveryAdapter $Adapter 'GetLoginAccounts')) {
            $accountName = Get-RecoveryField $login 'AccountName'
            if ($accountName -isnot [string] -or [string]::IsNullOrWhiteSpace($accountName)) { return $false }
            if ([string]::Equals($accountName, $name, [StringComparison]::OrdinalIgnoreCase)) { return $false }
        }
        return $true
    }
    return $false
}

function Get-ProvisioningDeleteSessionReason($Adapter, [string]$LoginName) {
    # Returns $null when the login has no active session, else a fallback reason.
    $sessions = Invoke-RecoveryAdapter $Adapter 'GetLoginSessions'
    $known = Get-RecoveryField $sessions 'known'
    $names = Get-RecoveryField $sessions 'accountNames'
    if ($known -isnot [bool] -or -not $known -or $names -isnot [array]) { return 'sessionUnknown' }
    foreach ($name in $names) {
        if ([string]::Equals([string]$name, $LoginName, [StringComparison]::OrdinalIgnoreCase)) { return 'sessionActive' }
    }
    return $null
}

function Get-ProvisioningDeleteLoginUse($Adapter, [string]$LoginName, $ExcludedUserId) {
    $use = Invoke-RecoveryAdapter $Adapter 'GetLoginUse' @($LoginName)
    $known = Get-RecoveryField $use 'known'
    $users = Get-RecoveryField $use 'users'
    $target = [string](Get-RecoveryField $use 'targetVaultGuid' '')
    if ($known -isnot [bool] -or -not $known -or $users -isnot [array] -or [string]::IsNullOrWhiteSpace($target)) {
        return 'loginUseUnknown'
    }
    foreach ($user in $users) {
        $id = Get-RecoveryId $user
        $vaultGuid = [string](Get-RecoveryField $user 'vaultGuid' '')
        if ($null -eq $id -or [string]::IsNullOrWhiteSpace($vaultGuid)) { return 'loginUseUnknown' }
        if ($null -ne $ExcludedUserId -and $id -eq $ExcludedUserId -and
            [string]::Equals($vaultGuid, $target, [StringComparison]::OrdinalIgnoreCase)) { continue }
        return 'loginShared'
    }
    return $null
}

function Test-ProvisioningDeleteOperator($Entry, $Operator, [string]$LoginName) {
    if ([string]::Equals($LoginName, [string]$Operator.loginName, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    return $Entry.kind -ceq 'vaultUser' -and (Get-RecoveryUserId $Entry) -eq (Get-RecoveryId $Operator)
}

function Invoke-ProvisioningDeleteFallback($Result, $Entries, $Adapter, [string]$Step, [string]$Reason, [switch]$UserAlreadyHandled) {
    $fallbackAdapter = @{}
    foreach ($key in $Adapter.Keys) { $fallbackAdapter[$key] = $Adapter[$key] }
    if ($Adapter.Contains('RecordCompletion')) {
        # Resolved through the caller's scope (not a module closure) so the bridge's journal checkpoint
        # keeps its own scope; the distinctive names avoid shadowing by the disable engine.
        $d62FallbackRecord = $Adapter['RecordCompletion']
        $d62FallbackDetail = [ordered]@{ failedStep = $Step; reason = $Reason }
        $fallbackAdapter['RecordCompletion'] = {
            param($Entry, [string]$Status)
            $value = if ($Status -ceq 'disabled') { 'disabledFallback' } else { $Status }
            & $d62FallbackRecord $Entry $value $d62FallbackDetail
        }
    }
    $sub = Invoke-ProvisioningDisableRollbackWithAdapter @{ entries = @($Entries) } $fallbackAdapter -UserAlreadyHandled:$UserAlreadyHandled
    foreach ($item in $sub.items) {
        if ($item.status -ceq 'disabled') {
            $item.status = 'disabledFallback'
            $item.message = 'Delete condition or step failed; owned account disabled and verified instead.'
        }
        $item['failedStep'] = $Step
        $item['reason'] = $Reason
        $Result.items.Add($item)
    }
    foreach ($errorValue in $sub.errors) { $Result.errors.Add($errorValue) }
    foreach ($warning in $sub.warnings) { $Result.warnings.Add($warning) }
    return $sub
}

function Complete-ProvisioningDeleteResult($Result) {
    foreach ($status in @('deleted', 'alreadyDeleted', 'disabled', 'alreadyDisabled', 'disabledFallback')) {
        $Result.summary[$status] = @($Result.items | Where-Object status -CEQ $status).Count
    }
    $Result.summary.kept = @($Result.items | Where-Object status -CEQ 'kept').Count
    $Result.ok = $Result.errors.Count -eq 0
    if ($Result.status -cne 'partiallyRolledBack' -or $Result.ok) {
        $Result.status = if ($Result.ok) { 'rolledBack' } else { 'partiallyRolledBack' }
    }
    return $Result
}

function Invoke-ProvisioningDeleteFirstRollbackWithAdapter($Journal, $Adapter) {
    $result = New-RecoveryResult 'rollback'
    $result['operation'] = 'deleteFirst'
    $entries = @(Get-RecoveryJournalEntries $Journal)
    if ($entries.Count -lt 1 -or
        @($entries | Where-Object kind -CEQ 'vaultUser').Count -gt 1 -or
        @($entries | Where-Object kind -CEQ 'login').Count -gt 1 -or
        @($entries | Where-Object { $_.kind -notin @('vaultUser', 'login') }).Count -gt 0) {
        Add-RecoveryItem $result 0 'journal' 'failed' 'E_NOT_OURS' 'Delete-first rollback requires a person journal.'
        return (Complete-ProvisioningDeleteResult $result)
    }
    $required = @('GetUserAccounts', 'GetLoginAccounts', 'GetLoginAccountOfUser', 'GetOperator', 'GetLoginUse',
        'DisableUser', 'DisableLogin', 'DeleteOwnedUser', 'DeleteOwnedLogin', 'GetLoginSessions',
        'GetUserGroupMemberships', 'DeleteFirst')
    if (-not (Test-RecoveryAdapter $Adapter $required)) {
        Add-RecoveryItem $result 0 'adapter' 'failed' 'E_API_READ' 'The delete-first adapter is incomplete.'
        return (Complete-ProvisioningDeleteResult $result)
    }
    if (-not (Test-ProvisioningDeleteGateOpen)) {
        Add-RecoveryItem $result 0 'deleteGate' 'failed' 'E_DELETE_GATE_CLOSED' 'The delete gate is closed; nothing was changed.'
        return (Complete-ProvisioningDeleteResult $result)
    }
    $operator = $null
    try { $operator = Invoke-RecoveryAdapter $Adapter 'GetOperator' } catch { $operator = $null }
    if ((Get-RecoveryField $operator 'known') -isnot [bool] -or (Get-RecoveryField $operator 'known') -cne $true -or
        $null -eq (Get-RecoveryId $operator) -or [string]::IsNullOrWhiteSpace([string]$operator.loginName)) {
        Add-RecoveryItem $result 0 'operator' 'failed' 'E_API_READ' 'Operator protection is incomplete.'
        return (Complete-ProvisioningDeleteResult $result)
    }
    $userEntry = @($entries | Where-Object kind -CEQ 'vaultUser')
    $userEntry = if ($userEntry.Count -eq 1) { $userEntry[0] } else { $null }
    $loginEntry = @($entries | Where-Object kind -CEQ 'login')
    $loginEntry = if ($loginEntry.Count -eq 1) { $loginEntry[0] } else { $null }
    $loginName = if ($null -ne $loginEntry) { [string]$loginEntry.name } else { [string]$userEntry.afterState.loginName }
    $personEntries = @(@($userEntry, $loginEntry) | Where-Object { $null -ne $_ })
    $recordCompletion = $Adapter.Contains('RecordCompletion')

    # A rerun keeps verified earlier deletions and never repeats them.
    $userDeleted = $false
    foreach ($entry in @($personEntries | Where-Object rollbackStatus -CEQ 'deleted')) {
        $absent = $false
        try { $absent = Test-ProvisioningDeletedAbsent $entry $Adapter } catch { $absent = $false }
        if (-not $absent) {
            Add-RecoveryRollbackItem $result $entry 'kept' 'E_READBACK' 'Journal records a deletion that could not be verified.'
            return (Complete-ProvisioningDeleteResult $result)
        }
        Add-RecoveryRollbackItem $result $entry 'alreadyDeleted' '' 'Owned account was already deleted and is absent.'
        if ($entry.kind -ceq 'vaultUser') { $userDeleted = $true; $userEntry = $null }
        if ($entry.kind -ceq 'login') { $loginEntry = $null }
    }
    $personEntries = @(@($userEntry, $loginEntry) | Where-Object { $null -ne $_ })

    # Step 1 and 2: memberships verified absent, then the vault user.
    if ($null -ne $userEntry) {
        $step = 'vaultUser'
        $reason = $null
        $userId = Get-RecoveryUserId $userEntry
        if (-not (Test-RecoveryCreatedIdentity $userEntry) -or -not (Test-RecoverySpikeIdentity $userEntry) -or
            ($null -ne $loginEntry -and (-not (Test-RecoveryCreatedIdentity $loginEntry) -or
                -not (Test-RecoverySpikeIdentity $loginEntry)))) {
            $reason = 'ownership'
        }
        if (-not $reason) {
            try { [void](Get-DisableAccount $userEntry $Adapter) } catch { $reason = 'identity' }
        }
        if (-not $reason -and (Test-ProvisioningDeleteOperator $userEntry $operator $loginName)) { $reason = 'operator' }
        if (-not $reason) {
            $step = 'memberships'
            try {
                $memberships = Invoke-RecoveryAdapter $Adapter 'GetUserGroupMemberships' @([int]$userId)
                $known = Get-RecoveryField $memberships 'known'
                $groupIds = Get-RecoveryField $memberships 'groupIds'
                if ($known -isnot [bool] -or -not $known -or $groupIds -isnot [array]) { $reason = 'membershipUnknown' }
                elseif ($groupIds.Count -ne 0) { $reason = 'membershipRemains' }
            } catch { $reason = 'membershipUnknown' }
        }
        if (-not $reason) {
            $step = 'vaultUser'
            try { $reason = Get-ProvisioningDeleteSessionReason $Adapter $loginName } catch { $reason = 'sessionUnknown' }
        }
        if (-not $reason) {
            try { [void](Invoke-RecoveryAdapter $Adapter 'DeleteOwnedUser' @([int]$userId)) } catch { $reason = 'deleteFailed' }
        }
        if (-not $reason) {
            $absent = $false
            try { $absent = Test-ProvisioningDeletedAbsent $userEntry $Adapter } catch { $absent = $false }
            if (-not $absent) { $reason = 'deleteUnverified' }
        }
        if ($reason) {
            if ($reason -ceq 'ownership') {
                foreach ($entry in $personEntries) {
                    Add-RecoveryRollbackItem $result $entry 'kept' 'E_NOT_OURS' 'Ownership or recorded spike identity is not proven.'
                }
                return (Complete-ProvisioningDeleteResult $result)
            }
            [void](Invoke-ProvisioningDeleteFallback $result $personEntries $Adapter $step $reason)
            return (Complete-ProvisioningDeleteResult $result)
        }
        if ($recordCompletion) {
            try { [void](Invoke-RecoveryAdapter $Adapter 'RecordCompletion' @($userEntry, 'deleted', $null)) } catch {
                Add-RecoveryRollbackItem $result $userEntry 'kept' 'E_IN_USE' 'Journal checkpoint failed after delete; further changes were stopped.'
                $result.status = 'partiallyRolledBack'
                $result.ok = $false
                return $result
            }
        }
        Add-RecoveryRollbackItem $result $userEntry 'deleted' '' 'Owned vault user deleted and verified absent.'
        $userDeleted = $true
    }

    # Step 3: the login, only after the vault user is deleted and verified.
    if ($null -ne $loginEntry) {
        $step = 'login'
        $reason = $null
        if (-not (Test-RecoveryCreatedIdentity $loginEntry) -or -not (Test-RecoverySpikeIdentity $loginEntry)) {
            Add-RecoveryRollbackItem $result $loginEntry 'kept' 'E_NOT_OURS' 'Ownership or recorded spike identity is not proven.'
            return (Complete-ProvisioningDeleteResult $result)
        }
        try { [void](Get-DisableAccount $loginEntry $Adapter) } catch { $reason = 'identity' }
        if (-not $reason -and (Test-ProvisioningDeleteOperator $loginEntry $operator $loginName)) { $reason = 'operator' }
        if (-not $reason) {
            try { $reason = Get-ProvisioningDeleteSessionReason $Adapter $loginName } catch { $reason = 'sessionUnknown' }
        }
        if (-not $reason) {
            try { $reason = Get-ProvisioningDeleteLoginUse $Adapter $loginName $null } catch { $reason = 'loginUseUnknown' }
        }
        if (-not $reason) {
            try { [void](Invoke-RecoveryAdapter $Adapter 'DeleteOwnedLogin' @($loginName)) } catch { $reason = 'deleteFailed' }
        }
        if (-not $reason) {
            $absent = $false
            try { $absent = Test-ProvisioningDeletedAbsent $loginEntry $Adapter } catch { $absent = $false }
            if (-not $absent) { $reason = 'deleteUnverified' }
        }
        if ($reason) {
            [void](Invoke-ProvisioningDeleteFallback $result @($loginEntry) $Adapter $step $reason -UserAlreadyHandled:$userDeleted)
            return (Complete-ProvisioningDeleteResult $result)
        }
        if ($recordCompletion) {
            try { [void](Invoke-RecoveryAdapter $Adapter 'RecordCompletion' @($loginEntry, 'deleted', $null)) } catch {
                Add-RecoveryRollbackItem $result $loginEntry 'kept' 'E_IN_USE' 'Journal checkpoint failed after delete; further changes were stopped.'
                $result.status = 'partiallyRolledBack'
                $result.ok = $false
                return $result
            }
        }
        Add-RecoveryRollbackItem $result $loginEntry 'deleted' '' 'Owned login deleted and verified absent.'
    }
    return (Complete-ProvisioningDeleteResult $result)
}
