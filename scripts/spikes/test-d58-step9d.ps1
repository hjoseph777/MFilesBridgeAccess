$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$script:fixtureRoot = $PSScriptRoot

# Import fixture setup and helpers, not the existing test cases or temporary files.
$tokens = $null
$errors = $null
$fixture = [System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $PSScriptRoot 'test-d58-step9b.ps1'), [ref]$tokens, [ref]$errors)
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

function New-ProvisioningApplyAdapter($RealAdapter, $Fields, [string]$AssemblyPath) {
    return @{
        GetSnapshot = { return $script:state }
        AddLoginAccount = {
            param($Payload, $Password)
            $script:state.loginAccounts += @{ name = $Payload.plannedIdentifier; fullName = $Payload.fullName }
        }
        AddUserAccount = {
            param($Payload)
            $script:state.users += @{ id = 701; name = $Payload.plannedName; loginName = $Payload.LoginName }
            return @{ ID = 701 }
        }
        GetLoginAccountOfUser = { param($Id) return @{ AccountName = $script:identifier } }
    }
}

function Get-TestDependency([string]$Kind) {
    $value = Copy-TestValue $script:facts[$Kind]
    if ($script:caseKind -ceq $Kind) {
        if ($script:caseMode -ceq 'error') { throw 'ZZ_SPIKE dependency read failed.' }
        if ($script:caseMode -ceq 'unknown') { $value.known = $false }
        if ($script:caseMode -ceq 'string known') { $value.known = 'true' }
        if ($script:caseMode -ceq 'present') { $value[$script:caseField] = @('ZZ_SPIKE_REFERENCE') }
        if ($script:caseMode -ceq 'null') { $value[$script:caseField] = $null }
        if ($script:caseMode -ceq 'missing') { [void]$value.Remove($script:caseField) }
        if ($script:caseMode -ceq 'string') { $value[$script:caseField] = 'clear' }
    }
    if ($Kind -ceq 'login' -and $script:changeAfterUser -and
        @($script:state.users | Where-Object { $_.id -eq 701 }).Count -eq 0) {
        $value.otherVaults = @('ZZ_SPIKE_OTHER_VAULT')
    }
    return $value
}

function New-ProvisioningRecoveryAdapter($RealAdapter) {
    return @{
        GetLoginAccounts = {
            if ($script:loginReadError -and $script:loginReads++ -gt 0) {
                throw 'ZZ_SPIKE login identity read failed.'
            }
            $script:state.loginAccounts | ForEach-Object { @{ AccountName = $_.name; FullName = $_.fullName } }
        }
        GetUserAccounts = {
            $records = @($script:state.users)
            if ($script:hideRetainedUser -and $script:userDependencyRead) {
                $records = @($records | Where-Object { $_.id -ne 701 })
            }
            $records | ForEach-Object { @{ ID = $_.id; LoginName = $_.loginName } }
        }
        GetUserGroupList = {
            if ($script:groupError -and $script:groupReads++ -gt 0) { throw 'ZZ_SPIKE group read failed.' }
            if ($script:hasMembership) { return @{ Key = 801; Name = 'ZZ_SPIKE_EXTRA_GROUP' } }
            return @()
        }
        GetUserGroupAdmin = {
            return @{ UserGroup = @{ ID = 801; Name = 'ZZ_SPIKE_EXTRA_GROUP'; Members = @(701) } }
        }
        GetLoginAccountOfUser = {
            param($Id)
            $records = @($script:state.users | Where-Object { $_.id -eq $Id })
            if ($records.Count -ne 1) { throw 'ZZ_SPIKE user association is not unique.' }
            return @{ AccountName = $records[0].loginName }
        }
        GetUserDependencies = {
            param($Id)
            $script:userDependencyRead = $true
            return (Get-TestDependency 'user')
        }
        GetLoginDependencies = { param($Name) return (Get-TestDependency 'login') }
        GetGroupDependencies = { throw 'ZZ_SPIKE unexpected group dependency check.' }
        RemoveUserAccount = {
            param($Id)
            $script:removals.Add('vaultUser')
            if ($Id -ne 701) { throw 'ZZ_SPIKE protected user removal attempted.' }
            $script:state.users = @($script:state.users | Where-Object { $_.id -ne $Id })
            if ($script:renameAfterUser) {
                @($script:state.loginAccounts | Where-Object { $_.name -ceq $script:identifier })[0].fullName = 'PROTECTED_OPERATOR'
            }
        }
        RemoveLoginAccount = {
            param($Name)
            $script:removals.Add('login')
            if ($Name -cne $script:identifier) { throw 'ZZ_SPIKE protected login removal attempted.' }
            $script:state.loginAccounts = @($script:state.loginAccounts | Where-Object { $_.name -cne $Name })
        }
    }
}

function Invoke-TestBoundRollback($Output) {
    $bound = ($Output -join "`n") | ConvertFrom-Json -AsHashtable
    if ($bound.Rollback -cne $script:memoryPlan.planId -or
        $bound.OpenProvisioningGuard -ne $true -or $bound.Json -ne $true -or $bound.leftovers -ne 0 -or
        (@($bound.keys | Sort-Object) -join ',') -cne 'Json,OpenProvisioningGuard,Rollback') {
        throw 'ZZ_SPIKE guarded binding differs from the real rollback call.'
    }
    $script:bindingCalls++
    return (Invoke-TestApplyCommand -Rollback $bound.Rollback -OpenProvisioningGuard)
}

function Invoke-TestNativeBridge([string]$Script, [string[]]$Arguments) {
    if ($Script -ceq 'bridge-plan.ps1' -and $Arguments.Count -eq 2 -and $Arguments[0] -ceq '-Verify') {
        return (ConvertTo-Json -InputObject @{ ok = $true; errors = @() })
    }
    if ($Script -ceq 'bridge-apply.ps1' -and $Arguments.Count -eq 1 -and $Arguments[0] -ceq '-Status') {
        return (Invoke-TestApplyCommand -Status)
    }
    throw 'ZZ_SPIKE unexpected native transport.'
}

function Invoke-TestApproval([switch]$ForRollback, [switch]$Open) {
    $PlanId = [string]$script:memoryPlan.planId
    [switch]$Rollback = $ForRollback
    [switch]$OpenProvisioningGuard = $Open
    foreach ($node in $approveAst.EndBlock.Statements | Where-Object {
        $_ -is [System.Management.Automation.Language.FunctionDefinitionAst]
    }) {
        $text = $node.Extent.Text.Replace('exit 1', "throw [OperationCanceledException]::new('ZZ_SPIKE_APPROVAL_EXIT')")
        if ($node.Name -ceq 'Invoke-BridgeJson') {
            $text = $text.Replace(
                '& $Pwsh -NoProfile -File (Join-Path $PSScriptRoot $Script) @Arguments -Json',
                'Invoke-TestNativeBridge $Script $Arguments').Replace(
                '$output = & (Join-Path $PSScriptRoot $Script) @guardedParameters',
                ('$output = & (Join-Path $PSScriptRoot $Script) @guardedParameters' +
                    "`n" + '$output = Invoke-TestBoundRollback $output')).Replace('$PSScriptRoot', '$script:commandRoot')
        }
        . ([scriptblock]::Create($text))
    }
    $script:approvalExit = 0
    try {
        foreach ($node in $approveAst.EndBlock.Statements | Where-Object {
            $_ -isnot [System.Management.Automation.Language.FunctionDefinitionAst]
        }) {
            if ($node -is [System.Management.Automation.Language.ExitStatementAst]) { break }
            $text = $node.Extent.Text.Replace('$PSScriptRoot', '$script:commandRoot').
                Replace('[Console]::IsInputRedirected', '(-not $script:interactive)').
                Replace('[Environment]::UserInteractive', '$script:interactive')
            . ([scriptblock]::Create($text))
        }
    } catch [OperationCanceledException] {
        if ($_.Exception.Message -cne 'ZZ_SPIKE_APPROVAL_EXIT') { throw }
        $script:approvalExit = 1
    }
}

function Assert-ProtectedState {
    Assert-Condition 'pre-existing operator user and login stay unchanged' (
        @($script:state.users | Where-Object { $_.id -eq 9 -and $_.name -ceq 'PROTECTED_OPERATOR' }).Count -eq 1 -and
        @($script:state.loginAccounts | Where-Object {
            $_.name -ceq '{{ZZ_SPIKE_EXISTING_ACCOUNT}}' -and $_.fullName -ceq 'PROTECTED_OPERATOR'
        }).Count -eq 1
    )
}

function Invoke-RollbackCase([string]$Label, [scriptblock]$Change, [string]$Expected = 'kept') {
    $script:memoryJournal = Copy-TestValue $script:baseJournal
    $script:state = Copy-TestValue $script:baseState
    $script:facts = @{
        user = @{ known = $true; objects = @(); createdObjects = @(); memberships = @(); references = @() }
        login = @{ known = $true; otherVaultUsers = @(); otherVaults = @(); references = @() }
    }
    $script:caseKind = ''
    $script:caseMode = ''
    $script:caseField = ''
    $script:changeAfterUser = $false
    $script:hasMembership = $false
    $script:groupError = $false
    $script:groupReads = 0
    $script:loginReadError = $false
    $script:loginReads = 0
    $script:renameAfterUser = $false
    $script:hideRetainedUser = $false
    $script:userDependencyRead = $false
    $script:removals.Clear()
    & $Change
    Write-SafeFixture $script:journalFile $script:memoryJournal
    [IO.File]::WriteAllBytes($script:evidencePath, $script:beforeEvidence)
    $output = @(Invoke-TestApproval -ForRollback -Open) -join "`n"
    Assert-Condition "$Label approval runs the real guarded binding" ($script:approvalExit -eq 0)
    Assert-Safe 'approval output has no runtime identifier or temporary value' $output
    $json = Invoke-TestApplyCommand -Rollback $script:id -Apply -ApprovalFile $script:rollbackApprovalPath -OpenProvisioningGuard
    $answer = $json | ConvertFrom-Json -AsHashtable
    Assert-Safe 'rollback output has no runtime identifier or temporary value' $json
    if ($Expected -ceq 'removed') {
        Assert-Condition "$Label removes the vault user before the login" (
            $answer.ok -and ($script:removals -join ',') -ceq 'vaultUser,login' -and
            $answer.provisioning.summary.removed -eq 2
        )
    } elseif ($Expected -ceq 'userOnly') {
        Assert-Condition "$Label keeps the unowned login" (
            ($script:removals -join ',') -ceq 'vaultUser' -and
            @($answer.provisioning.items | Where-Object { $_.kind -ceq 'login' -and $_.status -ceq 'retained' }).Count -eq 1
        )
    } elseif ($Expected -ceq 'partial') {
        Assert-Condition "$Label rechecks facts before login removal" (
            -not $answer.ok -and ($script:removals -join ',') -ceq 'vaultUser' -and
            @($answer.errors.code) -contains 'E_IN_USE'
        )
    } else {
        Assert-Condition "$Label never removes an object" ($script:removals.Count -eq 0)
        if ($Expected -cne 'retained') {
            Assert-Condition "$Label reports E_IN_USE" (-not $answer.ok -and @($answer.errors.code) -contains 'E_IN_USE')
        }
    }
    Assert-ProtectedState
}

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) "ZZ_SPIKE_D58_STEP9D_$([guid]::NewGuid().ToString('N'))"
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
    $script:prompts = [System.Collections.Generic.List[string]]::new()
    $script:removals = [System.Collections.Generic.List[string]]::new()
    $script:state = @{
        loginAccounts = @(@{ name = '{{ZZ_SPIKE_EXISTING_ACCOUNT}}'; fullName = 'PROTECTED_OPERATOR' })
        users = @(@{ id = 9; name = 'PROTECTED_OPERATOR'; loginName = '{{ZZ_SPIKE_EXISTING_ACCOUNT}}' })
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
    Assert-Condition 'real apply approval succeeds for the real-planner plan' ($approvalExit -eq 0)
    Assert-Safe 'apply approval output has no runtime identifier or temporary value' $output
    $json = Invoke-TestApplyCommand -PlanId $id -Apply -ApprovalFile (Join-Path $ApprovalDirectory "$id.apply.json") -OpenProvisioningGuard
    $applied = $json | ConvertFrom-Json -AsHashtable
    Assert-Condition 'real apply engine creates the two journaled objects' (
        $applied.ok -and $applied.provisioning.writtenCount -eq 2 -and $memoryJournal.entries.Count -eq 2
    )
    Assert-Safe 'apply output has no runtime identifier or temporary value' $json
    Assert-ProtectedState
    $script:baseJournal = Copy-TestValue $memoryJournal
    $script:baseState = Copy-TestValue $state
    $script:evidencePath = [string]$memoryJournal.evidencePath
    $script:beforeEvidence = [IO.File]::ReadAllBytes($evidencePath)

    Invoke-RollbackCase 'every dependency fact clear' {} 'removed'
    foreach ($kind in @('user', 'login')) {
        $fields = if ($kind -ceq 'user') { @('objects', 'createdObjects', 'memberships', 'references') } else {
            @('otherVaultUsers', 'otherVaults', 'references')
        }
        foreach ($field in $fields) {
            foreach ($mode in @('present', 'null', 'missing', 'string')) {
                Invoke-RollbackCase "$kind $field $mode" {
                    $script:caseKind = $kind
                    $script:caseField = $field
                    $script:caseMode = $mode
                }
            }
        }
        foreach ($mode in @('unknown', 'string known', 'error')) {
            Invoke-RollbackCase "$kind $mode" {
                $script:caseKind = $kind
                $script:caseMode = $mode
            }
        }
    }
    foreach ($flag in @('bridgeCreated', 'priorAbsence', 'rollbackOwned')) {
        foreach ($value in @($false, 'true')) {
            Invoke-RollbackCase "journal ownership $flag is not Boolean true" {
                foreach ($entry in $script:memoryJournal.entries) { $entry[$flag] = $value }
            } 'retained'
            Invoke-RollbackCase "login-only ownership $flag is not Boolean true" {
                $script:memoryJournal.entries[0][$flag] = $value
            } 'userOnly'
        }
    }
    Invoke-RollbackCase 'non-ZZ_SPIKE_ vault user' { $script:memoryJournal.entries[1].name = 'Morgan Wexler' }
    Invoke-RollbackCase 'unknown vault-user name' { $script:memoryJournal.entries[1].name = $null }
    Invoke-RollbackCase 'non-ZZ_SPIKE_ login Full name' { $script:memoryJournal.entries[0].afterState.fullName = 'Morgan Wexler' }
    Invoke-RollbackCase 'unknown login Full name' { [void]$script:memoryJournal.entries[0].afterState.Remove('fullName') }
    Invoke-RollbackCase 'operator user and login cannot be selected by a forged ownership claim' {
        $script:memoryJournal.entries[1].afterState.id = 9
        $script:memoryJournal.entries[1].afterState.loginName = '{{ZZ_SPIKE_EXISTING_ACCOUNT}}'
        $script:memoryJournal.entries[0].name = '{{ZZ_SPIKE_EXISTING_ACCOUNT}}'
    }
    foreach ($name in @('PROTECTED_OPERATOR', 'ZZ_SPIKE_CHANGED_NAME', $null)) {
        Invoke-RollbackCase 'current login Full name differs or is unknown' {
            @($script:state.loginAccounts | Where-Object { $_.name -ceq $script:identifier })[0].fullName = $name
        }
    }
    Invoke-RollbackCase 'current login identity read error' { $script:loginReadError = $true }
    Invoke-RollbackCase 'live remaining membership' { $script:hasMembership = $true }
    Invoke-RollbackCase 'group read error' { $script:groupError = $true }
    Invoke-RollbackCase 'second local user linked to the login' {
        $script:state.users += @{ id = 702; name = 'ZZ_SPIKE_OTHER_USER'; loginName = $script:identifier }
    }
    Invoke-RollbackCase 'kept user followed by an inconsistent empty inventory' {
        $script:caseKind = 'user'
        $script:caseMode = 'unknown'
        $script:hideRetainedUser = $true
    }
    Invoke-RollbackCase 'dependency appears after vault-user removal' { $script:changeAfterUser = $true } 'partial'
    Invoke-RollbackCase 'login Full name changes after vault-user removal' { $script:renameAfterUser = $true } 'partial'

    Assert-Condition 'every rollback approval uses real in-process parameter binding' ($bindingCalls -eq 62)
    foreach ($file in Get-ChildItem -LiteralPath $tempRoot -Recurse -File) {
        Assert-Safe 'temporary file has no runtime identifier or temporary value' ([IO.File]::ReadAllText($file.FullName))
    }
    Assert-Condition 'the production provisioning guard ends closed' (-not (Test-ProvisioningGuardOpen))
    Write-Output "PASS: D58 step 9d completed offline ($checks checks; real planner, approval and apply flow; mock dependency evidence only)."
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}
