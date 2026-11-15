param(
    [string]$OutputPath
)

. "$PSScriptRoot\..\_mfiles-common.ps1"
. "$PSScriptRoot\..\lib\bridge-guard.ps1"

# Throwaway, read-only: builds a mode-reuse blueprint from existing testVault items. Not part of the bridge.
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
if (-not $OutputPath) { $OutputPath = Join-Path $PSScriptRoot '..\..\local\reuse-blueprint.json' }
$ignored = @(0, 20, 21, 22, 23, 24, 25, 30, 31, 32, 89, 101)
$typeNames = @{ 1 = 'Text'; 2 = 'Integer'; 3 = 'Floating'; 5 = 'Date'; 7 = 'Timestamp'; 8 = 'Boolean'; 9 = 'Lookup'; 10 = 'MultiSelectLookup'; 13 = 'MultiLineText' }

function Test-UniqueName($Names, [string]$Name) {
    return @($Names | Where-Object { ([string]$_).Trim() -ieq $Name.Trim() }).Count -eq 1
}

$vault = (Connect-BridgeVault).Vault
$assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path (Join-Path $PSScriptRoot '..\..\IngestionPropertyDeploy\Interop.MFilesAPI.dll')).ProviderPath)
$builtInIds = @([Enum]::GetValues($assembly.GetType('MFilesAPI.MFBuiltInValueList', $true)) | ForEach-Object { [int]$_ })

$types = @($vault.ObjectTypeOperations.GetObjectTypesAdmin() | ForEach-Object { $_.ObjectType })
$lists = @($vault.ValueListOperations.GetValueListsAdmin() | ForEach-Object { $_.ObjectType } | Where-Object { -not $_.RealObjectType })
$typeAndListNames = @($types | ForEach-Object { $_.NameSingular }) + @($lists | ForEach-Object { $_.NameSingular })
$properties = @($vault.PropertyDefOperations.GetPropertyDefsAdmin() | ForEach-Object { $_.PropertyDef })
$propertyNames = @($properties | ForEach-Object { $_.Name })
$usableTypes = @($types | Where-Object { -not $_.External -and (Test-UniqueName $typeAndListNames $_.NameSingular) })
$usableTypeIds = @($usableTypes | ForEach-Object { [int]$_.ID })

function Test-UsableProperty($Property) {
    if (-not $typeNames.ContainsKey([int]$Property.DataType)) { return $false }
    if (-not (Test-UniqueName $propertyNames $Property.Name)) { return $false }
    if ([int]$Property.DataType -in @(9, 10)) {
        return $Property.BasedOnValueList -and $usableTypeIds -contains [int]$Property.ValueList
    }
    return $true
}

$classCandidates = foreach ($type in $usableTypes) {
    foreach ($class in $vault.ClassOperations.GetObjectClassesAdmin([int]$type.ID)) {
        # Effective associations, as the planner reads them (GetObjectClassAdmin lists only property 0 on this server).
        $associations = @($vault.ClassOperations.GetObjectClass([int]$class.ID).AssociatedPropertyDefs | Where-Object { $ignored -notcontains [int]$_.PropertyDef })
        $associated = @($associations | ForEach-Object { $id = [int]$_.PropertyDef; $properties | Where-Object { [int]$_.ID -eq $id } })
        if ([int]$class.Workflow -gt 0 -or $class.ForceWorkflow -or $associations.Count -gt 3) { continue }
        if (@($associated | Where-Object { -not (Test-UsableProperty $_) }).Count -gt 0 -or $associated.Count -ne $associations.Count) { continue }
        [pscustomobject]@{ Class = $class; Type = $type; Associations = $associations; Properties = $associated }
    }
}
$allClassNames = @($vault.ClassOperations.GetAllObjectClassesAdmin() | ForEach-Object { $_.Name })
$chosenClass = @($classCandidates | Where-Object { Test-UniqueName $allClassNames $_.Class.Name } |
    Sort-Object { $_.Associations.Count -eq 0 }, { $_.Associations.Count }, { $_.Class.ID -lt 0 }, { $_.Class.ID } | Select-Object -First 1)
$chosenProperties = [System.Collections.Generic.List[object]]::new()
$chosenTypeIds = [System.Collections.Generic.List[int]]::new()
if ($chosenClass.Count -eq 1) {
    $chosenTypeIds.Add([int]$chosenClass[0].Type.ID)
    foreach ($property in $chosenClass[0].Properties) { $chosenProperties.Add($property) }
}
if (@($chosenProperties | Where-Object { [int]$_.DataType -in @(9, 10) }).Count -eq 0 -and $chosenProperties.Count -lt 3) {
    $lookup = @($properties | Where-Object { [int]$_.DataType -in @(9, 10) -and (Test-UsableProperty $_) } |
        Sort-Object { [int]$_.ID -lt 1000 }, { [int]$_.ID } | Select-Object -First 1)
    if ($lookup.Count -eq 1) { $chosenProperties.Add($lookup[0]) }
}
foreach ($property in $chosenProperties) {
    if ([int]$property.DataType -in @(9, 10) -and $chosenTypeIds -notcontains [int]$property.ValueList) { $chosenTypeIds.Add([int]$property.ValueList) }
}
foreach ($property in @($properties | Where-Object { [int]$_.DataType -notin @(9, 10) -and (Test-UsableProperty $_) } |
    Sort-Object { [int]$_.ID -lt 1000 }, { [int]$_.ID })) {
    if ($chosenProperties.Count -ge 3) { break }
    if (@($chosenProperties | Where-Object { [int]$_.ID -eq [int]$property.ID }).Count -eq 0) { $chosenProperties.Add($property) }
}
foreach ($type in @($usableTypes | Sort-Object { [int]$_.ID })) {
    if ($chosenTypeIds.Count -ge 3) { break }
    if ($chosenTypeIds -notcontains [int]$type.ID) { $chosenTypeIds.Add([int]$type.ID) }
}

$valueLists = [System.Collections.Generic.List[object]]::new()
foreach ($list in @($lists | Where-Object {
    -not $_.External -and $builtInIds -notcontains [int]$_.ID -and (Test-UniqueName $typeAndListNames $_.NameSingular)
} | Sort-Object { [int]$_.ID })) {
    if ($valueLists.Count -ge 2) { break }
    $items = @($vault.ValueListItemOperations.GetValueListItems([int]$list.ID, $true, 0) | ForEach-Object { [string]$_.Name })
    $distinct = @($items | ForEach-Object { $_.Trim().ToLowerInvariant() } | Sort-Object -Unique)
    if ($items.Count -eq 0 -or $distinct.Count -ne $items.Count) { continue }
    $valueLists.Add([ordered]@{
        name = $list.NameSingular; mode = 'reuse'; source = 'Derived'
        values = @($items | ForEach-Object { [ordered]@{ name = $_; mode = 'reuse'; source = 'Derived' } })
    })
}

$typeById = @{}
foreach ($type in $types) { $typeById[[int]$type.ID] = $type }
$blueprint = [ordered]@{
    version = '1.0'
    target = [ordered]@{ vaultName = 'testVault' }
    approval = [ordered]@{ design = $false; approvedBy = $null; date = $null }
    valueLists = @($valueLists)
    objectTypes = @($chosenTypeIds | ForEach-Object {
        [ordered]@{ name = $typeById[$_].NameSingular; plural = $typeById[$_].NamePlural; mode = 'reuse'; source = 'Derived' }
    })
    propertyDefs = @($chosenProperties | ForEach-Object {
        $entry = [ordered]@{ name = $_.Name; mode = 'reuse'; dataType = $typeNames[[int]$_.DataType] }
        if ([int]$_.DataType -in @(9, 10)) { $entry.lookupTarget = [ordered]@{ kind = 'objectType'; name = $typeById[[int]$_.ValueList].NameSingular } }
        $entry.source = 'Derived'
        $entry
    })
    workflows = @()
    classes = @($chosenClass | ForEach-Object {
        $candidate = $_
        [ordered]@{
            name = $candidate.Class.Name; mode = 'reuse'; objectType = $candidate.Type.NameSingular
            properties = @($candidate.Associations | ForEach-Object {
                $id = [int]$_.PropertyDef
                [ordered]@{ name = ($properties | Where-Object { [int]$_.ID -eq $id }).Name; mode = 'reuse'; required = [bool]$_.Required }
            })
            workflow = $null; workflowMode = 'default'; source = 'Derived'
        }
    })
}
[void](New-Item -ItemType Directory -Path (Split-Path -Parent $OutputPath) -Force)
$blueprint | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $OutputPath -Encoding utf8NoBOM
Write-Output ("WROTE {0}: valueLists={1}, objectTypes={2}, propertyDefs={3}, classes={4}, workflows=0 (testVault has none)" -f
    (Resolve-Path -LiteralPath $OutputPath).ProviderPath, $blueprint.valueLists.Count, $blueprint.objectTypes.Count, $blueprint.propertyDefs.Count, $blueprint.classes.Count)
