$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repoRoot 'scripts\lib\discovery.ps1')
$script:checks = 0

function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

$blueprintPath = Join-Path $repoRoot 'blueprints\spikes\workflow-two.json'
$schemaPath = Join-Path $repoRoot 'schema\blueprint-1.0.schema.json'
$checker = Join-Path $repoRoot 'scripts\bridge-check.ps1'
$raw = [IO.File]::ReadAllText($blueprintPath)
$blueprint = ConvertFrom-Json -InputObject $raw -AsHashtable
Assert-Test 'blueprint passes schema' (Test-Json -Json $raw -SchemaFile $schemaPath)
$output = & pwsh -NoProfile -File $checker -BlueprintPath $blueprintPath
$exitCode = $LASTEXITCODE
$result = $output | ConvertFrom-Json -AsHashtable
Assert-Test 'blueprint passes offline checker' ($exitCode -eq 0 -and $result.ok -and $result.errors.Count -eq 0)
$items = @($blueprint.objectTypes) + @($blueprint.propertyDefs) + @($blueprint.workflows) + @($blueprint.classes)
foreach ($workflow in $blueprint.workflows) { $items += @($workflow.states) + @($workflow.transitions) }
Assert-Test 'all declared structure names have the spike prefix' (
    @($items | Where-Object { $_.name -cnotlike 'ZZ_SPIKE_*' }).Count -eq 0)
Assert-Test 'blueprint contains two workflows with shared draft and submit names' (
    $blueprint.workflows.Count -eq 2 -and
    @($blueprint.workflows | Where-Object { @($_.states | Where-Object name -ceq 'ZZ_SPIKE_Draft').Count -eq 1 }).Count -eq 2 -and
    @($blueprint.workflows | Where-Object { @($_.transitions | Where-Object name -ceq 'ZZ_SPIKE_Submit').Count -eq 1 }).Count -eq 2)
Assert-Test 'workflows have the required state and manual transition counts' (
    $blueprint.workflows[0].states.Count -eq 3 -and $blueprint.workflows[0].transitions.Count -eq 2 -and
    $blueprint.workflows[1].states.Count -eq 4 -and $blueprint.workflows[1].transitions.Count -eq 3 -and
    @($blueprint.workflows.transitions | Where-Object { $_.automatic -ne $false }).Count -eq 0)
Assert-Test 'approval workflow branches from submitted' (
    @($blueprint.workflows[1].transitions | Where-Object from -ceq 'approval-submitted').Count -eq 2)
Assert-Test 'two classes force their workflows and one has none' (
    $blueprint.classes.Count -eq 3 -and $blueprint.classes[0].workflowMode -ceq 'forced' -and
    $blueprint.classes[0].workflow -ceq $blueprint.workflows[0].name -and
    $blueprint.classes[1].workflowMode -ceq 'forced' -and
    $blueprint.classes[1].workflow -ceq $blueprint.workflows[1].name -and
    $null -eq $blueprint.classes[2].workflow)
Assert-Test 'only the review class uses the review property' (
    @($blueprint.classes | Where-Object { @($_.properties | Where-Object name -ceq 'ZZ_SPIKE_Prop_ReviewOnly').Count -gt 0 }).Count -eq 1 -and
    $blueprint.classes[0].properties[0].name -ceq 'ZZ_SPIKE_Prop_ReviewOnly')
Assert-Test 'entry transitions and security declarations are absent' (
    @($blueprint.workflows | Where-Object { $_.Contains('entryTransition') }).Count -eq 0 -and
    -not $blueprint.Contains('usersAndGroups') -and -not $blueprint.Contains('peopleToProvision'))
Assert-Test 'blueprint has no secret-shaped fields or values' (
    $raw -notmatch '(?i)password|passwd|secret|credential|token|connection[\s_-]*string|api[\s_-]*key|<bin\b')

$tempFile = Join-Path ([IO.Path]::GetTempPath()) ('bridge11b-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    foreach ($kind in 'states', 'transitions') {
        $copy = ConvertFrom-Json -InputObject $raw -AsHashtable
        $copy.workflows[0][$kind][1].name = '  ' + $copy.workflows[0][$kind][0].name.ToLowerInvariant() + '  '
        [IO.File]::WriteAllText($tempFile, ($copy | ConvertTo-Json -Depth 40), [Text.UTF8Encoding]::new($false))
        $output = & pwsh -NoProfile -File $checker -BlueprintPath $tempFile
        $exitCode = $LASTEXITCODE
        $duplicate = $output | ConvertFrom-Json -AsHashtable
        Assert-Test "duplicate $kind in one workflow remains refused" (
            $exitCode -eq 1 -and -not $duplicate.ok -and @($duplicate.errors | Where-Object code -ceq 'E_DUPLICATE').Count -eq 1)
    }
} finally {
    if ([IO.File]::Exists($tempFile)) { Remove-Item -LiteralPath $tempFile }
}

$sections = [ordered]@{}
foreach ($name in 'valueLists', 'objectTypes', 'propertyDefs', 'classes', 'workflows', 'userGroups', 'namedACLs') {
    $sections[$name] = @{ status = 'available'; items = @(); error = $null }
}
$sections.objectTypes.items = @(@{ id = 1; name = $blueprint.objectTypes[0].name })
$sections.propertyDefs.items = @(@{ id = 2; name = $blueprint.propertyDefs[0].name; isOwnerProperty = $false; lookupTargetId = $null })
$workflowIds = @{}
$wfId = 100
foreach ($workflow in $blueprint.workflows) {
    $workflowIds[$workflow.name] = $wfId
    $stateIds = @{}
    $stateItems = @()
    $stateId = 10
    foreach ($state in $workflow.states) {
        $stateIds[$state.id] = $stateId
        $stateItems += @{ id = $stateId++; name = $state.name }
    }
    $transitionItems = @()
    $transitionId = 20
    foreach ($transition in $workflow.transitions) {
        $transitionItems += @{
            id = $transitionId++; name = $transition.name
            fromStateId = $stateIds[$transition.from]; toStateId = $stateIds[$transition.to]
        }
    }
    $sections.workflows.items += @{
        id = $wfId++; name = $workflow.name
        states = @{ status = 'available'; items = $stateItems }
        transitions = @{ status = 'available'; items = $transitionItems }
    }
}
$classId = 200
foreach ($class in $blueprint.classes) {
    $properties = @()
    foreach ($association in $class.properties) { $properties += @{ propertyDefId = 2; required = $association.required } }
    $sections.classes.items += @{
        id = $classId++; name = $class.name; objectTypeId = 1
        workflowId = if ($null -eq $class.workflow) { $null } else { $workflowIds[$class.workflow] }
        properties = $properties
    }
}
$map = New-BridgeDiscoveryMap @{ sections = $sections }
$drafts = @($map.nodes | Where-Object { $_.kind -ceq 'state' -and $_.name -ceq 'ZZ_SPIKE_Draft' })
Assert-Test 'duplicate draft names have distinct workflow-scoped node keys' (
    $drafts.Count -eq 2 -and $drafts[0].id -eq $drafts[1].id -and $drafts[0].key -cne $drafts[1].key)
Assert-Test 'two class workflow links resolve to the requested workflows' (
    @($map.links | Where-Object { $_.relation -ceq 'classUsesWorkflow' -and $_.status -ceq 'resolved' }).Count -eq 2 -and
    @($map.links | Where-Object { $_.from -ceq 'class:200' -and $_.to -ceq 'workflow:100' }).Count -eq 1 -and
    @($map.links | Where-Object { $_.from -ceq 'class:201' -and $_.to -ceq 'workflow:101' }).Count -eq 1)
foreach ($case in @(
    @('workflowContainsState', 7), @('workflowContainsTransition', 5),
    @('transitionFromState', 5), @('transitionToState', 5), @('classUsesProperty', 1)
)) {
    Assert-Test "$($case[0]) links resolve" (
        @($map.links | Where-Object { $_.relation -ceq $case[0] -and $_.status -ceq 'resolved' }).Count -eq $case[1])
}
foreach ($case in @(
    @('workflow:100:transition:20', 'workflow:100:state:10', 'workflow:100:state:11'),
    @('workflow:100:transition:21', 'workflow:100:state:11', 'workflow:100:state:12'),
    @('workflow:101:transition:20', 'workflow:101:state:10', 'workflow:101:state:11'),
    @('workflow:101:transition:21', 'workflow:101:state:11', 'workflow:101:state:12'),
    @('workflow:101:transition:22', 'workflow:101:state:11', 'workflow:101:state:13')
)) {
    Assert-Test "transition $($case[0]) has the expected endpoints" (
        @($map.links | Where-Object { $_.relation -ceq 'transitionFromState' -and $_.from -ceq $case[0] -and $_.to -ceq $case[1] -and $_.status -ceq 'resolved' }).Count -eq 1 -and
        @($map.links | Where-Object { $_.relation -ceq 'transitionToState' -and $_.from -ceq $case[0] -and $_.to -ceq $case[2] -and $_.status -ceq 'resolved' }).Count -eq 1)
}
$submits = @($map.nodes | Where-Object { $_.kind -ceq 'transition' -and $_.name -ceq 'ZZ_SPIKE_Submit' })
Assert-Test 'duplicate submit names have distinct workflow-scoped node keys' (
    $submits.Count -eq 2 -and $submits[0].id -eq $submits[1].id -and $submits[0].key -cne $submits[1].key)
Assert-Test 'review property traces to review class and workflow' (
    @($map.links | Where-Object { $_.relation -ceq 'classUsesProperty' -and $_.from -ceq 'class:200' -and $_.to -ceq 'propertyDef:2' }).Count -eq 1 -and
    @($map.links | Where-Object { $_.relation -ceq 'classUsesWorkflow' -and $_.from -ceq 'class:200' -and $_.to -ceq 'workflow:100' }).Count -eq 1)
Write-Output "D58 step 11b: $script:checks checks passed. Offline only."
