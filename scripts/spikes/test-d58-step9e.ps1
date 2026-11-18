$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$script:fixtureRoot = $PSScriptRoot
$tokens = $null
$errors = $null
$fixture = [System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $PSScriptRoot 'test-d58-step9d.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count -gt 0) { throw 'Fixture source has syntax errors.' }
foreach ($node in $fixture.EndBlock.Statements) {
    if ($node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $node.Left.Extent.Text -ceq '$tempRoot') { break }
    $text = $node.Extent.Text
    foreach ($variable in @($node.FindAll({
        param($item)
        $item -is [System.Management.Automation.Language.VariableExpressionAst] -and
        $item.VariablePath.UserPath -ceq 'PSScriptRoot'
    }, $true) | Sort-Object { $_.Extent.StartOffset } -Descending)) {
        $offset = $variable.Extent.StartOffset - $node.Extent.StartOffset
        $text = $text.Remove($offset, $variable.Extent.Text.Length).Insert($offset, '$script:fixtureRoot')
    }
    . ([scriptblock]::Create($text))
}
. (Join-Path $repoRoot 'scripts\lib\provisioning-disable.ps1')
foreach ($name in @('Invoke-ProvisioningLiveRollback')) {
    $definition = @($bridgeAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
    }, $true))[0]
    . ([scriptblock]::Create($definition.Extent.Text.Replace('$PSScriptRoot', '$script:commandRoot')))
}
$warning = @($plannerAst.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Add-Warning'
}, $true))[0]
. ([scriptblock]::Create($warning.Extent.Text))
$builder = @($helpers.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'New-RealPlannerPlan'
}, $true))[0].Extent.Text
$builder = $builder.Replace(
    '$inventory = @{ loginAccount = @(); user = @(); userGroup = @() }', '$inventory = $script:plannerInventory').Replace(
    'return $plan', '$script:plannerWarnings = @($result.warnings); return $plan')
. ([scriptblock]::Create($builder))

function New-ProvisioningApplyAdapter($RealAdapter, $Fields, [string]$AssemblyPath) {
    return @{
        GetSnapshot = {
            return @{
                loginAccounts = @($script:state.loginAccounts | ForEach-Object {
                    @{ name = $_.name; fullName = $_.fullName; disabled = if ($_.enabled -is [bool]) { -not $_.enabled } else { $null } }
                })
                users = @($script:state.users | ForEach-Object {
                    @{ id = $_.id; name = $_.name; loginName = $_.loginName; disabled = if ($_.enabled -is [bool]) { -not $_.enabled } else { $null } }
                })
                userGroups = @()
            }
        }
        AddLoginAccount = {
            param($Payload, $Password)
            $script:state.loginAccounts += @{ name = $Payload.plannedIdentifier; fullName = $Payload.fullName; enabled = $true }
        }
        AddUserAccount = {
            param($Payload)
            $script:state.users += @{ id = 701; name = $Payload.plannedName; loginName = $Payload.LoginName; enabled = $true }
            return @{ ID = 701 }
        }
        GetLoginAccountOfUser = {
            param($Id)
            $record = @($script:state.users | Where-Object id -EQ $Id)
            if ($record.Count -ne 1) { throw 'ZZ_SPIKE ambiguous association.' }
            return @{ AccountName = $record[0].loginName }
        }
    }
}

function New-ProvisioningDisableAdapter($RealAdapter) {
    return @{
        GetLoginAccounts = {
            if ($script:readFailure) { throw 'ZZ_SPIKE read failed.' }
            $script:state.loginAccounts | ForEach-Object {
                @{ AccountName = $_.name; FullName = $_.fullName; Enabled = $_.enabled }
            }
        }
        GetUserAccounts = {
            if ($script:readFailure) { throw 'ZZ_SPIKE read failed.' }
            $script:state.users | ForEach-Object { @{ ID = $_.id; Enabled = $_.enabled } }
        }
        GetLoginAccountOfUser = {
            param($Id)
            $user = @($script:state.users | Where-Object id -EQ $Id)[0]
            $login = @($script:state.loginAccounts | Where-Object name -CEQ $user.loginName)[0]
            return @{ AccountName = $user.loginName; FullName = $login.fullName }
        }
        GetOperator = {
            if ($script:operatorUnknown) { return @{ known = $false } }
            return @{ known = $true; id = 9; loginName = '{{ZZ_SPIKE_EXISTING_ACCOUNT}}' }
        }
        GetLoginUse = {
            if ($script:useMode -ceq 'error') { throw 'ZZ_SPIKE coverage read failed.' }
            if ($script:useMode -ceq 'unknown') { return @{ known = $false } }
            if ($script:useMode -ceq 'missing') { return @{ known = $true } }
            if ($script:useMode -ceq 'null') { return @{ known = $true; otherEnabledUsers = $null } }
            if ($script:useMode -ceq 'string') { return @{ known = 'true'; otherEnabledUsers = @() } }
            $others = @()
            if ($script:useMode -ceq 'other') { $others = @($true) }
            return @{ known = $true; otherEnabledUsers = $others }
        }
        DisableUser = {
            param($Account)
            $script:changes.Add('vaultUser')
            if ($script:writeFailure) { throw 'ZZ_SPIKE save failed.' }
            if (-not $script:ignoreWrite) { @($script:state.users | Where-Object id -EQ $Account.ID)[0].enabled = $false }
        }
        DisableLogin = {
            param($Account)
            if ($script:memoryJournal.entries[1].rollbackStatus -cne 'disabled' -and
                $script:memoryJournal.entries[1].rollbackStatus -cne 'alreadyDisabled') { throw 'ZZ_SPIKE user checkpoint missing.' }
            $persisted = [IO.File]::ReadAllText($script:journalFile) | ConvertFrom-Json -AsHashtable
            if ($persisted.entries[1].rollbackStatus -notin @('disabled', 'alreadyDisabled')) { throw 'ZZ_SPIKE checkpoint not saved.' }
            $script:changes.Add('login')
            @($script:state.loginAccounts | Where-Object name -CEQ $Account.AccountName)[0].enabled = $false
        }
        RemoveUserAccount = { $script:deleteCalls++; throw 'ZZ_SPIKE DELETE FORBIDDEN.' }
        RemoveLoginAccount = { $script:deleteCalls++; throw 'ZZ_SPIKE DELETE FORBIDDEN.' }
    }
}

function New-ProvisioningRecoveryAdapter($RealAdapter) { return (New-ProvisioningDisableAdapter $RealAdapter) }

function Save-Journal($Journal) {
    if ($script:checkpointFailure -and $Journal.entries[1].rollbackStatus -ceq 'disabled') {
        $script:checkpointFailure = $false
        throw 'ZZ_SPIKE checkpoint write failed.'
    }
    $script:memoryJournal = $Journal
    Write-SafeFixture $script:journalFile $Journal
    return $script:journalFile
}

function Invoke-DisableCase([string]$Label, [scriptblock]$Change, [string]$Expected = 'blocked') {
    $script:memoryJournal = Copy-TestValue $script:baseJournal
    $script:state = Copy-TestValue $script:baseState
    $script:useMode = 'clear'
    $script:operatorUnknown = $false
    $script:readFailure = $false
    $script:writeFailure = $false
    $script:ignoreWrite = $false
    $script:checkpointFailure = $false
    $script:changes.Clear()
    & $Change
    Write-SafeFixture $script:journalFile $script:memoryJournal
    [IO.File]::WriteAllBytes($script:evidencePath, $script:beforeEvidence)
    $output = @(Invoke-TestApproval -ForRollback -Open) -join "`n"
    Assert-Condition "$Label real approval succeeds" ($script:approvalExit -eq 0)
    Assert-Condition "$Label approval describes disable" ($output -match 'would disable:')
    Assert-Safe 'approval output is redacted' $output
    $json = Invoke-TestApplyCommand -Rollback $script:id -Apply -ApprovalFile $script:rollbackApprovalPath -OpenProvisioningGuard
    $answer = $json | ConvertFrom-Json -AsHashtable
    Assert-Safe 'rollback output is redacted' $json
    if ($Expected -ceq 'disabled' -and -not $answer.ok) {
        throw ("Disable failed: " + (($answer.errors | ForEach-Object { "$($_.code): $($_.message)" }) -join '; '))
    }
    Assert-Condition "$Label never calls delete" ($script:deleteCalls -eq 0)
    Assert-Condition "$Label keeps both journal entries without removal markers" (
        $memoryJournal.entries.Count -eq 2 -and @($memoryJournal.entries | Where-Object { $_.removedAt }).Count -eq 0
    )
    switch ($Expected) {
        'disabled' {
            Assert-Condition "$Label disables user then login" ($answer.ok -and ($changes -join ',') -ceq 'vaultUser,login')
            Assert-Condition "$Label records two disabled markers" (
                @($memoryJournal.entries | Where-Object { $_.rollbackStatus -ceq 'disabled' -and $_.disabledAt }).Count -eq 2 -and
                $answer.provisioning.summary.disabled -eq 2
            )
        }
        'already' {
            Assert-Condition "$Label is idempotent" (
                $answer.ok -and $changes.Count -eq 0 -and $answer.provisioning.summary.alreadyDisabled -eq 2 -and
                @($answer.warnings | Where-Object code -CEQ 'W_ALREADY_DISABLED').Count -eq 2 -and
                @($memoryJournal.entries | Where-Object rollbackStatus -CEQ 'alreadyDisabled').Count -eq 2
            )
        }
        'partial' {
            Assert-Condition "$Label keeps the login enabled" (
                -not $answer.ok -and ($changes -join ',') -ceq 'vaultUser' -and
                @($state.loginAccounts | Where-Object name -CEQ $identifier)[0].enabled -eq $true -and
                (@($answer.errors.code) -contains 'E_IN_USE' -or @($answer.errors.code) -contains 'E_NOT_OURS') -and
                $answer.provisioning.status -ceq 'partiallyRolledBack'
            )
        }
        'writeFailure' {
            Assert-Condition "$Label stops before login write" (
                -not $answer.ok -and ($changes -join ',') -ceq 'vaultUser' -and @($answer.errors.code) -contains 'E_IN_USE'
            )
        }
        default { Assert-Condition "$Label changes nothing" (-not $answer.ok -and $changes.Count -eq 0) }
    }
    Assert-ProtectedState
    Assert-Condition "$Label preserves operator enabled flags" (
        $state.users[0].enabled -eq $true -and $state.loginAccounts[0].enabled -eq $true
    )
    if ($Expected -in @('disabled', 'already')) {
        $readback = Invoke-TestApplyCommand -Readback $script:id -OpenProvisioningGuard | ConvertFrom-Json -AsHashtable
        Assert-Condition "$Label real readback finds both disabled identities" (
            $readback.ok -and $readback.provisioning.summary.matched -eq 2 -and
            $state.users.Count -eq 2 -and $state.loginAccounts.Count -eq 2
        )
        $comparison = $answer.provisioning.evidenceComparison
        Assert-Condition "$Label evidence classifies retained disabled identities" (
            $comparison.different -eq 0 -and @($comparison.items | Where-Object status -CEQ 'disabledByBridge').Count -eq 2 -and
            @($comparison.items | Where-Object { $_.kind -ceq 'preExisting' -and $_.status -ceq 'matched' }).Count -eq 1
        )
        if ($Expected -ceq 'already') {
            Assert-Condition "$Label preserves first disabled observation" (
                @($memoryJournal.entries | Where-Object {
                    ([DateTimeOffset]$_.disabledAt).UtcDateTime -eq ([DateTimeOffset]'2000-01-01T00:00:00Z').UtcDateTime
                }).Count -eq 2
            )
        }
    } elseif ($Expected -ceq 'partial') {
        $readback = Invoke-TestApplyCommand -Readback $script:id -OpenProvisioningGuard | ConvertFrom-Json -AsHashtable
        Assert-Condition "$Label partial readback is not success" (-not $readback.ok -and $readback.provisioning.summary.mismatched -eq 1)
    } elseif ($Expected -ceq 'blocked') {
        $readback = Invoke-TestApplyCommand -Readback $script:id -OpenProvisioningGuard | ConvertFrom-Json -AsHashtable
        Assert-Condition "$Label blocked rollback cannot read back as completed" (
            -not $readback.ok -and $readback.provisioning.summary.mismatched -eq 2
        )
    }
    $script:caseCount++
}

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) "ZZ_SPIKE_D58_STEP9E_$([guid]::NewGuid().ToString('N'))"
$script:commandRoot = Join-Path $tempRoot 'scripts'
$PlanDirectory = Join-Path $tempRoot 'local\plans'
$JournalDirectory = Join-Path $tempRoot 'local\applied'
$ApprovalDirectory = Join-Path $tempRoot 'local\approvals'
foreach ($directory in @($commandRoot, $PlanDirectory, $JournalDirectory, $ApprovalDirectory, (Join-Path $tempRoot 'docs'))) {
    [void][IO.Directory]::CreateDirectory($directory)
}
try {
    $stub = $bridgeAst.ParamBlock.Extent.Text + @'

@{
    Rollback = $Rollback
    OpenProvisioningGuard = $OpenProvisioningGuard.IsPresent
    Json = $Json.IsPresent
    leftovers = @($args).Count
    keys = @($PSBoundParameters.Keys)
} | ConvertTo-Json -Compress
exit 0
'@
    [IO.File]::WriteAllText((Join-Path $commandRoot 'bridge-apply.ps1'), $stub, [Text.UTF8Encoding]::new($false))
    $script:interactive = $true
    $script:approvalText = 'testVault'
    $script:guardText = 'testVault'
    $script:connections = 0
    $script:bindingCalls = 0
    $script:deleteCalls = 0
    $script:caseCount = 0
    $script:prompts = [System.Collections.Generic.List[string]]::new()
    $script:changes = [System.Collections.Generic.List[string]]::new()
    $script:plannerInventory = @{ loginAccount = @(); user = @(); userGroup = @() }
    $script:state = @{
        loginAccounts = @(@{ name = '{{ZZ_SPIKE_EXISTING_ACCOUNT}}'; fullName = 'PROTECTED_OPERATOR'; enabled = $true })
        users = @(@{ id = 9; name = 'PROTECTED_OPERATOR'; loginName = '{{ZZ_SPIKE_EXISTING_ACCOUNT}}'; enabled = $true })
        userGroups = @()
    }
    $script:memoryPlan = New-RealPlannerPlan
    $script:id = [string]$memoryPlan.planId
    $script:identifier = [string]$memoryPlan.securityChanges.items[0].loginName
    $script:planFile = Join-Path $PlanDirectory "$id.json"
    $script:journalFile = Join-Path $JournalDirectory "$id.json"
    $script:rollbackApprovalPath = Join-Path $ApprovalDirectory "$id.rollback.json"
    Write-SafeFixture $planFile $memoryPlan
    $output = @(Invoke-TestApproval) -join "`n"
    Assert-Condition 'real apply approval succeeds' ($approvalExit -eq 0)
    Assert-Safe 'apply approval is redacted' $output
    $json = Invoke-TestApplyCommand -PlanId $id -Apply -ApprovalFile (Join-Path $ApprovalDirectory "$id.apply.json") -OpenProvisioningGuard
    $applied = $json | ConvertFrom-Json -AsHashtable
    Assert-Condition 'real apply engine creates both identities' ($applied.ok -and $applied.provisioning.writtenCount -eq 2)
    Assert-Safe 'apply output is redacted' $json
    $script:baseJournal = Copy-TestValue $memoryJournal
    $script:baseState = Copy-TestValue $state
    $script:evidencePath = [string]$memoryJournal.evidencePath
    $script:beforeEvidence = [IO.File]::ReadAllBytes($evidencePath)

    Invoke-DisableCase 'owned identities' {} 'disabled'
    Invoke-DisableCase 'already disabled' {
        $script:state.users[1].enabled = $false
        $script:state.loginAccounts[1].enabled = $false
        foreach ($entry in $script:memoryJournal.entries) {
            $entry.rollbackStatus = 'disabled'
            $entry.disabledAt = '2000-01-01T00:00:00Z'
        }
    } 'already'
    foreach ($mode in @('other', 'unknown', 'error', 'missing', 'null', 'string')) {
        Invoke-DisableCase "login use $mode" { $script:useMode = $mode } 'partial'
    }
    foreach ($flag in @('bridgeCreated', 'priorAbsence', 'rollbackOwned')) {
        foreach ($value in @($false, 'true', $null)) {
            Invoke-DisableCase "ownership $flag is not Boolean true" {
                foreach ($entry in $script:memoryJournal.entries) { $entry[$flag] = $value }
            }
        }
    }
    Invoke-DisableCase 'recorded user is not a spike' { $script:memoryJournal.entries[1].name = 'Morgan Wexler' }
    Invoke-DisableCase 'recorded login is not a spike' { $script:memoryJournal.entries[0].afterState.fullName = 'Morgan Wexler' } 'partial'
    foreach ($name in @('PROTECTED_OPERATOR', 'ZZ_SPIKE_RENAMED', $null)) {
        Invoke-DisableCase 'current Full name differs' { $script:state.loginAccounts[1].fullName = $name }
    }
    Invoke-DisableCase 'protected operator selection' {
        $script:memoryJournal.entries[1].afterState.id = 9
        $script:memoryJournal.entries[1].afterState.loginName = '{{ZZ_SPIKE_EXISTING_ACCOUNT}}'
        $script:memoryJournal.entries[0].name = '{{ZZ_SPIKE_EXISTING_ACCOUNT}}'
    }
    Invoke-DisableCase 'operator identity unknown' { $script:operatorUnknown = $true }
    Invoke-DisableCase 'current identity read fails' { $script:readFailure = $true }
    Invoke-DisableCase 'user enabled state unknown' { $script:state.users[1].enabled = $null }
    Invoke-DisableCase 'ambiguous current person association' {
        $other = Copy-TestValue $script:state.users[1]
        $other.id = 702
        $script:state.users += $other
    }
    Invoke-DisableCase 'modify fails' { $script:writeFailure = $true } 'writeFailure'
    Invoke-DisableCase 'modify readback stays enabled' { $script:ignoreWrite = $true } 'writeFailure'
    Invoke-DisableCase 'journal checkpoint fails' { $script:checkpointFailure = $true } 'writeFailure'

    $script:plannerInventory = @{
        loginAccount = @([pscustomobject]@{ name = $identifier; fullName = $baseState.loginAccounts[1].fullName; disabled = $true })
        user = @([pscustomobject]@{ id = 701; name = $baseState.users[1].name; loginName = $identifier; disabled = $true })
        userGroup = @()
    }
    $disabledPlan = New-RealPlannerPlan
    Assert-Condition 'disabled existing identities remain Skip' (
        $disabledPlan.securityChanges.items[0].loginAction -ceq 'skip' -and
        $disabledPlan.securityChanges.items[0].vaultUserAction -ceq 'skip'
    )
    Assert-Condition 'each disabled existing identity gives the warning' (
        @($plannerWarnings | Where-Object code -CEQ 'W_EXISTING_DISABLED').Count -eq 2
    )
    $before = [Text.Encoding]::UTF8.GetString($beforeEvidence) | ConvertFrom-Json -AsHashtable
    $ownedJournal = Copy-TestValue $baseJournal
    foreach ($entry in $ownedJournal.entries) { $entry.rollbackStatus = 'disabled' }
    $after = Copy-TestValue $before.before
    $after.users += @{ name = $baseState.users[1].name; disabled = $true }
    $after.loginAccounts += @{ fullName = $baseState.loginAccounts[1].fullName; disabled = $true }
    $expectedAfter = Copy-TestValue $after
    $after.users[0].disabled = -not $after.users[0].disabled
    $difference = Compare-ProvisioningDisabledEvidence $before.before $after $ownedJournal
    Assert-Condition 'unrelated pre-existing flag change is not hidden' ($difference.different -gt 0)
    $after = Copy-TestValue $expectedAfter
    foreach ($record in $after.users) { $record.disabled = $true }
    foreach ($record in $after.loginAccounts) { $record.disabled = $true; $record.emailAddress = 'ZZ_SPIKE_CHANGED' }
    $difference = Compare-ProvisioningDisabledEvidence $before.before $after $ownedJournal
    Assert-Condition 'owned identity unrelated field change is not hidden' ($difference.different -gt 0)

    . (Join-Path $repoRoot 'scripts\lib\provisioning-real-adapter.ps1')
    $script:rawCalls = [System.Collections.Generic.List[string]]::new()
    $script:rawUser = [pscustomobject]@{ ID = 701; Enabled = $true }
    $script:rawLogin = [pscustomobject]@{
        AccountName = 'ZZ_SPIKE_ADAPTER_ACCOUNT'; FullName = 'ZZ_SPIKE Adapter Person'; Enabled = $true
    }
    $rawUserOps = [pscustomobject]@{}
    $rawUserOps | Add-Member ScriptMethod GetUserAccounts { return $script:rawUser }
    $rawUserOps | Add-Member ScriptMethod GetLoginAccountOfUser {
        param($Id)
        if ($Id -eq 9) { return @{ AccountName = '{{ZZ_SPIKE_EXISTING_ACCOUNT}}' } }
        return $script:rawLogin
    }
    $rawUserOps | Add-Member ScriptMethod ModifyUserAccount {
        param($Account)
        if ($Account.Enabled -isnot [bool] -or $Account.Enabled) { throw 'ZZ_SPIKE invalid user save.' }
        $script:rawCalls.Add('vaultUser')
    }
    $rawUserOps | Add-Member ScriptMethod RemoveUserAccount { $script:deleteCalls++; throw 'ZZ_SPIKE DELETE FORBIDDEN.' }
    $rawLoginOps = [pscustomobject]@{}
    $rawLoginOps | Add-Member ScriptMethod GetLoginAccounts { return $script:rawLogin }
    $rawLoginOps | Add-Member ScriptMethod ModifyLoginAccount {
        param($Account)
        if ($Account.Enabled -isnot [bool] -or $Account.Enabled) { throw 'ZZ_SPIKE invalid login save.' }
        $script:rawCalls.Add('login')
    }
    $rawLoginOps | Add-Member ScriptMethod RemoveLoginAccount { $script:deleteCalls++; throw 'ZZ_SPIKE DELETE FORBIDDEN.' }
    $rawGroups = [pscustomobject]@{}
    $rawGroups | Add-Member ScriptMethod GetUserGroupList { return @() }
    $rawVault = [pscustomobject]@{
        CurrentLoggedInUserID = 9; UserOperations = $rawUserOps; UserGroupOperations = $rawGroups; UserOperationsEx = $null
    }
    $rawVault | Add-Member ScriptMethod GetGUID { return 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' }
    $script:rawVaults = @(@{ GUID = $rawVault.GetGUID() })
    $script:offlineOther = $false
    $script:otherConnections = 0
    $rawServer = [pscustomobject]@{ LoginAccountOperations = $rawLoginOps }
    $rawServer | Add-Member ScriptMethod GetVaults { return $script:rawVaults }
    $rawServer | Add-Member ScriptMethod GetOnlineVaults {
        if ($script:offlineOther) { return $script:rawVaults[0] }
        return $script:rawVaults
    }
    $script:otherUser = [pscustomobject]@{ ID = 702; Enabled = $true }
    $otherOps = [pscustomobject]@{}
    $otherOps | Add-Member ScriptMethod GetUserAccounts { return $script:otherUser }
    $otherOps | Add-Member ScriptMethod GetLoginAccountOfUser { param($Id) return $script:rawLogin }
    $script:otherVault = [pscustomobject]@{ UserOperations = $otherOps }
    $rawServer | Add-Member ScriptMethod LogInToVault {
        param($Guid)
        $script:otherConnections++
        return $script:otherVault
    }
    $rawAdapter = New-ProvisioningMFilesAdapter $rawServer $rawVault
    $disableAdapter = New-ProvisioningDisableAdapter $rawAdapter
    $operator = Invoke-RecoveryAdapter $disableAdapter 'GetOperator'
    Assert-Condition 'real adapter protects the current operator' ($operator.known -and $operator.id -eq 9)
    Invoke-RecoveryAdapter $disableAdapter 'DisableUser' @($rawUser)
    $use = Invoke-RecoveryAdapter $disableAdapter 'GetLoginUse' @($rawLogin.AccountName)
    Assert-Condition 'real reader excludes a disabled local user' ($use.known -and $use.otherEnabledUsers.Count -eq 0)
    $script:rawVaults += @{ GUID = 'B7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' }
    $use = Invoke-RecoveryAdapter $disableAdapter 'GetLoginUse' @($rawLogin.AccountName)
    Assert-Condition 'real reader includes another enabled vault user' ($use.known -and $use.otherEnabledUsers.Count -eq 1)
    $script:otherUser.Enabled = $false
    $use = Invoke-RecoveryAdapter $disableAdapter 'GetLoginUse' @($rawLogin.AccountName)
    Assert-Condition 'real reader excludes another disabled vault user' ($use.known -and $use.otherEnabledUsers.Count -eq 0)
    $script:offlineOther = $true
    $previousConnections = $script:otherConnections
    $use = Invoke-RecoveryAdapter $disableAdapter 'GetLoginUse' @($rawLogin.AccountName)
    Assert-Condition 'real reader does not connect to an offline vault' (-not $use.known -and $otherConnections -eq $previousConnections)
    $script:offlineOther = $false
    $script:otherUser.PSObject.Properties.Remove('Enabled')
    $use = Invoke-RecoveryAdapter $disableAdapter 'GetLoginUse' @($rawLogin.AccountName)
    Assert-Condition 'real reader rejects unknown other-user state' (-not $use.known)
    $script:rawVaults = @()
    $use = Invoke-RecoveryAdapter $disableAdapter 'GetLoginUse' @($rawLogin.AccountName)
    Assert-Condition 'real reader rejects incomplete target coverage' (-not $use.known)
    Invoke-RecoveryAdapter $disableAdapter 'DisableLogin' @($rawLogin)
    Assert-Condition 'real modify calls bind user then login and preserve IDs' (
        ($rawCalls -join ',') -ceq 'vaultUser,login' -and -not $rawUser.Enabled -and
        -not $rawLogin.Enabled -and $rawUser.ID -eq 701
    )
    $snapshot = Invoke-ProvisioningAdapter (New-ProvisioningApplyAdapter $rawAdapter @{} '') 'GetSnapshot'
    Assert-Condition 'real snapshot reads disabled user and login fields' ($snapshot.users[0].disabled -and $snapshot.loginAccounts[0].disabled)
    foreach ($method in @('RemoveVaultUser', 'RemoveLogin')) {
        $caught = $false
        try { & $rawAdapter[$method] '701' } catch {
            $caught = $_.Exception.Message -like '*permanently disabled*'
        }
        Assert-Condition 'real delete method fails closed' ($caught -and $deleteCalls -eq 0)
    }
    Assert-Condition 'all rollback approvals exercise actual parameter binding' ($bindingCalls -eq $caseCount)
    foreach ($file in Get-ChildItem -LiteralPath $tempRoot -Recurse -File) {
        Assert-Safe 'temporary file has no runtime identifier or temporary value' ([IO.File]::ReadAllText($file.FullName))
    }
    Assert-Condition 'production guard ends closed' (-not (Test-ProvisioningGuardOpen))
    Write-Output "PASS: D58 step 9e completed offline ($caseCount cases; $checks checks; real disable wiring and mock M-Files only)."
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}
