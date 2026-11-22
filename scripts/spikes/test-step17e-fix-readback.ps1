# Step 17e-fix (PRD D52): offline regression for the workflow permission readback call site.
# The fake ACL is enumerable, like the server-returned AccessControlList (GetEnumerator, default Item),
# which the Step 17d2 fakes were not. No vault or server connection.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:commandRoot = Join-Path $root 'scripts'
. (Join-Path $script:commandRoot '_mfiles-common.ps1')
. (Join-Path $script:commandRoot 'lib\provisioning-apply.ps1')

# Like the server's StateAdmin and StateTransition COM objects: no default member, so indexing one with [0]
# fails with the live message instead of returning the object (proven live 2026-11-21).
Add-Type -TypeDefinition @'
public class FakeComStateAdmin {
    public int ID; public string Name; public object StateACL;
    public bool ActionSendNotification; public object ActionSendNotificationDefinition;
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
public class FakeComStateTransition {
    public int ID; public string Name; public int FromState; public int ToState; public int TriggerMode; public object AccessControlList;
    public object this[int index] { get { throw new System.MissingMemberException("Error while invoking [PROPERTYGET, DISPID(0)]. Could not find member."); } }
}
'@

class FakeAcl : System.Collections.IEnumerable {
    [object]$CustomComponent
    [System.Collections.Generic.List[object]]$Entries
    FakeAcl([object]$Component, [object[]]$EntryObjects) {
        $this.CustomComponent = $Component
        $this.Entries = [System.Collections.Generic.List[object]]::new()
        foreach ($e in $EntryObjects) { $this.Entries.Add($e) }
    }
    [System.Collections.IEnumerator] GetEnumerator() { return $this.Entries.GetEnumerator() }
}

$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $script:commandRoot 'bridge-apply.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw 'Cannot parse bridge-apply.ps1.' }
foreach ($node in @($ast.EndBlock.Statements | Where-Object {
    $_ -is [System.Management.Automation.Language.FunctionDefinitionAst]
})) {
    . ([scriptblock]::Create($node.Extent.Text.Replace('$PSScriptRoot', '$script:commandRoot')))
}

$script:passed = 0
function Assert-Test([string]$Name, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Name" }
    $script:passed++
    Write-Output "PASS: $Name"
}

# Values as the server returned them on 2026-11-21: 0 Deny, 1 Allow, 2 NotSet.
function New-FakeAcl([int]$GroupId, [int]$Read, [int]$Edit, [int]$Delete = 2, [int]$Change = 2) {
    $key = [pscustomobject]@{ UserOrGroupID = $GroupId; IsGroup = $true; IsPseudoUser = $false }
    $data = [pscustomobject]@{ ReadPermission = $Read; EditPermission = $Edit; DeletePermission = $Delete; ChangePermissionsPermission = $Change }
    $container = [pscustomobject]@{ key = $key; data = $data }
    $container | Add-Member ScriptMethod GetKeys { return , @($this.key) }
    $container | Add-Member ScriptMethod At { param($k) if ($k.UserOrGroupID -eq $this.key.UserOrGroupID) { return $this.data } return $null }
    $component = [pscustomobject]@{ AccessControlEntries = $container }
    # The enumerated entry stands for the AccessControlEntry the real ACL yields; it has no CustomComponent.
    $entry = [pscustomobject]@{ Kind = 'AccessControlEntry'; UserOrGroupID = $GroupId }
    # Unary comma: function output would otherwise unroll the enumerable fake, just like the defect.
    return , [FakeAcl]::new($component, @($entry))
}

$script:states = [System.Collections.Generic.List[object]]::new()
$script:transitions = [System.Collections.Generic.List[object]]::new()
$workflowAdmin = [pscustomobject]@{
    Workflow = [pscustomobject]@{ ID = 116; Name = 'ZZ_SPIKE_WF_Permissions' }
    SemanticAliases = [pscustomobject]@{ Value = '' }
    States = $script:states; StateTransitions = $script:transitions
}
$ops = [pscustomobject]@{}
$ops | Add-Member ScriptMethod GetWorkflowsAdmin { return @($workflowAdmin) }
$ops | Add-Member ScriptMethod GetWorkflowAdmin { param($id) if ($id -ne 116) { throw 'Unexpected workflow.' } return $workflowAdmin }
$vault = [pscustomobject]@{ WorkflowOperations = $ops }

function Set-Owners([object]$DraftAcl, [object]$MoveAcl) {
    $script:states.Clear()
    $script:transitions.Clear()
    $state = [FakeComStateAdmin]::new()
    $state.ID = 137; $state.Name = 'ZZ_SPIKE_Draft'; $state.StateACL = $DraftAcl
    $script:states.Add($state)
    $transition = [FakeComStateTransition]::new()
    $transition.ID = 30; $transition.Name = 'ZZ_SPIKE_Move'; $transition.FromState = 137; $transition.ToState = 138
    $transition.AccessControlList = $MoveAcl
    $script:transitions.Add($transition)
}
function New-Permission([string]$Group, [int]$Id, [string]$Read, [string]$Edit) {
    return @{ group = $Group; vaultId = $Id; read = $Read; edit = $Edit; delete = 'NotSet'; changePermissions = 'NotSet' }
}
function New-Case([string]$Kind, [int]$Id, [string]$Name, $Permission) {
    $blueprintPermission = @{ group = $Permission.group; read = $Permission.read; edit = $Permission.edit; delete = $Permission.delete; changePermissions = $Permission.changePermissions }
    $entry = @{ kind = $Kind; vaultId = $Id; name = $Name; workflowId = 116; rollback = $true; permissions = @($Permission) }
    $work = [pscustomobject]@{ entry = @{ name = $Name; permissions = @($blueprintPermission) } }
    return @{ entry = $entry; work = $work }
}

$readers = New-Permission 'ZZ_SPIKE_Permission_Readers' 106 'Allow' 'NotSet'
$editors = New-Permission 'ZZ_SPIKE_Permission_Editors' 107 'Allow' 'Allow'
$draft = New-Case 'state' 137 'ZZ_SPIKE_Draft' $readers
$move = New-Case 'transition' 30 'ZZ_SPIKE_Move' $editors
$move.entry.fromStateId = 137
$move.entry.toStateId = 138
$move.entry.fromRef = 'draft'
$move.entry.toRef = 'ready'
$move.work.entry.from = 'draft'
$move.work.entry.to = 'ready'
$journal = @{ entries = @(
    @{ kind = 'state'; workflowId = 116; stateRef = 'draft'; vaultId = 137 },
    @{ kind = 'state'; workflowId = 116; stateRef = 'ready'; vaultId = 138 }) }

# 1. The fake reproduces the defect: the old if-expression pattern unrolls it.
$probe = New-FakeAcl 106 1 2
Assert-Test 'the fake ACL is held whole before the old pattern runs' ($probe -is [FakeAcl] -and @($probe.Entries).Count -eq 1)
$isState = $true
$unrolled = if ($isState) { $probe } else { $null }
Assert-Test 'fake ACL is unrolled by the old if-expression pattern (defect reproduced)' (
    $unrolled -isnot [FakeAcl] -and $unrolled.Kind -ceq 'AccessControlEntry')
$code = ''
try { [void](Get-WorkflowPermissionSnapshot $unrolled) } catch { $code = [string]$_.Exception.Data['Code'] }
Assert-Test 'the unrolled entry fails the snapshot (live symptom)' ($code -ceq 'E_READBACK')
Assert-Test 'the whole fake ACL passes the snapshot' (@(Get-WorkflowPermissionSnapshot $probe).Count -eq 1)

# 2. Fixed call site: matching ACLs read back as match.
Set-Owners (New-FakeAcl 106 1 2) (New-FakeAcl 107 1 1)
Assert-Test 'state readback matches a stored ACL that equals the plan' ((Test-WorkflowReadback $vault $draft.entry $draft.work $null) -ceq '')
$reason = Test-WorkflowReadback $vault $move.entry $move.work $journal
Assert-Test "transition readback matches a stored ACL that equals the plan (reason: '$reason')" ($reason -ceq '')

# 3. The live state on 2026-11-21: group 1 with read and edit Allow instead of the planned group.
Set-Owners (New-FakeAcl 1 1 1) (New-FakeAcl 107 1 1)
Assert-Test 'state readback reports the live principal difference' (
    (Test-WorkflowReadback $vault $draft.entry $draft.work $null) -ceq 'permission principal differs')
Assert-Test 'transition still matches beside a differing state' ((Test-WorkflowReadback $vault $move.entry $move.work $journal) -ceq '')

# 4. Value and absence mismatches.
Set-Owners (New-FakeAcl 106 1 1) (New-FakeAcl 107 1 2)
Assert-Test 'state readback reports an edit value difference' ((Test-WorkflowReadback $vault $draft.entry $draft.work $null) -ceq 'permission edit differs')
Assert-Test 'transition readback reports an edit value difference' ((Test-WorkflowReadback $vault $move.entry $move.work $journal) -ceq 'permission edit differs')
Set-Owners $null $null
$reason = ''
try { $reason = Test-WorkflowReadback $vault $draft.entry $draft.work $null } catch { $reason = [string]$_.Exception.Data['Code'] }
Assert-Test 'a missing ACL is reported, not read as a match' ($reason -cne '')

# 5. The fake owner reproduces the live failure when it is unrolled and indexed.
$owner = [FakeComStateAdmin]::new()
$unrolledOwners = if ($true) { @($owner) } else { $null }
# A COM object raises MissingMemberException here; PowerShell turns a .NET indexer's exception into $null.
# Either way the unrolled, indexed owner is not the owner, which is the failure the fix removes.
$indexed = $null
$threw = $false
try { $indexed = $unrolledOwners[0] } catch { $threw = $true }
Assert-Test 'fake owner fails like the live COM object when unrolled and indexed (no owner returned)' (
    $unrolledOwners -is [FakeComStateAdmin] -and ($threw -or -not [object]::ReferenceEquals($indexed, $owner)))

# 6. The call site no longer uses either if-expression assignment.
$source = [IO.File]::ReadAllText((Join-Path $script:commandRoot 'bridge-apply.ps1'))
Assert-Test 'bridge-apply.ps1 has no if-expression ACL assignment' (
    $source -notmatch '\$acl\s*=\s*if\s*\(\$isState\)')
Assert-Test 'bridge-apply.ps1 wraps the owner lookup in @()' (
    $source -notmatch '\$objects\s*=\s*if\s*\(\$isState\)' -and $source -match '\$objects\s*=\s*@\(if\s*\(\$isState\)')

Write-Output "PASS: $($script:passed) checks"
