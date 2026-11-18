$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required.'
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$plannerPath = Join-Path $repoRoot 'scripts\bridge-plan.ps1'
$applyPath = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$provisioningLibraryPath = Join-Path $repoRoot 'scripts\lib\provisioning-apply.ps1'
$failures = [System.Collections.Generic.List[string]]::new()
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
. $provisioningLibraryPath

function Assert-Condition([string]$Label, [bool]$Condition) {
    if ($Condition) {
        Write-Output "PASS: $Label"
    } else {
        $failures.Add($Label)
    }
}

function Reset-PlanResult {
    $script:result = [ordered]@{
        ok = $false
        items = [System.Collections.Generic.List[object]]::new()
        errors = [System.Collections.Generic.List[object]]::new()
    }
}

function Add-Error([string]$Code, [string]$Message, [string]$Where) {
    $result.errors.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

function Get-TestD60Identifier([string]$Name) {
    $parts = @($Name -split '\s+' | Where-Object { $_ -ne '' })
    if ($parts.Count -lt 2) { return '' }
    return ("{0}{1}" -f $parts[0].Substring(0, 1), $parts[-1].Substring(0, 1)).ToLowerInvariant()
}

function New-MockApiFields {
    return [ordered]@{
        LoginAccount = [ordered]@{
            RequiredFields = 'mock-only'
            AccountName = 'mock-only'
            UserName = 'mock-only'
            DomainName = 'mock-only'
            AccountType = 'mock-only'
            LicenseType = 'mock-only'
        }
        UserAccount = [ordered]@{
            RequiredFields = 'mock-only'
            VaultRoles = 'mock-only'
        }
        UserGroupAdmin = [ordered]@{
            RequiredFields = 'mock-only'
        }
    }
}

function New-InitialState {
    $alexName = 'ZZ_SPIKE_Alex Kline'
    $billName = 'ZZ_SPIKE_Bill Rowan'
    return [ordered]@{
        loginAccounts = @(
            [ordered]@{ name = (Get-TestD60Identifier $alexName); fullName = $alexName },
            [ordered]@{ name = (Get-TestD60Identifier $billName); fullName = $billName }
        )
        users = @(
            [ordered]@{ id = 702; name = $alexName; loginName = (Get-TestD60Identifier $alexName) },
            [ordered]@{ id = 703; name = $billName; loginName = (Get-TestD60Identifier $billName) }
        )
        userGroups = @(
            [ordered]@{ id = 902; name = 'ZZ_SPIKE_Existing Team'; memberIds = @(702, 703) }
        )
    }
}

function New-FullPlan {
    $quinnName = 'ZZ_SPIKE_Quinn Xanthus'
    $alexName = 'ZZ_SPIKE_Alex Kline'
    $quinnLogin = Get-TestD60Identifier $quinnName
    $alexLogin = Get-TestD60Identifier $alexName
    $quinn = [ordered]@{
        kind = 'personProvisioning'; key = $quinnName; name = $quinnName
        loginName = $quinnLogin; loginAction = 'create'; vaultUserName = $quinnName
        vaultUserAction = 'create'; association = $quinnLogin
    }
    $alex = [ordered]@{
        kind = 'personProvisioning'; key = $alexName; name = $alexName
        loginName = $alexLogin; loginAction = 'skip'; vaultUserName = $alexName
        vaultUserAction = 'skip'; vaultUserId = 702; association = $alexLogin
    }
    $newGroup = [ordered]@{
        kind = 'userGroup'; key = 'ZZ_SPIKE_New Team'; name = 'ZZ_SPIKE_New Team'; action = 'create'
    }
    $existingGroup = [ordered]@{
        kind = 'userGroup'; key = 'ZZ_SPIKE_Existing Team'; name = 'ZZ_SPIKE_Existing Team'
        action = 'skip'; vaultId = 902
    }
    $memberships = @(
        [ordered]@{
            kind = 'userGroupMember'; key = 'ZZ_SPIKE_New Team/ZZ_SPIKE_Quinn Xanthus'
            name = 'ZZ_SPIKE_Quinn Xanthus'; group = 'ZZ_SPIKE_New Team'; action = 'add'
            before = $false; memberPersonName = 'ZZ_SPIKE_Quinn Xanthus'
        },
        [ordered]@{
            kind = 'userGroupMember'; key = 'ZZ_SPIKE_New Team/ZZ_SPIKE_Alex Kline'
            name = 'ZZ_SPIKE_Alex Kline'; group = 'ZZ_SPIKE_New Team'; action = 'add'
            before = $false; memberVaultId = 702
        },
        [ordered]@{
            kind = 'userGroupMember'; key = 'ZZ_SPIKE_Existing Team/ZZ_SPIKE_Alex Kline'
            name = 'ZZ_SPIKE_Alex Kline'; group = 'ZZ_SPIKE_Existing Team'; action = 'retain'
            before = $true; memberVaultId = 702; groupVaultId = 902
        },
        [ordered]@{
            kind = 'userGroupMember'; key = 'ZZ_SPIKE_Existing Team/ZZ_SPIKE_Bill Rowan'
            name = 'ZZ_SPIKE_Bill Rowan'; group = 'ZZ_SPIKE_Existing Team'; action = 'remove'
            before = $true; memberVaultId = 703; groupVaultId = 902
        }
    )
    return [ordered]@{
        planId = 'ZZ_SPIKE_D58_STEP4'
        securityChanges = [ordered]@{ items = @($quinn, $alex, $newGroup, $existingGroup) + $memberships }
    }
}

function New-MockAdapter($StateBox, $CallBox, [bool]$FailUserCreate = $false) {
    $getSnapshot = {
        return $StateBox.value
    }.GetNewClosure()
    $getLogin = {
        param($UserId)
        $user = @($StateBox.value.users | Where-Object { [int]$_.id -eq [int]$UserId })
        if ($user.Count -ne 1) { return $null }
        return [ordered]@{ AccountName = [string]$user[0].loginName }
    }.GetNewClosure()
    $addGroup = {
        param($Payload)
        $CallBox.value.Add([ordered]@{ method = 'AddUserGroupAdmin' })
        $newId = 801
        $StateBox.value.userGroups = @($StateBox.value.userGroups) + @(
            [ordered]@{ id = $newId; name = [string]$Payload.name; memberIds = @() }
        )
        return [ordered]@{ id = $newId }
    }.GetNewClosure()
    $addLogin = {
        param($Payload, $Password)
        $CallBox.value.Add([ordered]@{ method = 'AddLoginAccount'; password = $Password; payload = $Payload })
        $StateBox.value.loginAccounts = @($StateBox.value.loginAccounts) + @(
            [ordered]@{ name = [string]$Payload.plannedIdentifier; fullName = [string]$Payload.fullName }
        )
    }.GetNewClosure()
    $addUser = {
        param($Payload)
        $CallBox.value.Add([ordered]@{ method = 'AddUserAccount' })
        if ($FailUserCreate) { throw 'Mock operation failed.' }
        $newId = 901
        $StateBox.value.users = @($StateBox.value.users) + @(
            [ordered]@{ id = $newId; name = [string]$Payload.plannedName; loginName = [string]$Payload.LoginName }
        )
        return [ordered]@{ id = $newId }
    }.GetNewClosure()
    $addMember = {
        param($GroupId, $MemberId)
        $CallBox.value.Add([ordered]@{ method = 'AddMemberToUserGroup' })
        $group = @($StateBox.value.userGroups | Where-Object { [int]$_.id -eq [int]$GroupId })[0]
        $group.memberIds = @($group.memberIds) + @([int]$MemberId)
    }.GetNewClosure()
    $removeMember = {
        param($GroupId, $MemberId)
        $CallBox.value.Add([ordered]@{ method = 'RemoveMemberFromUserGroup' })
        $group = @($StateBox.value.userGroups | Where-Object { [int]$_.id -eq [int]$GroupId })[0]
        $group.memberIds = @($group.memberIds | Where-Object { [int]$_ -ne [int]$MemberId })
    }.GetNewClosure()
    return @{
        GetSnapshot = $getSnapshot
        GetLoginAccountOfUser = $getLogin
        AddUserGroupAdmin = $addGroup
        AddLoginAccount = $addLogin
        AddUserAccount = $addUser
        AddMemberToUserGroup = $addMember
        RemoveMemberFromUserGroup = $removeMember
    }
}

function Get-WriteCalls($CallBox) {
    return @($CallBox.value | Where-Object { $_.method -in @(
        'AddUserGroupAdmin', 'AddLoginAccount', 'AddUserAccount',
        'AddMemberToUserGroup', 'RemoveMemberFromUserGroup'
    ) })
}

try {
    $plannerTokens = $null
    $plannerErrors = $null
    $plannerAst = [System.Management.Automation.Language.Parser]::ParseFile($plannerPath, [ref]$plannerTokens, [ref]$plannerErrors)
    if ($plannerErrors.Count -gt 0) { throw 'Planner has syntax errors.' }
    $peopleFunction = @($plannerAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Add-PeopleToProvision'
    }, $true))
    if ($peopleFunction.Count -ne 1) { throw 'Expected one Add-PeopleToProvision function.' }
    . ([scriptblock]::Create($peopleFunction[0].Extent.Text))

    $personName = 'ZZ_SPIKE_Alex Kline'
    Reset-PlanResult
    $skipPlan = Add-PeopleToProvision @([ordered]@{ name = $personName }) @{
        loginAccount = @([pscustomobject]@{ name = (Get-TestD60Identifier $personName).ToUpperInvariant(); fullName = $personName })
        user = @([pscustomobject]@{ id = 702; name = $personName; loginName = (Get-TestD60Identifier $personName) })
        userGroup = @()
    }
    $skipPerson = @($skipPlan.items | Where-Object { $_.name -ceq $personName })[0]
    Assert-Condition 'step 2 login Skip remains planned' ($result.errors.Count -eq 0 -and $skipPerson.loginAction -ceq 'skip')
    Assert-Condition 'step 2 vault-user Skip remains planned' ($skipPerson.vaultUserAction -ceq 'skip')

    Reset-PlanResult
    [void](Add-PeopleToProvision @(
        [ordered]@{ name = 'ZZ_SPIKE_Quinn Xanthus' },
        [ordered]@{ name = 'ZZ_SPIKE_Quincy Xander' }
    ) @{ loginAccount = @(); user = @(); userGroup = @() })
    Assert-Condition 'step 2 initials collision still fails the plan' (@($result.errors | Where-Object { $_.code -ceq 'E_PERSON_INITIALS_COLLISION' }).Count -eq 1)

    Reset-PlanResult
    [void](Add-PeopleToProvision @([ordered]@{ name = $personName }) @{
        loginAccount = @([pscustomobject]@{ name = (Get-TestD60Identifier $personName); fullName = $personName })
        user = @([pscustomobject]@{ id = 703; name = $personName; loginName = 'old-login' })
        userGroup = @()
    })
    Assert-Condition 'step 2 vault-user Update remains deferred' (@($result.errors | Where-Object { $_.code -ceq 'E_USER_UPDATE_DEFERRED' }).Count -eq 1)

    $mockApiFields = New-MockApiFields
    $stateBox = [pscustomobject]@{ value = New-InitialState }
    $callBox = [pscustomobject]@{ value = [System.Collections.Generic.List[object]]::new() }
    $adapter = New-MockAdapter $stateBox $callBox
    $fullResult = Invoke-ProvisioningApplyWithAdapter (New-FullPlan) $adapter $mockApiFields
    $fullOrderOk = (
        $fullResult.ok -and $fullResult.journal.status -ceq 'complete' -and
        (@(Get-WriteCalls $callBox).method -join ',') -ceq
            'AddUserGroupAdmin,AddLoginAccount,AddUserAccount,AddMemberToUserGroup,AddMemberToUserGroup,RemoveMemberFromUserGroup'
    )
    if ($fullOrderOk) {
        Write-Output 'PASS: full mocked chain completes in order'
    } else {
        $codes = @($fullResult.errors | ForEach-Object { $_.code }) -join ','
        $methods = @(Get-WriteCalls $callBox | ForEach-Object { $_.method }) -join ','
        $failures.Add("full mocked chain failed; journal=$($fullResult.journal.status); codes=$codes; calls=$methods")
    }
    $loginCall = @($callBox.value | Where-Object { $_.method -ceq 'AddLoginAccount' })[0]
    $expectedD60 = Get-TestD60Identifier 'ZZ_SPIKE_Quinn Xanthus'
    Assert-Condition 'D60 value is passed only as the mock login-call argument' (
        $null -ne $loginCall -and [string]$loginCall.password -ceq $expectedD60
    )
    $journalText = ConvertTo-Json -InputObject $fullResult.journal -Depth 30 -Compress
    Assert-Condition 'journal has no password or temporary-value field' (
        $journalText -notmatch '(?i)"(?:password|temporaryValue|temporary value)"\s*:'
    )
    $journalKinds = @($fullResult.journal.entries | ForEach-Object { [string]$_.kind } | Sort-Object -Unique)
    Assert-Condition 'journal records login, vault user, group, and membership states' (
        @('login', 'vaultUser', 'group', 'membership' | Where-Object { $_ -notin $journalKinds }).Count -eq 0 -and
        @($fullResult.journal.entries | Where-Object {
            $_.Contains('beforeState') -and $_.Contains('afterState') -and
            $_.Contains('bridgeCreated') -and $_.Contains('priorAbsence')
        }).Count -eq $fullResult.journal.entries.Count
    )
    $retainedEntry = @($fullResult.journal.entries | Where-Object { $_.kind -ceq 'membership' -and $_.action -ceq 'retain' })[0]
    $removedEntry = @($fullResult.journal.entries | Where-Object { $_.kind -ceq 'membership' -and $_.action -ceq 'remove' })[0]
    Assert-Condition 'journal ownership distinguishes Retain from bridge removal' (
        $null -ne $retainedEntry -and -not $retainedEntry.rollbackOwned -and
        $null -ne $removedEntry -and $removedEntry.rollbackOwned -and -not $removedEntry.bridgeCreated
    )

    $staleState = [pscustomobject]@{ value = New-InitialState }
    $staleState.value.userGroups = @($staleState.value.userGroups) + @(
        [ordered]@{ id = 999; name = 'ZZ_SPIKE_New Team'; memberIds = @() }
    )
    $staleCalls = [pscustomobject]@{ value = [System.Collections.Generic.List[object]]::new() }
    $staleResult = Invoke-ProvisioningApplyWithAdapter (New-FullPlan) (New-MockAdapter $staleState $staleCalls) $mockApiFields
    Assert-Condition 'stale before-state fails before every write' (
        -not $staleResult.ok -and @($staleResult.errors | Where-Object { $_.code -ceq 'E_PLAN_STALE' }).Count -eq 1 -and
        (Get-WriteCalls $staleCalls).Count -eq 0
    )

    $partialState = [pscustomobject]@{ value = New-InitialState }
    $partialCalls = [pscustomobject]@{ value = [System.Collections.Generic.List[object]]::new() }
    $partialAdapter = New-MockAdapter $partialState $partialCalls $true
    $partialResult = Invoke-ProvisioningApplyWithAdapter (New-FullPlan) $partialAdapter $mockApiFields
    Assert-Condition 'mid-chain error stops writes and marks the journal partial' (
        -not $partialResult.ok -and $partialResult.journal.status -ceq 'partial' -and
        @($partialResult.errors | Where-Object { $_.code -ceq 'E_APPLY_FAILED' }).Count -eq 1 -and
        (Get-WriteCalls $partialCalls).Count -eq 3 -and
        @($partialResult.written | Where-Object { $_.bridgeCreated }).Count -eq 2
    )

    $skipState = [pscustomobject]@{ value = New-InitialState }
    $skipCalls = [pscustomobject]@{ value = [System.Collections.Generic.List[object]]::new() }
    $skipSourcePlan = New-FullPlan
    $skipPersonItem = @($skipSourcePlan.securityChanges.items | Where-Object {
        $_.kind -ceq 'personProvisioning' -and $_.name -ceq $personName
    })[0]
    $skipGroupItem = @($skipSourcePlan.securityChanges.items | Where-Object {
        $_.kind -ceq 'userGroup' -and $_.action -ceq 'skip'
    })[0]
    $skipMembershipItem = @($skipSourcePlan.securityChanges.items | Where-Object {
        $_.kind -ceq 'userGroupMember' -and $_.action -ceq 'retain'
    })[0]
    $skipOnlyPlan = [ordered]@{
        planId = 'ZZ_SPIKE_SKIP_RETAIN'
        securityChanges = [ordered]@{
            items = @($skipPersonItem, $skipGroupItem, $skipMembershipItem)
        }
    }
    $skipResult = Invoke-ProvisioningApplyWithAdapter $skipOnlyPlan (New-MockAdapter $skipState $skipCalls) $mockApiFields
    $skipOnlyOk = (
        $skipResult.ok -and $skipResult.journal.status -ceq 'complete' -and
        (Get-WriteCalls $skipCalls).Count -eq 0 -and $skipResult.written.Count -eq 0
    )
    if ($skipOnlyOk) {
        Write-Output 'PASS: login Skip, vault-user Skip, and membership Retain write nothing'
    } else {
        $codes = @($skipResult.errors | ForEach-Object { $_.code }) -join ','
        $methods = @(Get-WriteCalls $skipCalls | ForEach-Object { $_.method }) -join ','
        $failures.Add("Skip/Retain case failed; journal=$($skipResult.journal.status); codes=$codes; calls=$methods; written=$($skipResult.written.Count)")
    }

    $placeholderCalls = [pscustomobject]@{ value = [System.Collections.Generic.List[object]]::new() }
    $placeholderResult = Invoke-ProvisioningApplyWithAdapter (New-FullPlan) `
        (New-MockAdapter ([pscustomobject]@{ value = New-InitialState }) $placeholderCalls)
    Assert-Condition 'UNVERIFIED placeholders refuse apply before adapter calls' (
        -not $placeholderResult.ok -and
        @($placeholderResult.errors | Where-Object { $_.code -ceq 'E_UNVERIFIED_PROVISIONING_FIELDS' }).Count -eq 1 -and
        $placeholderCalls.value.Count -eq 0
    )

    $applyTokens = $null
    $applyErrors = $null
    $applyAst = [System.Management.Automation.Language.Parser]::ParseFile($applyPath, [ref]$applyTokens, [ref]$applyErrors)
    if ($applyErrors.Count -gt 0) { throw 'Apply script has syntax errors.' }
    foreach ($name in @(
        'New-BridgeError', 'Assert-UserGroupApplyGuard',
        'Assert-UserGroupReadbackGuard', 'Assert-UserGroupRollbackGuard'
    )) {
        $function = @($applyAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($function.Count -ne 1) { throw "Expected one function named '$name'." }
        . ([scriptblock]::Create($function[0].Extent.Text))
    }
    $guardPlan = @{ items = @((New-FullPlan).securityChanges.items) }
    $guardCalls = [System.Collections.Generic.List[object]]::new()
    try {
        Assert-UserGroupApplyGuard $guardPlan
        [void]$guardCalls.Add('adapter invocation would follow the guard')
        $failures.Add('closed apply guard allowed provisioning')
    } catch {
        Assert-Condition 'closed apply guard refuses before any adapter call' (
            $_.Exception.Data['Code'] -ceq 'E_USER_PROVISIONING_APPLY_GUARD_CLOSED' -and $guardCalls.Count -eq 0
        )
    }
    try {
        Assert-UserGroupReadbackGuard @{ entries = @([ordered]@{ kind = 'personProvisioning' }) }
        $failures.Add('closed readback guard allowed provisioning')
    } catch {
        Assert-Condition 'readback guard remains closed' ($_.Exception.Data['Code'] -ceq 'E_USER_PROVISIONING_READBACK_GUARD_CLOSED')
    }
    try {
        Assert-UserGroupRollbackGuard @{ entries = @([ordered]@{ kind = 'personProvisioning' }) }
        $failures.Add('closed rollback guard allowed provisioning')
    } catch {
        Assert-Condition 'rollback guard remains closed' ($_.Exception.Data['Code'] -ceq 'E_USER_PROVISIONING_ROLLBACK_GUARD_CLOSED')
    }
    $applyFunction = @($applyAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Invoke-ApplyPlan'
    }, $true))[0]
    $applyBody = $applyFunction.Extent.Text
    Assert-Condition 'production apply keeps provisioning guard before vault connection and approval' (
        $applyBody.IndexOf('Assert-UserGroupApplyGuard', [StringComparison]::Ordinal) -ge 0 -and
        $applyBody.IndexOf('Connect-BridgeVault', [StringComparison]::Ordinal) -gt $applyBody.IndexOf('Assert-UserGroupApplyGuard', [StringComparison]::Ordinal) -and
        $applyBody.IndexOf('Confirm-Write', [StringComparison]::Ordinal) -gt $applyBody.IndexOf('Assert-UserGroupApplyGuard', [StringComparison]::Ordinal) -and
        $applyBody.IndexOf('Invoke-ProvisioningApplyWithAdapter', [StringComparison]::Ordinal) -lt 0
    )
    $approvalFunction = @($applyAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Confirm-Write'
    }, $true))[0]
    Assert-Condition 'approval mechanism still refuses without approval and keeps single-use checks' (
        $approvalFunction.Extent.Text.Contains('E_NOT_APPROVED') -and
        $approvalFunction.Extent.Text.Contains('Use-ApprovalFile') -and
        (Get-Content -LiteralPath $applyPath -Raw).Contains('FileMode]::CreateNew')
    )

} catch {
    $failures.Add($_.Exception.Message)
}

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ }
    exit 1
}
Write-Output 'All D58 step 4 tests passed.'
