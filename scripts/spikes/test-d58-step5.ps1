$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required.'
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$recoveryPath = Join-Path $repoRoot 'scripts\lib\provisioning-recovery.ps1'
$applyPath = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$failures = [System.Collections.Generic.List[string]]::new()
. $recoveryPath

function Assert-Condition([string]$Label, [bool]$Condition) {
    if ($Condition) {
        Write-Output "PASS: $Label"
    } else {
        $failures.Add($Label)
    }
}

function Get-TestIdentifier([string]$Name) {
    $parts = @($Name -split '\s+' | Where-Object { $_ -ne '' })
    if ($parts.Count -lt 2) { return '' }
    return ("{0}{1}" -f $parts[0].Substring(0, 1), $parts[-1].Substring(0, 1)).ToLowerInvariant()
}

function New-JournalEntry([int]$Sequence, [string]$Kind, [string]$Name, [string]$Action,
    [bool]$BridgeCreated, [bool]$PriorAbsence, [bool]$RollbackOwned, $BeforeState, $AfterState) {
    return [ordered]@{
        sequence = $Sequence
        kind = $Kind
        key = $Name
        name = $Name
        action = $Action
        bridgeCreated = $BridgeCreated
        priorAbsence = $PriorAbsence
        rollbackOwned = $RollbackOwned
        beforeState = $BeforeState
        afterState = $AfterState
    }
}

function New-FullJournal {
    $alex = 'ZZ_SPIKE_Alex Kline'
    $bill = 'ZZ_SPIKE_Bill Rowan'
    $casey = 'ZZ_SPIKE_Casey Morgan'
    $alexLogin = Get-TestIdentifier $alex
    $billLogin = Get-TestIdentifier $bill
    $entries = @(
        (New-JournalEntry 1 'group' 'ZZ_SPIKE_New Team' 'create' $true $true $true `
            ([ordered]@{ exists = $false; memberIds = @() }) `
            ([ordered]@{ exists = $true; id = 901; name = 'ZZ_SPIKE_New Team'; memberIds = @() })),
        (New-JournalEntry 2 'group' 'ZZ_SPIKE_Existing Team' 'skip' $false $false $false `
            ([ordered]@{ exists = $true; id = 902; name = 'ZZ_SPIKE_Existing Team'; memberIds = @(602, 603) }) `
            ([ordered]@{ exists = $true; id = 902; name = 'ZZ_SPIKE_Existing Team'; memberIds = @(602, 603) })),
        (New-JournalEntry 3 'login' $alexLogin 'create' $true $true $true `
            ([ordered]@{ exists = $false }) `
            ([ordered]@{ exists = $true; identifier = $alexLogin; fullName = $alex })),
        (New-JournalEntry 4 'login' $billLogin 'skip' $false $false $false `
            ([ordered]@{ exists = $true; identifier = $billLogin; fullName = $bill }) `
            ([ordered]@{ exists = $true; identifier = $billLogin; fullName = $bill })),
        (New-JournalEntry 5 'vaultUser' $alex 'create' $true $true $true `
            ([ordered]@{ exists = $false; loginName = $alexLogin }) `
            ([ordered]@{ exists = $true; id = 701; loginName = $alexLogin })),
        (New-JournalEntry 6 'vaultUser' $bill 'skip' $false $false $false `
            ([ordered]@{ exists = $true; id = 602; loginName = $billLogin }) `
            ([ordered]@{ exists = $true; id = 602; loginName = $billLogin })),
        (New-JournalEntry 7 'membership' 'ZZ_SPIKE_New Team/Alex' 'add' $true $true $true `
            ([ordered]@{ member = $false; group = 'ZZ_SPIKE_New Team'; groupId = 901; memberId = 701 }) `
            ([ordered]@{ member = $true; group = 'ZZ_SPIKE_New Team'; groupId = 901; memberId = 701 })),
        (New-JournalEntry 8 'membership' 'ZZ_SPIKE_Existing Team/Casey' 'remove' $false $false $true `
            ([ordered]@{ member = $true; group = 'ZZ_SPIKE_Existing Team'; groupId = 902; memberId = 603 }) `
            ([ordered]@{ member = $false; group = 'ZZ_SPIKE_Existing Team'; groupId = 902; memberId = 603 })),
        (New-JournalEntry 9 'membership' 'ZZ_SPIKE_Existing Team/Bill' 'retain' $false $false $false `
            ([ordered]@{ member = $true; group = 'ZZ_SPIKE_Existing Team'; groupId = 902; memberId = 602 }) `
            ([ordered]@{ member = $true; group = 'ZZ_SPIKE_Existing Team'; groupId = 902; memberId = 602 }))
    )
    return [ordered]@{ planId = 'ZZ_SPIKE_D58_STEP5'; status = 'complete'; entries = $entries }
}

function New-FullState {
    $alex = 'ZZ_SPIKE_Alex Kline'
    $bill = 'ZZ_SPIKE_Bill Rowan'
    $casey = 'ZZ_SPIKE_Casey Morgan'
    $alexLogin = Get-TestIdentifier $alex
    $billLogin = Get-TestIdentifier $bill
    return [ordered]@{
        logins = @(
            [ordered]@{ AccountName = $alexLogin; FullName = $alex },
            [ordered]@{ AccountName = $billLogin; FullName = $bill }
        )
        users = @(
            [ordered]@{ ID = 701; LoginName = $alexLogin },
            [ordered]@{ ID = 602; LoginName = $billLogin },
            [ordered]@{ ID = 603; LoginName = (Get-TestIdentifier $casey) }
        )
        groups = @(
            [ordered]@{ id = 901; name = 'ZZ_SPIKE_New Team'; memberIds = @(701) },
            [ordered]@{ id = 902; name = 'ZZ_SPIKE_Existing Team'; memberIds = @(602) }
        )
        userDependencies = @{}
        groupDependencies = @{}
        loginDependencies = @{}
    }
}

function New-RecoveryAdapter($StateBox, $CallBox, [string]$FailMethod = '') {
    $getLogins = {
        return @($StateBox.value.logins)
    }.GetNewClosure()
    $getUsers = {
        return @($StateBox.value.users)
    }.GetNewClosure()
    $getGroups = {
        return @($StateBox.value.groups | ForEach-Object {
            [ordered]@{ id = [int]$_.id; name = [string]$_.name }
        })
    }.GetNewClosure()
    $getGroupAdmin = {
        param($GroupId)
        $group = @($StateBox.value.groups | Where-Object { [int]$_.id -eq [int]$GroupId })
        if ($group.Count -ne 1) { return $null }
        return [ordered]@{
            UserGroup = [ordered]@{
                ID = [int]$group[0].id
                Name = [string]$group[0].name
                Members = @($group[0].memberIds)
            }
        }
    }.GetNewClosure()
    $getLoginOfUser = {
        param($UserId)
        $user = @($StateBox.value.users | Where-Object { [int]$_.ID -eq [int]$UserId })
        if ($user.Count -ne 1) { return $null }
        return [ordered]@{ AccountName = [string]$user[0].LoginName }
    }.GetNewClosure()
    $getUserDependencies = {
        param($UserId)
        $key = [string]$UserId
        if ($StateBox.value.userDependencies.ContainsKey($key)) { return $StateBox.value.userDependencies[$key] }
        return [ordered]@{ known = $true; objects = @(); createdObjects = @(); memberships = @(); references = @() }
    }.GetNewClosure()
    $getGroupDependencies = {
        param($GroupId)
        $key = [string]$GroupId
        if ($StateBox.value.groupDependencies.ContainsKey($key)) { return $StateBox.value.groupDependencies[$key] }
        return [ordered]@{ known = $true; references = @(); permissions = @(); workflows = @(); memberships = @() }
    }.GetNewClosure()
    $getLoginDependencies = {
        param($AccountName)
        if ($StateBox.value.loginDependencies.ContainsKey([string]$AccountName)) {
            return $StateBox.value.loginDependencies[[string]$AccountName]
        }
        return [ordered]@{ known = $true; otherVaultUsers = @(); otherVaults = @(); references = @() }
    }.GetNewClosure()
    $removeMember = {
        param($GroupId, $MemberId)
        $CallBox.value.Add([ordered]@{ method = 'RemoveMemberFromUserGroup'; arguments = @([int]$GroupId, [int]$MemberId) })
        $group = @($StateBox.value.groups | Where-Object { [int]$_.id -eq [int]$GroupId })
        if ($group.Count -ne 1) { throw 'Mock group missing.' }
        $group[0].memberIds = @($group[0].memberIds | Where-Object { [int]$_ -ne [int]$MemberId })
    }.GetNewClosure()
    $addMember = {
        param($GroupId, $MemberId)
        $CallBox.value.Add([ordered]@{ method = 'AddMemberToUserGroup'; arguments = @([int]$GroupId, [int]$MemberId) })
        $group = @($StateBox.value.groups | Where-Object { [int]$_.id -eq [int]$GroupId })
        if ($group.Count -ne 1) { throw 'Mock group missing.' }
        if ([int]$MemberId -notin @($group[0].memberIds)) {
            $group[0].memberIds = @($group[0].memberIds) + @([int]$MemberId)
        }
    }.GetNewClosure()
    $removeUser = {
        param($UserId)
        $CallBox.value.Add([ordered]@{ method = 'RemoveUserAccount'; arguments = @([int]$UserId) })
        if ($FailMethod -ceq 'RemoveUserAccount') { throw 'Mock operation failed.' }
        $StateBox.value.users = @($StateBox.value.users | Where-Object { [int]$_.ID -ne [int]$UserId })
    }.GetNewClosure()
    $removeGroup = {
        param($GroupId)
        $CallBox.value.Add([ordered]@{ method = 'RemoveUserGroupAdmin'; arguments = @([int]$GroupId) })
        if ($FailMethod -ceq 'RemoveUserGroupAdmin') { throw 'Mock operation failed.' }
        $StateBox.value.groups = @($StateBox.value.groups | Where-Object { [int]$_.id -ne [int]$GroupId })
    }.GetNewClosure()
    $removeLogin = {
        param($AccountName)
        $CallBox.value.Add([ordered]@{ method = 'RemoveLoginAccount'; arguments = @([string]$AccountName) })
        if ($FailMethod -ceq 'RemoveLoginAccount') { throw 'Mock operation failed.' }
        $StateBox.value.logins = @($StateBox.value.logins | Where-Object {
            -not [string]::Equals([string]$_.AccountName, [string]$AccountName, [StringComparison]::OrdinalIgnoreCase)
        })
    }.GetNewClosure()
    return @{
        GetLoginAccounts = $getLogins
        GetUserAccounts = $getUsers
        GetUserGroupList = $getGroups
        GetUserGroupAdmin = $getGroupAdmin
        GetLoginAccountOfUser = $getLoginOfUser
        GetUserDependencies = $getUserDependencies
        GetGroupDependencies = $getGroupDependencies
        GetLoginDependencies = $getLoginDependencies
        RemoveMemberFromUserGroup = $removeMember
        AddMemberToUserGroup = $addMember
        RemoveUserAccount = $removeUser
        RemoveUserGroupAdmin = $removeGroup
        RemoveLoginAccount = $removeLogin
    }
}

function New-DependencyJournal {
    $nameA = 'ZZ_SPIKE_Avery Quinn'
    $nameB = 'ZZ_SPIKE_Bailey Rivera'
    $loginA = Get-TestIdentifier $nameA
    $loginB = Get-TestIdentifier $nameB
    $entries = @(
        (New-JournalEntry 1 'group' 'ZZ_SPIKE_Dependency Team' 'create' $true $true $true `
            ([ordered]@{ exists = $false; memberIds = @() }) `
            ([ordered]@{ exists = $true; id = 710; name = 'ZZ_SPIKE_Dependency Team'; memberIds = @() })),
        (New-JournalEntry 2 'login' $loginA 'create' $true $true $true ([ordered]@{ exists = $false }) `
            ([ordered]@{ exists = $true; identifier = $loginA; fullName = $nameA })),
        (New-JournalEntry 3 'login' $loginB 'create' $true $true $true ([ordered]@{ exists = $false }) `
            ([ordered]@{ exists = $true; identifier = $loginB; fullName = $nameB })),
        (New-JournalEntry 4 'vaultUser' $nameA 'create' $true $true $true ([ordered]@{ exists = $false }) `
            ([ordered]@{ exists = $true; id = 811; loginName = $loginA })),
        (New-JournalEntry 5 'vaultUser' $nameB 'create' $true $true $true ([ordered]@{ exists = $false }) `
            ([ordered]@{ exists = $true; id = 812; loginName = $loginB })),
        (New-JournalEntry 6 'membership' 'ZZ_SPIKE_Dependency Team/Avery' 'add' $true $true $true `
            ([ordered]@{ member = $false; group = 'ZZ_SPIKE_Dependency Team'; groupId = 710; memberId = 811 }) `
            ([ordered]@{ member = $true; group = 'ZZ_SPIKE_Dependency Team'; groupId = 710; memberId = 811 })),
        (New-JournalEntry 7 'membership' 'ZZ_SPIKE_Dependency Team/Bailey' 'add' $true $true $true `
            ([ordered]@{ member = $false; group = 'ZZ_SPIKE_Dependency Team'; groupId = 710; memberId = 812 }) `
            ([ordered]@{ member = $true; group = 'ZZ_SPIKE_Dependency Team'; groupId = 710; memberId = 812 }))
    )
    return [ordered]@{ planId = 'ZZ_SPIKE_D58_DEPENDENCIES'; status = 'complete'; entries = $entries }
}

try {
    $journal = New-FullJournal
    $stateBox = [pscustomobject]@{ value = New-FullState }
    $calls = [pscustomobject]@{ value = [System.Collections.Generic.List[object]]::new() }
    $adapter = New-RecoveryAdapter $stateBox $calls
    $readback = Invoke-ProvisioningReadbackWithAdapter $journal $adapter
    Assert-Condition 'clean journal readback matches groups, logins, users, associations, and memberships' (
        $readback.ok -and $readback.status -ceq 'matched' -and $readback.summary.mismatched -eq 0 -and
        $readback.summary.matched -ge $journal.entries.Count
    )

    $stateBox.value.groups[0].memberIds = @()
    $changedReadback = Invoke-ProvisioningReadbackWithAdapter $journal $adapter
    Assert-Condition 'hand-made membership removal is reported as a mismatch' (
        -not $changedReadback.ok -and @($changedReadback.items | Where-Object {
            $_.kind -ceq 'membership' -and $_.status -ceq 'mismatched'
        }).Count -gt 0
    )

    $stateBox = [pscustomobject]@{ value = New-FullState }
    $calls = [pscustomobject]@{ value = [System.Collections.Generic.List[object]]::new() }
    $adapter = New-RecoveryAdapter $stateBox $calls
    $rollback = Invoke-ProvisioningRollbackWithAdapter $journal $adapter
    $callOrder = @($calls.value | ForEach-Object { $_.method }) -join ','
    $remainingExistingGroup = @($stateBox.value.groups | Where-Object { $_.name -ceq 'ZZ_SPIKE_Existing Team' })[0]
    Assert-Condition 'clean rollback follows membership, vault-user, group, then login order' (
        $rollback.ok -and $rollback.status -ceq 'rolledBack' -and
        $callOrder -ceq 'AddMemberToUserGroup,RemoveMemberFromUserGroup,RemoveUserAccount,RemoveUserGroupAdmin,RemoveLoginAccount'
    )
    Assert-Condition 'rollback retains pre-existing login, vault user, group, and untouched members' (
        @($stateBox.value.logins | Where-Object { $_.AccountName -ceq (Get-TestIdentifier 'ZZ_SPIKE_Bill Rowan') }).Count -eq 1 -and
        @($stateBox.value.users | Where-Object { [int]$_.ID -eq 602 }).Count -eq 1 -and
        @($stateBox.value.groups | Where-Object { $_.name -ceq 'ZZ_SPIKE_Existing Team' }).Count -eq 1 -and
        $remainingExistingGroup.memberIds.Count -eq 2
    )
    $loginRemovalCall = @($calls.value | Where-Object { $_.method -ceq 'RemoveLoginAccount' })[0]
    Assert-Condition 'login rollback receives only the account name and never a credential' (
        $null -ne $loginRemovalCall -and @($loginRemovalCall.arguments).Count -eq 1 -and
        $loginRemovalCall.arguments[0] -ceq (Get-TestIdentifier 'ZZ_SPIKE_Alex Kline')
    )

    $dependencyJournal = New-DependencyJournal
    $dependencyState = [ordered]@{
        logins = @(
            [ordered]@{ AccountName = (Get-TestIdentifier 'ZZ_SPIKE_Avery Quinn'); FullName = 'ZZ_SPIKE_Avery Quinn' },
            [ordered]@{ AccountName = (Get-TestIdentifier 'ZZ_SPIKE_Bailey Rivera'); FullName = 'ZZ_SPIKE_Bailey Rivera' }
        )
        users = @(
            [ordered]@{ ID = 811; LoginName = (Get-TestIdentifier 'ZZ_SPIKE_Avery Quinn') },
            [ordered]@{ ID = 812; LoginName = (Get-TestIdentifier 'ZZ_SPIKE_Bailey Rivera') }
        )
        groups = @([ordered]@{ id = 710; name = 'ZZ_SPIKE_Dependency Team'; memberIds = @(811, 812, 999) })
        userDependencies = @{
            '811' = [ordered]@{ known = $true; objects = @('ZZ_SPIKE_Object'); createdObjects = @('ZZ_SPIKE_Object'); memberships = @(); references = @() }
        }
        groupDependencies = @{}
        loginDependencies = @{}
    }
    $stateBox = [pscustomobject]@{ value = $dependencyState }
    $calls = [pscustomobject]@{ value = [System.Collections.Generic.List[object]]::new() }
    $adapter = New-RecoveryAdapter $stateBox $calls
    $dependencyRollback = Invoke-ProvisioningRollbackWithAdapter $dependencyJournal $adapter
    Assert-Condition 'E_IN_USE keeps dependent user and extra hand-added group membership while rolling back the rest' (
        $dependencyRollback.status -ceq 'partiallyRolledBack' -and
        @($dependencyRollback.errors | Where-Object { $_.code -ceq 'E_IN_USE' }).Count -ge 3 -and
        @($stateBox.value.users | Where-Object { [int]$_.ID -eq 811 }).Count -eq 1 -and
        @($stateBox.value.users | Where-Object { [int]$_.ID -eq 812 }).Count -eq 0 -and
        @($stateBox.value.logins | Where-Object { $_.AccountName -ceq (Get-TestIdentifier 'ZZ_SPIKE_Bailey Rivera') }).Count -eq 0 -and
        @($stateBox.value.groups[0].memberIds | Where-Object { [int]$_ -eq 999 }).Count -eq 1
    )

    $crossVaultName = 'ZZ_SPIKE_Charlie Delta'
    $crossVaultLogin = Get-TestIdentifier $crossVaultName
    $crossVaultJournal = [ordered]@{
        entries = @(
            (New-JournalEntry 1 'login' $crossVaultLogin 'create' $true $true $true `
                ([ordered]@{ exists = $false }) ([ordered]@{ exists = $true; identifier = $crossVaultLogin; fullName = $crossVaultName }))
        )
    }
    $crossVaultState = [ordered]@{
        logins = @([ordered]@{ AccountName = $crossVaultLogin; FullName = $crossVaultName })
        users = @()
        groups = @()
        userDependencies = @{}
        groupDependencies = @{}
        loginDependencies = @{
            $crossVaultLogin = [ordered]@{ known = $true; otherVaultUsers = @(77); otherVaults = @('ZZ_SPIKE_Other Vault'); references = @() }
        }
    }
    $stateBox = [pscustomobject]@{ value = $crossVaultState }
    $calls = [pscustomobject]@{ value = [System.Collections.Generic.List[object]]::new() }
    $adapter = New-RecoveryAdapter $stateBox $calls
    $crossVaultRollback = Invoke-ProvisioningRollbackWithAdapter $crossVaultJournal $adapter
    Assert-Condition 'login used by another vault is kept with E_IN_USE' (
        $crossVaultRollback.status -ceq 'partiallyRolledBack' -and
        @($crossVaultRollback.errors | Where-Object { $_.code -ceq 'E_IN_USE' }).Count -eq 1 -and
        @($calls.value | Where-Object { $_.method -ceq 'RemoveLoginAccount' }).Count -eq 0
    )

    $replacementState = New-FullState
    $replacementState.groups[0].id = 990
    $stateBox = [pscustomobject]@{ value = $replacementState }
    $calls = [pscustomobject]@{ value = [System.Collections.Generic.List[object]]::new() }
    $adapter = New-RecoveryAdapter $stateBox $calls
    $replacementRollback = Invoke-ProvisioningRollbackWithAdapter $journal $adapter
    Assert-Condition 'rollback keeps a same-name replacement group whose ID differs from the journal' (
        $replacementRollback.status -ceq 'partiallyRolledBack' -and
        @($replacementRollback.errors | Where-Object { $_.code -ceq 'E_IN_USE' }).Count -gt 0 -and
        @($stateBox.value.groups | Where-Object { [int]$_.id -eq 990 }).Count -eq 1 -and
        @($calls.value | Where-Object {
            $_.method -in @('RemoveMemberFromUserGroup', 'RemoveUserGroupAdmin') -and
            [int]$_.arguments[0] -eq 990
        }).Count -eq 0
    )

    $absentState = New-FullState
    $absentState.logins = @($absentState.logins | Where-Object { $_.AccountName -cne (Get-TestIdentifier 'ZZ_SPIKE_Alex Kline') })
    $absentState.users = @($absentState.users | Where-Object { [int]$_.ID -ne 701 })
    $absentState.groups = @($absentState.groups | Where-Object { $_.name -cne 'ZZ_SPIKE_New Team' })
    $absentState.groups[0].memberIds = @(602)
    $stateBox = [pscustomobject]@{ value = $absentState }
    $calls = [pscustomobject]@{ value = [System.Collections.Generic.List[object]]::new() }
    $adapter = New-RecoveryAdapter $stateBox $calls
    $absentRollback = Invoke-ProvisioningRollbackWithAdapter $journal $adapter
    Assert-Condition 'already-absent journal objects return W_ALREADY_ABSENT' (
        @($absentRollback.warnings | Where-Object { $_.code -ceq 'W_ALREADY_ABSENT' }).Count -ge 3 -and
        $absentRollback.status -ceq 'rolledBack'
    )

    $stateBox = [pscustomobject]@{ value = New-FullState }
    $calls = [pscustomobject]@{ value = [System.Collections.Generic.List[object]]::new() }
    $adapter = New-RecoveryAdapter $stateBox $calls 'RemoveUserGroupAdmin'
    $partialRollback = Invoke-ProvisioningRollbackWithAdapter $journal $adapter
    Assert-Condition 'unexpected midpoint error stops writes and marks partial rollback' (
        -not $partialRollback.ok -and $partialRollback.status -ceq 'partiallyRolledBack' -and
        @($partialRollback.errors | Where-Object { $_.code -ceq 'E_ROLLBACK_FAILED' }).Count -eq 1 -and
        @($calls.value | Where-Object { $_.method -ceq 'RemoveLoginAccount' }).Count -eq 0
    )

    $identifier = Get-TestIdentifier 'ZZ_SPIKE_Alex Kline'
    $demoValue = Get-TestIdentifier 'ZZ_SPIKE_Alex Kline'
    $readbackText = $readback | ConvertTo-Json -Depth 20 -Compress
    $rollbackText = $rollback | ConvertTo-Json -Depth 20 -Compress
    $journalText = $journal | ConvertTo-Json -Depth 20 -Compress
    Assert-Condition 'readback and rollback outputs contain no temporary value or password field' (
        -not $readbackText.Contains($demoValue) -and -not $rollbackText.Contains($demoValue) -and
        $readbackText -notmatch '(?i)"(password|temporaryValue|temporaryPassword)"' -and
        $rollbackText -notmatch '(?i)"(password|temporaryValue|temporaryPassword)"'
    )
    Assert-Condition 'journal has no password or temporary-value field' (
        $journalText -notmatch '(?i)"(password|temporaryValue|temporaryPassword)"' -and
        $journalText.Contains($identifier)
    )

    $applyTokens = $null
    $applyErrors = $null
    $applyAst = [System.Management.Automation.Language.Parser]::ParseFile($applyPath, [ref]$applyTokens, [ref]$applyErrors)
    if ($applyErrors.Count -gt 0) { throw 'Production apply script has syntax errors.' }
    foreach ($name in @(
        'New-BridgeError', 'Get-UserGroupJournalEntries',
        'Assert-UserGroupReadbackGuard', 'Assert-UserGroupRollbackGuard'
    )) {
        $function = @($applyAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($function.Count -ne 1) { throw "Expected one function named '$name'." }
        . ([scriptblock]::Create($function[0].Extent.Text))
    }
    $guardJournal = @{ entries = @([ordered]@{ kind = 'personProvisioning' }) }
    $guardCalls = [System.Collections.Generic.List[object]]::new()
    try {
        Assert-UserGroupReadbackGuard $guardJournal
        [void]$guardCalls.Add('adapter invocation would follow the guard')
        $failures.Add('closed readback guard allowed provisioning')
    } catch {
        Assert-Condition 'closed readback guard refuses before any adapter call' (
            $_.Exception.Data['Code'] -ceq 'E_USER_PROVISIONING_READBACK_GUARD_CLOSED' -and $guardCalls.Count -eq 0
        )
    }
    try {
        Assert-UserGroupRollbackGuard $guardJournal
        [void]$guardCalls.Add('adapter invocation would follow the guard')
        $failures.Add('closed rollback guard allowed provisioning')
    } catch {
        Assert-Condition 'closed rollback guard refuses before any adapter call' (
            $_.Exception.Data['Code'] -ceq 'E_USER_PROVISIONING_ROLLBACK_GUARD_CLOSED' -and $guardCalls.Count -eq 0
        )
    }
    $readbackFunction = @($applyAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Invoke-ReadbackPlan'
    }, $true))[0]
    $rollbackFunction = @($applyAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Invoke-RollbackPlan'
    }, $true))[0]
    Assert-Condition 'production readback keeps guard before connection and excludes mock helper' (
        $readbackFunction.Extent.Text.IndexOf('Assert-UserGroupReadbackGuard', [StringComparison]::Ordinal) -ge 0 -and
        $readbackFunction.Extent.Text.IndexOf('Connect-BridgeVault', [StringComparison]::Ordinal) -gt
        $readbackFunction.Extent.Text.IndexOf('Assert-UserGroupReadbackGuard', [StringComparison]::Ordinal) -and
        $readbackFunction.Extent.Text.IndexOf('Invoke-ProvisioningReadbackWithAdapter', [StringComparison]::Ordinal) -lt 0
    )
    Assert-Condition 'production rollback keeps guard and approval act before writes, excluding mock helper' (
        $rollbackFunction.Extent.Text.IndexOf('Assert-UserGroupRollbackGuard', [StringComparison]::Ordinal) -ge 0 -and
        $rollbackFunction.Extent.Text.IndexOf('Connect-BridgeVault', [StringComparison]::Ordinal) -gt
        $rollbackFunction.Extent.Text.IndexOf('Assert-UserGroupRollbackGuard', [StringComparison]::Ordinal) -and
        $rollbackFunction.Extent.Text.IndexOf("Confirm-Write 'rollback'", [StringComparison]::Ordinal) -gt
        $rollbackFunction.Extent.Text.IndexOf('Assert-UserGroupRollbackGuard', [StringComparison]::Ordinal) -and
        $rollbackFunction.Extent.Text.IndexOf('Invoke-ProvisioningRollbackWithAdapter', [StringComparison]::Ordinal) -lt 0
    )

    if ($failures.Count -gt 0) {
        $failures | ForEach-Object { Write-Output "FAIL: $_" }
        throw ("{0} D58 step 5 assertion(s) failed." -f $failures.Count)
    }
    Write-Output 'PASS: D58 step 5 offline mocked recovery tests completed.'
} catch {
    Write-Output ("FAIL: {0}" -f $_.Exception.Message)
    throw
}
