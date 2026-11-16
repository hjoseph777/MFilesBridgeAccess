$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\_mfiles-common.ps1"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$checker = Join-Path $repoRoot 'scripts\bridge-check.ps1'
$planner = Join-Path $repoRoot 'scripts\bridge-plan.ps1'
$apply = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$pwsh = (Get-Command pwsh -ErrorAction Stop).Source
$fixturePath = Join-Path $repoRoot 'blueprints\spikes\entry-transition.json'
$demoPath = Join-Path $repoRoot 'blueprints\demo-acme\acme-demo-1.0.json'
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-entry-transition-" + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $tempRoot -Force)
$failures = [System.Collections.Generic.List[string]]::new()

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
    Assert-Check 'semantic entry marker to first state' $fixture $true

    $notFirst = ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $fixture -Depth 100) -AsHashtable
    $notFirst.workflows[0].transitions[0].to = 'done'
    Assert-Check 'entry marker cannot target a later state' $notFirst $false 'E_ENTRY_TRANSITION_INVALID'

    $multiple = ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $fixture -Depth 100) -AsHashtable
    $multiple.workflows[0].transitions += [ordered]@{
        from = $null; to = 'draft'; name = 'ZZ_SPIKE_SecondEntry'; automatic = $false; source = 'Designed'
    }
    Assert-Check 'only one entry transition is accepted' $multiple $false 'E_ENTRY_TRANSITION_INVALID'

    $automatic = ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $fixture -Depth 100) -AsHashtable
    $automatic.workflows[0].transitions[0].automatic = $true
    $automatic.workflows[0].transitions[0].condition = [ordered]@{ property = 'unused' }
    Assert-Check 'entry transition must be manual' $automatic $false 'E_ENTRY_TRANSITION_INVALID'

    $numericFrom = ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $fixture -Depth 100) -AsHashtable
    $numericFrom.workflows[0].transitions[0].from = 0
    Assert-Check 'numeric state identifiers are rejected by schema' $numericFrom $false 'E_SCHEMA'

    $unresolved = ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $fixture -Depth 100) -AsHashtable
    $unresolved.workflows[0].transitions[0].to = 'missing'
    Assert-Check 'entry transition target must resolve' $unresolved $false 'E_MISSING_DEPENDENCY'

    $demo = Get-Content -LiteralPath $demoPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    Assert-Check 'existing Acme blueprint without entry marker' $demo $true

    $plannerTokens = $null
    $plannerErrors = $null
    $plannerAst = [System.Management.Automation.Language.Parser]::ParseFile($planner, [ref]$plannerTokens, [ref]$plannerErrors)
    if ($plannerErrors.Count -gt 0) { throw 'Planner has syntax errors.' }
    foreach ($name in @('Test-NameSet', 'Get-ComparisonReason', 'Add-WorkflowTransitionDecision')) {
        $functions = @($plannerAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($functions.Count -ne 1) { throw "Expected one planner function named '$name'." }
        . ([scriptblock]::Create($functions[0].Extent.Text))
    }

    function Get-RecordDefinition($Vault, $Record) { return $script:mockWorkflowDefinition }
    function Add-Decision($Kind, $Entry, $Candidates, $Vault, $Resolved, [string]$Parent, [string]$ParentAction) {
        return [pscustomobject]@{ item = [ordered]@{ kind = $Kind; key = "$Parent/$($Entry.name)"; name = $Entry.name; action = 'create' } }
    }

    $workflowEntry = [ordered]@{
        states = @([ordered]@{ id = 'draft'; name = 'Draft' }, [ordered]@{ id = 'done'; name = 'Done' })
        transitions = @([ordered]@{ from = $null; to = 'draft'; name = 'Entry'; automatic = $false })
    }
    $script:mockWorkflowDefinition = [ordered]@{
        states = @([ordered]@{ id = 1; name = 'Draft' }, [ordered]@{ id = 2; name = 'Done' })
        transitions = @([ordered]@{ id = 3; name = 'Entry'; from = $EntryTransitionNoStateIdUnverified; to = 1; triggerMode = 0 })
    }
    $reason = Get-ComparisonReason $null ([pscustomobject]@{ kind = 'workflow' }) $workflowEntry @{}
    if ($reason) { $failures.Add("offline entry comparison expected match, got '$reason'") }
    else { Write-Output 'PASS: offline comparison recognizes the named, unverified entry-marker candidate' }

    $decision = Add-WorkflowTransitionDecision $workflowEntry.transitions[0] @() $null @{} 'Flow' 'create'
    if (-not $decision.item.Contains('fromRef') -or $null -ne $decision.item.fromRef -or
        -not $decision.item.entryTransition) {
        $failures.Add('entry transition plan decision did not preserve the semantic null marker')
    } else { Write-Output 'PASS: planner preserves fromRef=null and entryTransition=true' }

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
        $failures.Add('apply guard accepted an entry transition')
    } catch {
        if ($_.Exception.Data['Code'] -cne 'E_ENTRY_TRANSITION_GUARD_CLOSED') {
            $failures.Add("apply guard returned unexpected code '$($_.Exception.Data['Code'])'")
        } else { Write-Output 'PASS: apply guard refuses entry transitions before vault connection' }
    }
    try {
        $work = [pscustomobject]@{ kind = 'transition'; name = 'Entry'; entry = $fixture.workflows[0].transitions[0] }
        [void](Invoke-Create $null $work 1 0 1)
        $failures.Add('transition writer accepted an entry transition')
    } catch {
        if ($_.Exception.Data['Code'] -cne 'E_ENTRY_TRANSITION_GUARD_CLOSED') {
            $failures.Add("transition writer returned unexpected code '$($_.Exception.Data['Code'])'")
        } else { Write-Output 'PASS: transition writer independently refuses the unverified entry marker' }
    }
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ }
    exit 1
}
Write-Output 'All entry-transition tests passed.'
