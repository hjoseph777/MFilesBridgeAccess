$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$temp = Join-Path ([IO.Path]::GetTempPath()) ('bridge-step12a-' + [guid]::NewGuid().ToString())
$checks = 0

function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

function Run-Impact([string[]]$Arguments) {
    $output = @(& pwsh -NoProfile -File (Join-Path $temp 'scripts\bridge-impact.ps1') @Arguments)
    return @{ output = $output; exit = $LASTEXITCODE }
}

function Read-Answer($Run) {
    $line = @($Run.output | Where-Object { $_ -clike 'folder: *' })
    if ($Run.exit -ne 0 -or $line.Count -ne 1) {
        throw "Impact command failed (exit $($Run.exit)): $($Run.output -join '; ')"
    }
    $folder = $line[0].Substring('folder: '.Length)
    return ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $temp "$folder\impact.json"))) -AsHashtable
}

try {
    $forbiddenVaultCode = '\bConnect-BridgeVault\b|\bMFilesAPI\b|New-Object\s+-ComObject|\bMFilesServerApplication\b|\b(?:GetTypeFromProgID|GetActiveObject|VaultOperations)\b|\[Activator\]::CreateInstance|\$(?:Vault|Server|Connection)\b|\b(?:Get|Create|Add|Update|Remove|Set|SearchFor|Invoke|LogIn|LogOut)-?(?:Vault|Workflow|Object|ObjectClass|ObjectClasses|ObjectType|ObjType|Property|PropertyDef|PropertyDefs|ValueList|ValueListItem|User|UserAccount|UserAccounts|UserGroup|UserGroups|LoginAccount|NamedACL|State|Transition|Metadata|Server)[A-Za-z0-9_]*\s*\('
    foreach ($relativePath in @('scripts\bridge-impact.ps1', 'scripts\lib\impact.ps1')) {
        $source = [IO.File]::ReadAllText((Join-Path $repo $relativePath))
        Assert-Test "$relativePath contains no vault API or native vault call" (
            -not [regex]::IsMatch($source, $forbiddenVaultCode, [Text.RegularExpressions.RegexOptions]::IgnoreCase))
    }

    [void][IO.Directory]::CreateDirectory((Join-Path $temp 'scripts\lib'))
    Copy-Item -LiteralPath (Join-Path $repo 'scripts\bridge-impact.ps1') -Destination (Join-Path $temp 'scripts\bridge-impact.ps1')
    Copy-Item -LiteralPath (Join-Path $repo 'scripts\lib\impact.ps1') -Destination (Join-Path $temp 'scripts\lib\impact.ps1')
    Copy-Item -LiteralPath (Join-Path $repo 'scripts\lib\discovery.ps1') -Destination (Join-Path $temp 'scripts\lib\discovery.ps1')
    . (Join-Path $temp 'scripts\lib\discovery.ps1')
    . (Join-Path $temp 'scripts\lib\impact.ps1')
    $discovery = Join-Path $temp 'local\discovery'
    [void][IO.Directory]::CreateDirectory($discovery)
    $runId = [guid]::NewGuid().ToString()
    $run = Join-Path $discovery $runId
    [void][IO.Directory]::CreateDirectory($run)
    $sections = [ordered]@{}
    foreach ($section in 'valueLists', 'objectTypes', 'propertyDefs', 'classes', 'workflows', 'userGroups', 'namedACLs') {
        $sections[$section] = @{ status = 'available'; items = @(); error = $null }
    }
    $sections.namedACLs.status = 'unavailable'
    $inventory = @{
        schemaVersion = '1.0'; runId = $runId; status = 'partial'; capturedAt = '2026-11-18T14:00:00Z'; sections = $sections
    }
    $nodes = @(
        @{ key = 'valueList:1'; kind = 'valueList'; name = 'ZZ_SPIKE_List' },
        @{ key = 'objectType:2'; kind = 'objectType'; name = 'ZZ_SPIKE_Type' },
        @{ key = 'propertyDef:3'; kind = 'propertyDef'; name = 'ZZ_SPIKE_Property' },
        @{ key = 'propertyDef:4'; kind = 'propertyDef'; name = 'ZZ_SPIKE_Empty' },
        @{ key = 'propertyDef:12'; kind = 'propertyDef'; name = 'ZZ_SPIKE_ObjectLookup' },
        @{ key = 'class:5'; kind = 'class'; name = 'ZZ_SPIKE_Class' },
        @{ key = 'class:14'; kind = 'class'; name = 'ZZ_SPIKE_NoWorkflow' },
        @{ key = 'class:6'; kind = 'class'; name = 'ZZ_SPIKE_Duplicate' },
        @{ key = 'class:7'; kind = 'class'; name = 'ZZ_SPIKE_Duplicate' },
        @{ key = 'workflow:8'; kind = 'workflow'; name = 'ZZ_SPIKE_Workflow' },
        @{ key = 'workflow:8:state:9'; kind = 'state'; name = 'ZZ_SPIKE_Draft' },
        @{ key = 'workflow:8:state:10'; kind = 'state'; name = 'ZZ_SPIKE_Done' },
        @{ key = 'workflow:8:transition:11'; kind = 'transition'; name = 'ZZ_SPIKE_Submit' }
    )
    $links = @(
        @{ relation = 'propertyUsesValueList'; from = 'propertyDef:3'; to = 'valueList:1'; status = 'resolved' },
        @{ relation = 'propertyUsesObjectType'; from = 'propertyDef:12'; to = 'objectType:2'; status = 'resolved' },
        @{ relation = 'classUsesProperty'; from = 'class:5'; to = 'propertyDef:3'; status = 'resolved'; required = $true },
        @{ relation = 'classUsesObjectType'; from = 'class:5'; to = 'objectType:2'; status = 'resolved' },
        @{ relation = 'classUsesWorkflow'; from = 'class:5'; to = 'workflow:8'; status = 'resolved' },
        @{ relation = 'workflowContainsState'; from = 'workflow:8'; to = 'workflow:8:state:9'; status = 'resolved' },
        @{ relation = 'workflowContainsState'; from = 'workflow:8'; to = 'workflow:8:state:10'; status = 'resolved' },
        @{ relation = 'workflowContainsTransition'; from = 'workflow:8'; to = 'workflow:8:transition:11'; status = 'resolved' },
        @{ relation = 'transitionFromState'; from = 'workflow:8:transition:11'; to = 'workflow:8:state:9'; status = 'resolved' },
        @{ relation = 'transitionToState'; from = 'workflow:8:transition:11'; to = 'workflow:8:state:10'; status = 'resolved' },
        @{ relation = 'propertyOwnerRelationship'; from = 'propertyDef:3'; to = $null; status = 'unresolved' }
    )
    $map = @{ schemaVersion = '1.0'; runId = $runId; status = 'partial'; nodes = $nodes; links = $links }
    [IO.File]::WriteAllText((Join-Path $run 'inventory.json'), ($inventory | ConvertTo-Json -Depth 30))
    [IO.File]::WriteAllText((Join-Path $run 'dependencies.json'), ($map | ConvertTo-Json -Depth 30))
    $runArg = "local\discovery\$runId"

    foreach ($level in 'root', 'local', 'discovery') {
        $caseRoot = Join-Path $temp "input-$level"
        $caseTarget = Join-Path $caseRoot 'target'
        $caseRepo = Join-Path $caseRoot 'repo'
        [void][IO.Directory]::CreateDirectory($caseTarget)
        $caseLink = switch ($level) {
            'root' { $caseRepo }
            'local' { Join-Path $caseRepo 'local' }
            'discovery' { Join-Path $caseRepo 'local\discovery' }
        }
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($caseLink))
        [void](New-Item -ItemType Junction -Path $caseLink -Target $caseTarget)
        try {
            $refused = $false
            try { [void](Get-ImpactRunDirectory $caseRepo '') } catch { $refused = $true }
            Assert-Test "input $level junction is refused" (
                $refused -and [IO.Directory]::GetFileSystemEntries($caseTarget).Count -eq 0)
        } finally { [IO.Directory]::Delete($caseLink) }
    }

    $target = Join-Path $temp 'junction-target'
    [void][IO.Directory]::CreateDirectory($target)
    $impactLink = Join-Path $temp 'local\impact'
    [void](New-Item -ItemType Junction -Path $impactLink -Target $target)
    try {
        $blocked = Run-Impact @('-RunFolder', $runArg, '-Kind', 'property', '-Name', 'ZZ_SPIKE_Property')
        Assert-Test 'output junction is refused without writing through it' (
            $blocked.exit -eq 1 -and [IO.Directory]::GetFileSystemEntries($target).Count -eq 0)
    } finally { [IO.Directory]::Delete($impactLink) }
    $linkId = [guid]::NewGuid().ToString()
    $runLink = Join-Path $discovery $linkId
    [void](New-Item -ItemType Junction -Path $runLink -Target $run)
    try {
        $blocked = Run-Impact @('-RunFolder', "local\discovery\$linkId", '-Kind', 'property', '-Name', 'ZZ_SPIKE_Property')
        Assert-Test 'input run junction is refused' ($blocked.exit -eq 1)
    } finally { [IO.Directory]::Delete($runLink) }

    $listResult = Run-Impact @('-RunFolder', $runArg, '-Kind', 'valueList', '-Name', 'ZZ_SPIKE_List', '-Direction', 'usedBy')
    $list = Read-Answer $listResult
    Assert-Test 'value list reaches property, class and associated workflow' (
        $list.counts.property -eq 1 -and $list.counts.class -eq 1 -and $list.counts.workflow -eq 1 -and
        @($list.results | Where-Object { $_.node.kind -ceq 'workflow' -and $_.direction -ceq 'associatedWorkflow' }).Count -eq 1)
    Assert-Test 'coverage identifies capture, partial reads and owner gap' (
        $list.coverage.runId -ceq $runId -and
        ([DateTimeOffset]$list.coverage.capturedAt).ToUniversalTime() -eq [DateTimeOffset]::Parse('2026-11-18T14:00:00Z', [Globalization.CultureInfo]::InvariantCulture) -and
        $list.coverage.status -ceq 'partial' -and $list.coverage.unresolvedLinks -eq 1 -and
        $list.coverage.unresolvedOwnerLinks -eq 1 -and
        $list.coverage.unavailableSections -ccontains 'namedACLs' -and
        @($list.coverage.excluded | Where-Object { $_ -clike 'owner relationships*' }).Count -eq 1 -and
        $list.coverage.excluded -ccontains 'object data' -and $list.coverage.excluded -ccontains 'permissions' -and
        $list.coverage.excluded -ccontains 'add-ins' -and $list.coverage.excluded -ccontains 'VAF' -and
        $list.coverage.excluded -ccontains 'required-flag effects on existing objects')
    $property = Read-Answer (Run-Impact @('-RunFolder', $runArg, '-Kind', 'property', '-Name', 'ZZ_SPIKE_Property'))
    Assert-Test 'property impact includes class and associated workflow' ($property.counts.class -eq 1 -and $property.counts.workflow -eq 1)
    $shallow = Read-Answer (Run-Impact @('-RunFolder', $runArg, '-Kind', 'property', '-Name', 'ZZ_SPIKE_Property', '-Direction', 'usedBy', '-Depth', '1'))
    Assert-Test 'depth limits associated workflows' ($shallow.counts.class -eq 1 -and $shallow.counts.workflow -eq 0)
    $workflow = Read-Answer (Run-Impact @('-RunFolder', $runArg, '-Kind', 'workflow', '-Name', 'ZZ_SPIKE_Workflow'))
    Assert-Test 'workflow includes its class, states and transition' (
        $workflow.counts.class -eq 1 -and $workflow.counts.state -eq 2 -and $workflow.counts.transition -eq 1)
    $type = Read-Answer (Run-Impact @('-RunFolder', $runArg, '-Kind', 'objectType', '-Name', 'ZZ_SPIKE_Type', '-Direction', 'usedBy'))
    Assert-Test 'object type reaches lookup property, class and its workflow' (
        $type.counts.property -eq 1 -and $type.counts.class -eq 1 -and $type.counts.workflow -eq 1)
    $uses = Read-Answer (Run-Impact @('-RunFolder', $runArg, '-Kind', 'property', '-Name', 'ZZ_SPIKE_Property', '-Direction', 'uses'))
    Assert-Test 'uses follows only outgoing edges' ($uses.counts.valueList -eq 1 -and $uses.counts.class -eq 0 -and $uses.counts.workflow -eq 0)
    $case = Read-Answer (Run-Impact @('-RunFolder', $runArg, '-Kind', 'VALUeLIST', '-Name', 'ZZ_SPIKE_List', '-Direction', 'USEDBY'))
    Assert-Test 'validated options are case insensitive' ($case.counts.class -eq 1 -and $case.counts.workflow -eq 1)
    $zero = Read-Answer (Run-Impact @('-RunFolder', $runArg, '-Kind', 'property', '-Name', 'ZZ_SPIKE_Property', '-Depth', '0'))
    Assert-Test 'zero depth has no results' ($zero.results.Count -eq 0)
    $emptyRun = Run-Impact @('-RunFolder', $runArg, '-Kind', 'property', '-Name', 'ZZ_SPIKE_Empty')
    $empty = Read-Answer $emptyRun
    $emptyFolder = @($emptyRun.output | Where-Object { $_ -clike 'folder: *' })[0].Substring(8)
    $markdown = [IO.File]::ReadAllText((Join-Path $temp "$emptyFolder\impact.md"))
    Assert-Test 'empty answer states limits in JSON, markdown and console' (
        $empty.summary -ceq 'no structural dependency found in this run' -and
        $markdown -clike '*## Coverage*' -and $markdown -clike '*no structural dependency found in this run*' -and
        @($emptyRun.output | Where-Object { $_ -clike 'coverage excludes:*' }).Count -eq 1)
    $noWorkflowRun = Run-Impact @('-RunFolder', $runArg, '-Kind', 'class', '-Name', 'ZZ_SPIKE_NoWorkflow', '-Direction', 'uses')
    $noWorkflow = Read-Answer $noWorkflowRun
    $noWorkflowFolder = @($noWorkflowRun.output | Where-Object { $_ -clike 'folder: *' })[0].Substring(8)
    $noWorkflowMarkdown = [IO.File]::ReadAllText((Join-Path $temp "$noWorkflowFolder\impact.md"))
    Assert-Test 'class without workflow has empty answer and coverage' (
        $noWorkflow.results.Count -eq 0 -and
        $noWorkflow.summary -ceq 'no structural dependency found in this run' -and
        $noWorkflow.coverage.runId -ceq $runId -and
        $noWorkflowMarkdown -clike '*## Coverage*' -and
        @($noWorkflowRun.output | Where-Object { $_ -clike 'coverage excludes:*' }).Count -eq 1)
    $ambiguous = Run-Impact @('-RunFolder', $runArg, '-Kind', 'class', '-Name', 'ZZ_SPIKE_Duplicate')
    Assert-Test 'ambiguous name refuses with candidates' (
        $ambiguous.exit -eq 1 -and $ambiguous.output -ccontains 'E_NAME_AMBIGUOUS' -and
        @($ambiguous.output | Where-Object {
            $_.StartsWith('candidate: class - ZZ_SPIKE_Duplicate [', [StringComparison]::Ordinal)
        }).Count -eq 2)
    $missing = Run-Impact @('-RunFolder', $runArg, '-Kind', 'property', '-Name', 'ZZ_SPIKE_Missing')
    Assert-Test 'missing name refuses with candidates' (
        $missing.exit -eq 1 -and $missing.output -ccontains 'E_NAME_NOT_FOUND' -and
        $missing.output -ccontains 'candidate: property - ZZ_SPIKE_Property [propertyDef:3]')
    $outside = Run-Impact @('-RunFolder', $temp, '-Kind', 'class', '-Name', 'ZZ_SPIKE_Class')
    $escape = Run-Impact @('-RunFolder', "local\discovery\..\discovery\$runId", '-Kind', 'class', '-Name', 'ZZ_SPIKE_Class')
    Assert-Test 'outside and dot-dot paths are refused' ($outside.exit -eq 1 -and $escape.exit -eq 1)
    $default = Read-Answer (Run-Impact @('-Kind', 'property', '-Name', 'ZZ_SPIKE_Property'))
    Assert-Test 'default selects the eligible synthetic run' ($default.coverage.runId -ceq $runId)
    $trailing = Read-Answer (Run-Impact @('-RunFolder', "$runArg\", '-Kind', 'property', '-Name', 'ZZ_SPIKE_Property'))
    Assert-Test 'explicit run folder accepts a trailing separator' ($trailing.coverage.runId -ceq $runId)
    $runningId = [guid]::NewGuid().ToString()
    $running = Join-Path $discovery $runningId
    [void][IO.Directory]::CreateDirectory($running)
    [IO.File]::WriteAllText((Join-Path $running 'inventory.json'), '{"status":"running"}')
    [IO.Directory]::SetCreationTimeUtc($run, [DateTime]::UtcNow.AddMinutes(-2))
    [IO.Directory]::SetCreationTimeUtc($running, [DateTime]::UtcNow.AddMinutes(-1))
    $selected = Read-Answer (Run-Impact @('-Kind', 'property', '-Name', 'ZZ_SPIKE_Property'))
    Assert-Test 'default skips a newer ineligible inventory' ($selected.coverage.runId -ceq $runId)
    $cycle = $map.Clone()
    $cycle.links = @($map.links) + @(@{
        relation = 'transitionToState'; from = 'workflow:8:state:9'; to = 'workflow:8'; status = 'resolved'
    })
    [IO.File]::WriteAllText((Join-Path $run 'dependencies.json'), ($cycle | ConvertTo-Json -Depth 30))
    $cycleResult = Read-Answer (Run-Impact @('-RunFolder', $runArg, '-Kind', 'workflow', '-Name', 'ZZ_SPIKE_Workflow', '-Direction', 'uses'))
    Assert-Test 'cycles terminate without returning the source' (
        $cycleResult.results.Count -eq 3 -and @($cycleResult.results | Where-Object { $_.node.key -ceq 'workflow:8' }).Count -eq 0)
    $shared = $map.Clone()
    $shared.nodes = @($map.nodes) + @(@{ key = 'class:13'; kind = 'class'; name = 'ZZ_SPIKE_Other' })
    $shared.links = @($map.links) + @(
        @{ relation = 'classUsesProperty'; from = 'class:13'; to = 'propertyDef:3'; status = 'resolved' },
        @{ relation = 'classUsesWorkflow'; from = 'class:13'; to = 'workflow:8'; status = 'resolved' }
    )
    [IO.File]::WriteAllText((Join-Path $run 'dependencies.json'), ($shared | ConvertTo-Json -Depth 30))
    $sharedResult = Read-Answer (Run-Impact @('-RunFolder', $runArg, '-Kind', 'property', '-Name', 'ZZ_SPIKE_Property', '-Direction', 'usedBy'))
    Assert-Test 'shared workflow keeps both class associations' (
        $sharedResult.counts.class -eq 2 -and $sharedResult.counts.workflow -eq 1 -and $sharedResult.associatedWorkflows.Count -eq 2)
    $bad = $map.Clone()
    $bad.runId = [guid]::NewGuid().ToString()
    [IO.File]::WriteAllText((Join-Path $run 'dependencies.json'), ($bad | ConvertTo-Json -Depth 30))
    $mismatch = Run-Impact @('-RunFolder', $runArg, '-Kind', 'property', '-Name', 'ZZ_SPIKE_Property')
    Assert-Test 'mismatched run files are refused' ($mismatch.exit -eq 1 -and $mismatch.output -ccontains 'E_INPUT')

    Write-Output "Step 12a: $checks checks passed. Synthetic folders only."
} finally {
    if ([IO.Directory]::Exists($temp)) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
