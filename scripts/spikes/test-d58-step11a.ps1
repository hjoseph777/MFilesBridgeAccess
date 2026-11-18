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

$source = Join-Path $PSScriptRoot 'diag-property-views.ps1'
$tokens = $null; $errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$errors)
$commands = @($ast.FindAll({
    param($node)
    $node -is [Management.Automation.Language.CommandAst] -and
        $node.GetCommandName() -ceq 'Invoke-PropertyViewDiagnostic'
}, $true))
Assert-Test 'diagnostic has one real entry and parses' ($errors.Count -eq 0 -and $commands.Count -eq 1)
$elements = $commands[0].CommandElements
$rootParameter = -1
for ($i = 0; $i -lt $elements.Count; $i++) {
    if ($elements[$i].Extent.Text -ceq '-RepositoryRoot') { $rootParameter = $i; break }
}
Assert-Test 'entry provides a root expression' ($rootParameter -ge 0 -and $rootParameter + 1 -lt $elements.Count)
Assert-Test 'test and diagnostic use the same actual script directory' ((Split-Path -Parent $source) -ceq $PSScriptRoot)
$script:diagnosticDirectory = Split-Path -Parent $source
$rootExpression = $elements[$rootParameter + 1].Extent.Text
Assert-Test 'real root expression uses the script directory' ($rootExpression.Contains('$PSScriptRoot'))
$actualRoot = Invoke-Expression ($rootExpression.Replace('$PSScriptRoot', '$script:diagnosticDirectory'))
$outputParent = [IO.Path]::GetFullPath((Join-Path $actualRoot 'local'))
Assert-Test 'real entry root selects the repository local parent' (
    $outputParent -ceq [IO.Path]::GetFullPath((Join-Path $repoRoot 'local')))

$script:calls = [Collections.Generic.List[string]]::new()
$ops = [pscustomobject]@{}
$script:rows = @(
    [pscustomobject]@{ PropertyDef = [pscustomobject]@{
        ID = 101; Name = 'ZZ_SPIKE_Ordinary'; DataType = 1; BasedOnValueList = $false; ThisIsOwnerPD = $false
    } },
    [pscustomobject]@{ PropertyDef = [pscustomobject]@{
        ID = 102; Name = 'ZZ_SPIKE_Owner'; DataType = 9; BasedOnValueList = $true; ValueList = 42; ThisIsOwnerPD = $true
    } }
)
$ops | Add-Member ScriptMethod GetPropertyDefsAdmin { $script:calls.Add('GetPropertyDefsAdmin'); return ,$script:rows }
$vault = [pscustomobject]@{ Name = 'testVault'; PropertyDefOperations = $ops }
$adapter = New-BridgeDiscoveryAdapter $vault
$section = Invoke-DiscoverySection -Name 'propertyDefs' -Read $adapter.propertyDefs
Assert-Test 'admin view includes both ordinary and owner properties' (
    $section.status -ceq 'available' -and $section.items.Count -eq 2 -and
    -not $section.items[0].isOwnerProperty -and $section.items[1].isOwnerProperty)
Assert-Test 'property wrapper calls only the admin enumeration' (
    $script:calls.Count -eq 1 -and $script:calls[0] -ceq 'GetPropertyDefsAdmin')
Assert-Test 'lookup and existing data type fields are retained' (
    $section.items[1].lookupTargetId -eq 42 -and $section.items[1].dataTypeNumber -eq 9 -and
    $section.items[1].dataType -ceq 'MFDatatypeLookup')

$sections = [ordered]@{}
foreach ($name in 'valueLists', 'objectTypes', 'propertyDefs', 'classes', 'workflows', 'userGroups', 'namedACLs') {
    $sections[$name] = @{ status = 'available'; items = @(); error = $null }
}
$sections.propertyDefs = $section
$sections.objectTypes.items = @(@{ id = 42; name = 'ZZ_SPIKE_ObjectType' })
$map = New-BridgeDiscoveryMap @{ sections = $sections }
$ownerLinks = @($map.links | Where-Object relation -ceq 'propertyOwnerRelationship')
Assert-Test 'owner relationship resolves its observed lookup target without an owned-type guess' (
    $ownerLinks.Count -eq 1 -and $ownerLinks[0].from -ceq 'propertyDef:102' -and
    $ownerLinks[0].status -ceq 'resolved' -and $ownerLinks[0].to -ceq 'objectType:42' -and
    $null -eq $ownerLinks[0].ownedObjectType -and $null -eq $ownerLinks[0].ownerObjectType)
Assert-Test 'known lookup target is still represented separately' (
    @($map.links | Where-Object { $_.relation -ceq 'propertyUsesObjectType' -and
        $_.from -ceq 'propertyDef:102' -and $_.to -ceq 'objectType:42' -and $_.status -ceq 'resolved' }).Count -eq 1)
Assert-Test 'ordinary property has no owner relationship' (
    @($ownerLinks | Where-Object from -ceq 'propertyDef:101').Count -eq 0)
$script:rows[1].PropertyDef.ThisIsOwnerPD = 'invalid'
$failed = Invoke-DiscoverySection -Name 'propertyDefs' -Read $adapter.propertyDefs
Assert-Test 'invalid owner flag makes the property section unavailable' ($failed.status -ceq 'unavailable')
Write-Output "D58 step 11a: $script:checks checks passed. Offline only."
