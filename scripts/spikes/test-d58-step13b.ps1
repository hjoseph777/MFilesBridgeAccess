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

$blueprintPath = Join-Path $repoRoot 'blueprints\spikes\implicit-class-properties.json'
$schemaPath = Join-Path $repoRoot 'schema\blueprint-1.0.schema.json'
$raw = [IO.File]::ReadAllText($blueprintPath)
$blueprint = ConvertFrom-Json -InputObject $raw -AsHashtable
Assert-Test 'implicit-class spike passes schema' (Test-Json -Json $raw -SchemaFile $schemaPath)
$output = & pwsh -NoProfile -File (Join-Path $repoRoot 'scripts\bridge-check.ps1') -BlueprintPath $blueprintPath
$exitCode = $LASTEXITCODE
$result = $output | ConvertFrom-Json -AsHashtable
Assert-Test 'implicit-class spike passes offline check without audit output' (
    $exitCode -eq 0 -and $result.ok -and $result.errors.Count -eq 0 -and $result.auditFolder -ceq '')

$items = @($blueprint.valueLists) + @($blueprint.objectTypes) + @($blueprint.propertyDefs) +
    @($blueprint.workflows) + @($blueprint.classes)
foreach ($type in $blueprint.objectTypes) { $items += @($type.implicitClassProperties) }
Assert-Test 'all declared names and object-type plurals have the spike prefix' (
    @($items | Where-Object { $_.name -cnotlike 'ZZ_SPIKE_*' }).Count -eq 0 -and
    @($blueprint.objectTypes | Where-Object { $_.plural -cnotlike 'ZZ_SPIKE_*' }).Count -eq 0)
Assert-Test 'only new spike types and properties can be changed; no built-in type or foreign class' (
    $blueprint.target.vaultName -ceq 'testVault' -and
    $blueprint.objectTypes.Count -gt 0 -and $blueprint.propertyDefs.Count -gt 0 -and
    @($blueprint.objectTypes | Where-Object { $_.mode -cne 'create' }).Count -eq 0 -and
    @($blueprint.propertyDefs | Where-Object { $_.mode -cne 'create' }).Count -eq 0 -and
    $blueprint.classes.Count -eq 0)
Assert-Test 'spike has no other metadata or security scope' (
    $blueprint.valueLists.Count -eq 0 -and $blueprint.workflows.Count -eq 0 -and
    -not $blueprint.Contains('usersAndGroups') -and -not $blueprint.Contains('peopleToProvision'))

$sections = [ordered]@{}
foreach ($name in 'valueLists', 'objectTypes', 'propertyDefs', 'classes', 'workflows', 'userGroups', 'namedACLs') {
    $sections[$name] = @{ status = 'available'; items = @(); error = $null }
}
$propertyIds = @{}
$propertyId = 100
foreach ($property in $blueprint.propertyDefs) {
    $propertyIds[$property.name] = $propertyId
    $sections.propertyDefs.items += @{
        id = $propertyId++; name = $property.name; isOwnerProperty = $false; lookupTargetId = $null
    }
}
$typeId = 200
$classId = 300
$expected = @()
foreach ($type in $blueprint.objectTypes) {
    $sections.objectTypes.items += @{ id = $typeId; name = $type.name }
    $properties = @()
    foreach ($association in $type.implicitClassProperties) {
        Assert-Test "association $($association.name) uses a declared property" ($propertyIds.ContainsKey($association.name))
        $required = $association.Contains('required') -and [bool]$association.required
        $properties += @{ propertyDefId = $propertyIds[$association.name]; required = $required }
        $expected += @{
            from = "class:$classId"; to = "propertyDef:$($propertyIds[$association.name])"; required = $required
        }
    }
    $sections.classes.items += @{
        id = $classId++; name = $type.name; objectTypeId = $typeId++
        workflowId = $null; properties = $properties
    }
}
$map = New-BridgeDiscoveryMap @{ sections = $sections }
$links = @($map.links | Where-Object relation -ceq 'classUsesProperty')
Assert-Test 'fake discovery includes every requested implicit-class association' (
    $expected.Count -gt 0 -and $links.Count -eq $expected.Count)
foreach ($association in $expected) {
    $matches = @($links | Where-Object {
        $_.from -ceq $association.from -and $_.to -ceq $association.to -and
        $_.required -eq $association.required -and $_.status -ceq 'resolved'
    })
    Assert-Test "implicit class uses added property $($association.to) with its required flag" ($matches.Count -eq 1)
}
Assert-Test 'fake implicit classes use their new object types without unresolved links' (
    @($map.links | Where-Object { $_.relation -ceq 'classUsesObjectType' -and $_.status -ceq 'resolved' }).Count -eq
        $blueprint.objectTypes.Count -and @($map.links | Where-Object status -ceq 'unresolved').Count -eq 0)

$sections.propertyDefs.items = @()
$missing = New-BridgeDiscoveryMap @{ sections = $sections }
Assert-Test 'fake discovery does not resolve an added property when its target is absent' (
    @($missing.links | Where-Object { $_.relation -ceq 'classUsesProperty' -and $_.status -ceq 'unresolved' }).Count -eq
        $expected.Count)
Write-Output "D58 step 13b: $script:checks checks passed. Offline only."
