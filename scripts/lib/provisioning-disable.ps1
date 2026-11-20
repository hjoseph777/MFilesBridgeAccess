. (Join-Path $PSScriptRoot 'user-association.ps1')
. (Join-Path $PSScriptRoot 'provisioning-delete.ps1')

function Get-DisableAccount($Entry, $Adapter) {
    if ($Entry.kind -ceq 'vaultUser') {
        $matches = [System.Collections.Generic.List[object]]::new()
        $detachedTarget = $false
        foreach ($user in @(Invoke-RecoveryAdapter $Adapter 'GetUserAccounts')) {
            $id = Get-RecoveryId $user
            if ($null -eq $id) { throw 'User inventory identity is unknown.' }
            $login = if (-not (Test-BridgeDetachedUser $user)) {
                Invoke-BridgeUserLoginRead {
                    param($Value, $UserId)
                    Invoke-RecoveryAdapter $Value 'GetLoginAccountOfUser' @($UserId)
                } @($Adapter, $id) -UserId $id
            }
            if (-not (Test-BridgeDetachedUser $user) -and $null -eq $login) { throw 'User association is unknown.' }
            if ((Test-BridgeDetachedUser $user) -or (Test-BridgeDetachedUser $login)) {
                if ($id -eq (Get-RecoveryUserId $Entry)) { $detachedTarget = $true }
                continue
            }
            if (Test-RecoveryLiveSpikeIdentity $login ([string]$Entry.name)) {
                if ([string]::Equals([string]$login.AccountName, [string]$Entry.afterState.loginName,
                    [StringComparison]::OrdinalIgnoreCase)) { $matches.Add($user) }
            }
        }
        if ($matches.Count -ne 1 -or (Get-RecoveryId $matches[0]) -ne (Get-RecoveryUserId $Entry)) {
            $errorValue = [InvalidOperationException]::new('Named user association is missing, ambiguous, or differs from the journal ID.')
            $errorValue.Data['detached'] = $detachedTarget
            throw $errorValue
        }
        return $matches[0]
    }
    $records = @(Invoke-RecoveryAdapter $Adapter 'GetLoginAccounts' | Where-Object {
        [string]::Equals([string]$_.AccountName, [string]$Entry.name, [StringComparison]::OrdinalIgnoreCase)
    })
    if ($records.Count -ne 1 -or
        -not (Test-RecoveryLiveSpikeIdentity $records[0] ([string]$Entry.afterState.fullName))) {
        throw 'Current login identity is missing, ambiguous, or differs.'
    }
    return $records[0]
}

function Invoke-ProvisioningDisableRollbackWithAdapter($Journal, $Adapter, [switch]$UserAlreadyHandled) {
    $result = New-RecoveryResult 'rollback'
    $result.summary['disabled'] = 0
    $result.summary['alreadyDisabled'] = 0
    $entries = @(Get-RecoveryJournalEntries $Journal)
    if ($entries.Count -lt 1 -or
        @($entries | Where-Object kind -CEQ 'vaultUser').Count -gt 1 -or
        @($entries | Where-Object kind -CEQ 'login').Count -gt 1 -or
        @($entries | Where-Object { $_.kind -notin @('vaultUser', 'login') }).Count -gt 0) {
        Add-RecoveryItem $result 0 'journal' 'failed' 'E_NOT_OURS' 'Disable rollback requires a person journal.'
        return $result
    }
    $required = @('GetUserAccounts', 'GetLoginAccounts', 'GetLoginAccountOfUser', 'GetOperator',
        'GetLoginUse', 'DisableUser', 'DisableLogin')
    if (-not (Test-RecoveryAdapter $Adapter $required)) {
        Add-RecoveryItem $result 0 'adapter' 'failed' 'E_API_READ' 'The disable adapter is incomplete.'
        return $result
    }
    $operator = $null
    try { $operator = Invoke-RecoveryAdapter $Adapter 'GetOperator' } catch {
        Add-RecoveryItem $result 0 'operator' 'failed' 'E_API_READ' 'Operator protection could not be read.'
        return $result
    }
    if ((Get-RecoveryField $operator 'known') -cne $true -or
        (Get-RecoveryField $operator 'known') -isnot [bool] -or
        $null -eq (Get-RecoveryId $operator) -or [string]::IsNullOrWhiteSpace([string]$operator.loginName)) {
        Add-RecoveryItem $result 0 'operator' 'failed' 'E_API_READ' 'Operator protection is incomplete.'
        return $result
    }
    # D62 fallback: the vault user was already deleted and verified, so only the login is disabled here.
    $userDone = $UserAlreadyHandled.IsPresent
    foreach ($kind in @('vaultUser', 'login')) {
        foreach ($entry in @($entries | Where-Object { $_.kind -ceq $kind })) {
            if (-not (Test-RecoveryCreatedIdentity $entry) -or -not (Test-RecoverySpikeIdentity $entry)) {
                Add-RecoveryRollbackItem $result $entry 'kept' 'E_NOT_OURS' 'Ownership or recorded spike identity is not proven.'
                continue
            }
            try {
                $reason = 'identityUnknown'
                $account = Get-DisableAccount $entry $Adapter
                $loginName = if ($kind -ceq 'login') { [string]$entry.name } else { [string]$entry.afterState.loginName }
                if ([string]::Equals($loginName, [string]$operator.loginName, [StringComparison]::OrdinalIgnoreCase) -or
                    ($kind -ceq 'vaultUser' -and (Get-RecoveryUserId $entry) -eq (Get-RecoveryId $operator))) {
                    throw 'Operator accounts are protected.'
                }
                $enabled = Get-RecoveryField $account 'Enabled'
                if ($enabled -isnot [bool]) { throw 'Enabled state is unknown.' }
                if ($kind -ceq 'login' -and -not $userDone) { throw 'User disable is not verified.' }
                if (-not $enabled) {
                    if ($Adapter.Contains('RecordCompletion')) {
                        $reason = 'journalWriteFailed'
                        [void](Invoke-RecoveryAdapter $Adapter 'RecordCompletion' @($entry, 'alreadyDisabled'))
                    }
                    Add-RecoveryRollbackItem $result $entry 'alreadyDisabled' '' 'Owned account is already disabled.'
                    $result.warnings.Add([ordered]@{ code = 'W_ALREADY_DISABLED'; message = 'Owned account is already disabled.' })
                    if ($kind -ceq 'vaultUser') { $userDone = $true }
                    continue
                }
                if ($kind -ceq 'login') {
                    $reason = 'loginUseUnknown'
                    $use = Invoke-RecoveryAdapter $Adapter 'GetLoginUse' @($loginName)
                    if (-not (Test-RecoveryDependencyClear $use @('otherEnabledUsers'))) {
                        if ((Get-RecoveryField $use 'known') -eq $true -and
                            @(Get-RecoveryField $use 'otherEnabledUsers' @()).Count -gt 0) { $reason = 'otherEnabledVaultUser' }
                        throw 'Another enabled vault user uses the login, or login use is unknown.'
                    }
                }
                $method = if ($kind -ceq 'vaultUser') { 'DisableUser' } else { 'DisableLogin' }
                $reason = 'writeOrReadbackUnverified'
                [void](Invoke-RecoveryAdapter $Adapter $method @($account))
                $after = Get-DisableAccount $entry $Adapter
                $afterEnabled = Get-RecoveryField $after 'Enabled'
                if ($afterEnabled -isnot [bool] -or $afterEnabled) { throw 'Disabled state was not verified.' }
                if ($Adapter.Contains('RecordCompletion')) {
                    $reason = 'journalWriteFailed'
                    [void](Invoke-RecoveryAdapter $Adapter 'RecordCompletion' @($entry, 'disabled'))
                }
                Add-RecoveryRollbackItem $result $entry 'disabled' '' 'Owned account disabled and verified.'
                if ($kind -ceq 'vaultUser') { $userDone = $true }
            } catch {
                $message = switch ($reason) {
                    'otherEnabledVaultUser' { 'Login stays enabled because another enabled vault user uses it.' }
                    'loginUseUnknown' { 'Login stays enabled because other-vault use is unknown or unreadable.' }
                    'writeOrReadbackUnverified' { 'Account modification or readback failed; the saved state is unverified.' }
                    'journalWriteFailed' { 'Journal checkpoint failed after disable; further changes were stopped.' }
                    default { 'Ownership, current identity, state, or operator protection could not be verified.' }
                }
                Add-RecoveryRollbackItem $result $entry 'kept' 'E_IN_USE' $message
                if ($_.Exception.Data['detached'] -eq $true) {
                    $result.items[$result.items.Count - 1]['detached'] = $true
                    $result.items[$result.items.Count - 1]['association'] = $null
                }
                if ($reason -eq 'journalWriteFailed') {
                    $result.status = 'partiallyRolledBack'
                    return $result
                }
            }
        }
    }
    $result.summary['disabled'] = @($result.items | Where-Object status -CEQ 'disabled').Count
    $result.summary['alreadyDisabled'] = @($result.items | Where-Object status -CEQ 'alreadyDisabled').Count
    $result.ok = $result.errors.Count -eq 0
    $result.status = if ($result.ok) { 'rolledBack' } else { 'partiallyRolledBack' }
    return $result
}

function Invoke-ProvisioningDisabledReadbackWithAdapter($Journal, $Adapter) {
    $result = New-RecoveryResult 'readback'
    foreach ($entry in @(Get-RecoveryJournalEntries $Journal)) {
        if ($entry.rollbackStatus -ceq 'deleted') {
            $absent = $false
            try { $absent = Test-ProvisioningDeletedAbsent $entry $Adapter } catch { $absent = $false }
            if ($absent) {
                Add-RecoveryItem $result (Get-RecoverySequence $entry) $entry.kind 'matched' '' 'Owned account is absent (deleted under D62).'
            } else {
                Add-RecoveryItem $result (Get-RecoverySequence $entry) $entry.kind 'mismatched' 'E_READBACK' 'Deleted owned account is still present or could not be verified.'
            }
            continue
        }
        try {
            $account = Get-DisableAccount $entry $Adapter
            if (-not (Test-RecoveryCreatedIdentity $entry) -or -not (Test-RecoverySpikeIdentity $entry) -or
                $entry.rollbackStatus -cnotin @('disabled', 'alreadyDisabled', 'disabledFallback')) { throw 'Disable completion is missing.' }
            $enabled = Get-RecoveryField $account 'Enabled'
            if ($enabled -isnot [bool] -or $enabled) { throw 'Disabled state differs.' }
            Add-RecoveryItem $result (Get-RecoverySequence $entry) $entry.kind 'matched' '' 'Owned account exists and is disabled.'
        } catch {
            Add-RecoveryItem $result (Get-RecoverySequence $entry) $entry.kind 'mismatched' 'E_READBACK' 'Owned disabled account could not be verified.'
            if ($_.Exception.Data['detached'] -eq $true) {
                $result.items[$result.items.Count - 1]['detached'] = $true
                $result.items[$result.items.Count - 1]['association'] = $null
            }
        }
    }
    $result.ok = $result.summary.mismatched -eq 0
    $result.status = if ($result.ok) { 'matched' } else { 'mismatched' }
    return $result
}

function Compare-ProvisioningDisabledEvidence($Before, $After, $Journal) {
    if ((Get-RecoveryField $Journal 'provisioningProfile') -ceq 'PersonGroup') {
        return (Compare-PersonGroupEvidence $Before $After $Journal)
    }
    $beforeValue = New-ProvisioningEvidence $Before
    $afterValue = New-ProvisioningEvidence $After
    $remaining = $afterValue | ConvertTo-Json -Depth 50 | ConvertFrom-Json -AsHashtable
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in @(Get-RecoveryJournalEntries $Journal)) {
        $field = if ($entry.kind -ceq 'vaultUser') { 'users' } else { 'loginAccounts' }
        $key = if ($field -ceq 'users') { 'name' } else { 'fullName' }
        $name = if ($field -ceq 'users') { [string]$entry.name } else { [string]$entry.afterState.fullName }
        $matches = @($afterValue[$field] | Where-Object { $_[$key] -ceq $name })
        $prior = @($beforeValue[$field] | Where-Object { $_[$key] -ceq $name })
        if ($entry.rollbackStatus -ceq 'deleted') {
            $deleted = (Test-RecoveryCreatedIdentity $entry) -and (Test-RecoverySpikeIdentity $entry) -and
                $prior.Count -eq 0 -and $matches.Count -eq 0
            $items.Add([ordered]@{
                kind = $entry.kind
                status = if ($deleted) { 'deletedByBridge' } else { 'different' }
                outcome = 'deleted'
                changed = $true
            })
            continue
        }
        $owned = (Test-RecoveryCreatedIdentity $entry) -and (Test-RecoverySpikeIdentity $entry) -and
            $prior.Count -eq 0 -and $matches.Count -eq 1 -and -not (Test-BridgeDetachedUser $matches[0])
        $valid = $false
        if ($owned) {
            $record = if ($field -ceq 'users') {
                [ordered]@{ name = $name; disabled = $true }
            } else {
                [ordered]@{
                    fullName = $name
                    emailAddress = [string](Get-RecoveryField $entry.afterState 'emailAddress' '')
                    licenseType = [string](Get-RecoveryField $entry.afterState 'licenseType' '')
                    disabled = $true
                }
            }
            $valid = $entry.rollbackStatus -cin @('disabled', 'alreadyDisabled', 'disabledFallback') -and
                (ConvertTo-Json -InputObject $record -Compress) -ceq
                (ConvertTo-Json -InputObject $matches[0] -Compress)
            $remaining[$field] = @($remaining[$field] | Where-Object { $_[$key] -cne $name })
        }
        $items.Add([ordered]@{
            kind = $entry.kind
            status = if ($valid) { 'disabledByBridge' } else { 'different' }
            outcome = Get-RecoveryField $entry 'rollbackStatus' ''
            changed = $entry.rollbackStatus -cin @('disabled', 'disabledFallback')
        })
    }
    $comparison = Compare-ProvisioningEvidence $beforeValue $remaining
    $items.Add([ordered]@{ kind = 'preExisting'; status = if ($comparison.different -eq 0) { 'matched' } else { 'different' } })
    return [ordered]@{
        matched = @($items | Where-Object status -CNE 'different').Count
        different = @($items | Where-Object status -CEQ 'different').Count
        items = @($items)
    }
}
