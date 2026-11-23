param(
    [string]$BlueprintPath
)

. "$PSScriptRoot\_mfiles-common.ps1"

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) {
    [ordered]@{
        command = 'check'; ok = $false; items = @()
        errors = @(@{ code = 'E_RUNTIME'; message = 'PowerShell 7 is required.'; where = 'runtime' })
        warnings = @()
    } | ConvertTo-Json -Depth 10 -Compress
    exit 1
}

$result = [ordered]@{
    command = 'check'
    ok = $false
    bridgeVersion = '0.1.0'
    blueprintVersion = ''
    vault = ''
    startedAt = [DateTime]::UtcNow.ToString('o')
    items = [System.Collections.Generic.List[object]]::new()
    errors = [System.Collections.Generic.List[object]]::new()
    warnings = [System.Collections.Generic.List[object]]::new()
    auditFolder = ''
}
$supportedTypes = @('Text', 'Integer', 'Floating', 'Date', 'Timestamp', 'Boolean', 'MultiLineText', 'Lookup', 'MultiSelectLookup')
$names = @{}
$aliases = @{}
$references = @{}
foreach ($kind in @('valueLists', 'objectTypes', 'propertyDefs', 'workflows', 'classes', 'values', 'states', 'transitions')) {
    $names[$kind] = @{}
    $aliases[$kind] = @{}
    $references[$kind] = @{}
}

function Add-Error([string]$Code, [string]$Message, [string]$Where) {
    $result.errors.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

function Add-Warning([string]$Code, [string]$Message, [string]$Where) {
    $result.warnings.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

# Step 17g (PRD D52): a condition without function and trigger is a property-value criterion.
function Test-PlainTransitionCriterion($Condition) {
    return $Condition -is [System.Collections.IDictionary] -and -not $Condition.Contains('function') -and -not $Condition.Contains('trigger')
}

# The criterion property must be declared in the blueprint as Integer or Floating, the value a number of that
# type, and the operator one of the six comparisons. Returns $null when the criterion is valid.
function Get-TransitionCriterionError($Condition, $Blueprint) {
    $operators = @('=', '!=', '>', '<', '>=', '<=')
    if (-not $Condition.Contains('property') -or $Condition['property'] -isnot [string] -or [string]::IsNullOrWhiteSpace($Condition['property'])) {
        return @{ code = 'E_SCHEMA'; message = 'A transition criterion requires a property name.' }
    }
    if (-not $Condition.Contains('operator') -or $operators -cnotcontains [string]$Condition['operator']) {
        return @{ code = 'E_SCHEMA'; message = 'A transition criterion requires one of the operators = != > < >= <=.' }
    }
    $propertyKey = Get-BridgeNameKey (Normalize-BridgeName ([string]$Condition['property']))
    $declared = @(@($Blueprint['propertyDefs']) | Where-Object {
        $_ -is [System.Collections.IDictionary] -and (Get-BridgeNameKey (Normalize-BridgeName ([string]$_['name']))) -ceq $propertyKey
    })
    if ($declared.Count -ne 1) {
        return @{ code = 'E_MISSING_DEPENDENCY'; message = "Criterion property '$($Condition['property'])' must be declared once in propertyDefs." }
    }
    $dataType = [string]$declared[0]['dataType']
    if ($dataType -cnotin @('Integer', 'Floating')) {
        return @{ code = 'E_UNSUPPORTED'; message = "Criterion property '$($Condition['property'])' must be Integer or Floating, not '$dataType'." }
    }
    $value = if ($Condition.Contains('value')) { $Condition['value'] } else { $null }
    $isNumber = $value -is [int] -or $value -is [long] -or $value -is [double] -or $value -is [decimal]
    if (-not $isNumber -or ($dataType -ceq 'Integer' -and -not ($value -is [int] -or $value -is [long]))) {
        return @{ code = 'E_SCHEMA'; message = "Criterion value must be a number of type $dataType." }
    }
    return $null
}

# Step 17j (PRD D52): a days-to date criterion. The property must be declared once as Date, the operator one of
# the six comparisons, the value an integer; no trigger and no other field. Returns $null when valid.
function Get-DateCriterionError($Condition, $Blueprint) {
    $operators = @('=', '!=', '>', '<', '>=', '<=')
    foreach ($field in @($Condition.Keys)) {
        if ($field -cnotin @('property', 'function', 'operator', 'value')) {
            return @{ code = 'E_UNSUPPORTED'; message = "Field '$field' is not supported on a days-to criterion." }
        }
    }
    if ([string]$Condition['function'] -cne 'daysTo') { return @{ code = 'E_UNSUPPORTED'; message = 'Only the daysTo function is supported.' } }
    if ($Condition['property'] -isnot [string] -or [string]::IsNullOrWhiteSpace($Condition['property'])) {
        return @{ code = 'E_SCHEMA'; message = 'A days-to criterion requires a property name.' }
    }
    if ($operators -cnotcontains [string]$Condition['operator']) {
        return @{ code = 'E_SCHEMA'; message = 'A days-to criterion requires one of the operators = != > < >= <=.' }
    }
    $propertyKey = Get-BridgeNameKey (Normalize-BridgeName ([string]$Condition['property']))
    $declared = @(@($Blueprint['propertyDefs']) | Where-Object {
        $_ -is [System.Collections.IDictionary] -and (Get-BridgeNameKey (Normalize-BridgeName ([string]$_['name']))) -ceq $propertyKey
    })
    if ($declared.Count -ne 1) {
        return @{ code = 'E_MISSING_DEPENDENCY'; message = "Days-to property '$($Condition['property'])' must be declared once in propertyDefs." }
    }
    if ([string]$declared[0]['dataType'] -cne 'Date') {
        return @{ code = 'E_UNSUPPORTED'; message = "Days-to property '$($Condition['property'])' must be a Date." }
    }
    $value = $Condition['value']
    if (-not ($value -is [int] -or $value -is [long])) { return @{ code = 'E_SCHEMA'; message = 'A days-to value must be an integer.' } }
    return $null
}

function Add-Item([string]$Kind, $Entry, [string]$Where) {
    $name = Normalize-BridgeName ([string]$Entry['name'])
    $nameKey = Get-BridgeNameKey $name
    if ($names[$Kind].ContainsKey($nameKey)) {
        Add-Error 'E_DUPLICATE' "Duplicate $Kind name '$name'." $Where
    } else {
        $names[$Kind][$nameKey] = $true
    }
    if ($Entry.Contains('alias')) {
        $alias = Normalize-BridgeName ([string]$Entry['alias'])
        $aliasKey = Get-BridgeNameKey $alias
        if ($aliases[$Kind].ContainsKey($aliasKey)) {
            Add-Error 'E_DUPLICATE' "Duplicate $Kind alias '$alias'." $Where
        } else {
            $aliases[$Kind][$aliasKey] = $true
        }
    }
    $result.items.Add([ordered]@{ kind = $Kind; key = $name; name = $name; action = 'none'; reason = 'offline check' })
}

function Finish-Result {
    $result.ok = $result.errors.Count -eq 0
    $result | ConvertTo-Json -Depth 30 -Compress
    if ($result.ok) { exit 0 }
    exit 1
}

try {
    if ([string]::IsNullOrWhiteSpace($BlueprintPath)) { throw 'BlueprintPath is required.' }
    $raw = Get-Content -LiteralPath $BlueprintPath -Raw -Encoding UTF8
    $blueprint = ConvertFrom-Json -InputObject $raw -AsHashtable -ErrorAction Stop
    if ($blueprint -isnot [System.Collections.IDictionary]) { throw 'The blueprint must be a JSON object.' }
} catch {
    Add-Error 'E_SCHEMA' "Cannot read blueprint JSON: $($_.Exception.Message)" 'blueprint'
    Finish-Result
}

if ($blueprint['version'] -is [string]) { $result.blueprintVersion = $blueprint['version'] }
if ($blueprint['target'] -is [System.Collections.IDictionary] -and $blueprint['target']['vaultName'] -is [string]) {
    $result.vault = $blueprint['target']['vaultName']
}
if ($result.vault -cne 'testVault') {
    Add-Error 'E_VAULT_NOT_ALLOWED' 'target.vaultName must be exactly testVault.' 'target.vaultName'
}
if ($blueprint['propertyDefs'] -is [array]) {
    foreach ($property in $blueprint['propertyDefs']) {
        if ($property -is [System.Collections.IDictionary] -and $property['dataType'] -is [string] -and
            $supportedTypes -cnotcontains $property['dataType']) {
            Add-Error 'E_UNSUPPORTED' 'Requires scoping: unsupported property data type.' 'propertyDefs.dataType'
        }
    }
}

if ($blueprint['objectTypes'] -is [array]) {
    foreach ($type in $blueprint['objectTypes']) {
        if ($type -isnot [System.Collections.IDictionary] -or -not $type.Contains('implicitClassProperties')) { continue }
        $implicitProperties = $type['implicitClassProperties']
        if ($implicitProperties -isnot [array]) {
            Add-Error 'E_SCHEMA' 'implicitClassProperties must be an array.' "objectTypes.$($type['name']).implicitClassProperties"
            Finish-Result
        }
        for ($index = 0; $index -lt $implicitProperties.Count; $index++) {
            if ($implicitProperties[$index] -isnot [System.Collections.IDictionary]) {
                Add-Error 'E_SCHEMA' "implicitClassProperties entry $index must be an object." "objectTypes.$($type['name']).implicitClassProperties"
                Finish-Result
            }
        }
    }
}

if ($blueprint['workflows'] -is [array]) {
    foreach ($workflow in $blueprint['workflows']) {
        if ($workflow -isnot [System.Collections.IDictionary] -or -not $workflow.Contains('entryTransition')) { continue }
        $entryTransition = $workflow['entryTransition']
        $validEntryTransition = $entryTransition -is [System.Collections.IDictionary] -and
            $entryTransition.Count -eq 2 -and $entryTransition.Contains('name') -and $entryTransition.Contains('to') -and
            $entryTransition['name'] -is [string] -and -not [string]::IsNullOrWhiteSpace($entryTransition['name']) -and
            $entryTransition['to'] -is [string] -and -not [string]::IsNullOrWhiteSpace($entryTransition['to'])
        if (-not $validEntryTransition) {
            Add-Error 'E_ENTRY_TRANSITION_INVALID' 'entryTransition must be an object with exactly non-empty string name and to fields.' "workflows.$($workflow['name']).entryTransition"
        }
    }
    if (@($result.errors | Where-Object { $_.code -ceq 'E_ENTRY_TRANSITION_INVALID' }).Count -gt 0) { Finish-Result }
}

if ($blueprint.Contains('peopleToProvision')) {
    $people = $blueprint['peopleToProvision']
    if ($people -isnot [array]) {
        Add-Error 'E_SCHEMA' 'peopleToProvision must be an array.' 'peopleToProvision'
        Finish-Result
    }
    $seenPeople = @{}
    for ($index = 0; $index -lt $people.Count; $index++) {
        $person = $people[$index]
        if ($person -isnot [System.Collections.IDictionary] -or $person.Count -ne 1 -or
            -not $person.Contains('name') -or $person['name'] -isnot [string] -or
            [string]::IsNullOrWhiteSpace([string]$person['name']) -or
            ([string]$person['name'] -notmatch '^\s*\S+(?:\s+\S+)+\s*$')) {
            Add-Error 'E_SCHEMA' "peopleToProvision entry $index must contain only a person name with at least two words." 'peopleToProvision'
            Finish-Result
        }
        $personName = Normalize-BridgeName ([string]$person['name'])
        $personKey = Get-BridgeNameKey $personName
        if ($seenPeople.ContainsKey($personKey)) {
            Add-Error 'E_DUPLICATE' "Duplicate person name '$personName'." 'peopleToProvision'
        } else {
            $seenPeople[$personKey] = $true
        }
    }
}

if ($blueprint.Contains('usersAndGroups') -and $null -eq $blueprint['usersAndGroups']) {
    $blueprint['usersAndGroups'] = @()
    $raw = ConvertTo-Json -InputObject $blueprint -Depth 100
}

try {
    $schemaPath = Join-Path $PSScriptRoot '..\schema\blueprint-1.0.schema.json'
    $valid = Test-Json -Json $raw -SchemaFile $schemaPath -ErrorAction Stop
    if (-not $valid) { throw 'Blueprint does not match the schema.' }
} catch {
    Add-Error 'E_SCHEMA' "Schema validation failed: $($_.Exception.Message)" 'blueprint'
    Finish-Result
}

$blueprint = Normalize-BridgeBlueprintNames $blueprint

if (-not $blueprint['approval']['design']) {
    Add-Warning 'W_DESIGN_NOT_APPROVED' 'Design is not approved; do not apply this blueprint.' 'approval.design'
}

foreach ($kind in @('valueLists', 'objectTypes', 'propertyDefs', 'workflows', 'classes')) {
    foreach ($entry in $blueprint[$kind]) {
        Add-Item $kind $entry "$kind.$($entry['name'])"
        $references[$kind][(Get-BridgeNameKey ([string]$entry['name']))] = $true
    }
}

# Decisions F and H: names M-Files generates for a list or type the blueprint may create.
# Value list: property 'Owner (<list>)'. Object type: properties 'Owner (<type>)' and '<type>', class '<type>'.
$generatedNames = @{
    propertyDefs = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
    classes = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
}
foreach ($group in @(@('valueLists', 'value list'), @('objectTypes', 'object type'))) {
    foreach ($owner in $blueprint[$group[0]]) {
        $mode = if ($owner.Contains('mode')) { [string]$owner['mode'] } else { 'reuse-or-create' }
        if ($mode -notin @('create', 'reuse-or-create')) { continue }
        $ownerName = Normalize-BridgeName ([string]$owner['name'])
        $generatedNames.propertyDefs["Owner ($ownerName)"] = "$($group[1]) '$ownerName'"
        if ($group[0] -ceq 'objectTypes') {
            $generatedNames.propertyDefs[$ownerName] = "$($group[1]) '$ownerName'"
            $generatedNames.classes[$ownerName] = "$($group[1]) '$ownerName'"
        }
    }
}
foreach ($kind in @('propertyDefs', 'classes')) {
    foreach ($entry in $blueprint[$kind]) {
        $source = $null
        if ($generatedNames[$kind].TryGetValue((Normalize-BridgeName ([string]$entry['name'])), [ref]$source)) {
            Add-Error 'E_IMPLICIT_DUPLICATE' "'$($entry['name'])' is generated by M-Files with the $source; do not declare it." "$kind.$($entry['name'])"
        }
    }
}
foreach ($list in $blueprint['valueLists']) {
    foreach ($value in $list['values']) {
        Add-Item 'values' $value "valueLists.$($list['name']).values.$($value['name'])"
        if ($value['source'] -ceq 'Designed') {
            Add-Warning 'W_DESIGNED_VALUE' "Value '$($value['name'])' is Designed and needs review." "valueLists.$($list['name'])"
        }
    }
}

foreach ($property in $blueprint['propertyDefs']) {
    if ($property['dataType'] -in @('Lookup', 'MultiSelectLookup')) {
        $target = $property['lookupTarget']
        $targetKind = if ($target['kind'] -ceq 'valueList') { 'valueLists' } else { 'objectTypes' }
        if (-not $references[$targetKind].ContainsKey((Get-BridgeNameKey ([string]$target['name'])))) {
            Add-Error 'E_MISSING_DEPENDENCY' "Lookup $($target['kind']) '$($target['name'])' is not declared." "propertyDefs.$($property['name']).lookupTarget"
        }
    }
}

foreach ($type in $blueprint['objectTypes']) {
    if (-not $type.Contains('implicitClassProperties')) { continue }
    $seen = @{}
    foreach ($association in $type['implicitClassProperties']) {
        $name = Normalize-BridgeName ([string]$association['name'])
        $nameKey = Get-BridgeNameKey $name
        $where = "objectTypes.$($type['name']).implicitClassProperties.$name"
        if ($seen.ContainsKey($nameKey)) {
            Add-Error 'E_DUPLICATE' "Duplicate implicit-class property '$name'." "objectTypes.$($type['name']).implicitClassProperties"
        } else {
            $seen[$nameKey] = $true
        }
        if (-not $references['propertyDefs'].ContainsKey($nameKey)) {
            Add-Error 'E_MISSING_DEPENDENCY' "Property '$name' is not declared." $where
        }
        $required = $association.Contains('required') -and [bool]$association['required']
        $result.items.Add([ordered]@{
            kind = 'implicitClassAssociation'; key = "$($type['name'])/$name"; name = $name
            action = 'none'; reason = "offline check; required=$($required.ToString().ToLowerInvariant())"
        })
    }
}

$allTransitionNames = @{}
foreach ($workflow in $blueprint['workflows']) {
    $names['states'] = @{}
    $names['transitions'] = @{}
    $stateIds = @{}
    foreach ($state in $workflow['states']) {
        Add-Item 'states' $state "workflows.$($workflow['name']).states.$($state['name'])"
        if ($stateIds.ContainsKey($state['id'])) {
            Add-Error 'E_DUPLICATE' "Duplicate state ID '$($state['id'])'." "workflows.$($workflow['name']).states"
        } else {
            $stateIds[$state['id']] = $true
        }
    }
    foreach ($transition in $workflow['transitions']) {
        Add-Item 'transitions' $transition "workflows.$($workflow['name']).transitions.$($transition['name'])"
        $allTransitionNames[(Get-BridgeNameKey ([string]$transition['name']))] = $true
        foreach ($endpoint in @('from', 'to')) {
            if ($null -eq $transition[$endpoint] -or -not $stateIds.ContainsKey($transition[$endpoint])) {
                Add-Error 'E_MISSING_DEPENDENCY' "Unknown transition state '$($transition[$endpoint])'." "workflows.$($workflow['name']).transitions.$($transition['name']).$endpoint"
            }
        }
        $condition = $transition['condition']
        if ($transition['automatic'] -and -not $condition) {
            Add-Error 'E_SCHEMA' 'Automatic transition requires a condition.' "workflows.$($workflow['name']).transitions.$($transition['name'])"
        } elseif ($condition -and -not $transition['automatic']) {
            Add-Error 'E_SCHEMA' 'A condition requires an automatic transition.' "workflows.$($workflow['name']).transitions.$($transition['name'])"
        }
        # Step 17i (PRD D52): an assignment trigger is allAssignmentsCompleted only, out of a state that has a
        # create-assignment action.
        if ($transition['automatic'] -and $condition -is [System.Collections.IDictionary] -and $condition.Contains('trigger')) {
            $fromStates = @(@($workflow['states']) | Where-Object { $_ -is [System.Collections.IDictionary] -and [string]$_['id'] -ceq [string]$transition['from'] })
            $hasAssignment = $fromStates.Count -eq 1 -and $fromStates[0]['actions'] -is [array] -and
                @($fromStates[0]['actions'] | Where-Object { $_ -is [System.Collections.IDictionary] -and $_['type'] -ceq 'createAssignment' }).Count -eq 1
            if ([string]$condition['trigger'] -cne 'allAssignmentsCompleted' -or -not $hasAssignment -or $condition.Count -ne 1) {
                Add-Error 'E_UNSUPPORTED' 'An assignment trigger must be allAssignmentsCompleted, alone, on a transition out of a state with a create-assignment action.' "workflows.$($workflow['name']).transitions.$($transition['name']).condition"
            }
        }
        # Step 17j (PRD D52): a days-to date criterion on an automatic transition.
        if ($transition['automatic'] -and $condition -is [System.Collections.IDictionary] -and $condition.Contains('function')) {
            $dateReason = Get-DateCriterionError $condition $blueprint
            if ($dateReason) {
                Add-Error $dateReason.code $dateReason.message "workflows.$($workflow['name']).transitions.$($transition['name']).condition"
            }
        }
        # Step 17g (PRD D52): a property-value criterion (no function, no trigger) on an automatic transition.
        # (Step 17h state preconditions are checked after this loop.)
        if ($transition['automatic'] -and (Test-PlainTransitionCriterion $condition)) {
            $criterionReason = Get-TransitionCriterionError $condition $blueprint
            if ($criterionReason) {
                Add-Error $criterionReason.code $criterionReason.message "workflows.$($workflow['name']).transitions.$($transition['name']).condition"
            }
        }
    }
}

# Step 17h (PRD D52): state preconditions "is not missing"; each property declared once in propertyDefs,
# no property twice on one state.
foreach ($workflow in @($blueprint['workflows'])) {
    if ($workflow -isnot [System.Collections.IDictionary]) { continue }
    foreach ($state in @($workflow['states'])) {
        if ($state -isnot [System.Collections.IDictionary] -or -not $state.Contains('preconditions')) { continue }
        $where = "workflows.$($workflow['name']).states.$($state['name']).preconditions"
        $seenPreconditionProperties = @{}
        foreach ($precondition in @($state['preconditions'])) {
            if ($precondition -isnot [System.Collections.IDictionary] -or [string]$precondition['operator'] -cne 'isNotMissing' -or
                $precondition['property'] -isnot [string] -or [string]::IsNullOrWhiteSpace($precondition['property'])) {
                Add-Error 'E_SCHEMA' 'A precondition requires a property name and the operator isNotMissing.' $where
                continue
            }
            $propertyKey = Get-BridgeNameKey (Normalize-BridgeName ([string]$precondition['property']))
            if ($seenPreconditionProperties.ContainsKey($propertyKey)) {
                Add-Error 'E_DUPLICATE' "Duplicate precondition property '$($precondition['property'])'." $where
            }
            $seenPreconditionProperties[$propertyKey] = $true
            $declared = @(@($blueprint['propertyDefs']) | Where-Object {
                $_ -is [System.Collections.IDictionary] -and (Get-BridgeNameKey (Normalize-BridgeName ([string]$_['name']))) -ceq $propertyKey
            })
            if ($declared.Count -ne 1) {
                Add-Error 'E_MISSING_DEPENDENCY' "Precondition property '$($precondition['property'])' must be declared once in propertyDefs." $where
            }
        }
    }
}

# Step 17l (PRD D52): automatic values. autoNumber on an Integer property with an increment and no expression;
# placeholders on a Text property with an expression whose {names} are properties declared earlier in propertyDefs.
# A class nameProperty is a declared Text property that is not also listed in the class properties.
$declaredOrder = @{}
$declaredTypes = @{}
$position = 0
foreach ($property in @($blueprint['propertyDefs'])) {
    if ($property -isnot [System.Collections.IDictionary]) { continue }
    $key = Get-BridgeNameKey (Normalize-BridgeName ([string]$property['name']))
    if (-not $declaredOrder.ContainsKey($key)) { $declaredOrder[$key] = $position; $declaredTypes[$key] = [string]$property['dataType'] }
    $position++
}
$position = 0
foreach ($property in @($blueprint['propertyDefs'])) {
    if ($property -isnot [System.Collections.IDictionary] -or -not $property.Contains('automaticValue')) { $position++; continue }
    $where = "propertyDefs.$($property['name']).automaticValue"
    $automatic = $property['automaticValue']
    $dataType = [string]$property['dataType']
    if ([string]$automatic['type'] -ceq 'autoNumber') {
        if ($dataType -cne 'Integer') { Add-Error 'E_UNSUPPORTED' 'An autoNumber value needs an Integer property.' $where }
        if (-not $automatic.Contains('increment') -or $automatic.Contains('expression')) { Add-Error 'E_SCHEMA' 'An autoNumber value needs an increment and no expression.' $where }
    } else {
        if ($dataType -cne 'Text') { Add-Error 'E_UNSUPPORTED' 'A placeholders value needs a Text property.' $where }
        if (-not $automatic.Contains('expression') -or $automatic.Contains('increment')) { Add-Error 'E_SCHEMA' 'A placeholders value needs an expression and no increment.' $where }
        $placeholderNames = @([regex]::Matches([string]$automatic['expression'], '\{([^{}]+)\}') | ForEach-Object { $_.Groups[1].Value })
        if ($placeholderNames.Count -eq 0) { Add-Error 'E_SCHEMA' 'A placeholders expression needs at least one {property} name.' $where }
        foreach ($name in $placeholderNames) {
            $key = Get-BridgeNameKey (Normalize-BridgeName $name)
            if (-not $declaredOrder.ContainsKey($key) -or $declaredOrder[$key] -ge $position) {
                Add-Error 'E_MISSING_DEPENDENCY' "Placeholder '$name' must be a property declared earlier in propertyDefs." $where
            }
        }
    }
    $position++
}
foreach ($class in @($blueprint['classes'])) {
    if ($class -isnot [System.Collections.IDictionary] -or -not $class.Contains('nameProperty')) { continue }
    $where = "classes.$($class['name']).nameProperty"
    $key = Get-BridgeNameKey (Normalize-BridgeName ([string]$class['nameProperty']))
    if (-not $declaredTypes.ContainsKey($key)) {
        Add-Error 'E_MISSING_DEPENDENCY' "Name property '$($class['nameProperty'])' must be declared in propertyDefs." $where
    } elseif ($declaredTypes[$key] -cne 'Text') {
        Add-Error 'E_UNSUPPORTED' "Name property '$($class['nameProperty'])' must be a Text property." $where
    }
    if (@(@($class['properties']) | Where-Object { $_ -is [System.Collections.IDictionary] -and (Get-BridgeNameKey (Normalize-BridgeName ([string]$_['name']))) -ceq $key }).Count -gt 0) {
        Add-Error 'E_DUPLICATE' "Name property '$($class['nameProperty'])' is associated as the name property; do not list it in properties." $where
    }
}

# Step 17k (PRD D52): views. Names unique; each state condition names a state in exactly one blueprint workflow;
# the grouping property is a declared Lookup or MultiSelectLookup property.
$seenViews = @{}
foreach ($view in @($blueprint['views'])) {
    if ($view -isnot [System.Collections.IDictionary]) { continue }
    $where = "views.$($view['name'])"
    $viewKey = Get-BridgeNameKey (Normalize-BridgeName ([string]$view['name']))
    if ($seenViews.ContainsKey($viewKey)) { Add-Error 'E_DUPLICATE' "Duplicate view name '$($view['name'])'." $where }
    $seenViews[$viewKey] = $true
    $seenStates = @{}
    foreach ($condition in @($view['conditions'])) {
        if ($condition -isnot [System.Collections.IDictionary]) { continue }
        $stateKey = Get-BridgeNameKey (Normalize-BridgeName ([string]$condition['state']))
        $owners = @(@($blueprint['workflows']) | Where-Object {
            $_ -is [System.Collections.IDictionary] -and @(@($_['states']) | Where-Object {
                $_ -is [System.Collections.IDictionary] -and (Get-BridgeNameKey (Normalize-BridgeName ([string]$_['name']))) -ceq $stateKey
            }).Count -eq 1
        })
        if ($owners.Count -ne 1) { Add-Error 'E_MISSING_DEPENDENCY' "View state '$($condition['state'])' must be a state of exactly one blueprint workflow." "$where.conditions" }
        if ($seenStates.ContainsKey($stateKey)) { Add-Error 'E_DUPLICATE' "Duplicate view condition on state '$($condition['state'])'." "$where.conditions" }
        $seenStates[$stateKey] = $true
    }
    if ($view.Contains('groupBy')) {
        $groupKey = Get-BridgeNameKey (Normalize-BridgeName ([string]$view['groupBy']))
        $declared = @(@($blueprint['propertyDefs']) | Where-Object {
            $_ -is [System.Collections.IDictionary] -and (Get-BridgeNameKey (Normalize-BridgeName ([string]$_['name']))) -ceq $groupKey
        })
        if ($declared.Count -ne 1) {
            Add-Error 'E_MISSING_DEPENDENCY' "View grouping property '$($view['groupBy'])' must be declared once in propertyDefs." "$where.groupBy"
        } elseif ([string]$declared[0]['dataType'] -cnotin @('Lookup', 'MultiSelectLookup')) {
            Add-Error 'E_UNSUPPORTED' "View grouping property '$($view['groupBy'])' must be a Lookup or MultiSelectLookup." "$where.groupBy"
        }
    }
}

$names['transitions'] = $allTransitionNames
foreach ($workflow in $blueprint['workflows']) {
    if ($workflow -isnot [System.Collections.IDictionary] -or -not $workflow.Contains('entryTransition')) { continue }
    $entryTransition = $workflow['entryTransition']
    $entryName = Normalize-BridgeName ([string]$entryTransition['name'])
    $entryKey = Get-BridgeNameKey $entryName
    $where = "workflows.$($workflow['name']).entryTransition"
    $targetKey = Get-BridgeNameKey ([string]$entryTransition['to'])
    $targetStates = @($workflow['states'] | Where-Object { (Get-BridgeNameKey ([string]$_.name)) -ceq $targetKey })
    if ($targetStates.Count -ne 1) {
        Add-Error 'E_ENTRY_TRANSITION_INVALID' "Entry transition target '$($entryTransition['to'])' is not a state in workflow '$($workflow['name'])'." "$where.to"
    }
    if ($names['transitions'].ContainsKey($entryKey)) {
        Add-Error 'E_ENTRY_TRANSITION_INVALID' "Entry transition name '$entryName' conflicts with another transition name." "$where.name"
    } else {
        Add-Item 'transitions' $entryTransition $where
    }
}

if ($blueprint.Contains('usersAndGroups')) {
    $seenGroups = @{}
    $declarations = $blueprint['usersAndGroups']
    if ($declarations -isnot [array]) {
        Add-Error 'E_SCHEMA' 'usersAndGroups must be an array.' 'usersAndGroups'
    } else {
        foreach ($declaration in $declarations) {
            if ($declaration -isnot [System.Collections.IDictionary]) {
                Add-Error 'E_SCHEMA' 'Each usersAndGroups entry must be an object.' 'usersAndGroups'
                continue
            }
            if (-not $declaration.Contains('group') -or $declaration.group -isnot [string] -or
                [string]::IsNullOrWhiteSpace([string]$declaration.group)) {
                Add-Error 'E_SCHEMA' 'Each usersAndGroups entry must have a nonempty group name.' 'usersAndGroups.group'
                continue
            }
            if (-not $declaration.Contains('members') -or $declaration.members -isnot [array]) {
                Add-Error 'E_SCHEMA' 'Each usersAndGroups entry must have a members array.' 'usersAndGroups.members'
                continue
            }
            if ($declaration.Contains('membersComplete') -and $declaration.membersComplete -isnot [bool]) {
                Add-Error 'E_SCHEMA' 'membersComplete must be a Boolean when supplied.' 'usersAndGroups.membersComplete'
            }
            if ($declaration.Contains('mode') -and $declaration.mode -ceq 'reuse' -and
                ($declaration.members.Count -ne 0 -or $declaration.Contains('membersComplete'))) {
                Add-Error 'E_UNSUPPORTED' 'A reuse-only group cannot declare or reconcile members.' 'usersAndGroups'
            }
            $groupName = Normalize-BridgeName ([string]$declaration['group'])
            $groupKey = Get-BridgeNameKey $groupName
            $where = "usersAndGroups.$groupName"
            if ($seenGroups.ContainsKey($groupKey)) {
                Add-Error 'E_DUPLICATE' "Duplicate user group '$groupName'." 'usersAndGroups'
            } else {
                $seenGroups[$groupKey] = $true
            }
            $result.items.Add([ordered]@{
                kind = 'userGroup'; key = $groupName; name = $groupName; action = 'none'; reason = 'offline check'
            })
            $seenMembers = @{}
            foreach ($memberNameValue in $declaration['members']) {
                if ($memberNameValue -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$memberNameValue)) {
                    Add-Error 'E_SCHEMA' 'Each member must be a nonempty user name.' "$where.members"
                    continue
                }
                $memberName = Normalize-BridgeName ([string]$memberNameValue)
                $memberKey = Get-BridgeNameKey $memberName
                if ($seenMembers.ContainsKey($memberKey)) {
                    Add-Error 'E_DUPLICATE' "Duplicate member '$memberName' in user group '$groupName'." "$where.members"
                } else {
                    $seenMembers[$memberKey] = $true
                }
                $result.items.Add([ordered]@{
                    kind = 'userGroupMember'; key = "$groupName/$memberName"; name = $memberName
                    action = 'none'; reason = "offline check; group=$groupName"
                })
            }
        }
    }
}

$permissionGroups = @{}
$hasWorkflowPermissions = $false
foreach ($group in @($blueprint['usersAndGroups'])) {
    if ($group -is [System.Collections.IDictionary] -and $group['mode'] -ceq 'reuse') {
        $permissionGroups[(Get-BridgeNameKey ([string]$group['group']))] = $true
    }
}
foreach ($workflow in $blueprint['workflows']) {
    foreach ($child in @($workflow['states']) + @($workflow['transitions'])) {
        if ($child -isnot [System.Collections.IDictionary] -or -not $child.Contains('permissions')) { continue }
        $hasWorkflowPermissions = $true
        $seenPermissionGroups = @{}
        foreach ($permission in $child['permissions']) {
            $groupName = Normalize-BridgeName ([string]$permission['group'])
            $groupKey = Get-BridgeNameKey $groupName
            if ($seenPermissionGroups.ContainsKey($groupKey)) {
                Add-Error 'E_DUPLICATE' "Duplicate permission group '$groupName'." "workflows.$($workflow['name']).$($child['name']).permissions"
            }
            $seenPermissionGroups[$groupKey] = $true
            if (-not $permissionGroups.ContainsKey($groupKey)) {
                Add-Error 'E_MISSING_DEPENDENCY' "Permission group '$groupName' must be declared reuse-only." "workflows.$($workflow['name']).$($child['name']).permissions"
            }
        }
    }
}
# Step 17f: a state "Set permissions" action is a permission spike too.
foreach ($workflow in $blueprint['workflows']) {
    foreach ($state in @($workflow['states'])) {
        if ($state -is [System.Collections.IDictionary] -and $state['actions'] -is [array] -and
            @($state['actions'] | Where-Object { $_ -is [System.Collections.IDictionary] -and $_['type'] -ceq 'setPermissions' }).Count -gt 0) {
            $hasWorkflowPermissions = $true
        }
    }
}
if ($hasWorkflowPermissions) {
    foreach ($workflow in $blueprint['workflows']) {
        if ($workflow.Contains('entryTransition')) {
            Add-Error 'E_UNSUPPORTED' 'Permission spikes cannot contain entry transitions.' "workflows.$($workflow['name'])"
        }
        foreach ($transition in $workflow['transitions']) {
            # Step 17g: an automatic transition with a property-value criterion and no permissions is allowed.
            if ($transition.Contains('automatic') -and $transition['automatic'] -and
                ($transition.Contains('permissions') -or -not (Test-PlainTransitionCriterion $transition['condition']))) {
                Add-Error 'E_UNSUPPORTED' 'Permission spikes cannot contain automatic transitions.' "workflows.$($workflow['name']).transitions.$($transition['name'])"
            }
        }
    }
}

$knownNotificationRecipients = @{}
foreach ($declaration in @($blueprint['usersAndGroups'])) {
    if ($declaration -is [System.Collections.IDictionary] -and $declaration['group'] -is [string] -and
        -not [string]::IsNullOrWhiteSpace([string]$declaration['group'])) {
        $knownNotificationRecipients[(Get-BridgeNameKey ([string]$declaration['group']))] = $true
    }
}
foreach ($person in @($blueprint['peopleToProvision'])) {
    if ($person -is [System.Collections.IDictionary] -and $person['name'] -is [string] -and
        -not [string]::IsNullOrWhiteSpace([string]$person['name'])) {
        $knownNotificationRecipients[(Get-BridgeNameKey ([string]$person['name']))] = $true
    }
}
foreach ($workflow in @($blueprint['workflows'])) {
    if ($workflow -isnot [System.Collections.IDictionary]) { continue }
    foreach ($state in @($workflow['states'])) {
        if ($state -isnot [System.Collections.IDictionary] -or -not $state.Contains('actions')) { continue }
        $where = "workflows.$($workflow['name']).states.$($state['name']).actions"
        $actions = $state['actions']
        if ($actions -isnot [array]) {
            Add-Error 'E_SCHEMA' 'State actions must be an array.' $where
            continue
        }
        if ($actions.Count -gt 1) {
            Add-Error 'E_UNSUPPORTED' 'Only one notification action is supported on a state; other actions must be configured by hand.' $where
        }
        for ($actionIndex = 0; $actionIndex -lt $actions.Count; $actionIndex++) {
            $action = $actions[$actionIndex]
            $actionWhere = "$where.$actionIndex"
            if ($action -isnot [System.Collections.IDictionary]) {
                Add-Error 'E_SCHEMA' 'Each state action must be an object.' $actionWhere
                continue
            }
            if ($action['type'] -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$action['type'])) {
                Add-Error 'E_SCHEMA' 'State action type must be a nonempty string.' "$actionWhere.type"
                continue
            }
            if ([string]$action['type'] -ceq 'setPermissions') {
                # Step 17f (PRD D52): fixed groups only, each declared reuse-only.
                foreach ($field in @($action.Keys)) {
                    if ($field -cnotin @('type', 'permissions', 'discardAutomaticPermissions')) {
                        Add-Error 'E_UNSUPPORTED' "Field '$field' on a set-permissions action is not supported." "$actionWhere.$field"
                    }
                }
                if ($action.Contains('discardAutomaticPermissions') -and $action['discardAutomaticPermissions'] -isnot [bool]) {
                    Add-Error 'E_SCHEMA' 'discardAutomaticPermissions must be a Boolean when supplied.' "$actionWhere.discardAutomaticPermissions"
                }
                $setPermissions = $action['permissions']
                if ($setPermissions -isnot [array] -or $setPermissions.Count -eq 0) {
                    Add-Error 'E_SCHEMA' 'A set-permissions action requires at least one permission entry.' "$actionWhere.permissions"
                    continue
                }
                $seenSetGroups = @{}
                foreach ($permission in $setPermissions) {
                    if ($permission -isnot [System.Collections.IDictionary] -or $permission['group'] -isnot [string] -or
                        [string]::IsNullOrWhiteSpace([string]$permission['group'])) {
                        Add-Error 'E_SCHEMA' 'Each set-permissions entry must name a group.' "$actionWhere.permissions"
                        continue
                    }
                    foreach ($field in @('read', 'edit', 'delete', 'changePermissions')) {
                        if ([string]$permission[$field] -cnotin @('Allow', 'Deny', 'NotSet')) {
                            Add-Error 'E_SCHEMA' "Set-permissions $field must be Allow, Deny or NotSet." "$actionWhere.permissions"
                        }
                    }
                    $groupName = Normalize-BridgeName ([string]$permission['group'])
                    $groupKey = Get-BridgeNameKey $groupName
                    if ($seenSetGroups.ContainsKey($groupKey)) {
                        Add-Error 'E_DUPLICATE' "Duplicate set-permissions group '$groupName'." "$actionWhere.permissions"
                    }
                    $seenSetGroups[$groupKey] = $true
                    if (-not $permissionGroups.ContainsKey($groupKey)) {
                        Add-Error 'E_MISSING_DEPENDENCY' "Set-permissions group '$groupName' must be declared reuse-only." "$actionWhere.permissions"
                    }
                }
                continue
            }
            if ([string]$action['type'] -ceq 'createAssignment') {
                # Step 17i (PRD D52): a separate assignment to fixed groups, each declared reuse-only.
                foreach ($field in @($action.Keys)) {
                    if ($field -cnotin @('type', 'title', 'description', 'assignees')) {
                        Add-Error 'E_UNSUPPORTED' "Field '$field' on a create-assignment action is not supported." "$actionWhere.$field"
                    }
                }
                if ($action['title'] -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$action['title'])) {
                    Add-Error 'E_SCHEMA' 'A create-assignment action requires a title.' "$actionWhere.title"
                }
                $assignees = $action['assignees']
                if ($assignees -isnot [array] -or $assignees.Count -eq 0) {
                    Add-Error 'E_SCHEMA' 'A create-assignment action requires at least one assignee group.' "$actionWhere.assignees"
                    continue
                }
                $seenAssignees = @{}
                foreach ($assignee in $assignees) {
                    if ($assignee -isnot [string] -or [string]::IsNullOrWhiteSpace($assignee)) {
                        Add-Error 'E_SCHEMA' 'Each assignee must be a nonempty group name.' "$actionWhere.assignees"
                        continue
                    }
                    $assigneeKey = Get-BridgeNameKey (Normalize-BridgeName $assignee)
                    if ($seenAssignees.ContainsKey($assigneeKey)) {
                        Add-Error 'E_DUPLICATE' "Duplicate assignee group '$assignee'." "$actionWhere.assignees"
                    }
                    $seenAssignees[$assigneeKey] = $true
                    if (-not $permissionGroups.ContainsKey($assigneeKey)) {
                        Add-Error 'E_MISSING_DEPENDENCY' "Assignee group '$assignee' must be declared reuse-only." "$actionWhere.assignees"
                    }
                }
                continue
            }
            if ([string]$action['type'] -cne 'notification') {
                Add-Error 'E_UNSUPPORTED' "Workflow action type '$($action['type'])' is not supported; it must be configured by hand." "$actionWhere.type"
                continue
            }
            foreach ($field in @($action.Keys)) {
                if ($field -cnotin @('type', 'subject', 'message', 'recipients')) {
                    Add-Error 'E_UNSUPPORTED' "Field '$field' on a notification action is not supported." "$actionWhere.$field"
                }
            }
            foreach ($field in @('subject', 'message')) {
                if ($action[$field] -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$action[$field])) {
                    Add-Error 'E_SCHEMA' "Notification $field must be a nonempty string." "$actionWhere.$field"
                }
            }
            $recipients = $action['recipients']
            if ($recipients -isnot [array] -or $recipients.Count -eq 0) {
                Add-Error 'E_NOTIFICATION_RECIPIENTS' 'A notification requires at least one recipient name.' "$actionWhere.recipients"
                continue
            }
            $seenRecipients = @{}
            foreach ($recipientValue in $recipients) {
                if ($recipientValue -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$recipientValue)) {
                    Add-Error 'E_SCHEMA' 'Each notification recipient must be a nonempty user or group name.' "$actionWhere.recipients"
                    continue
                }
                $recipient = Normalize-BridgeName ([string]$recipientValue)
                $recipientKey = Get-BridgeNameKey $recipient
                if ($seenRecipients.ContainsKey($recipientKey)) {
                    Add-Error 'E_DUPLICATE' "Duplicate notification recipient '$recipient'." "$actionWhere.recipients"
                } else {
                    $seenRecipients[$recipientKey] = $true
                }
                if (-not $knownNotificationRecipients.ContainsKey($recipientKey)) {
                    Add-Error 'E_NOTIFICATION_RECIPIENT_UNKNOWN' "Recipient '$recipient' must be declared in usersAndGroups or peopleToProvision." "$actionWhere.recipients"
                }
            }
        }
    }
}

foreach ($class in $blueprint['classes']) {
    $where = "classes.$($class['name'])"
    if (-not $references['objectTypes'].ContainsKey((Get-BridgeNameKey ([string]$class['objectType'])))) {
        Add-Error 'E_MISSING_DEPENDENCY' "Object type '$($class['objectType'])' is not declared." "$where.objectType"
    }
    if ($null -ne $class['workflow'] -and -not $references['workflows'].ContainsKey((Get-BridgeNameKey ([string]$class['workflow'])))) {
        Add-Error 'E_MISSING_DEPENDENCY' "Workflow '$($class['workflow'])' is not declared." "$where.workflow"
    }
    $associated = @{}
    foreach ($property in $class['properties']) {
        $name = Normalize-BridgeName ([string]$property['name'])
        $nameKey = Get-BridgeNameKey $name
        if ($associated.ContainsKey($nameKey)) { Add-Error 'E_DUPLICATE' "Duplicate class property '$name'." "$where.properties" }
        $associated[$nameKey] = $true
        if (-not $references['propertyDefs'].ContainsKey($nameKey) -and -not $references['objectTypes'].ContainsKey($nameKey)) {
            Add-Error 'E_MISSING_DEPENDENCY' "Property '$name' is not declared." "$where.properties"
        }
    }
}

Finish-Result
