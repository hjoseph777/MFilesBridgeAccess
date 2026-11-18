$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:scriptsRoot = Join-Path $repoRoot 'scripts'
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-apply.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-live.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-recovery.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-disable.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-real-adapter.ps1')
$script:checks = 0

function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

function Read-TestSource([string]$Path) {
    $tokens = $null
    $errors = $null
    $value = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw 'Production source has syntax errors.' }
    return $value
}

function Reset-TestResult {
    $script:result = @{
        items = [Collections.Generic.List[object]]::new()
        errors = [Collections.Generic.List[object]]::new()
        warnings = [Collections.Generic.List[object]]::new()
    }
}

$planner = Read-TestSource (Join-Path $repoRoot 'scripts\bridge-plan.ps1')
foreach ($name in @('Add-Error', 'Add-Warning', 'Get-Aliases', 'New-Record', 'Get-Inventory',
    'Add-DetachedUserWarnings', 'Add-PeopleToProvision', 'Add-SecurityChanges')) {
    $node = @($planner.EndBlock.Statements | Where-Object {
        $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name
    })
    if ($node.Count -ne 1) { throw 'Expected one production function.' }
    . ([scriptblock]::Create($node[0].Extent.Text.Replace('$PSScriptRoot', '$script:scriptsRoot')))
}
$blueprint = Get-Content -LiteralPath (Join-Path $repoRoot 'blueprints\spikes\provision-one-person-2.json') -Raw |
    ConvertFrom-Json -AsHashtable
Reset-TestResult
$initial = Add-PeopleToProvision $blueprint.peopleToProvision @{ loginAccount = @(); user = @(); userGroup = @() }
$script:person = [string]$blueprint.peopleToProvision[0].name
$script:loginName = [string]$initial.items[0].loginName
$script:detachedName = 'ZZ_SPIKE_Detached Person'
$script:readCode = [int]0x8004000B
$script:writes = 0
$script:users = @(
    [pscustomobject]@{ ID = 701; Enabled = $true },
    [pscustomobject]@{ ID = 702; Enabled = $false }
)
$script:login = [pscustomobject]@{ AccountName = $loginName; FullName = $person; Enabled = $true }
$operations = [pscustomobject]@{}
$operations | Add-Member ScriptMethod GetUserAccounts { return $script:users }
$operations | Add-Member ScriptMethod GetUserList {
    foreach ($user in $script:users) {
        @{ Key = $user.ID; Name = if ($user.ID -eq 701) { $script:person } else { $script:detachedName } }
    }
}
$operations | Add-Member ScriptMethod GetLoginAccountOfUser {
    param($Id)
    if ($script:nullRead) { return $null }
    if ($Id -eq 900) { return @{ AccountName = 'ZZ_SPIKE_OPERATOR_ACCOUNT'; FullName = 'ZZ_SPIKE_Operator Caller' } }
    if ($Id -ne 701) { throw [Runtime.InteropServices.COMException]::new('ZZ_SPIKE localized failure', $script:readCode) }
    return $script:login
}
$operations | Add-Member ScriptMethod ModifyUserAccount { param($Account) $script:writes++ }
$empty = [pscustomobject]@{}
foreach ($method in @('GetUserGroupList', 'GetValueListsAdmin', 'GetObjectTypesAdmin',
    'GetPropertyDefsAdmin', 'GetWorkflowsAdmin')) {
    $empty | Add-Member ScriptMethod $method { return @() }
}
$loginOps = [pscustomobject]@{}
$loginOps | Add-Member ScriptMethod GetLoginAccounts { return $script:login }
$loginOps | Add-Member ScriptMethod ModifyLoginAccount { param($Account) $script:writes++ }
$vault = [pscustomobject]@{
    Name = 'testVault'; CurrentLoggedInUserID = 900; UserOperations = $operations
    UserGroupOperations = $empty; UserOperationsEx = $null; ValueListOperations = $empty
    ObjectTypeOperations = $empty; PropertyDefOperations = $empty; WorkflowOperations = $empty
}
$vault | Add-Member ScriptMethod GetGUID { return 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' }
$server = [pscustomobject]@{ LoginAccountOperations = $loginOps }
$server | Add-Member ScriptMethod GetVaults { return @{ GUID = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' } }
$server | Add-Member ScriptMethod GetOnlineVaults { return @{ GUID = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' } }

Reset-TestResult
$inventory = Get-Inventory $vault $true $server $true
$detached = @($inventory.user | Where-Object detached -EQ $true)
Assert-Test 'real planner inventory retains the detached user' ($inventory.user.Count -eq 2 -and $detached.Count -eq 1)
Assert-Test 'detached association is null' ($null -eq $detached[0].association -and $null -eq $detached[0].loginName)
Assert-Test 'planner warns with a generic label and numeric ID only' (
    $result.warnings.Count -eq 1 -and $result.warnings[0].code -ceq 'W_DETACHED_USER_PRESENT' -and
    -not $result.warnings[0].message.Contains($detachedName) -and $result.warnings[0].message.Contains('702') -and
    $result.warnings[0].message.Contains('a detached vault user')
)
$people = Add-PeopleToProvision $blueprint.peopleToProvision $inventory
Assert-Test 'unrelated detached user does not prevent normal Skip' (
    $result.errors.Count -eq 0 -and $people.items[0].loginAction -ceq 'skip' -and $people.items[0].vaultUserAction -ceq 'skip'
)
$script:detachedName = $person
Reset-TestResult
$inventory = Get-Inventory $vault $true $server $true
$people = Add-PeopleToProvision $blueprint.peopleToProvision $inventory
Assert-Test 'same detached person name conflicts instead of Skip or Create' (
    @($result.errors.code) -contains 'E_VAULT_USER_NAME_CONFLICT' -and $people.items[0].vaultUserAction -ceq 'refuse'
)
$securityNode = @($planner.FindAll({
    param($item)
    $item -is [Management.Automation.Language.IfStatementAst] -and
    $item.Clauses[0].Item1.Extent.Text -ceq '$hasSecurityChanges'
}, $true))
function Finish-Result { throw [OperationCanceledException]::new('ZZ_SPIKE_PLAN_REFUSED') }
$hasSecurityChanges = $true
$hasPeopleToProvision = $true
Reset-TestResult
$stopped = $false
try { . ([scriptblock]::Create($securityNode[0].Extent.Text)) } catch [OperationCanceledException] {
    $stopped = $_.Exception.Message -ceq 'ZZ_SPIKE_PLAN_REFUSED'
}
Assert-Test 'production security block refuses the whole conflicting plan' ($stopped -and @($result.errors.code) -contains 'E_VAULT_USER_NAME_CONFLICT')
$script:detachedName = $loginName
Reset-TestResult
$inventory = Get-Inventory $vault $true $server $true
$people = Add-PeopleToProvision $blueprint.peopleToProvision $inventory
Assert-Test 'detached display name equal to calculated login is not an association' (
    $result.errors.Count -eq 0 -and $people.items[0].vaultUserAction -ceq 'skip'
)
$script:users = @($script:users[1])
Reset-TestResult
$inventory = Get-Inventory $vault $true $server $true
$people = Add-PeopleToProvision $blueprint.peopleToProvision $inventory
Assert-Test 'detached display name cannot substitute for a linked user' (
    $result.errors.Count -eq 0 -and $people.items[0].vaultUserAction -ceq 'create'
)
. ([scriptblock]::Create($securityNode[0].Extent.Text))
$finish = @($planner.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Finish-Result'
})[0]
. ([scriptblock]::Create($finish.Body.EndBlock.Statements[0].Extent.Text))
Assert-Test 'real security plan succeeds with a detached warning and person Create' (
    $result.ok -eq $true -and $result.warnings.Count -eq 1 -and
    $result.warnings[0].code -ceq 'W_DETACHED_USER_PRESENT' -and
    $result.securityChanges.items[0].vaultUserAction -ceq 'create'
)
$inventory.loginAccount.Clear()
Reset-TestResult
$people = Add-PeopleToProvision $blueprint.peopleToProvision $inventory
Assert-Test 'detached calculated-name collision does not suppress either Create' (
    $result.errors.Count -eq 0 -and $people.items[0].loginAction -ceq 'create' -and $people.items[0].vaultUserAction -ceq 'create'
)
$warnings = @(1..12 | ForEach-Object { [pscustomobject]@{ id = $_; name = "ZZ_SPIKE_Detached Name $_"; detached = $true } })
Reset-TestResult
Add-DetachedUserWarnings @($warnings + $warnings[0])
Assert-Test 'detached warnings are capped at ten' ($result.warnings.Count -eq 10)
Reset-TestResult
Add-DetachedUserWarnings @($warnings[0], $warnings[0])
Assert-Test 'detached warnings are emitted once per user' ($result.warnings.Count -eq 1)
$script:readCode = [int]0x80070005
$failed = $false
try { [void](Get-Inventory $vault $true $server $true) } catch {
    $failed = -not (Test-BridgeAssociationNotFound $_.Exception)
}
Assert-Test 'another HRESULT still fails inventory' $failed
$failed = $false
try { Invoke-BridgeUserLoginRead { throw [InvalidOperationException]::new('Not found 0x8004000B') } } catch { $failed = $true }
Assert-Test 'message text cannot classify Not found' $failed
$script:nullRead = $true
$failed = $false
try { [void](Get-Inventory $vault $true $server $true) } catch { $failed = $true }
Assert-Test 'a null read without the HRESULT remains an error' $failed
$script:nullRead = $false
$script:readCode = [int]0x8004000B
$script:detachedName = 'ZZ_SPIKE_Detached Person'
$raw = New-ProvisioningMFilesAdapter $server $vault
$apply = New-ProvisioningApplyAdapter $raw @{} ''
$snapshot = Get-ProvisioningSnapshot $apply
Assert-Test 'real snapshot preserves detached and null association' (
    $snapshot.users.Count -eq 1 -and $snapshot.users[0].detached -eq $true -and $null -eq $snapshot.users[0].association
)
$evidence = New-ProvisioningEvidence $snapshot
Assert-Test 'evidence retains detached state without an identifier' (
    $evidence.users[0].detached -eq $true -and $null -eq $evidence.users[0].association -and
    -not ($evidence | ConvertTo-Json -Depth 20 -Compress).Contains($loginName)
)
$unchanged = Compare-ProvisioningDisabledEvidence $snapshot $snapshot @{ entries = @() }
Assert-Test 'unchanged detached baseline remains matched' ($unchanged.different -eq 0)
$disabled = New-ProvisioningDisableAdapter $raw
$use = Invoke-RecoveryAdapter $disabled 'GetLoginUse' @($loginName)
Assert-Test 'detached user is never counted as login use' ($use.known -and $use.otherEnabledUsers.Count -eq 0)
$failed = $false
try { Invoke-RecoveryAdapter $disabled 'DisableUser' @($snapshot.users[0]) } catch { $failed = $true }
Assert-Test 'real disable wrapper rejects a detached user' ($failed -and $writes -eq 0)
$journal = @{
    entries = @(@{
        sequence = 1; kind = 'vaultUser'; action = 'create'; name = $detachedName
        bridgeCreated = $true; priorAbsence = $true; rollbackOwned = $true
        beforeState = @{ exists = $false }
        afterState = @{ id = 702; loginName = $loginName }
    })
}
$answer = Invoke-ProvisioningDisableRollbackWithAdapter $journal $disabled
Assert-Test 'journal ownership cannot authorize a detached disable' (
    -not $answer.ok -and $answer.items[0].detached -eq $true -and $writes -eq 0
)
$bridge = Read-TestSource (Join-Path $repoRoot 'scripts\bridge-apply.ps1')
$projection = @($bridge.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Add-ProvisioningRecoveryResult'
})[0]
. ([scriptblock]::Create($projection.Extent.Text))
Reset-TestResult
Add-ProvisioningRecoveryResult $answer 'rollback'
Assert-Test 'public recovery output preserves the detached flag' (
    $result.provisioning.items[0].detached -eq $true -and $null -eq $result.provisioning.items[0].association
)
$publicJson = $result | ConvertTo-Json -Depth 30 -Compress
Assert-Test 'public recovery output contains no identifier or temporary value' (
    $publicJson -notmatch ('(?<![A-Za-z0-9])' + [regex]::Escape($loginName) + '(?![A-Za-z0-9])')
)
$readback = Invoke-ProvisioningDisabledReadbackWithAdapter $journal $disabled
Assert-Test 'disabled readback flags detached as a mismatch' (-not $readback.ok -and $readback.items[0].detached -eq $true)
$recovery = New-ProvisioningRecoveryAdapter $raw
$readback = Invoke-ProvisioningReadbackWithAdapter $journal $recovery
Assert-Test 'creation readback cannot match a detached association' (-not $readback.ok -and $readback.items[0].detached -eq $true)
$answer = Invoke-ProvisioningRollbackWithAdapter $journal $recovery
Assert-Test 'legacy rollback also keeps detached users' (-not $answer.ok -and $answer.items[0].detached -eq $true -and $writes -eq 0)
$journal.entries[0].rollbackStatus = 'disabled'
$comparison = Compare-ProvisioningDisabledEvidence @{} $snapshot $journal
Assert-Test 'detached evidence is never classified as disabledByBridge' (
    @($comparison.items | Where-Object status -CEQ 'disabledByBridge').Count -eq 0 -and $comparison.different -gt 0
)
$script:users = @([pscustomobject]@{ ID = 701; Enabled = $true }, $script:users[0])
$journal.entries[0].afterState.id = 701
$journal.entries[0].name = $person
$answer = Invoke-ProvisioningDisableRollbackWithAdapter $journal $disabled
Assert-Test 'unrelated detached user does not block owned-user disable' ($answer.ok -and $writes -eq 1)
$mixed = Get-ProvisioningSnapshot $apply
Assert-Test 'mixed snapshot retains both linked and detached users' (
    $mixed.users.Count -eq 2 -and @($mixed.users | Where-Object detached -EQ $true).Count -eq 1
)
$script:readCode = [int]0x80070005
$failed = $false
try { [void](Invoke-RecoveryAdapter $disabled 'GetLoginUse' @($loginName)) } catch { $failed = $true }
Assert-Test 'another association error cannot prove clear login use' $failed
$script:readCode = [int]0x8004000B
$groups = [pscustomobject]@{}
$groups | Add-Member ScriptMethod GetUserGroupList { return @{ Key = 801; Name = 'ZZ_SPIKE_Missing Group' } }
$groups | Add-Member ScriptMethod GetUserGroupAdmin {
    param($Id)
    throw [Runtime.InteropServices.COMException]::new('ZZ_SPIKE localized group failure', [int]0x8004000B)
}
$vault.UserGroupOperations = $groups
$failed = $false
try { [void](Get-Inventory $vault $true $server $true) } catch { $failed = $true }
Assert-Test 'missing group detail is not silently discarded' $failed
Write-Output "PASS: D58 step 9f completed offline ($checks checks; fake API operations; no approval or storage files)."
