$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:testScriptRoot = Join-Path $root 'scripts'
. (Join-Path $root 'scripts\_mfiles-common.ps1')
. (Join-Path $root 'scripts\lib\provisioning-apply.ps1')

function Import-Functions([string]$Path, [string[]]$Names) {
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    if ($errors.Count -ne 0) { throw "Parse errors in $Path." }
    foreach ($name in $Names) {
        $found = @($ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($found.Count -ne 1) { throw "Function $name not found exactly once." }
        $source = $found[0].Extent.Text.Replace("function $name", "function script:$name").Replace('$PSScriptRoot', '$script:testScriptRoot')
        . ([scriptblock]::Create($source))
    }
}
function Assert-Test([string]$Name, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Name" }
    Write-Output "PASS: $Name"
}
function Copy-Object($Value) { return (ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Value -Depth 100 -Compress) -AsHashtable) }
function New-TestResult {
    return [ordered]@{
        items = [System.Collections.Generic.List[object]]::new()
        errors = [System.Collections.Generic.List[object]]::new()
        warnings = [System.Collections.Generic.List[object]]::new()
    }
}
function Add-Error([string]$Code, [string]$Message, [string]$Where) {
    $script:result.errors.Add(@{ code = $Code; message = $Message; where = $Where })
}
function Add-Warning([string]$Code, [string]$Message, [string]$Where) {
    $script:result.warnings.Add(@{ code = $Code; message = $Message; where = $Where })
}

Import-Functions (Join-Path $root 'scripts\bridge-plan.ps1') @('Add-SecurityChanges', 'Add-WorkflowPermissionPlans')
Import-Functions (Join-Path $root 'scripts\bridge-apply.ps1') @(
    'New-BridgeError', 'Test-PermissionPlanScope', 'Assert-PermissionApplyGuard',
    'New-WorkflowPermissionAcl', 'Get-WorkflowPermissionSnapshot', 'Test-WorkflowPermissionReadback',
    'Get-RollbackTargets', 'Invoke-ApplyPlan', 'Invoke-Create', 'Get-EntryAlias',
    'Get-GroupsOnlySpikeNames', 'Test-GroupsOnlyPlanScope', 'Test-SetPermissionsPlanScope', 'Assert-SetPermissionsApplyGuard',
    'Test-TransitionCriteriaPlanScope', 'Assert-TransitionCriteriaApplyGuard',
    'Test-PreconditionPlanScope', 'Assert-PreconditionApplyGuard',
    'Test-AssignmentPlanScope', 'Assert-AssignmentApplyGuard',
    'Test-DateCriteriaPlanScope', 'Assert-DateCriteriaApplyGuard',
    'Test-ViewPlanScope', 'Assert-ViewApplyGuard', 'Get-VaultViewList'
)
$fixturePath = Join-Path $root 'blueprints\spikes\state-permissions.json'
$raw = [IO.File]::ReadAllText($fixturePath)
$fixture = ConvertFrom-Json -InputObject $raw -AsHashtable
Assert-Test 'fixture satisfies schema' (Test-Json -Json $raw -SchemaFile (Join-Path $root 'schema\blueprint-1.0.schema.json'))

$temp = Join-Path ([IO.Path]::GetTempPath()) ("bridge-17d-" + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $temp)
try {
    function Invoke-Check($Blueprint) {
        $path = Join-Path $temp 'fixture.json'
        [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $Blueprint -Depth 100), [Text.UTF8Encoding]::new($false))
        $output = & (Get-Command pwsh).Source -NoProfile -File (Join-Path $root 'scripts\bridge-check.ps1') -BlueprintPath $path
        return [pscustomobject]@{ code = $LASTEXITCODE; result = ($output | ConvertFrom-Json -AsHashtable) }
    }
    Assert-Test 'checker accepts fixture' ((Invoke-Check $fixture).code -eq 0)
    foreach ($case in @('null', 'empty', 'duplicate', 'extra', 'user', 'unknown', 'automatic', 'members')) {
        $bp = Copy-Object $fixture
        switch ($case) {
            'null' { $bp.workflows[0].states[0].permissions = $null }
            'empty' { $bp.workflows[0].states[0].permissions = @() }
            'duplicate' { $bp.workflows[0].states[0].permissions += @((Copy-Object $bp.workflows[0].states[0].permissions[0])) }
            'extra' { $bp.workflows[0].states[0].permissions[0].extra = $true }
            'user' { $bp.workflows[0].states[0].permissions[0].user = 'ZZ_SPIKE_User' }
            'unknown' { $bp.workflows[0].states[0].permissions[0].group = 'ZZ_SPIKE_Unknown' }
            'automatic' {
                $bp.workflows[0].transitions[0].automatic = $true
                $bp.workflows[0].transitions[0].condition = @{ property = 'ZZ_SPIKE_Date'; operator = '='; value = 1 }
            }
            'members' { $bp.usersAndGroups[0].members = @('ZZ_SPIKE_User') }
        }
        Assert-Test "checker rejects $case" ((Invoke-Check $bp).code -ne 0)
    }
    $bp = Copy-Object $fixture
    $bp.workflows[0].states[0].Remove('permissions')
    Assert-Test 'checker accepts absent optional permissions' ((Invoke-Check $bp).code -eq 0)
} finally {
    Remove-Item -LiteralPath (Join-Path $temp 'fixture.json') -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $temp -Force
}

$groups = @(
    [pscustomobject]@{ id = 101; name = 'ZZ_SPIKE_Permission_Readers'; members = @() },
    [pscustomobject]@{ id = 102; name = 'ZZ_SPIKE_Permission_Editors'; members = @() }
)
$inventory = @{ userGroup = $groups; user = @() }
$script:result = New-TestResult
$security = Add-SecurityChanges $fixture.usersAndGroups $inventory @{}
Assert-Test 'reuse-only groups are skipped' (@($security.items | Where-Object { $_.action -ceq 'skip' }).Count -eq 2)
$script:result = New-TestResult
$missing = Add-SecurityChanges $fixture.usersAndGroups @{ userGroup = @(); user = @() } @{}
Assert-Test 'missing reuse-only group refused' (
    @($missing.items | Where-Object { $_.action -ceq 'refuse' }).Count -eq 2 -and
    @($script:result.errors | Where-Object { $_.code -ceq 'E_MISSING_DEPENDENCY' }).Count -eq 2)
$script:result = New-TestResult
$ambiguous = Add-SecurityChanges $fixture.usersAndGroups @{ userGroup = @($groups[0], $groups[0], $groups[1]); user = @() } @{}
Assert-Test 'ambiguous reuse-only group refused' (
    @($ambiguous.items | Where-Object { $_.name -ceq 'ZZ_SPIKE_Permission_Readers' -and $_.action -ceq 'refuse' }).Count -eq 1)

$script:result = New-TestResult
$wf = $fixture.workflows[0]
$items = [System.Collections.Generic.List[object]]::new()
$items.Add(@{ kind = 'workflow'; key = $wf.name; name = $wf.name; action = 'create' })
foreach ($group in $security.items) { $items.Add($group) }
$decisions = [System.Collections.Generic.List[object]]::new()
foreach ($kind in @('state', 'transition')) {
    $children = if ($kind -ceq 'state') { $wf.states } else { $wf.transitions }
    foreach ($child in $children) {
        $item = @{ kind = $kind; key = "$($wf.name)/$($child.name)"; name = $child.name; action = 'create' }
        $items.Add($item)
        $decisions.Add([pscustomobject]@{ item = $item })
    }
}
Add-WorkflowPermissionPlans $fixture $security $decisions
Assert-Test 'planner binds the three permission lists' (
    $script:result.errors.Count -eq 0 -and
    @($items | Where-Object { $_.Contains('permissions') }).Count -eq 3)
$plan = @{ items = @($items); securityChanges = $security }
Assert-Test 'exact permission scope accepted' (Test-PermissionPlanScope $plan $fixture)
$OpenPermissionGuard = $false
$threw = $false
try { Assert-PermissionApplyGuard $plan $fixture } catch { $threw = $_.Exception.Data['Code'] -ceq 'E_PERMISSION_GUARD_CLOSED' }
Assert-Test 'permission guard closed by default' $threw
$OpenPermissionGuard = $true
Assert-PermissionApplyGuard $plan $fixture
Assert-Test 'explicit guard accepts exact scope' $true
foreach ($case in @('extra-item', 'extra-security', 'wrong-id', 'duplicate', 'null', 'empty', 'actions', 'automatic', 'other-workflow')) {
    $bp = Copy-Object $fixture
    $p = Copy-Object $plan
    switch ($case) {
        'extra-item' { $p.items += @(@{ kind = 'class'; key = 'x'; name = 'x'; action = 'create' }) }
        'extra-security' { $p.securityChanges.items += @(@{ kind = 'userGroupMember'; name = 'x'; action = 'add' }) }
        'wrong-id' { ($p.items | Where-Object { $_.kind -ceq 'state' })[0].permissions[0].vaultId = 999 }
        'duplicate' { $bp.workflows[0].states[0].permissions += @((Copy-Object $bp.workflows[0].states[0].permissions[0])) }
        'null' { $bp.workflows[0].states[0].permissions = $null }
        'empty' { $bp.workflows[0].states[0].permissions = @() }
        'actions' { $bp.workflows[0].states[0].actions = @() }
        'automatic' { $bp.workflows[0].transitions[0].automatic = $true }
        'other-workflow' { $bp.workflows += @((Copy-Object $bp.workflows[0])) }
    }
    Assert-Test "scope rejects $case" (-not (Test-PermissionPlanScope $p $bp))
}

function ConvertTo-PlanGuid([string]$Id) { return $Id }
function Get-StoredPlan([string]$Id) { return $plan }
function Test-PlanTarget($Value) { return $true }
function Get-PlanBlueprint($Value) { return $fixture }
function Test-NotificationGroupPlanScope($Value, $Blueprint) { return $false }
function Connect-BridgeVault { throw 'Unexpected fake vault connection.' }
$plan.target = @{ vaultName = 'testVault' }
$script:result = New-TestResult
$OpenPermissionGuard = $false
$threw = $false
try { Invoke-ApplyPlan 'fake' $true } catch { $threw = $_.Exception.Data['Code'] -ceq 'E_PERMISSION_GUARD_CLOSED' }
Assert-Test 'production apply guard refuses before connecting' $threw
$script:permissionScopePlan = $plan
$script:permissionScopeBlueprint = $fixture
foreach ($kind in @('state', 'transition')) {
    $item = @($items | Where-Object { $_.kind -ceq $kind })[0]
    $child = if ($kind -ceq 'state') { $wf.states[0] } else { $wf.transitions[0] }
    $work = @{ kind = $kind; name = $child.name; entry = $child; planItem = $item }
    $threw = $false
    try { Invoke-Create $null $work 1 1 2 } catch { $threw = $_.Exception.Data['Code'] -ceq 'E_PERMISSION_GUARD_CLOSED' }
    Assert-Test "production $kind create guard refuses before COM" $threw
}

function New-WorkflowNotificationComObject([string]$TypeName) {
    switch ($TypeName) {
        'AccessControlListClass' { return [pscustomobject]@{ CustomComponent = $null } }
        'AccessControlListComponentClass' { return [pscustomobject]@{ AccessControlEntries = $null } }
        'AccessControlEntryKeyClass' {
            $key = [pscustomobject]@{ UserOrGroupID = 0; IsGroup = $false; IsPseudoUser = $false }
            $key | Add-Member ScriptMethod SetUserOrGroupID { param($id, $group) $this.UserOrGroupID = $id; $this.IsGroup = $group }
            return $key
        }
        'AccessControlEntryDataClass' {
            $data = [pscustomobject]@{ ReadPermission = 0; EditPermission = 0; DeletePermission = 0; ChangePermissionsPermission = 0 }
            $data | Add-Member ScriptMethod SetAllPermissions { param($value) $this.ReadPermission = $value; $this.EditPermission = $value; $this.DeletePermission = $value; $this.ChangePermissionsPermission = $value }
            return $data
        }
        'AccessControlEntryContainerClass' {
            $container = [pscustomobject]@{ pairs = [System.Collections.Generic.List[object]]::new() }
            $container | Add-Member ScriptMethod Add { param($key, $data) $this.pairs.Add(@{ key = $key; data = $data }) }
            $container | Add-Member ScriptMethod GetKeys { return ,@($this.pairs | ForEach-Object { $_.key }) }
            $container | Add-Member ScriptMethod At { param($key) return @($this.pairs | Where-Object { $_.key.UserOrGroupID -eq $key.UserOrGroupID })[0].data }
            return $container
        }
        default { throw "Unexpected type $TypeName" }
    }
}
$plannedPermission = @($items | Where-Object { $_.kind -ceq 'state' })[0].permissions
$acl = New-WorkflowPermissionAcl $plannedPermission
Assert-Test 'fake ACL roundtrip matches' ((Test-WorkflowPermissionReadback $acl $plannedPermission) -ceq '')
$bad = @(Copy-Object $plannedPermission)
$bad[0].edit = 'Deny'
Assert-Test 'readback detects permission mismatch' ((Test-WorkflowPermissionReadback $acl $bad) -match 'differs')
$bad = @(Copy-Object $plannedPermission)
$bad[0].vaultId = 999
Assert-Test 'readback detects principal mismatch' ((Test-WorkflowPermissionReadback $acl $bad) -match 'principal')
$bad = @($plannedPermission[0], $plannedPermission[0])
Assert-Test 'readback detects extra duplicate entries' ((Test-WorkflowPermissionReadback $acl $bad) -ne '')

$journal = @{ entries = @(
    @{ kind = 'workflow'; seq = 1; rollback = $true; vaultId = 1 },
    @{ kind = 'state'; seq = 2; rollback = $true; vaultId = 2 },
    @{ kind = 'transition'; seq = 3; rollback = $true; vaultId = 3 },
    @{ kind = 'userGroup'; seq = 4; rollback = $false; vaultId = 101 }
) }
$targets = @(Get-RollbackTargets $journal)
Assert-Test 'rollback targets workflow first and retains reused group' (
    $targets.Count -eq 3 -and $targets[0].kind -ceq 'workflow' -and
    @($targets | Where-Object { $_.kind -ceq 'userGroup' }).Count -eq 0)
Write-Output 'PASS: Step 17d permission checks'
