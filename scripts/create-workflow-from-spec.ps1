<#
encoding: ASCII only (no BOM). Keep this file ASCII so it parses under
Windows PowerShell 5.1 and PowerShell 7+.

Creates an M-Files workflow (states, transitions, diagram positions) from a canvas spec -
the same JSON contract uix/workflow-canvas draws (see its README).

DRY-RUN BY DEFAULT. Without -Apply it connects, checks the target, prints the plan, and
writes nothing (CLAUDE.md section 4.5 plan/apply, MfilesProperties.md Decision 8 dry-run-first).

  # 1. Review the plan
  .\create-workflow-from-spec.ps1 -SpecPath ..\uix\workflow-canvas\sample-workflow.json -VaultGuid '{...}'
  # 2. Create it
  .\create-workflow-from-spec.ps1 -SpecPath ... -VaultGuid '{...}' -Apply
  # Rollback: delete the workflow this script created (name must match the spec).
  # Dry run without -Apply; -Apply writes rollback\<timestamp>_rollback-workflow\audit.json
  .\create-workflow-from-spec.ps1 -SpecPath ... -VaultGuid '{...}' -RollbackWorkflowId 123 -Apply
  # Then a property it created (must be declared under the spec's "properties")
  .\create-workflow-from-spec.ps1 -SpecPath ... -VaultGuid '{...}' -RollbackPropertyId 1057 -Apply

Transitions:
- "automatic": true REQUIRES a "condition" ({ property, operator, value }). It becomes an
  M-Files "criteria fulfilled" transition (TriggerMode 4) that fires when the condition holds.
  An automatic transition without a condition is rejected, because it would fire on every object.
- Manual transitions are left for a person to choose. Their "description" (written to the
  transition's Description in M-Files) should say exactly who decides and on what basis.
- Properties a condition uses can be declared under "properties"; missing ones are created
  on -Apply (dry-run reports them). -RollbackPropertyId removes one again (name must match).

Known limits, deliberately not papered over:
- No initial state is flagged. MFStateFlags has only None/TechnicalState - setting 1 (as
  push-to-vault.ps1 does) marks a technical state, not an initial one.
- Diagram positions go into IWorkflowAdmin.LayoutData (stateLayout only; transition paths
  are left for M-Files Admin to route). The format is reverse-engineered from real vaults
  (discovering.md section 9), never written before this script - -SkipLayout leaves it out.
#>
param(
    [Parameter(Mandatory=$true)] [string]$SpecPath,
    [Parameter(Mandatory=$true)] [string]$VaultGuid,
    [string]$ServerAddress = 'localhost',
    [string]$Port          = '2266',
    [switch]$Apply,
    [switch]$SkipLayout,
    [int]   $RollbackWorkflowId = 0,
    [int]   $RollbackPropertyId = 0
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_mfiles-common.ps1"

function Say  { param([string]$m) Write-Output "[INFO] $m" }
function Warn { param([string]$m) Write-Output "[WARN] $m" }
# Optional spec fields (name, automatic) may be absent; StrictMode throws on reading a missing one.
function Opt  { param($obj, [string]$prop) if ($obj.PSObject.Properties[$prop]) { $obj.$prop } else { $null } }

# M-Files built-in value list holding every workflow state; its items carry the state GUID
# LayoutData is keyed on (IStateAdmin itself has no GUID member).
$StatesValueList = 8
$CriteriaFulfilled = 4   # MFAutoStateTransitionMode.MFASTModeCriteriaFulfilled
$ConditionTypes = @{ '=' = 1; '!=' = 2; '>' = 3; '<' = 4; '>=' = 5; '<=' = 6 }   # MFConditionType
$DataTypes = @{ 'floating' = 3; 'integer' = 2; 'text' = 1; 'date' = 5 }            # MFDataType
# Non-criteria automatic triggers (MFAutoStateTransitionMode). These only fire once the
# state's own assignment action exists - the script records that in the state description.
# The older per-count modes (2 "one", 3 "all") are rejected on 26.10 with "Invalid advise flags";
# mode 6 is the current "assignment completed" trigger - the assignment action itself decides
# whether all assignees or any one of them must complete.
$Triggers = @{ 'allAssignmentsCompleted' = 6; 'assignmentRejected' = 7 }

function Test-Spec {
    param($spec)
    $errors = @()
    if (-not $spec.name) { $errors += 'missing workflow name' }
    if (-not $spec.states -or @($spec.states).Count -eq 0) { $errors += 'states must be non-empty' }
    $ids = @{}; $names = @{}
    foreach ($s in @($spec.states)) {
        if (-not $s.id -or -not $s.name) { $errors += "state missing id or name: $($s | ConvertTo-Json -Compress)"; continue }
        if ($ids.ContainsKey($s.id)) { $errors += "duplicate state id '$($s.id)'" }
        # States are matched back by name after the vault assigns IDs, so names must be unique too.
        if ($names.ContainsKey($s.name)) { $errors += "duplicate state name '$($s.name)'" }
        $ids[$s.id] = $s; $names[$s.name] = $true
    }
    foreach ($p in @(Opt $spec 'properties')) {
        if ($p -and -not $DataTypes.ContainsKey("$(Opt $p 'dataType')")) { $errors += "property '$(Opt $p 'name')' needs dataType floating|integer|text" }
    }
    foreach ($t in @($spec.transitions)) {
        if (-not $ids.ContainsKey($t.from)) { $errors += "transition from unknown state '$($t.from)'" }
        if (-not $ids.ContainsKey($t.to))   { $errors += "transition to unknown state '$($t.to)'" }
        $c = Opt $t 'condition'
        if ((Opt $t 'automatic') -and -not $c) { $errors += "automatic transition $($t.from)->$($t.to) has no condition" }
        if ($c) {
            if (-not (Opt $t 'automatic')) { $errors += "transition $($t.from)->$($t.to) has a condition but is not automatic" }
            if (Opt $c 'trigger') {
                if (-not $Triggers.ContainsKey("$($c.trigger)")) { $errors += "transition $($t.from)->$($t.to): trigger must be one of $($Triggers.Keys -join ' ')" }
            } else {
                if (-not $ConditionTypes.ContainsKey("$(Opt $c 'operator')")) { $errors += "transition $($t.from)->$($t.to): operator must be one of $($ConditionTypes.Keys -join ' ')" }
                if (-not (Opt $c 'property')) { $errors += "transition $($t.from)->$($t.to): condition needs a property (or a trigger)" }
                if ((Opt $c 'function') -and $c.function -ne 'daysTo') { $errors += "transition $($t.from)->$($t.to): only function 'daysTo' is supported" }
            }
        }
    }
    return ,$errors
}

$srvApp = $null; $vault = $null
try {
    if (-not (Test-Path $SpecPath)) { throw "Spec not found: $SpecPath" }
    # -Encoding UTF8: the default OEM codepage mangles accented state names (see push-to-vault.ps1).
    $spec = Get-Content $SpecPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $specErrors = Test-Spec $spec
    if ($specErrors.Count) { throw "Invalid spec: $($specErrors -join '; ')" }
    $stateById = @{}; foreach ($s in $spec.states) { $stateById[$s.id] = $s }

    Say "Connecting to $ServerAddress (Windows SSO)..."
    $srvApp = New-Object -ComObject MFilesAPI.MFilesServerApplication
    $srvApp.Connect(1, $null, $null, $null, 'ncacn_ip_tcp', $ServerAddress, $Port, '', $true) | Out-Null
    $target = @($srvApp.GetOnlineVaults()) | Where-Object { $_.GUID -ieq $VaultGuid }
    if (-not $target) { throw "Vault $VaultGuid is not online on $ServerAddress" }
    $vaultName = $target.Name
    $vault = $srvApp.LogInAsUserToVault($VaultGuid, $null, 1, $null, $null, $null)
    Say "Vault: '$vaultName' $VaultGuid"

    $existing = @(@($vault.WorkflowOperations.GetWorkflowsAdmin()) | Where-Object { $_.Workflow.Name -ieq $spec.name })

    # Resolve condition properties by name (never by hard-coded ID - CLAUDE.md section 4.1).
    $propIdByName = @{}
    foreach ($pd in $vault.PropertyDefOperations.GetPropertyDefs()) { $propIdByName[$pd.Name] = $pd.ID }
    $specProps = @(Opt $spec 'properties') | Where-Object { $_ }
    $propsToCreate = @($specProps | Where-Object { -not $propIdByName.ContainsKey($_.name) })
    foreach ($t in $spec.transitions) {
        $c = Opt $t 'condition'
        if ($c -and -not (Opt $c 'trigger') -and -not $propIdByName.ContainsKey($c.property) -and -not ($propsToCreate | Where-Object { $_.name -eq $c.property })) {
            throw "Condition property '$($c.property)' doesn't exist in the vault and isn't declared under 'properties'"
        }
    }

    # ---- Rollback mode -------------------------------------------------------------------
    # A delete is a write too, so it gets the same self-kept record as a create (section 4.5):
    # the audit is saved as 'started' before the delete and updated with the outcome after.
    $rollbackWithAudit = {
        param([string]$kind, [int]$targetId, [string]$targetName, [scriptblock]$delete)
        $dir = Join-Path $PSScriptRoot "..\rollback\$(Get-Date -Format 'yyyy-MM-dd_HHmmss')_rollback-$kind"
        New-Item -ItemType Directory -Force $dir | Out-Null
        Copy-Item $SpecPath (Join-Path $dir 'spec.json')
        $rb = [ordered]@{ startedAt = (Get-Date).ToString('o'); vaultName = $vaultName; vaultGuid = $VaultGuid
                          target = $kind; targetId = $targetId; nameChecked = $targetName
                          operator = "$env:USERDOMAIN\$env:USERNAME"; result = 'started' }
        $saveRb = { $rb | ConvertTo-Json | Set-Content (Join-Path $dir 'audit.json') -Encoding UTF8 }
        & $saveRb
        try { & $delete | Out-Null }
        catch { $rb.result = "failed: $($_.Exception.Message)"; & $saveRb; throw }
        $rb.finishedAt = (Get-Date).ToString('o'); $rb.result = 'deleted'; & $saveRb
        $dir
    }
    if ($RollbackPropertyId -gt 0) {
        $pdName = $vault.PropertyDefOperations.GetPropertyDef($RollbackPropertyId).Name
        if (-not ($specProps | Where-Object { $_.name -ceq $pdName })) {
            throw "Property $RollbackPropertyId is '$pdName', not one this spec declares - refusing to delete"
        }
        if (-not $Apply) { Say "DRY RUN: would delete property $RollbackPropertyId '$pdName'. Re-run with -Apply."; exit 0 }
        $rbDir = & $rollbackWithAudit 'property' $RollbackPropertyId $pdName {
            $vault.PropertyDefOperations.RemovePropertyDefAdmin($RollbackPropertyId, $false, 0, $false, $true) }
        Say "Deleted property $RollbackPropertyId '$pdName'. Audit: $rbDir"
        exit 0
    }
    if ($RollbackWorkflowId -gt 0) {
        $victim = $vault.WorkflowOperations.GetWorkflowAdmin($RollbackWorkflowId)
        # Only ever delete the workflow this spec created - a mistyped ID must not take out a real one.
        if ($victim.Workflow.Name -cne $spec.name) {
            throw "Workflow $RollbackWorkflowId is '$($victim.Workflow.Name)', not '$($spec.name)' - refusing to delete"
        }
        if (-not $Apply) { Say "DRY RUN: would delete workflow $RollbackWorkflowId '$($spec.name)'. Re-run with -Apply."; exit 0 }
        $rbDir = & $rollbackWithAudit 'workflow' $RollbackWorkflowId $victim.Workflow.Name {
            $vault.WorkflowOperations.RemoveWorkflowAdmin($RollbackWorkflowId) }
        Say "Deleted workflow $RollbackWorkflowId '$($spec.name)'. Audit: $rbDir"
        exit 0
    }

    # ---- Plan ----------------------------------------------------------------------------
    Say "PLAN for workflow '$($spec.name)':"
    foreach ($p in $specProps) {
        if ($propsToCreate -contains $p) { Say "  property   CREATE '$($p.name)' ($($p.dataType))" }
        else { Say "  property   use existing '$($p.name)' (ID $($propIdByName[$p.name]))" }
    }
    foreach ($s in $spec.states) { Say ("  state      {0,-28} at ({1}, {2})" -f $s.name, $s.x, $s.y) }
    foreach ($t in $spec.transitions) {
        $label = if (Opt $t 'name') { $t.name } else { "$($stateById[$t.from].name) to $($stateById[$t.to].name)" }
        $c = Opt $t 'condition'
        $mode  = if (-not $c) { 'manual (solid)' }
                 elseif (Opt $c 'trigger') { "AUTOMATIC on $($c.trigger) (dashed)" }
                 elseif (Opt $c 'function') { "AUTOMATIC when $($c.function)('$($c.property)') $($c.operator) $($c.value) (dashed)" }
                 else { "AUTOMATIC when '$($c.property)' $($c.operator) $($c.value) (dashed)" }
        Say ("  transition {0} -> {1}  '{2}'  [{3}]" -f $stateById[$t.from].name, $stateById[$t.to].name, $label, $mode)
        if (Opt $t 'description') { Say "               $($t.description)" }
    }
    Say ("  layout     " + $(if ($SkipLayout) { 'skipped (-SkipLayout)' } else { 'write state positions to LayoutData' }))
    if ($existing) { throw "A workflow named '$($spec.name)' already exists (ID $($existing[0].Workflow.ID)) - nothing written" }

    if (-not $Apply) { Say 'DRY RUN: nothing was written. Re-run with -Apply to create it.'; exit 0 }

    # ---- Apply ---------------------------------------------------------------------------
    # The vault keeps no event-log trail of admin writes, so this run's record lives here (section 4.5).
    $auditDir = Join-Path $PSScriptRoot "..\rollback\$(Get-Date -Format 'yyyy-MM-dd_HHmmss')_create-workflow"
    New-Item -ItemType Directory -Force $auditDir | Out-Null
    Copy-Item $SpecPath (Join-Path $auditDir 'spec.json')
    $audit = [ordered]@{ startedAt = (Get-Date).ToString('o'); vaultName = $vaultName; vaultGuid = $VaultGuid
                         workflowName = $spec.name; operator = "$env:USERDOMAIN\$env:USERNAME"; steps = @() }
    $saveAudit = { $audit | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $auditDir 'audit.json') -Encoding UTF8 }

    try {
        foreach ($p in $propsToCreate) {
            $pda = New-Object -ComObject MFilesAPI.PropertyDefAdmin
            $pda.PropertyDef.Name = $p.name
            $pda.PropertyDef.DataType = $DataTypes[$p.dataType]
            $pda.PropertyDef.AllObjectTypes = $true
            # ResetLastUsedValue must be null: an empty TypedValue is rejected as "parameter is incorrect".
            $newId = $vault.PropertyDefOperations.AddPropertyDefAdmin($pda, $null).PropertyDef.ID
            $propIdByName[$p.name] = $newId
            $audit.steps += "created property $newId '$($p.name)'"; & $saveAudit
            Say "Created property '$($p.name)' (ID $newId) - rollback: -RollbackPropertyId $newId -Apply"
        }

        # Shell first, then states, then transitions: transitions need the state IDs the vault
        # only assigns once the states are committed.
        $wfAdmin = New-Object -ComObject MFilesAPI.WorkflowAdmin
        $wfAdmin.Workflow.Name = $spec.name
        $wfId = $vault.WorkflowOperations.AddWorkflowAdmin($wfAdmin).Workflow.ID
        $audit.workflowId = $wfId; $audit.steps += "created workflow shell $wfId"; & $saveAudit
        Say "Created workflow shell (ID $wfId)"

        $wf = $vault.WorkflowOperations.GetWorkflowAdmin($wfId)
        foreach ($s in $spec.states) {
            $st = New-Object -ComObject MFilesAPI.StateAdmin
            $st.Name = $s.name
            if (Opt $s 'description') { $st.Description = $s.description }
            $wf.States.Add(-1, $st)
        }
        $vault.WorkflowOperations.UpdateWorkflowAdmin($wf) | Out-Null

        $wf = $vault.WorkflowOperations.GetWorkflowAdmin($wfId)
        $vaultStateId = @{}
        foreach ($st in $wf.States) { $vaultStateId[$st.Name] = $st.ID }
        if ($vaultStateId.Count -ne @($spec.states).Count) {
            throw "Expected $(@($spec.states).Count) states, vault has $($vaultStateId.Count)"
        }
        $audit.steps += "added $($vaultStateId.Count) states"; & $saveAudit
        Say "Added $($vaultStateId.Count) states"

        foreach ($t in $spec.transitions) {
            $tr = New-Object -ComObject MFilesAPI.StateTransition
            $tr.FromState = $vaultStateId[$stateById[$t.from].name]
            $tr.ToState   = $vaultStateId[$stateById[$t.to].name]
            $tr.Name      = if (Opt $t 'name') { $t.name } else { "$($stateById[$t.from].name) to $($stateById[$t.to].name)" }
            if (Opt $t 'description') { $tr.Description = $t.description }
            $c = Opt $t 'condition'
            if ($c -and (Opt $c 'trigger')) {
                $tr.TriggerMode = $Triggers["$($c.trigger)"]
            } elseif ($c -and (Opt $c 'function')) {
                # Days from today until the date property (e.g. Expiration Date): an integer comparison.
                $fn = New-Object -ComObject MFilesAPI.DataFunctionCall
                $fn.SetDataDaysTo()
                $cond = New-Object -ComObject MFilesAPI.SearchCondition
                $cond.Expression.SetPropertyValueExpression($propIdByName[$c.property], 0, $fn)
                $cond.ConditionType = $ConditionTypes["$($c.operator)"]
                $cond.TypedValue.SetValue(2, [int]$c.value)
                $criteria = New-Object -ComObject MFilesAPI.SearchConditions
                $criteria.Add(-1, $cond)
                $tr.TriggerMode = $CriteriaFulfilled
                $tr.TriggerCriteria = $criteria
            } elseif ($c) {
                $pdId = $propIdByName[$c.property]
                $pdType = $vault.PropertyDefOperations.GetPropertyDef($pdId).DataType
                $cond = New-Object -ComObject MFilesAPI.SearchCondition
                $cond.Expression.DataPropertyValuePropertyDef = $pdId
                $cond.ConditionType = $ConditionTypes["$($c.operator)"]
                # The compared value has to carry the property's own datatype or the criteria won't match.
                $value = switch ([int]$pdType) { 3 { [double]$c.value } 2 { [int]$c.value } default { [string]$c.value } }
                $cond.TypedValue.SetValue([int]$pdType, $value)
                $criteria = New-Object -ComObject MFilesAPI.SearchConditions
                $criteria.Add(-1, $cond)
                $tr.TriggerMode = $CriteriaFulfilled
                $tr.TriggerCriteria = $criteria
            }
            $wf.StateTransitions.Add(-1, $tr)
        }
        $vault.WorkflowOperations.UpdateWorkflowAdmin($wf) | Out-Null
        $wf = $vault.WorkflowOperations.GetWorkflowAdmin($wfId)
        if ($wf.StateTransitions.Count -ne @($spec.transitions).Count) {
            throw "Expected $(@($spec.transitions).Count) transitions, vault has $($wf.StateTransitions.Count)"
        }
        $audit.steps += "added $($wf.StateTransitions.Count) transitions"; & $saveAudit
        Say "Added $($wf.StateTransitions.Count) transitions"

        if (-not $SkipLayout) {
            $stateLayout = foreach ($s in $spec.states) {
                $id   = $vaultStateId[$s.name]
                $guid = $vault.ValueListItemOperations.GetValueListItemByID($StatesValueList, $id).ItemGUID
                # Same string-number shape M-Files itself writes ("625.00"), invariant culture.
                [ordered]@{ GUID = $guid
                            x = ([double]$s.x).ToString('F2', [Globalization.CultureInfo]::InvariantCulture)
                            y = ([double]$s.y).ToString('F2', [Globalization.CultureInfo]::InvariantCulture) }
            }
            $layout = [ordered]@{ version = '1.8'; stateLayout = @($stateLayout); transitionLayout = @()
                                  scale = '1.00'; xposition = '0'; yposition = '0' }
            $wf.LayoutData = $layout | ConvertTo-Json -Depth 5 -Compress
            $vault.WorkflowOperations.UpdateWorkflowAdmin($wf) | Out-Null

            $readBack = $vault.WorkflowOperations.GetWorkflowAdmin($wfId).LayoutData
            Set-Content (Join-Path $auditDir 'layout-readback.json') $readBack -Encoding UTF8
            $written = @(($readBack | ConvertFrom-Json).stateLayout).Count
            if ($written -ne @($spec.states).Count) { Warn "LayoutData read back with $written state positions, expected $(@($spec.states).Count)" }
            $audit.steps += "wrote LayoutData ($written state positions read back)"; & $saveAudit
            Say "Wrote diagram positions ($written read back)"
        }

        $audit.finishedAt = (Get-Date).ToString('o'); $audit.result = 'created'; & $saveAudit
        Say "DONE: '$($spec.name)' is workflow ID $wfId in '$vaultName'. Audit: $auditDir"
        # Full paths, so the hint works from whatever folder it is pasted into.
        Say "Rollback: & '$PSCommandPath' -SpecPath '$((Resolve-Path $SpecPath).Path)' -VaultGuid '$VaultGuid' -RollbackWorkflowId $wfId -Apply"
        exit 0
    } catch {
        $audit.result = "failed: $($_.Exception.Message)"; & $saveAudit
        if ($audit.Contains('workflowId')) {
            Warn "Partially created workflow $($audit.workflowId) left in place for inspection. Remove it with -RollbackWorkflowId $($audit.workflowId) -Apply"
        }
        throw
    }
} catch {
    Write-Output "[ERROR] $($_.Exception.Message)"
    exit 1
} finally {
    if ($vault)  { try { $vault.LogOutSilent() } catch {} ; [void][Runtime.InteropServices.Marshal]::ReleaseComObject($vault) }
    if ($srvApp) { try { $srvApp.Disconnect() } catch {} ; [void][Runtime.InteropServices.Marshal]::ReleaseComObject($srvApp) }
}
