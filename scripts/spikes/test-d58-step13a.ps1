$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repo 'scripts\lib\discovery.ps1')
. (Join-Path $repo 'scripts\lib\impact.ps1')
$checks = 0

function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

$assembly = [Reflection.Assembly]::LoadFrom((Join-Path $repo 'IngestionPropertiesMfiles\Interop.MFilesAPI.dll'))
$ownerInterface = $assembly.GetType('MFilesAPI.IObjectType', $true)
foreach ($member in @(@('HasOwnerType', [bool]), @('OwnerType', [int]))) {
    $property = $ownerInterface.GetProperty($member[0])
    Assert-Test "reflected $($member[0]) getter has the required scalar type; runtime not verified" (
        $null -ne $property -and $property.PropertyType -eq $member[1] -and
        $null -ne $property.GetGetMethod())
}

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
namespace DiscoveryOwnerFake {
    public class Type {
        public static List<string> Calls = new List<string>();
        public int ID { get; set; }
        public string NameSingular { get; set; }
        public bool RealObjectType { get; set; }
        public bool HasOwner;
        public int Owner;
        public bool FailHasOwner;
        public bool FailOwner;
        public bool HasOwnerType {
            get {
                Calls.Add("HasOwnerType");
                if (FailHasOwner) throw new InvalidOperationException("private owner-read detail");
                return HasOwner;
            }
        }
        public int OwnerType {
            get {
                Calls.Add("OwnerType");
                if (FailOwner) throw new InvalidOperationException("private owner-read detail");
                return Owner;
            }
        }
    }
}
'@

function New-NativeType([int]$Id, [string]$Name, [bool]$Real, [bool]$HasOwner, [int]$Owner) {
    $type = [DiscoveryOwnerFake.Type]::new()
    $type.ID = $Id
    $type.NameSingular = $Name
    $type.RealObjectType = $Real
    $type.HasOwner = $HasOwner
    $type.Owner = $Owner
    return $type
}

function New-Sections {
    $sections = [ordered]@{}
    foreach ($section in 'valueLists', 'objectTypes', 'propertyDefs', 'classes', 'workflows', 'userGroups', 'namedACLs') {
        $sections[$section] = @{ status = 'available'; items = @(); error = $null }
    }
    return $sections
}

$script:lists = @(
    (New-NativeType 1 'ZZ_SPIKE_OwnerList' $false $false 0),
    (New-NativeType 2 'ZZ_SPIKE_OwnedList' $false $true 10)
)
$script:types = @(
    (New-NativeType 10 'ZZ_SPIKE_OwnerType' $true $false 0),
    (New-NativeType 11 'ZZ_SPIKE_OwnedType' $true $true 1)
)
$operations = [pscustomobject]@{}
$operations | Add-Member ScriptMethod GetValueLists { return $script:lists }
$operations | Add-Member ScriptMethod GetObjectTypes { return $script:types }
$operations | Add-Member ScriptMethod GetValueListItems { param($id, $update, $refresh); return [pscustomobject]@{ Count = 0 } }
$vault = [pscustomobject]@{
    Name = 'testVault'; ValueListOperations = $operations
    ObjectTypeOperations = $operations; ValueListItemOperations = $operations
}
$adapter = New-BridgeDiscoveryAdapter $vault
$sections = New-Sections
[DiscoveryOwnerFake.Type]::Calls.Clear()
$sections.valueLists = Invoke-DiscoverySection -Name 'valueLists' -Read $adapter.valueLists
$sections.objectTypes = Invoke-DiscoverySection -Name 'objectTypes' -Read $adapter.objectTypes
Assert-Test 'native wrapper reads both type families and preserves list counts' (
    $sections.valueLists.status -ceq 'available' -and $sections.objectTypes.status -ceq 'available' -and
    $sections.valueLists.items.Count -eq 2 -and $sections.objectTypes.items.Count -eq 2 -and
    $sections.valueLists.items[0].itemCount -eq 0)
$ownerCalls = @([DiscoveryOwnerFake.Type]::Calls)
Assert-Test 'owner getters are limited to Boolean and Int32 and skip OwnerType when absent' (
    @($ownerCalls | Where-Object { $_ -cnotin @('HasOwnerType', 'OwnerType') }).Count -eq 0 -and
    @($ownerCalls | Where-Object { $_ -ceq 'HasOwnerType' }).Count -eq 4 -and
    @($ownerCalls | Where-Object { $_ -ceq 'OwnerType' }).Count -eq 2)
$sections.propertyDefs.items = @(
    @{ id = 100; name = 'ZZ_SPIKE_OwnerListProperty'; isOwnerProperty = $true; lookupTargetId = 1 },
    @{ id = 101; name = 'ZZ_SPIKE_OwnerTypeProperty'; isOwnerProperty = $true; lookupTargetId = 10 }
)
$inventory = [ordered]@{ schemaVersion = '1.0'; vault = 'testVault'; sections = $sections }
$map = New-BridgeDiscoveryMap $inventory
foreach ($pair in @(@(100, 'valueList:1'), @(101, 'objectType:10'))) {
    foreach ($relation in 'ownerPropertyOf', 'propertyOwnerRelationship') {
        $link = @($map.links | Where-Object { $_.relation -ceq $relation -and $_.from -ceq "propertyDef:$($pair[0])" })
        Assert-Test "$relation resolves property $($pair[0]) to its own lookup target" (
            $link.Count -eq 1 -and $link[0].status -ceq 'resolved' -and $link[0].to -ceq $pair[1])
    }
}
$legacy = @($map.links | Where-Object relation -ceq 'propertyOwnerRelationship')
Assert-Test 'legacy owner-link fields and schema version remain present' (
    $map.schemaVersion -ceq '1.0' -and $legacy[0].Contains('ownedObjectType') -and
    $legacy[0].Contains('ownerObjectType'))
foreach ($pair in @(@('valueList:2', 'objectType:10'), @('objectType:11', 'valueList:1'))) {
    $links = @($map.links | Where-Object { $_.relation -ceq 'ownedBy' -and $_.from -ceq $pair[0] })
    Assert-Test "ownedBy resolves $($pair[0]) to $($pair[1])" (
        $links.Count -eq 1 -and $links[0].status -ceq 'resolved' -and $links[0].to -ceq $pair[1])
}
Assert-Test 'types without an owner emit no ownedBy link' (
    @($map.links | Where-Object { $_.relation -ceq 'ownedBy' -and $_.from -cin @('valueList:1', 'objectType:10') }).Count -eq 0)

$temp = Join-Path ([IO.Path]::GetTempPath()) ('bridge-step13a-' + [guid]::NewGuid().ToString())
try {
    [void][IO.Directory]::CreateDirectory($temp)
    $export = Export-BridgeDiscovery $inventory $map $temp
    Assert-Test 'resolved owners give complete status with unchanged count keys' (
        $export.status -ceq 'complete' -and $export.counts.unresolvedLinks -eq 0 -and
        $export.counts.unavailableReads -eq 0 -and
        ($export.counts.Keys -join ',') -ceq 'valueLists,objectTypes,propertyDefs,classes,workflows,userGroups,namedACLs,unavailableReads,unresolvedLinks,dependencyNodes,dependencyLinks')
    $graph = @{ inventory = $inventory; map = $map; nodes = @{} }
    foreach ($node in $map.nodes) { $graph.nodes[$node.key] = $node }
    $impact = Find-ImpactNodes $graph 'objectType' 'ZZ_SPIKE_OwnedType' 'uses' -1
    Assert-Test 'impact uses traverses ownedBy' (
        @($impact.results | Where-Object { $_.node.key -ceq 'valueList:1' -and $_.relation -ceq 'ownedBy' }).Count -eq 1)
    $reverse = Find-ImpactNodes $graph 'valueList' 'ZZ_SPIKE_OwnerList' 'usedBy' -1
    Assert-Test 'impact usedBy traverses ownedBy and ownerPropertyOf' (
        @($reverse.results | Where-Object { $_.node.key -ceq 'objectType:11' -and $_.relation -ceq 'ownedBy' }).Count -eq 1 -and
        @($reverse.results | Where-Object { $_.node.key -ceq 'propertyDef:100' -and $_.relation -ceq 'ownerPropertyOf' }).Count -eq 1)
    $complete = Invoke-BridgeImpact $temp $export.folder 'objectType' 'ZZ_SPIKE_OwnedType' 'uses' -1
    $text = [IO.File]::ReadAllText((Join-Path $temp "$($complete.folder)\impact.md"))
    Assert-Test 'resolved owner coverage removes the owner exclusion in JSON and Markdown' (
        $complete.result.coverage.unresolvedOwnerLinks -eq 0 -and
        $complete.result.coverage.excluded -cnotcontains 'owner relationships' -and
        -not $text.Contains('owner relationships'))

    $sections.propertyDefs.items += @{
        id = 102; name = 'ZZ_SPIKE_MissingOwner'; isOwnerProperty = $true; lookupTargetId = 999
    }
    $missingMap = New-BridgeDiscoveryMap $inventory
    $missingLinks = @($missingMap.links | Where-Object { $_.relation -ceq 'ownerPropertyOf' -and $_.from -ceq 'propertyDef:102' })
    Assert-Test 'missing owner-property target stays unresolved with a redacted reason' (
        $missingLinks.Count -eq 1 -and $missingLinks[0].status -ceq 'unresolved' -and
        $missingLinks[0].to -ceq 'lookupTarget:999' -and
        $missingLinks[0].reason -ceq 'A dependency endpoint is missing from this run.')
    $missingExport = Export-BridgeDiscovery $inventory $missingMap $temp
    $partial = Invoke-BridgeImpact $temp $missingExport.folder 'objectType' 'ZZ_SPIKE_OwnedType' 'uses' -1
    $text = [IO.File]::ReadAllText((Join-Path $temp "$($partial.folder)\impact.md"))
    Assert-Test 'unresolved owner coverage retains the exclusion in JSON and Markdown' (
        $partial.result.coverage.unresolvedOwnerLinks -eq 2 -and
        $partial.result.coverage.excluded -ccontains 'owner relationships' -and
        $text.Contains('owner relationships') -and $missingExport.status -ceq 'partial')
    $sections.propertyDefs.items = @($sections.propertyDefs.items | Where-Object id -ne 102)

    foreach ($case in @(@('valueLists', $script:lists[1], 'FailOwner'), @('objectTypes', $script:types[1], 'FailHasOwner'))) {
        $sectionName = $case[0]
        $case[1].($case[2]) = $true
        $failed = Invoke-DiscoverySection -Name $sectionName -Read $adapter[$sectionName]
        $failedItem = $failed.items[1]
        Assert-Test "$sectionName owner failure is isolated and redacted" (
            $failed.status -ceq 'available' -and $failed.items.Count -eq 2 -and
            $failed.items[0].ownerReadStatus -ceq 'available' -and
            $failedItem.ownerReadStatus -ceq 'unavailable' -and
            $null -eq $failedItem.hasOwnerType -and $null -eq $failedItem.ownerTypeId -and
            $failedItem.ownerReadError.message -ceq 'Metadata read unavailable. Native message withheld.' -and
            -not ($failedItem | ConvertTo-Json -Depth 10).Contains('private owner-read detail'))
        $original = $sections[$sectionName]
        $sections[$sectionName] = $failed
        $failedMap = New-BridgeDiscoveryMap $inventory
        $failedExport = Export-BridgeDiscovery $inventory $failedMap $temp
        Assert-Test "$sectionName unavailable owner read makes only one read unavailable" (
            $failedExport.status -ceq 'partial' -and $failedExport.counts.unavailableReads -eq 1 -and
            $failedExport.counts.unresolvedLinks -eq 0)
        $sections[$sectionName] = $original
        $case[1].($case[2]) = $false
    }
    $script:types[1].Owner = 999
    $sections.objectTypes = Invoke-DiscoverySection -Name 'objectTypes' -Read $adapter.objectTypes
    $missingTypeMap = New-BridgeDiscoveryMap $inventory
    $missingTypeLink = @($missingTypeMap.links | Where-Object { $_.relation -ceq 'ownedBy' -and $_.from -ceq 'objectType:11' })
    Assert-Test 'missing ownedBy target is unresolved with a reason' (
        $missingTypeLink.Count -eq 1 -and $missingTypeLink[0].status -ceq 'unresolved' -and
        $missingTypeLink[0].reason -ceq 'A dependency endpoint is missing from this run.')
    $missingCoverage = New-ImpactCoverage @{ inventory = $inventory; map = $missingTypeMap }
    Assert-Test 'unresolved ownedBy retains the owner exclusion' (
        $missingCoverage.unresolvedOwnerLinks -eq 1 -and $missingCoverage.excluded -ccontains 'owner relationships')
    Write-Output "D58 step 13a: $checks checks passed. Synthetic files only; no vault connection."
} finally {
    if ([IO.Directory]::Exists($temp)) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
