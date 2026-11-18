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

$assembly = [Reflection.Assembly]::LoadFrom((Join-Path $repoRoot 'IngestionPropertiesMfiles\Interop.MFilesAPI.dll'))
$enumType = $assembly.GetType('MFilesAPI.MFDataType', $true)
$script:demoValue = ((('ZZ_SPIKE_Qiana Vale' -replace '^ZZ_SPIKE_', '') -split ' ' |
    ForEach-Object { $_.Substring(0, 1) }) -join '').ToLowerInvariant()
foreach ($word in 'or', 'by', 'to', 'of', 'in') {
    $name = "ZZ_SPIKE_Name $word title"
    Assert-Test "ordinary $word word stays inside a longer label" ((Get-DiscoveryLabel $name) -ceq $name)
}
foreach ($label in @($script:demoValue, $script:demoValue.ToUpperInvariant(), "  $script:demoValue  ", 'or')) {
    Assert-Test 'whole two-letter label stays redacted after normalization' ((Get-DiscoveryLabel $label) -ceq '[redacted]')
}
Assert-Test 'synthetic prefix does not cause partial label redaction' (
    (Get-DiscoveryLabel "ZZ_SPIKE_$script:demoValue") -ceq "ZZ_SPIKE_$script:demoValue")
foreach ($label in 'ZZ_SPIKE password value', 'ZZ_SPIKE api-key value', '<bin>ZZ_SPIKE_PAYLOAD</bin>') {
    Assert-Test 'secret-shaped label remains fully redacted' ((Get-DiscoveryLabel $label) -ceq '[redacted]')
}

$script:properties = [Collections.Generic.List[object]]::new()
$script:acls = [Collections.Generic.List[object]]::new()
$id = 100
foreach ($value in [Enum]::GetValues($enumType)) {
    $script:properties.Add([pscustomobject]@{
        ID = $id++; Name = "ZZ_SPIKE_Name of type $id"; DataType = [int]$value; BasedOnValueList = $false
    })
}
$knownCount = $script:properties.Count
foreach ($number in 4, 987654, -1) {
    $script:properties.Add([pscustomobject]@{
        ID = $id++; Name = "ZZ_SPIKE_Unknown type $id"; DataType = $number; BasedOnValueList = $false
    })
}
$script:properties.Add([pscustomobject]@{
    ID = $id++; Name = 'ZZ_SPIKE_Typed enum'; DataType = [Enum]::ToObject($enumType, 9); BasedOnValueList = $true; ValueList = 42
})
$script:properties.Add([pscustomobject]@{
    ID = $id++; Name = 'ZZ_SPIKE_Existing named fixture'; DataType = 'MFDatatypeLookup'; BasedOnValueList = $false
})
$script:properties.Add([pscustomobject]@{
    ID = $id++; Name = $script:demoValue; DataType = 1; BasedOnValueList = $false
})
foreach ($property in $script:properties) { $property | Add-Member NoteProperty ThisIsOwnerPD $false }
foreach ($word in 'or', 'by', 'to', 'of', 'in') {
    $script:acls.Add([pscustomobject]@{ ID = $id++; Name = "ZZ_SPIKE_Name $word title" })
}
$script:acls.Add([pscustomobject]@{ ID = $id++; Name = $script:demoValue })

$ops = [pscustomobject]@{}
$script:calls = [Collections.Generic.List[string]]::new()
$ops | Add-Member ScriptMethod GetPropertyDefsAdmin {
    $script:calls.Add('GetPropertyDefsAdmin')
    return ,@($script:properties | ForEach-Object { [pscustomobject]@{ PropertyDef = $_ } })
}
$ops | Add-Member ScriptMethod GetNamedACLs { $script:calls.Add('GetNamedACLs'); return ,$script:acls.ToArray() }
$ops | Add-Member ScriptMethod GetValueLists { return ,@() }
$ops | Add-Member ScriptMethod GetObjectTypes { return ,@() }
$ops | Add-Member ScriptMethod GetAllObjectClasses { return ,@() }
$ops | Add-Member ScriptMethod GetWorkflowsAdmin { return ,@() }
$ops | Add-Member ScriptMethod GetUserGroups { return ,@() }
$vault = [pscustomobject]@{
    Name = 'testVault'; PropertyDefOperations = $ops; NamedACLOperations = $ops
    ValueListOperations = $ops; ObjectTypeOperations = $ops; ClassOperations = $ops
    WorkflowOperations = $ops; UserGroupOperations = $ops
}
$inventory = Get-BridgeDiscoveryInventory (New-BridgeDiscoveryAdapter $vault)
Assert-Test 'real adapter keeps every section available with fake native operations' (
    @($inventory.sections.Values | Where-Object status -eq 'available').Count -eq 7)
Assert-Test 'real adapter reads the admin property enumeration once' (
    @($script:calls | Where-Object { $_ -ceq 'GetPropertyDefsAdmin' }).Count -eq 1)
$items = $inventory.sections.propertyDefs.items
Assert-Test 'projection keeps every property without a new count filter' ($items.Count -eq $script:properties.Count)
for ($i = 0; $i -lt $knownCount; $i++) {
    $expected = $script:properties[$i]
    Assert-Test "native number $($expected.DataType) projects its reflected name and numeric value" (
        $items[$i].dataType -ceq [Enum]::GetName($enumType, $expected.DataType) -and
        $items[$i].dataTypeNumber -is [int] -and $items[$i].dataTypeNumber -eq $expected.DataType)
}
foreach ($number in 4, 987654, -1) {
    $item = @($items | Where-Object dataTypeNumber -eq $number)[0]
    Assert-Test "unknown $number keeps its number and explicit Unknown label" (
        $item.dataType -ceq "Unknown($number)" -and $item.dataTypeNumber -eq $number)
}
Assert-Test 'native enum value keeps the lookup link and reflected type' (
    $items[$knownCount + 3].dataType -ceq 'MFDatatypeLookup' -and
    $items[$knownCount + 3].dataTypeNumber -eq 9 -and $items[$knownCount + 3].lookupTargetId -eq 42)
Assert-Test 'existing named enum fixture still projects a numeric value' (
    $items[$knownCount + 4].dataType -ceq 'MFDatatypeLookup' -and $items[$knownCount + 4].dataTypeNumber -eq 9)

$script:tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('bridge-discovery10d-' + [guid]::NewGuid())
[void][IO.Directory]::CreateDirectory($script:tempRoot)
try {
    $map = New-BridgeDiscoveryMap $inventory
    $result = Export-BridgeDiscovery $inventory $map $script:tempRoot
    $folder = Join-Path $script:tempRoot $result.folder
    $saved = [IO.File]::ReadAllText((Join-Path $folder 'inventory.json')) | ConvertFrom-Json
    $savedMap = [IO.File]::ReadAllText((Join-Path $folder 'dependencies.json')) | ConvertFrom-Json
    Assert-Test 'export preserves the property count and numeric JSON field' (
        $result.counts.propertyDefs -eq $script:properties.Count -and
        @($saved.sections.propertyDefs.items).Count -eq $script:properties.Count -and
        $saved.sections.propertyDefs.items[1].dataTypeNumber -is [long])
    Assert-Test 'export keeps the type name as a string' (
        $saved.sections.propertyDefs.items[1].dataType -ceq 'MFDatatypeText')
    foreach ($word in 'or', 'by', 'to', 'of', 'in') {
        $name = "ZZ_SPIKE_Name $word title"
        Assert-Test "saved ACL and dependency labels preserve ordinary $word word" (
            @($saved.sections.namedACLs.items | Where-Object name -CEQ $name).Count -eq 1 -and
            @($savedMap.nodes | Where-Object name -CEQ $name).Count -eq 1)
    }
    Assert-Test 'saved whole-label demo initials remain redacted in both sections' (
        $saved.sections.propertyDefs.items[-1].name -ceq '[redacted]' -and
        $saved.sections.namedACLs.items[-1].name -ceq '[redacted]')
    foreach ($file in [IO.Directory]::GetFiles($folder)) {
        $text = [IO.File]::ReadAllText($file)
        Assert-Test 'output file has no whole-label demo value or secret payload' (
            $text -notmatch 'ZZ_SPIKE_PAYLOAD|password|api-key' -and
            $text -notmatch ('"name"\s*:\s*"' + [regex]::Escape($script:demoValue) + '"'))
    }
    $original = $script:properties[0].DataType
    foreach ($invalid in @($null, $true, 'ZZ_SPIKE_INVALID_TYPE')) {
        $script:properties[0].DataType = $invalid
        $partial = Get-BridgeDiscoveryInventory (New-BridgeDiscoveryAdapter $vault)
        Assert-Test 'invalid native data type marks only properties unavailable' (
            $partial.sections.propertyDefs.status -ceq 'unavailable' -and
            @($partial.sections.Values | Where-Object status -eq 'available').Count -eq 6)
    }
    $script:properties[0].DataType = $original
    Write-Output ("PASS: D58 step 10d offline checks complete ({0} checks)." -f $script:checks)
} finally {
    Remove-Item -LiteralPath $script:tempRoot -Recurse -Force
}
