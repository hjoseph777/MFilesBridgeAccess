$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-apply.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-recovery.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-live.ps1')

function Read-TestAst([string]$Path) {
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) { throw 'Production script has syntax errors.' }
    return $ast
}

function Get-TestAssignment($Ast, [string]$Name) {
    $nodes = @($Ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $node.Left.Extent.Text -ceq $Name -and $node.Right.Extent.Text.StartsWith('[ordered]@{')
    }, $true))
    if ($nodes.Count -ne 1) { throw "Expected one production assignment for $Name." }
    return [scriptblock]::Create($nodes[0].Extent.Text)
}

$plannerAst = Read-TestAst (Join-Path $repoRoot 'scripts\bridge-plan.ps1')
foreach ($name in @('Add-Error', 'Add-PeopleToProvision', 'Add-SecurityChanges', 'Get-Fingerprint')) {
    $node = @($plannerAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
    }, $true))
    if ($node.Count -ne 1) { throw "Expected one planner function named $name." }
    . ([scriptblock]::Create($node[0].Extent.Text))
}
$securityNodes = @($plannerAst.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.IfStatementAst] -and
    $node.Clauses[0].Item1.Extent.Text -ceq '$hasSecurityChanges'
}, $true))
if ($securityNodes.Count -ne 1) { throw 'Expected one production security planning block.' }
$securityBlock = [scriptblock]::Create($securityNodes[0].Extent.Text)
$plannerResultCode = Get-TestAssignment $plannerAst '$result'
$summaryCode = Get-TestAssignment $plannerAst '$summary'
$planCode = Get-TestAssignment $plannerAst '$plan'
$bridgeAst = Read-TestAst (Join-Path $repoRoot 'scripts\bridge-apply.ps1')
$applyResultCode = Get-TestAssignment $bridgeAst '$result'
$script:bridgeScriptRoot = Join-Path $repoRoot 'scripts'
foreach ($node in $bridgeAst.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst]
}, $true)) {
    . ([scriptblock]::Create($node.Extent.Text.Replace('$PSScriptRoot', '$script:bridgeScriptRoot')))
}

${function:Invoke-ProvisioningLiveRollback} = ${function:Invoke-ProvisioningLegacyLiveRollback}
$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
$SupportedKinds = @('valueList', 'value', 'objectType', 'propertyDef', 'implicitClassAssociation',
    'workflow', 'state', 'transition', 'class')
$testVault = [pscustomobject]@{ Name = $ExpectedVaultName; Guid = $ExpectedVaultGuid.ToString() }
$testVault | Add-Member ScriptMethod GetGUID { return $this.Guid }
$testVault | Add-Member ScriptMethod GetMetadataStructureVersionID { return 487 }
$blueprintFile = Join-Path $repoRoot 'blueprints\spikes\provision-one-person.json'
$checks = 0

function Assert-Condition([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

function Assert-Code([string]$Label, [string]$Code, [scriptblock]$Command) {
    $actual = ''
    try { & $Command } catch { $actual = [string]$_.Exception.Data['Code'] }
    Assert-Condition $Label ($actual -ceq $Code)
}

function Copy-TestValue($Value) {
    return (ConvertTo-Json -InputObject $Value -Depth 100 -Compress | ConvertFrom-Json -AsHashtable)
}

function New-RealPlannerPlan([scriptblock]$Change = {}) {
    $resolvedPath = $blueprintFile
    $checksum = (Get-FileHash -LiteralPath $resolvedPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $blueprint = Get-Content -LiteralPath $resolvedPath -Raw | ConvertFrom-Json -AsHashtable
    $inventory = @{ loginAccount = @(); user = @(); userGroup = @() }
    & $Change $blueprint $inventory
    . $plannerResultCode
    $hasPeopleToProvision = $blueprint.Contains('peopleToProvision')
    $hasSecurityChanges = $blueprint.Contains('usersAndGroups') -or $hasPeopleToProvision
    . $securityBlock
    if ($result.errors.Count -ne 0) { throw 'Real planner refused the offline fixture.' }
    $vault = $testVault
    $fingerprint = Get-Fingerprint $vault $inventory @()
    . $summaryCode
    $planId = [guid]::NewGuid().ToString()
    . $planCode
    if ($null -ne $securityChanges) { $plan.securityChanges = $securityChanges }
    return $plan
}

# All external boundaries below are in-memory mocks. No real adapter is loaded.
function Get-StoredPlan([string]$Id) { return $script:testPlan }
function Get-Journal([string]$Id) { if ($script:failure -ceq 'existing journal') { return @{ status = 'complete' } } }
function Test-ConsoleAvailable { return $script:failure -cne 'noninteractive' }
function Read-Host([string]$Prompt) {
    if ($script:failure -ceq 'invalid answer') { return 'invalid' }
    if ($script:failure -ceq 'design answer' -and $Prompt -match 'Stop B') { return 'no' }
    if ($script:failure -ceq 'admin answer' -and $Prompt -match 'Admin') { return 'no' }
    return 'yes'
}
function Write-ProvisioningRunRecord($Plan, $Answers, [string]$Path) {
    if ($script:failure -ceq 'run record') { throw 'ZZ_SPIKE mock record failure' }
    $script:records.Add((New-ProvisioningRunRecord $Plan $Answers))
}
function Invoke-PlanVerify([string]$Id) {
    return @{ ok = ($script:failure -cne 'verification'); errors = @() }
}
function Connect-BridgeVault {
    $script:calls.Add('connect')
    return @{ Server = $null; Vault = $testVault }
}
function New-ProvisioningMFilesAdapter($Server, $Vault) {
    $script:calls.Add('adapter boundary')
    return @{}
}
function Get-Counts($Vault) { return @{ metadataVersion = 487 } }
function Write-ProvisioningEvidenceFile($Path, $Before, $After = $null) {
    if ($script:failure -ceq 'evidence') { throw 'ZZ_SPIKE mock evidence failure' }
    $script:records.Add((New-ProvisioningEvidence $Before))
}
function Use-ApprovalFile([string]$Action, [string]$Id, [string]$Hash) {
    $script:calls.Add('approval boundary')
    if ($script:failure -ceq 'approval rejected') {
        Add-Error 'E_NOT_APPROVED' 'ZZ_SPIKE mock approval refused.' 'approval'
        return $null
    }
    return @{ action = $Action; planId = $Id; fingerprint = $Hash }
}
function Save-Journal($Journal) { $script:savedJournal = $Journal }
function Get-JournalPath([string]$Id) { return (Join-Path $repoRoot 'docs\ZZ_SPIKE_memory_only.json') }
function New-ProvisioningApplyAdapter($RealAdapter, $Fields, [string]$AssemblyPath) {
    $adapter = [ordered]@{
        GetSnapshot = {
            $script:snapshotReads++
            if ($script:failure -ceq 'snapshot error' -or
                ($script:failure -ceq 'second snapshot error' -and $script:snapshotReads -eq 2)) {
                throw 'ZZ_SPIKE mock snapshot failure'
            }
            if ($script:failure -ceq 'snapshot null' -or
                ($script:failure -ceq 'second snapshot null' -and $script:snapshotReads -eq 2)) { return $null }
            return $script:state
        }
        AddLoginAccount = {
            param($Payload, $Password)
            $script:calls.Add('create login')
            if ($script:failure -ceq 'login create') { throw "ZZ_SPIKE rejected $Password" }
            $script:state.loginAccounts = @(@{ name = $Payload.plannedIdentifier; fullName = $Payload.fullName })
        }
        AddUserAccount = {
            param($Payload)
            $script:calls.Add('create user')
            if ($script:failure -ceq 'user create') { throw 'ZZ_SPIKE mock user failure' }
            if ($script:failure -ceq 'user id') { return @{} }
            $script:state.users = @(@{ id = 701; name = $Payload.plannedName; loginName = $Payload.LoginName })
            return @{ ID = 701 }
        }
        GetLoginAccountOfUser = {
            param($UserId)
            if ($script:failure -ceq 'association read') { throw 'ZZ_SPIKE mock association failure' }
            if ($script:failure -ceq 'association mismatch') { return @{ AccountName = 'ZZ_SPIKE_other' } }
            return @{ AccountName = $script:testPlan.securityChanges.items[0].loginName }
        }
    }
    if ($script:failure -ceq 'adapter incomplete') { $adapter.Remove('AddUserAccount') }
    return $adapter
}

function Reset-ApplyCase([string]$Failure = '') {
    $script:failure = $Failure
    $testVault.Name = $ExpectedVaultName
    $testVault.Guid = $ExpectedVaultGuid.ToString()
    $script:testPlan = New-RealPlannerPlan
    . $applyResultCode
    $script:result = $result
    $script:calls = [System.Collections.Generic.List[string]]::new()
    $script:records = [System.Collections.Generic.List[object]]::new()
    $script:state = @{ loginAccounts = @(); users = @(); userGroups = @() }
    $script:savedJournal = $null
    $script:snapshotReads = 0
    $script:ApprovalFile = 'ZZ_SPIKE_IN_MEMORY_APPROVAL'
}

function Invoke-TestApply([bool]$DoApply = $true) {
    Invoke-ProvisioningGuardScope $true $true 'testVault' {
        Invoke-ApplyPlan $script:testPlan.planId $DoApply
    }
}

$scopeDefinitions = @($bridgeAst.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
    $node.Name -ceq 'Test-ProvisioningFirstPassPlanShape'
}, $true))
Assert-Condition 'bridge uses the library scope check without a duplicate' ($scopeDefinitions.Count -eq 0)
$basePlan = New-RealPlannerPlan
Assert-Condition 'real planner stores the person in both item lists' (
    $basePlan.items.Count -eq 1 -and $basePlan.securityChanges.items.Count -eq 1 -and
    $basePlan.items[0].kind -ceq 'personProvisioning'
)
Assert-Condition 'real-planner person-only plan is accepted' ($null -eq (Test-ProvisioningFirstPassPlanShape $basePlan))

$scopeCases = [ordered]@{
    'metadata item' = { param($p) $extra = Copy-TestValue $p.items[0]; $extra.kind = 'propertyDef'; $p.items += $extra }
    'two persons' = { param($p) $p.items += Copy-TestValue $p.items[0]; $p.securityChanges.items += Copy-TestValue $p.items[0] }
    'group' = { param($p) $extra = Copy-TestValue $p.items[0]; $extra.kind = 'userGroup'; $p.securityChanges.items += $extra }
    'membership' = { param($p) $extra = Copy-TestValue $p.items[0]; $extra.kind = 'userGroupMember'; $p.securityChanges.items += $extra }
    'top-level second person' = { param($p) $p.items += Copy-TestValue $p.items[0] }
    'top-level group' = { param($p) $p.items[0].kind = 'userGroup' }
    'mismatched copies' = { param($p) $p.items[0].name = 'ZZ_SPIKE_Other Person' }
    'non-spike name' = { param($p) $p.items[0].name = $p.securityChanges.items[0].name = 'Other Person' }
    'login skip' = { param($p) $p.items[0].loginAction = $p.securityChanges.items[0].loginAction = 'skip' }
    'vault user skip' = { param($p) $p.items[0].vaultUserAction = $p.securityChanges.items[0].vaultUserAction = 'skip' }
    'vault user update' = { param($p) $p.items[0].vaultUserAction = $p.securityChanges.items[0].vaultUserAction = 'update' }
}
foreach ($case in $scopeCases.Keys) {
    Reset-ApplyCase
    $script:testPlan = Copy-TestValue $basePlan
    & $scopeCases[$case] $script:testPlan
    Assert-Code "$case refused through apply guard" 'E_PROVISIONING_FIRST_PASS_SCOPE' { Invoke-TestApply }
    Assert-Condition "$case makes no external call" ($calls.Count -eq 0)
}

Reset-ApplyCase
Assert-Code 'default apply guard remains closed' 'E_USER_PROVISIONING_APPLY_GUARD_CLOSED' {
    Invoke-ApplyPlan $testPlan.planId $true
}
Invoke-TestApply
Assert-Condition 'real-planner plan completes every apply-path check with mocks' (
    $result.errors.Count -eq 0 -and $result.provisioning.ok -and $result.provisioning.writtenCount -eq 2 -and
    $savedJournal.entries.Count -eq 2 -and ($calls -join ',') -ceq
        'connect,adapter boundary,approval boundary,create login,create user'
)
Assert-Condition 'guard closes after successful mock apply' (-not (Test-ProvisioningGuardOpen))
$happyJournal = $savedJournal
$happyState = Copy-TestValue $state
$safeRecords = ConvertTo-Json -InputObject @($records) -Depth 50
$identifier = [string]$testPlan.securityChanges.items[0].loginName
$temporary = Get-ProvisioningD60Value $testPlan.securityChanges.items[0].name $identifier
Assert-Condition 'run record and evidence omit identifier and temporary value' (
    $safeRecords -cnotmatch ('"' + [regex]::Escape($identifier) + '"') -and
    $safeRecords -cnotmatch ('"' + [regex]::Escape($temporary) + '"')
)

$failureCases = [ordered]@{
    'existing journal' = 'E_PLAN_STALE'; 'noninteractive' = 'E_PROVISIONING_GUARD_INTERACTIVE'
    'design answer' = 'E_NOT_APPROVED'; 'admin answer' = 'E_MFILES_ADMIN_OFFLINE'
    'run record' = 'E_RUN_RECORD'; 'verification' = 'E_PLAN_STALE'
    'snapshot error' = 'E_API_READ'; 'snapshot null' = 'E_API_READ'
    'evidence' = 'E_EVIDENCE_WRITE'; 'approval rejected' = 'E_NOT_APPROVED'
    'adapter incomplete' = 'E_API'; 'second snapshot error' = 'E_API_READ'
    'second snapshot null' = 'E_API_READ'; 'login create' = 'E_APPLY_FAILED'
    'user create' = 'E_APPLY_FAILED'; 'user id' = 'E_API'
    'association read' = 'E_API_READ'; 'association mismatch' = 'E_ASSOCIATION_MISMATCH'
    'wrong vault' = 'E_VAULT_NOT_ALLOWED'; 'wrong guid' = 'E_VAULT_NOT_ALLOWED'
    'connected vault' = 'E_VAULT_NOT_ALLOWED'; 'connected guid' = 'E_VAULT_NOT_ALLOWED'
    'blueprint missing' = 'E_PLAN_STALE'; 'blueprint changed' = 'E_PLAN_STALE'
    'design missing' = 'E_NOT_APPROVED'; 'no approval' = 'E_NOT_APPROVED'
    'conflict' = 'E_DIFFERS'; 'refused disposition' = 'E_DIFFERS'; 'unsupported create' = 'E_UNSUPPORTED'
    'existing login' = 'E_PLAN_STALE'
    'existing full name' = 'E_PLAN_STALE'; 'existing user' = 'E_PLAN_STALE'
    'invalid identifier' = 'E_LOGIN_IDENTIFIER_INVALID'
}
foreach ($case in $failureCases.Keys) {
    Reset-ApplyCase $case
    $person = $testPlan.securityChanges.items[0]
    switch -CaseSensitive ($case) {
        'wrong vault' { $testPlan.target.vaultName = 'ZZ_SPIKE_other' }
        'wrong guid' { $testPlan.target.vaultGuid = [guid]::Empty.ToString() }
        'connected vault' { $testVault.Name = 'ZZ_SPIKE_other' }
        'connected guid' { $testVault.Guid = [guid]::Empty.ToString() }
        'blueprint missing' { $testPlan.blueprintPath = Join-Path $repoRoot 'blueprints\spikes\ZZ_SPIKE_missing.json' }
        'blueprint changed' { $testPlan.blueprintSha256 = 'ZZ_SPIKE_changed' }
        'design missing' { $testPlan.designApproved = $false }
        'no approval' { $script:ApprovalFile = '' }
        'conflict' { $testPlan.summary.conflict = 1 }
        'refused disposition' { $person.action = 'refuse' }
        'unsupported create' { $person.action = 'create' }
        'existing login' { $state.loginAccounts = @(@{ name = $person.loginName; fullName = $person.name }) }
        'existing full name' { $state.loginAccounts = @(@{ name = 'ZZ_SPIKE_other'; fullName = $person.name }) }
        'existing user' { $state.users = @(@{ id = 702; name = $person.vaultUserName; loginName = $person.loginName }) }
        'invalid identifier' { $person.loginName = 'ZZ_SPIKE_invalid' }
    }
    Invoke-TestApply
    Assert-Condition "$case stops with the expected error" (@($result.errors.code) -contains $failureCases[$case])
    Assert-Condition "$case closes the guard" (-not (Test-ProvisioningGuardOpen))
    if ($case -notin @('login create', 'user create', 'user id', 'association read', 'association mismatch')) {
        Assert-Condition "$case performs no provisioning write" (@($calls | Where-Object { $_ -like 'create *' }).Count -eq 0)
    }
    if ($case -ceq 'login create') {
        $errorText = ConvertTo-Json -InputObject @($result.errors) -Depth 20
        Assert-Condition 'API error keeps context and redacts the temporary value' (
            $errorText.Contains('ZZ_SPIKE rejected [REDACTED]') -and -not $errorText.Contains($temporary)
        )
    }
}

Reset-ApplyCase 'invalid answer'
Assert-Code 'invalid typed human answer refuses' 'E_PREFLIGHT_ANSWER' { Invoke-TestApply }
Assert-Condition 'guard closes after invalid typed answer' (-not (Test-ProvisioningGuardOpen))
Reset-ApplyCase
Invoke-TestApply $false
Assert-Condition 'apply switch remains required' (@($result.errors.code) -contains 'E_PROVISIONING_APPLY_REQUIRED' -and $calls.Count -eq 0)
$fields = Get-ProvisioningFirstPassApiFields
$fields.LoginAccount.UserName = '{{UNVERIFIED_LOGIN_USER_NAME}}'
Assert-Condition 'remaining API-field gate refuses placeholders with real-planner items' (
    -not (Test-ProvisioningFirstPassApiFields $fields $basePlan.securityChanges.items)
)
Assert-Condition 'Test-ApplyGates still checks blueprint design approval' (& {
    . $applyResultCode
    $blueprint = Get-PlanBlueprint $basePlan
    $blueprint.approval.design = $false
    Test-ApplyGates $basePlan $blueprint @{ ok = $true; errors = @() }
    return @($result.errors.code) -contains 'E_NOT_APPROVED'
})

foreach ($journal in @($happyJournal, (Copy-TestValue $happyJournal))) {
    Assert-Condition 'real apply journal is accepted before and after JSON serialization' (Test-ProvisioningFirstPassJournal $journal)
    foreach ($command in @('Readback', 'Rollback')) {
        $guard = "Assert-UserGroup${command}Guard"
        $closedCode = "E_USER_PROVISIONING_$($command.ToUpperInvariant())_GUARD_CLOSED"
        Assert-Code "$command remains closed by default for the real journal" $closedCode { & $guard $journal }
        Invoke-ProvisioningGuardScope $true $true 'testVault' { & $guard $journal }
        foreach ($kind in @('propertyDef', 'userGroup', 'userGroupMember', 'group', 'membership')) {
            $mixed = Copy-TestValue $journal
            $extra = Copy-TestValue $mixed.entries[0]
            $extra.kind = $kind
            $mixed.entries += $extra
            Assert-Code "$command refuses mixed $kind journal" 'E_PROVISIONING_FIRST_PASS_SCOPE' {
                Invoke-ProvisioningGuardScope $true $true 'testVault' { & $guard $mixed }
            }
        }
    }
}
$partial = Copy-TestValue $happyJournal
$partial.entries = @($partial.entries[0])
Assert-Condition 'partial one-login journal remains eligible for guarded recovery' (Test-ProvisioningFirstPassJournal $partial)
$mixed = Copy-TestValue $partial
$extra = Copy-TestValue $mixed.entries[0]
$extra.kind = 'propertyDef'
$mixed.entries += $extra
Assert-Condition 'unknown entry cannot hide in a two-entry journal' (-not (Test-ProvisioningFirstPassJournal $mixed))
$duplicate = Copy-TestValue $happyJournal
$duplicate.entries[1] = Copy-TestValue $duplicate.entries[0]
Assert-Condition 'duplicate login journal refuses' (-not (Test-ProvisioningFirstPassJournal $duplicate))
$scalar = Copy-TestValue $partial
$scalar.entries = $scalar.entries[0]
Assert-Condition 'scalar journal entries remain invalid' (-not (Test-ProvisioningFirstPassJournal $scalar))

$script:state = $happyState
$script:failure = ''
$recoveryAdapter = @{
    GetLoginAccounts = { $script:state.loginAccounts | ForEach-Object { @{ AccountName = $_.name; FullName = $_.fullName } } }
    GetUserAccounts = { $script:state.users | ForEach-Object { @{ ID = $_.id; LoginName = $_.loginName } } }
    GetUserGroupList = { return @() }
    GetUserGroupAdmin = { throw 'ZZ_SPIKE unexpected group operation' }
    GetLoginAccountOfUser = { param($Id) return @{ AccountName = $script:state.users[0].loginName } }
    GetUserDependencies = { return @{ known = $true; objects = @(); createdObjects = @(); memberships = @(); references = @() } }
    GetGroupDependencies = { throw 'ZZ_SPIKE unexpected group dependencies' }
    GetLoginDependencies = { return @{ known = $true; otherVaultUsers = @(); otherVaults = @(); references = @() } }
    RemoveUserAccount = { param($Id) $script:state.users = @() }
    RemoveLoginAccount = { param($Name) $script:state.loginAccounts = @() }
}
$readback = Invoke-ProvisioningReadbackWithAdapter $happyJournal $recoveryAdapter
Assert-Condition 'real apply journal passes real readback engine with mocks' ($readback.ok -and $readback.summary.matched -eq 2)
$rollback = Invoke-ProvisioningRollbackWithAdapter $happyJournal $recoveryAdapter
Assert-Condition 'real apply journal passes real rollback engine with mocks' (
    $rollback.ok -and $rollback.summary.removed -eq 2 -and $state.users.Count -eq 0 -and $state.loginAccounts.Count -eq 0
)
Assert-Condition 'production guard ends closed' (-not (Test-ProvisioningGuardOpen))
Write-Output "PASS: D58 step 8b2 completed offline ($checks checks; no files written; no real adapters used)."
