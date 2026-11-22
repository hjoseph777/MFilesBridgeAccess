$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\_mfiles-common.ps1"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$checker = Join-Path $repoRoot 'scripts\bridge-check.ps1'
$planner = Join-Path $repoRoot 'scripts\bridge-plan.ps1'
$apply = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$pwsh = (Get-Command pwsh -ErrorAction Stop).Source
$fixturePath = Join-Path $repoRoot 'blueprints\spikes\entry-transition.json'
$demoPath = Join-Path $repoRoot 'blueprints\demo-acme\acme-demo-1.0.json'
$nullFromBaselinePath = Join-Path $repoRoot 'scripts\spikes\baselines\wp0-run-2\canonical\negative__transition-null-from.json'
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-entry-transition-" + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $tempRoot -Force)
$failures = [System.Collections.Generic.List[string]]::new()

function Copy-Blueprint($Blueprint) {
    return (ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Blueprint -Depth 100) -AsHashtable)
}

function Invoke-Checker($Blueprint, [string]$Label) {
    $path = Join-Path $tempRoot ($Label + '.json')
    $json = ConvertTo-Json -InputObject $Blueprint -Depth 100
    [IO.File]::WriteAllText($path, $json, [Text.UTF8Encoding]::new($false))
    $output = & $pwsh -NoProfile -File $checker -BlueprintPath $path 2>&1 | Out-String
    $exitCode = $LASTEXITCODE
    try { $result = $output | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
    catch { throw "Checker output for '$Label' was not JSON: $output" }
    return [pscustomobject]@{ exitCode = $exitCode; result = $result }
}

function Assert-Check([string]$Label, $Blueprint, [bool]$ExpectedOk, [string]$ExpectedCode = '') {
    $check = Invoke-Checker $Blueprint $Label
    $codes = @($check.result.errors | ForEach-Object { [string]$_.code })
    if (($check.exitCode -eq 0) -ne $ExpectedOk -or [bool]$check.result.ok -ne $ExpectedOk -or
        ($ExpectedCode -and $codes -cnotcontains $ExpectedCode)) {
        $failures.Add("$Label expected ok=$ExpectedOk code=$ExpectedCode, got exit=$($check.exitCode) ok=$($check.result.ok) codes=$($codes -join ',')")
    } else {
        Write-Output "PASS: $Label -> ok=$ExpectedOk codes=$($codes -join ',')"
    }
}

try {
    $fixture = Get-Content -LiteralPath $fixturePath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    Assert-Check 'workflow-level entry transition to declared state name' $fixture $true

    $badTarget = Copy-Blueprint $fixture
    $badTarget.workflows[0].entryTransition.to = 'Missing State'
    Assert-Check 'entry target must be a state in its workflow' $badTarget $false 'E_ENTRY_TRANSITION_INVALID'

    $malformed = Copy-Blueprint $fixture
    $malformed.workflows[0].entryTransition = @(
        [ordered]@{ name = 'ZZ_SPIKE_FirstEntry'; to = 'ZZ_SPIKE_Draft' },
        [ordered]@{ name = 'ZZ_SPIKE_SecondEntry'; to = 'ZZ_SPIKE_Draft' }
    )
    Assert-Check 'entryTransition must be a single object' $malformed $false 'E_ENTRY_TRANSITION_INVALID'

    $missingTo = Copy-Blueprint $fixture
    $missingTo.workflows[0].entryTransition = [ordered]@{ name = 'ZZ_SPIKE_Entry' }
    Assert-Check 'entryTransition requires name and to' $missingTo $false 'E_ENTRY_TRANSITION_INVALID'

    $automatic = Copy-Blueprint $fixture
    $automatic.workflows[0].entryTransition.automatic = $true
    Assert-Check 'entryTransition rejects automatic mode' $automatic $false 'E_ENTRY_TRANSITION_INVALID'

    $alias = Copy-Blueprint $fixture
    $alias.workflows[0].entryTransition.alias = 'ZZ_SPIKE.Entry'
    Assert-Check 'entryTransition rejects unsupported alias' $alias $false 'E_ENTRY_TRANSITION_INVALID'

    $duplicateLocal = Copy-Blueprint $fixture
    $duplicateLocal.workflows[0].transitions = @([ordered]@{
        from = 'draft'; to = 'done'; name = 'ZZ_SPIKE_Entry'; automatic = $false; source = 'Designed'
    })
    Assert-Check 'entry name must be unique against transitions in its workflow' $duplicateLocal $false 'E_ENTRY_TRANSITION_INVALID'

    $duplicateGlobal = Copy-Blueprint $fixture
    $secondWorkflow = Copy-Blueprint $duplicateGlobal.workflows[0]
    $secondWorkflow.name = 'ZZ_SPIKE_EntryWorkflow_Second'
    $secondWorkflow.states[0].id = 'draft2'
    $secondWorkflow.states[0].name = 'ZZ_SPIKE_Draft_Second'
    $secondWorkflow.states[1].id = 'done2'
    $secondWorkflow.states[1].name = 'ZZ_SPIKE_Done_Second'
    $secondWorkflow.entryTransition.to = 'ZZ_SPIKE_Draft_Second'
    $duplicateGlobal.workflows += $secondWorkflow
    Assert-Check 'entry name is unique across the whole blueprint' $duplicateGlobal $false 'E_ENTRY_TRANSITION_INVALID'

    $nullFrom = Copy-Blueprint $fixture
    [void]$nullFrom.workflows[0].Remove('entryTransition')
    $nullFrom.workflows[0].transitions = @([ordered]@{
        from = $null; to = 'draft'; name = 'ZZ_SPIKE_NullFrom'; source = 'Designed'
    })
    $nullCheck = Invoke-Checker $nullFrom 'null-from-remains-schema-error'
    $nullBaseline = Get-Content -LiteralPath $nullFromBaselinePath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    if ($nullCheck.exitCode -ne 1 -or $nullCheck.result.ok -or $nullCheck.result.errors.Count -ne 1 -or
        $nullCheck.result.errors[0].code -cne 'E_SCHEMA' -or
        $nullCheck.result.errors[0].message -cne $nullBaseline.errors[0].message) {
        $failures.Add("null from expected exit=1, ok=false, E_SCHEMA with baseline message '$($nullBaseline.errors[0].message)'; got exit=$($nullCheck.exitCode) ok=$($nullCheck.result.ok) errors=$(@($nullCheck.result.errors | ForEach-Object { $_.code }) -join ',')")
    } else { Write-Output 'PASS: null from remains E_SCHEMA with the WP0 baseline message' }

    $demo = Get-Content -LiteralPath $demoPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    Assert-Check 'existing Acme blueprint without entryTransition' $demo $true

    $plannerTokens = $null
    $plannerErrors = $null
    $plannerAst = [System.Management.Automation.Language.Parser]::ParseFile($planner, [ref]$plannerTokens, [ref]$plannerErrors)
    if ($plannerErrors.Count -gt 0) { throw 'Planner has syntax errors.' }
    foreach ($name in @('Test-NameSet', 'Get-ComparisonReason', 'Add-EntryTransitionDecision')) {
        $functions = @($plannerAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($functions.Count -ne 1) { throw "Expected one planner function named '$name'." }
        . ([scriptblock]::Create($functions[0].Extent.Text))
    }

    function Get-RecordDefinition($Vault, $Record) { return $script:mockWorkflowDefinition }
    function Add-Decision($Kind, $Entry, $Candidates, $Vault, $Resolved, [string]$Parent, [string]$ParentAction) {
        return [pscustomobject]@{ item = [ordered]@{ kind = $Kind; key = "$Parent/$($Entry.name)"; name = $Entry.name; action = 'create'; reason = 'No name or alias match.' } }
    }

    $workflowEntry = [ordered]@{
        states = @([ordered]@{ id = 'draft'; name = 'Draft' }, [ordered]@{ id = 'done'; name = 'Done' })
        transitions = @()
        entryTransition = [ordered]@{ name = 'Entry'; to = 'Draft' }
    }
    $script:mockWorkflowDefinition = [ordered]@{
        states = @([ordered]@{ id = 1; name = 'Draft' }, [ordered]@{ id = 2; name = 'Done' })
        transitions = @([ordered]@{ id = 3; name = 'Entry'; from = $EntryTransitionNoStateIdUnverified; to = 1; triggerMode = 0 })
    }
    $reason = Get-ComparisonReason $null ([pscustomobject]@{ kind = 'workflow' }) $workflowEntry @{}
    if ($reason) { $failures.Add("offline entry comparison expected match, got '$reason'") }
    else { Write-Output 'PASS: planner compares the candidate marker and target state by name' }

    $decision = Add-EntryTransitionDecision $workflowEntry.entryTransition @(
        [pscustomobject]@{ id = 'draft'; name = 'Draft' }, [pscustomobject]@{ id = 'done'; name = 'Done' }
    ) @() $null @{} 'Flow' 'create'
    if (-not $decision.item.Contains('fromRef') -or $null -ne $decision.item.fromRef -or
        -not $decision.item.entryTransition -or $decision.item.reason -cne '(no state) -> Draft') {
        $failures.Add("plan item did not show the entry transition: $($decision.item | ConvertTo-Json -Compress)")
    } else { Write-Output 'PASS: plan item shows (no state) -> Draft' }

    # Step 18c regression (2026-11-22): the planner call site must pass the blueprint states. For a workflow the
    # plan creates, the vault state list is empty, and the live plan refused the entry transition.
    $callSites = @($plannerAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -ceq 'Add-EntryTransitionDecision'
    }, $true))
    $callArgs = if ($callSites.Count -eq 1) { @($callSites[0].CommandElements | Select-Object -Skip 1) } else { @() }
    if ($callSites.Count -ne 1 -or $callArgs.Count -lt 2 -or $callArgs[1].Extent.Text -cne '@($entry.states)') {
        $failures.Add("planner call site does not pass the blueprint states: $(@($callSites | ForEach-Object { $_.Extent.Text }) -join ' | ')")
    } else { Write-Output 'PASS: planner call site passes the blueprint states' }
    $fixtureForPlan = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($fixturePath)) -AsHashtable
    $fixtureWorkflow = $fixtureForPlan.workflows[0]
    $created = Add-EntryTransitionDecision $fixtureWorkflow.entryTransition @($fixtureWorkflow.states) @() $null @{} ([string]$fixtureWorkflow.name) 'create'
    if ($created.item.action -cne 'create' -or -not $created.item.entryTransition -or
        $created.item.reason -cne '(no state) -> ZZ_SPIKE_Draft' -or $created.item.toRef -cne 'ZZ_SPIKE_Draft') {
        $failures.Add("created workflow: entry item was not planned: $($created.item | ConvertTo-Json -Compress)")
    } else { Write-Output 'PASS: created workflow with no vault states plans (no state) -> ZZ_SPIKE_Draft' }

    $applyTokens = $null
    $applyErrors = $null
    $applyAst = [System.Management.Automation.Language.Parser]::ParseFile($apply, [ref]$applyTokens, [ref]$applyErrors)
    if ($applyErrors.Count -gt 0) { throw 'Apply script has syntax errors.' }
    foreach ($name in @('New-BridgeError', 'Get-EntryAlias', 'Assert-EntryTransitionApplyGuard', 'Invoke-Create')) {
        $functions = @($applyAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($functions.Count -ne 1) { throw "Expected one apply function named '$name'." }
        . ([scriptblock]::Create($functions[0].Extent.Text))
    }

    Assert-EntryTransitionApplyGuard $demo
    try {
        Assert-EntryTransitionApplyGuard $fixture
        $failures.Add('apply guard accepted an entryTransition workflow')
    } catch {
        if ($_.Exception.Data['Code'] -cne 'E_ENTRY_TRANSITION_GUARD_CLOSED') {
            $failures.Add("apply guard returned unexpected code '$($_.Exception.Data['Code'])'")
        } else { Write-Output 'PASS: apply guard refuses entryTransition before vault connection' }
    }
    try {
        $work = [pscustomobject]@{
            kind = 'transition'; name = 'Entry'
            entry = [ordered]@{ name = 'Entry'; from = $EntryTransitionNoStateIdUnverified; to = 'draft' }
            entryTransition = $true
        }
        [void](Invoke-Create $null $work 1 $EntryTransitionNoStateIdUnverified 1)
        $failures.Add('transition writer accepted an entryTransition work item')
    } catch {
        if ($_.Exception.Data['Code'] -cne 'E_ENTRY_TRANSITION_GUARD_CLOSED') {
            $failures.Add("transition writer returned unexpected code '$($_.Exception.Data['Code'])'")
        } else { Write-Output 'PASS: transition writer independently refuses entryTransition' }
    }
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ }
    exit 1
}
Write-Output 'All entry-transition tests passed.'
