function Get-ImpactRunDirectory([string]$RepositoryRoot, [string]$RunFolder) {
    $root = [IO.Path]::GetFullPath($RepositoryRoot)
    foreach ($path in @($root, (Join-Path $root 'local'), (Join-Path $root 'local\discovery'))) {
        if (-not (Test-DiscoveryOutputDirectory $path)) { throw 'E_RUN_FOLDER' }
    }
    $base = [IO.Path]::GetFullPath((Join-Path $root 'local\discovery'))
    if ([string]::IsNullOrWhiteSpace($RunFolder)) { return $base }
    if (@($RunFolder -split '[\\/]' | Where-Object { $_ -ceq '..' }).Count -gt 0) { throw 'E_RUN_FOLDER' }
    $path = [IO.Path]::GetFullPath($RunFolder, $root).TrimEnd('\')
    if (-not [string]::Equals([IO.Path]::GetDirectoryName($path), $base, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'E_RUN_FOLDER'
    }
    $id = [guid]::Empty
    if (-not [guid]::TryParse([IO.Path]::GetFileName($path), [ref]$id)) { throw 'E_RUN_FOLDER' }
    if (-not (Test-DiscoveryOutputDirectory $path)) { throw 'E_RUN_FOLDER' }
    return $path
}

function Read-ImpactJson([string]$Path) {
    try {
        $attributes = [IO.File]::GetAttributes($Path)
        if (($attributes -band [IO.FileAttributes]::Directory) -ne 0) { throw 'Not a file.' }
        if ($null -ne [IO.FileInfo]::new($Path).ResolveLinkTarget($false)) { throw 'File is a link.' }
        $data = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($Path)) -AsHashtable -ErrorAction Stop
        if ($data -isnot [Collections.IDictionary]) { throw 'Not an object.' }
        return $data
    } catch { throw 'E_INPUT' }
}

function Select-ImpactRun([string]$RepositoryRoot, [string]$RunFolder) {
    $path = Get-ImpactRunDirectory $RepositoryRoot $RunFolder
    if (-not [string]::IsNullOrWhiteSpace($RunFolder)) {
        return @{ path = $path; inventory = (Read-ImpactJson (Join-Path $path 'inventory.json')) }
    }
    $folders = @([IO.DirectoryInfo]::new($path).GetDirectories() | Sort-Object -Property CreationTimeUtc -Descending)
    foreach ($folder in $folders) {
        $id = [guid]::Empty
        if (-not [guid]::TryParse($folder.Name, [ref]$id)) { continue }
        if (-not (Test-DiscoveryOutputDirectory $folder.FullName)) { throw 'E_RUN_FOLDER' }
        $inventoryPath = Join-Path $folder.FullName 'inventory.json'
        if (-not [IO.File]::Exists($inventoryPath)) { continue }
        $inventory = Read-ImpactJson $inventoryPath
        if ($inventory.status -cin @('complete', 'partial')) {
            return @{ path = $folder.FullName; inventory = $inventory }
        }
    }
    throw 'E_NO_RUN'
}

function Read-ImpactGraph([string]$RepositoryRoot, [string]$RunFolder) {
    $selection = Select-ImpactRun $RepositoryRoot $RunFolder
    $inventory = $selection.inventory
    $map = Read-ImpactJson (Join-Path $selection.path 'dependencies.json')
    $capture = [DateTimeOffset]::MinValue
    $hasCapture = if ($inventory.capturedAt -is [DateTime]) {
        $capture = [DateTimeOffset]$inventory.capturedAt
        $true
    } else {
        [DateTimeOffset]::TryParse([string]$inventory.capturedAt, [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::None, [ref]$capture)
    }
    $folderId = [IO.Path]::GetFileName($selection.path)
    if ($inventory.schemaVersion -cne '1.0' -or $map.schemaVersion -cne '1.0' -or
        $inventory.status -cnotin @('complete', 'partial') -or $inventory.status -cne $map.status -or
        $inventory.runId -cne $folderId -or $map.runId -cne $folderId -or
        -not $hasCapture -or
        $inventory.sections -isnot [Collections.IDictionary] -or
        $map.nodes -isnot [array] -or $map.links -isnot [array]) { throw 'E_INPUT' }
    $inventory.capturedAt = $capture.ToString('o', [Globalization.CultureInfo]::InvariantCulture)
    foreach ($section in 'valueLists', 'objectTypes', 'propertyDefs', 'classes', 'workflows', 'userGroups', 'namedACLs') {
        if (-not $inventory.sections.Contains($section) -or
            $inventory.sections[$section] -isnot [Collections.IDictionary] -or
            $inventory.sections[$section].status -cnotin @('available', 'unavailable')) { throw 'E_INPUT' }
    }
    $nodes = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
    foreach ($node in $map.nodes) {
        if ($node -isnot [Collections.IDictionary] -or $node.key -isnot [string] -or
            [string]::IsNullOrWhiteSpace($node.key) -or $node.kind -isnot [string] -or
            $node.name -isnot [string] -or -not $nodes.TryAdd($node.key, $node)) { throw 'E_INPUT' }
    }
    foreach ($link in $map.links) {
        if ($link -isnot [Collections.IDictionary] -or $link.relation -isnot [string] -or
            $link.status -cnotin @('resolved', 'unresolved')) { throw 'E_INPUT' }
        if ($link.status -ceq 'resolved' -and
            ($link.from -isnot [string] -or $link.to -isnot [string] -or
             -not $nodes.ContainsKey($link.from) -or -not $nodes.ContainsKey($link.to))) { throw 'E_INPUT' }
    }
    return @{ path = $selection.path; inventory = $inventory; map = $map; nodes = $nodes }
}

function Get-ImpactNodeLabel($Node) {
    $kind = if ($Node.kind -ceq 'propertyDef') { 'property' } else { $Node.kind }
    return @{ kind = $kind; name = $Node.name; key = $Node.key }
}

function Find-ImpactNodes($Graph, [string]$Kind, [string]$Name, [string]$Direction, [int]$Depth) {
    $nativeKind = if ($Kind -ceq 'property') { 'propertyDef' } else { $Kind }
    $candidates = @($Graph.map.nodes | Where-Object { $_.kind -ceq $nativeKind })
    $matches = @($candidates | Where-Object { $_.name -ceq $Name })
    if ($matches.Count -ne 1) {
        $code = if ($matches.Count -eq 0) { 'E_NAME_NOT_FOUND' } else { 'E_NAME_AMBIGUOUS' }
        $display = if ($matches.Count -eq 0) { $candidates } else { $matches }
        return @{ error = $code; candidates = @($display | ForEach-Object { Get-ImpactNodeLabel $_ }) }
    }
    $relations = @(
        'classUsesProperty', 'propertyUsesValueList', 'propertyUsesObjectType', 'classUsesObjectType',
        'classUsesWorkflow', 'workflowContainsState', 'workflowContainsTransition',
        'transitionFromState', 'transitionToState', 'ownedBy', 'ownerPropertyOf'
    )
    $links = @($Graph.map.links | Where-Object { $_.status -ceq 'resolved' -and $_.relation -cin $relations })
    $start = $matches[0]
    $found = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
    $usedByClasses = [Collections.Generic.Dictionary[string, int]]::new([StringComparer]::Ordinal)
    $associations = [Collections.Generic.List[object]]::new()
    $directions = if ($Direction -ceq 'both') { @('uses', 'usedBy') } else { @($Direction) }
    foreach ($way in $directions) {
        $visited = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        [void]$visited.Add($start.key)
        $queue = [Collections.Generic.Queue[object]]::new()
        $queue.Enqueue(@{ key = $start.key; distance = 0 })
        while ($queue.Count -gt 0) {
            $current = $queue.Dequeue()
            if ($Depth -ge 0 -and $current.distance -ge $Depth) { continue }
            foreach ($link in $links) {
                if ($way -ceq 'uses') {
                    if ($link.from -cne $current.key) { continue }
                    $next = $link.to
                } else {
                    if ($link.to -cne $current.key) { continue }
                    $next = $link.from
                }
                if (-not $visited.Add($next)) { continue }
                $distance = $current.distance + 1
                $queue.Enqueue(@{ key = $next; distance = $distance })
                if ($way -ceq 'usedBy' -and $Graph.nodes[$next].kind -ceq 'class') {
                    $usedByClasses[$next] = $distance
                }
                if (-not $found.ContainsKey($next) -or $distance -lt $found[$next].distance) {
                    $found[$next] = @{
                        node = (Get-ImpactNodeLabel $Graph.nodes[$next]); distance = $distance
                        direction = $way; relation = $link.relation
                        from = (Get-ImpactNodeLabel $Graph.nodes[$link.from])
                        to = (Get-ImpactNodeLabel $Graph.nodes[$link.to])
                    }
                }
            }
        }
    }
    if ($Direction -cin @('both', 'usedBy')) {
        foreach ($classKey in $usedByClasses.Keys) {
            $classDistance = $usedByClasses[$classKey]
            if ($Depth -ge 0 -and $classDistance -ge $Depth) { continue }
            foreach ($link in $links) {
                if ($link.relation -cne 'classUsesWorkflow' -or $link.from -cne $classKey -or
                    $link.to -ceq $start.key) { continue }
                $associations.Add(@{
                    from = (Get-ImpactNodeLabel $Graph.nodes[$link.from])
                    to = (Get-ImpactNodeLabel $Graph.nodes[$link.to])
                    relation = $link.relation; distance = $classDistance + 1
                })
                if ($found.ContainsKey($link.to)) { continue }
                $found[$link.to] = @{
                    node = (Get-ImpactNodeLabel $Graph.nodes[$link.to]); distance = $classDistance + 1
                    direction = 'associatedWorkflow'; relation = $link.relation
                    from = (Get-ImpactNodeLabel $Graph.nodes[$link.from])
                    to = (Get-ImpactNodeLabel $Graph.nodes[$link.to])
                }
            }
        }
    }
    return @{ source = (Get-ImpactNodeLabel $start); results = @($found.Values); associations = @($associations) }
}

function New-ImpactCoverage($Graph) {
    $excluded = @('object data', 'permissions', 'add-ins', 'VAF', 'required-flag effects on existing objects')
    $unresolved = @($Graph.map.links | Where-Object { $_.status -ceq 'unresolved' })
    $ownerUnresolved = @($unresolved | Where-Object {
        $_.relation -cin @('propertyOwnerRelationship', 'ownerPropertyOf', 'ownedBy')
    }).Count
    if ($ownerUnresolved -gt 0) { $excluded += 'owner relationships' }
    $unavailable = @($Graph.inventory.sections.Keys | Where-Object {
        $Graph.inventory.sections[$_].status -cne 'available'
    })
    return @{
        runId = $Graph.inventory.runId; capturedAt = $Graph.inventory.capturedAt
        status = $Graph.inventory.status; excluded = $excluded
        unavailableSections = $unavailable; unresolvedLinks = $unresolved.Count
        unresolvedOwnerLinks = $ownerUnresolved
        note = 'Missing data is not evidence of absence. Partial runs can have unavailable nested reads. Other relations are outside this analysis.'
    }
}

function Write-ImpactFile([string]$Path, [string]$Content) {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($Content)
    $stream = [IO.FileStream]::new($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
}

function Invoke-BridgeImpact(
    [string]$RepositoryRoot, [string]$RunFolder, [string]$Kind, [string]$Name,
    [string]$Direction, [int]$Depth
) {
    $graph = Read-ImpactGraph $RepositoryRoot $RunFolder
    $answer = Find-ImpactNodes $graph $Kind $Name $Direction $Depth
    if ($answer.ContainsKey('error')) { return $answer }
    $coverage = New-ImpactCoverage $graph
    $counts = [ordered]@{}
    foreach ($kindName in 'valueList', 'objectType', 'property', 'class', 'workflow', 'state', 'transition') {
        $counts[$kindName] = @($answer.results | Where-Object { $_.node.kind -ceq $kindName }).Count
    }
    $summary = if ($answer.results.Count -eq 0) { 'no structural dependency found in this run' } else { 'structural links found in this run' }
    $result = [ordered]@{
        schemaVersion = '1.0'; source = $answer.source; direction = $Direction
        depth = if ($Depth -lt 0) { $null } else { $Depth }
        summary = $summary; counts = $counts; results = $answer.results
        associatedWorkflows = $answer.associations; coverage = $coverage
    }
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add('# Structural impact')
    $lines.Add('')
    $lines.Add("Source: $($answer.source.kind) - $($answer.source.name)")
    $lines.Add("Direction: $Direction. Depth: $(if ($Depth -lt 0) { 'unlimited' } else { $Depth }).")
    $lines.Add($summary)
    $lines.Add('')
    $lines.Add('## Results')
    foreach ($item in $answer.results) {
        $lines.Add(('- {0}: {1} [{2}] ({3}, {4}; {5}: {6} {7} [{8}] -> {9} {10} [{11}])' -f
            $item.node.kind, $item.node.name, $item.node.key, $item.direction, $item.distance, $item.relation,
            $item.from.kind, $item.from.name, $item.from.key, $item.to.kind, $item.to.name, $item.to.key))
    }
    if ($answer.associations.Count -gt 0) {
        $lines.Add('')
        $lines.Add('## Associated workflows')
        foreach ($association in $answer.associations) {
            $lines.Add(('- class: {0} [{1}] -> workflow: {2} [{3}]' -f
                $association.from.name, $association.from.key, $association.to.name, $association.to.key))
        }
    }
    $lines.Add('')
    $lines.Add('## Coverage')
    $lines.Add("Run: $($coverage.runId); captured: $($coverage.capturedAt); status: $($coverage.status).")
    $lines.Add("Not covered: $($coverage.excluded -join ', ').")
    $lines.Add("Unavailable sections: $($coverage.unavailableSections -join ', '). Unresolved links: $($coverage.unresolvedLinks). Unresolved owner links: $($coverage.unresolvedOwnerLinks).")
    $lines.Add($coverage.note)
    $destination = New-DiscoveryOutputFolder $RepositoryRoot 'impact'
    Write-ImpactFile (Join-Path $destination.path 'impact.json') ($result | ConvertTo-Json -Depth 40)
    Write-ImpactFile (Join-Path $destination.path 'impact.md') (($lines -join "`r`n") + "`r`n")
    return @{ result = $result; folder = $destination.relative }
}
