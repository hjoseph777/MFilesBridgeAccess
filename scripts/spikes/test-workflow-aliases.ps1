<#
.SYNOPSIS
    Offline test: workflow and state aliases in the bridge (schema, checker, planner conflict check, apply
    create, readback). No vault connection. COM objects (WorkflowAdmin, StateAdmin) are created locally
    from the registered M-Files API; the vault is a fake object.
#>
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:testScriptRoot = Join-Path $repoRoot 'scripts'
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
$script:checks = 0
$script:failures = 0

function Assert-Test([string]$Label, [bool]$Condition) {
    $script:checks++
    if ($Condition) { Write-Output "PASS: $Label" } else { $script:failures++; Write-Output "FAIL: $Label" }
}

function Import-ProductionFunctions([string]$Path, [string[]]$Names) {
    $tokens = $null; $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) { throw "Syntax errors in $Path." }
    foreach ($name in $Names) {
        $found = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name }, $true))
        if ($found.Count -ne 1) { throw "Expected one production function named $name in $Path." }
        [scriptblock]::Create($found[0].Extent.Text.Replace('$PSScriptRoot', '$script:testScriptRoot'))
    }
}

$planPath = Join-Path $repoRoot 'scripts\bridge-plan.ps1'
$applyPath = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$functions = @(Import-ProductionFunctions $planPath @('Get-WorkflowDetail', 'Get-VaultStateAliases', 'Test-StateAliasConflict')) +
    @(Import-ProductionFunctions $applyPath @('New-BridgeError', 'Get-Aliases', 'Get-EntryAlias', 'Get-StateNotificationSnapshot',
        'Get-WorkflowSnapshot', 'Invoke-Create', 'Test-AliasReadback', 'Test-WorkflowReadback', 'Test-WorkflowScope',
        'Test-TransitionCriteriaPlanScope', 'Get-GroupsOnlySpikeNames', 'Test-PreconditionPlanScope', 'Test-AssignmentPlanScope', 'Test-DateCriteriaPlanScope'))
foreach ($f in $functions) { . $f }

$script:result = [ordered]@{ errors = [System.Collections.Generic.List[object]]::new() }
function Add-Error([string]$Code, [string]$Message, [string]$Where) { $script:result.errors.Add([ordered]@{ code = $Code; message = $Message; where = $Where }) }

# ---------- Schema and checker ----------
$schemaPath = Join-Path $repoRoot 'schema\blueprint-1.0.schema.json'
$fixturePath = Join-Path $repoRoot 'blueprints\spikes\workflow-alias.json'
$fixtureRaw = [IO.File]::ReadAllText($fixturePath)
Assert-Test 'alias blueprint passes JSON schema' (Test-Json -Json $fixtureRaw -SchemaFile $schemaPath)
foreach ($old in 'entry-transition.json', 'workflow-two.json', 'state-action-notify.json') {
    $raw = [IO.File]::ReadAllText((Join-Path $repoRoot "blueprints\spikes\$old"))
    Assert-Test "existing blueprint without aliases still passes JSON schema: $old" (Test-Json -Json $raw -SchemaFile $schemaPath)
}
$bad = ConvertFrom-Json $fixtureRaw -AsHashtable
$bad.workflows[0].states[0].alias = ''
Assert-Test 'empty state alias fails JSON schema' (-not (Test-Json -Json ($bad | ConvertTo-Json -Depth 20) -SchemaFile $schemaPath -ErrorAction SilentlyContinue))

$checkScript = Join-Path $repoRoot 'scripts\bridge-check.ps1'
$check = (pwsh -NoProfile -File $checkScript -BlueprintPath $fixturePath | Select-Object -Last 1) | ConvertFrom-Json
Assert-Test 'bridge-check accepts the alias blueprint' ($check.ok -eq $true)

$tempDir = Join-Path ([IO.Path]::GetTempPath()) ('wf-alias-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $tempDir)
try {
    $dup = ConvertFrom-Json $fixtureRaw -AsHashtable
    $second = ConvertFrom-Json (ConvertTo-Json $dup.workflows[0] -Depth 20) -AsHashtable
    $second.name = 'ZZ_SPIKE_WF_SQL2'; $second.alias = 'WF.ZZ_SPIKE_WF_SQL2'
    $second.states[1].alias = 'WFS.ZZ_SPIKE_WF_SQL2.Done'   # state 0 keeps the first workflow's alias
    $dup.workflows = @($dup.workflows[0], $second)
    $dupPath = Join-Path $tempDir 'dup.json'
    [IO.File]::WriteAllText($dupPath, ($dup | ConvertTo-Json -Depth 20))
    $dupCheck = (pwsh -NoProfile -File $checkScript -BlueprintPath $dupPath | Select-Object -Last 1) | ConvertFrom-Json
    Assert-Test 'bridge-check refuses a state alias used in two workflows (E_DUPLICATE)' (($dupCheck.ok -eq $false) -and @($dupCheck.errors | Where-Object { $_.code -ceq 'E_DUPLICATE' -and $_.message -like '*states alias*' }).Count -eq 1)

    $wfDup = ConvertFrom-Json $fixtureRaw -AsHashtable
    $wf2 = ConvertFrom-Json (ConvertTo-Json $wfDup.workflows[0] -Depth 20) -AsHashtable
    $wf2.name = 'ZZ_SPIKE_WF_SQL3'
    $wf2.states[0].alias = 'WFS.ZZ_SPIKE_WF_SQL3.Draft'; $wf2.states[1].alias = 'WFS.ZZ_SPIKE_WF_SQL3.Done'
    $wfDup.workflows = @($wfDup.workflows[0], $wf2)
    $wfDupPath = Join-Path $tempDir 'wfdup.json'
    [IO.File]::WriteAllText($wfDupPath, ($wfDup | ConvertTo-Json -Depth 20))
    $wfDupCheck = (pwsh -NoProfile -File $checkScript -BlueprintPath $wfDupPath | Select-Object -Last 1) | ConvertFrom-Json
    Assert-Test 'bridge-check refuses a workflow alias used twice (E_DUPLICATE)' (($wfDupCheck.ok -eq $false) -and @($wfDupCheck.errors | Where-Object { $_.code -ceq 'E_DUPLICATE' -and $_.message -like '*workflows alias*' }).Count -eq 1)
} finally { Remove-Item -LiteralPath $tempDir -Recurse -Force }

# ---------- Planner: vault-wide state alias conflict ----------
function New-FakeState([int]$Id, [string]$Name, [string]$Alias) {
    return [pscustomobject]@{ ID = $Id; Name = $Name; SemanticAliases = [pscustomobject]@{ Value = $Alias } }
}
$fakeAdmins = @{
    101 = [pscustomobject]@{ States = @((New-FakeState 7 'Draft' 'WFS.Other.Draft'), (New-FakeState 8 'Done' '')) }
    102 = [pscustomobject]@{ States = @((New-FakeState 9 'Open' 'WFS.Another.Open;WFS.Another.Start')) }
}
$planVault = [pscustomobject]@{ WorkflowOperations = [pscustomobject]@{} }
$planVault.WorkflowOperations | Add-Member -MemberType ScriptMethod -Name GetWorkflowAdmin -Value { param($id) $fakeAdmins[[int]$id] }
$inventory = @{ workflow = @([pscustomobject]@{ id = 101 }, [pscustomobject]@{ id = 102 }) }
$vaultStates = @(Get-VaultStateAliases $planVault $inventory)
Assert-Test 'planner collects state aliases from every workflow, split on semicolons' ($vaultStates.Count -eq 3 -and @($vaultStates | Where-Object { $_.alias -ceq 'WFS.Another.Start' -and $_.stateId -eq 9 }).Count -eq 1)

function New-Decision([string]$Action, [string]$Alias) { return [pscustomobject]@{ item = [ordered]@{ kind = 'state'; key = 'ZZ_SPIKE_WF_SQL/ZZ_SPIKE_Draft'; alias = $Alias; action = $Action; reason = '' } } }
$script:result.errors.Clear()
$d1 = New-Decision 'create' 'wfs.other.draft'
Test-StateAliasConflict $d1 $vaultStates
Assert-Test 'planner refuses a new state whose alias exists in another workflow (case-insensitive)' ($d1.item.action -ceq 'refuse' -and $script:result.errors.Count -eq 1 -and $script:result.errors[0].code -ceq 'E_DUPLICATE')
$d2 = New-Decision 'create' 'WFS.ZZ_SPIKE_WF_SQL.Draft'
Test-StateAliasConflict $d2 $vaultStates
Assert-Test 'planner keeps create for a new unique alias' ($d2.item.action -ceq 'create' -and $script:result.errors.Count -eq 1)
$d3 = New-Decision 'reuse' 'WFS.Other.Draft'
Test-StateAliasConflict $d3 $vaultStates
Assert-Test 'planner does not apply the create-only check to reuse' ($d3.item.action -ceq 'reuse')
$d4 = New-Decision 'create' ''
Test-StateAliasConflict $d4 $vaultStates
Assert-Test 'planner ignores a state without alias' ($d4.item.action -ceq 'create' -and $script:result.errors.Count -eq 1)

# ---------- Apply: 8c scope guard accepts alias on workflow and state ----------
$scopeBlueprint = ConvertFrom-Json $fixtureRaw -AsHashtable
$scopePlan = [pscustomobject]@{ items = @(
    [pscustomobject]@{ kind = 'workflow'; key = 'ZZ_SPIKE_WF_SQL'; action = 'create' },
    [pscustomobject]@{ kind = 'state'; key = 'ZZ_SPIKE_WF_SQL/ZZ_SPIKE_Draft'; action = 'create' },
    [pscustomobject]@{ kind = 'state'; key = 'ZZ_SPIKE_WF_SQL/ZZ_SPIKE_Done'; action = 'create' }) }
$script:result.errors.Clear()
Test-WorkflowScope $scopePlan $scopeBlueprint
Assert-Test 'apply scope guard accepts alias on workflow and states' ($script:result.errors.Count -eq 0)
$scopeBlueprint.workflows[0].states[0].unknownField = 'x'
$script:result.errors.Clear()
Test-WorkflowScope $scopePlan $scopeBlueprint
Assert-Test 'apply scope guard still refuses an unknown state field (E_UNSUPPORTED)' (@($script:result.errors | Where-Object { $_.code -ceq 'E_UNSUPPORTED' }).Count -eq 1)
$script:result.errors.Clear()

# ---------- Apply: alias set at creation (real COM admin objects, fake vault) ----------
$script:captured = @{}
$script:wfAdmin = New-Object -ComObject MFilesAPI.WorkflowAdmin
$script:wfAdmin.Workflow.ID = 501
$script:wfAdmin.Workflow.Name = 'ZZ_SPIKE_WF_SQL'
$applyVault = [pscustomobject]@{ WorkflowOperations = [pscustomobject]@{} }
$applyVault.WorkflowOperations | Add-Member -MemberType ScriptMethod -Name AddWorkflowAdmin -Value { param($a) $script:captured.workflowAlias = [string]$a.SemanticAliases.Value; $r = New-Object -ComObject MFilesAPI.WorkflowAdmin; $r.Workflow.ID = 501; $r }
$applyVault.WorkflowOperations | Add-Member -MemberType ScriptMethod -Name GetWorkflowsAdmin -Value { , @($script:wfAdmin) }
$applyVault.WorkflowOperations | Add-Member -MemberType ScriptMethod -Name GetWorkflowAdmin -Value { param($id) $script:wfAdmin }
$applyVault.WorkflowOperations | Add-Member -MemberType ScriptMethod -Name UpdateWorkflowAdmin -Value { param($a) $i = 0; foreach ($s in $a.States) { $i++; if ([int]$s.ID -eq 0) { $s.ID = 600 + $i } }; $a }

$fixture = ConvertFrom-Json $fixtureRaw -AsHashtable
$wfWork = [pscustomobject]@{ kind = 'workflow'; key = 'ZZ_SPIKE_WF_SQL'; name = 'ZZ_SPIKE_WF_SQL'; entry = $fixture.workflows[0] }
$newWf = Invoke-Create $applyVault $wfWork 0 0
Assert-Test 'apply sets the workflow alias on WorkflowAdmin before AddWorkflowAdmin' ($newWf -eq 501 -and $script:captured.workflowAlias -ceq 'WF.ZZ_SPIKE_WF_SQL')

$stateWork = [pscustomobject]@{ kind = 'state'; key = 'ZZ_SPIKE_WF_SQL/ZZ_SPIKE_Draft'; name = 'ZZ_SPIKE_Draft'; entry = $fixture.workflows[0].states[0] }
$newState = Invoke-Create $applyVault $stateWork 501 0
$liveState = @($script:wfAdmin.States | Where-Object { [int]$_.ID -eq $newState })
Assert-Test 'apply sets the state alias on StateAdmin in the workflow update' ($liveState.Count -eq 1 -and [string]$liveState[0].SemanticAliases.Value -ceq 'WFS.ZZ_SPIKE_WF_SQL.Draft')

$noAliasEntry = ConvertFrom-Json (ConvertTo-Json $fixture.workflows[0].states[1] -Depth 10) -AsHashtable
$noAliasEntry.Remove('alias'); $noAliasEntry.name = 'ZZ_SPIKE_Plain'
$plainId = Invoke-Create $applyVault ([pscustomobject]@{ kind = 'state'; key = 'ZZ_SPIKE_WF_SQL/ZZ_SPIKE_Plain'; name = 'ZZ_SPIKE_Plain'; entry = $noAliasEntry }) 501 0
$plain = @($script:wfAdmin.States | Where-Object { [int]$_.ID -eq $plainId })
Assert-Test 'apply leaves the alias empty when the blueprint has none' ($plain.Count -eq 1 -and [string]$plain[0].SemanticAliases.Value -ceq '')

# ---------- Readback ----------
$script:wfAdmin.SemanticAliases.Value = 'WF.ZZ_SPIKE_WF_SQL'
$wfEntry = [ordered]@{ kind = 'workflow'; key = 'ZZ_SPIKE_WF_SQL'; name = 'ZZ_SPIKE_WF_SQL'; vaultId = 501 }
Assert-Test 'readback: workflow alias matches' ((Test-WorkflowReadback $applyVault $wfEntry $wfWork $null) -ceq '')
$script:wfAdmin.SemanticAliases.Value = 'WF.Wrong'
Assert-Test 'readback: workflow alias mismatch is reported' ((Test-WorkflowReadback $applyVault $wfEntry $wfWork $null) -ceq "alias 'WF.ZZ_SPIKE_WF_SQL' not read back")
$script:wfAdmin.SemanticAliases.Value = 'WF.ZZ_SPIKE_WF_SQL'

$stEntry = [ordered]@{ kind = 'state'; key = 'ZZ_SPIKE_WF_SQL/ZZ_SPIKE_Draft'; name = 'ZZ_SPIKE_Draft'; vaultId = $newState; workflowId = 501 }
Assert-Test 'readback: state alias matches' ((Test-WorkflowReadback $applyVault $stEntry $stateWork $null) -ceq '')
$liveState[0].SemanticAliases.Value = ''
Assert-Test 'readback: missing state alias is reported' ((Test-WorkflowReadback $applyVault $stEntry $stateWork $null) -ceq "alias 'WFS.ZZ_SPIKE_WF_SQL.Draft' not read back")
$plainEntry = [ordered]@{ kind = 'state'; key = 'ZZ_SPIKE_WF_SQL/ZZ_SPIKE_Plain'; name = 'ZZ_SPIKE_Plain'; vaultId = $plainId; workflowId = 501 }
Assert-Test 'readback: no blueprint alias means no alias check' ((Test-WorkflowReadback $applyVault $plainEntry ([pscustomobject]@{ entry = $noAliasEntry }) $null) -ceq '')
Assert-Test 'readback: no work item means no alias check (unchanged behaviour)' ((Test-WorkflowReadback $applyVault $wfEntry $null $null) -ceq '')

Write-Output ("RESULT: {0} checks, {1} failed" -f $script:checks, $script:failures)
if ($script:failures) { exit 1 }
exit 0
