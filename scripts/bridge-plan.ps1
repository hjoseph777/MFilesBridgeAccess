param(
    [string]$BlueprintPath,
    [string]$Verify,
    [switch]$Json
)

. "$PSScriptRoot\_mfiles-common.ps1"
. "$PSScriptRoot\lib\bridge-guard.ps1"

$ErrorActionPreference = 'Stop'
$result = [ordered]@{
    command = 'plan'; ok = $false; bridgeVersion = '0.1.0'
    blueprintVersion = ''; vault = ''; startedAt = [DateTime]::UtcNow.ToString('o')
    items = [System.Collections.Generic.List[object]]::new()
    errors = [System.Collections.Generic.List[object]]::new()
    warnings = [System.Collections.Generic.List[object]]::new()
    auditFolder = ''
}

function Add-Error([string]$Code, [string]$Message, [string]$Where) {
    $result.errors.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

function Add-Warning([string]$Code, [string]$Message, [string]$Where) {
    $result.warnings.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

function Finish-Result {
    $result.ok = $result.errors.Count -eq 0
    if ($Json) {
        $result | ConvertTo-Json -Depth 100 -Compress
    } else {
        foreach ($field in @('command', 'ok', 'bridgeVersion', 'blueprintVersion', 'vault', 'startedAt', 'auditFolder', 'planId', 'fingerprint', 'planPath')) {
            if ($result.Contains($field)) { Write-Output ("{0}: {1}" -f $field, $result[$field]) }
        }
        if ($result.Contains('summary')) {
            Write-Output ("summary: create={0}, reuse={1}, implicit={2}, conflict={3}" -f $result.summary.create, $result.summary.reuse, $result.summary.implicit, $result.summary.conflict)
        }
        if ($result.Contains('securityChanges')) {
            Write-Output 'SECURITY CHANGES'
            Write-Output ("Groups: REUSE {0}, CREATE {1}" -f $result.securityChanges.summary.groups.reuse, $result.securityChanges.summary.groups.create)
            Write-Output ("Memberships: REUSE {0}, CREATE {1}" -f $result.securityChanges.summary.memberships.reuse, $result.securityChanges.summary.memberships.create)
            Write-Output ("Login accounts: REUSE {0}, CREATE {1}" -f $result.securityChanges.summary.loginAccounts.reuse, $result.securityChanges.summary.loginAccounts.create)
            Write-Output ("Vault users: REUSE {0}, CREATE {1}" -f $result.securityChanges.summary.vaultUsers.reuse, $result.securityChanges.summary.vaultUsers.create)
        }
        foreach ($item in $result.items) {
            $id = if ($item.Contains('vaultId')) { $item.vaultId } else { '' }
            Write-Output ("item: kind={0}; key={1}; name={2}; alias={3}; action={4}; reason={5}; vaultId={6}" -f
                $item.kind, $item.key, $item.name, $item.alias, $item.action, $item.reason, $id)
        }
        foreach ($errorItem in $result.errors) {
            Write-Output ("error: {0}; {1}; {2}" -f $errorItem.code, $errorItem.where, $errorItem.message)
        }
        foreach ($warning in $result.warnings) {
            Write-Output ("warning: {0}; {1}; {2}" -f $warning.code, $warning.where, $warning.message)
        }
    }
    if ($result.ok) { exit 0 }
    exit 1
}

function Get-Aliases($Admin) {
    return @(([string]$Admin.SemanticAliases.Value -split ';') |
        ForEach-Object { Normalize-BridgeName $_ } | Where-Object { $_ -ne '' } | Sort-Object)
}

function New-Record([string]$Kind, [int]$Id, [string]$Name, $Aliases, $Admin, [bool]$BuiltIn = $false) {
    return [pscustomobject]@{ kind = $Kind; id = $Id; name = (Normalize-BridgeName $Name); aliases = @($Aliases | ForEach-Object { Normalize-BridgeName ([string]$_) }); admin = $Admin; builtIn = $BuiltIn }
}

function Get-Inventory($Vault, [bool]$IncludeSecurity = $false) {
    $assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path (Join-Path $PSScriptRoot '..\IngestionPropertyDeploy\Interop.MFilesAPI.dll')).ProviderPath)
    $builtInType = $assembly.GetType('MFilesAPI.MFBuiltInValueList', $true)
    $builtInIds = [System.Collections.Generic.HashSet[int]]::new()
    foreach ($value in [Enum]::GetValues($builtInType)) { [void]$builtInIds.Add([int]$value) }
    $inventory = @{
        valueList = [System.Collections.Generic.List[object]]::new()
        objectType = [System.Collections.Generic.List[object]]::new()
        propertyDef = [System.Collections.Generic.List[object]]::new()
        workflow = [System.Collections.Generic.List[object]]::new()
        class = [System.Collections.Generic.List[object]]::new()
    }
    if ($IncludeSecurity) {
        $inventory.user = [System.Collections.Generic.List[object]]::new()
        $inventory.userGroup = [System.Collections.Generic.List[object]]::new()
        foreach ($pair in $Vault.UserOperations.GetUserList()) {
            $inventory.user.Add((New-Record 'user' ([int]$pair.Key) ([string]$pair.Name) @() $null))
        }
        foreach ($pair in $Vault.UserGroupOperations.GetUserGroupList()) {
            $groupId = [int]$pair.Key
            $groupAdmin = $Vault.UserGroupOperations.GetUserGroupAdmin($groupId)
            $memberIds = [System.Collections.Generic.List[int]]::new()
            foreach ($memberId in $groupAdmin.UserGroup.Members) {
                $memberIds.Add([int]$memberId)
            }
            $inventory.userGroup.Add([pscustomobject]@{
                kind = 'userGroup'; id = $groupId; name = (Normalize-BridgeName ([string]$pair.Name))
                aliases = @(); admin = $groupAdmin; memberIds = @($memberIds | Sort-Object -Unique)
            })
        }
    }
    foreach ($admin in $Vault.ValueListOperations.GetValueListsAdmin()) {
        if (-not $admin.ObjectType.RealObjectType) {
            $inventory.valueList.Add((New-Record 'valueList' $admin.ObjectType.ID $admin.ObjectType.NameSingular (Get-Aliases $admin) $admin ($builtInIds.Contains([int]$admin.ObjectType.ID))))
        }
    }
    foreach ($admin in $Vault.ObjectTypeOperations.GetObjectTypesAdmin()) {
        $type = $admin.ObjectType
        $inventory.objectType.Add((New-Record 'objectType' $type.ID $type.NameSingular (Get-Aliases $admin) $admin))
        foreach ($classAdmin in $Vault.ClassOperations.GetObjectClassesAdmin([int]$type.ID)) {
            $inventory.class.Add((New-Record 'class' $classAdmin.ID $classAdmin.Name (Get-Aliases $classAdmin) $classAdmin))
        }
    }
    foreach ($admin in $Vault.PropertyDefOperations.GetPropertyDefsAdmin()) {
        $property = $admin.PropertyDef
        $inventory.propertyDef.Add((New-Record 'propertyDef' $property.ID $property.Name (Get-Aliases $admin) $admin))
    }
    foreach ($admin in $Vault.WorkflowOperations.GetWorkflowsAdmin()) {
        $workflow = $admin.Workflow
        $inventory.workflow.Add((New-Record 'workflow' $workflow.ID $workflow.Name (Get-Aliases $admin) $admin))
    }
    return $inventory
}

function Find-Records($Records, [string]$Name, [string]$Alias, [bool]$NameOnly) {
    $name = Normalize-BridgeName $Name
    $alias = Normalize-BridgeName $Alias
    $foundRecords = foreach ($record in $Records) {
        if ($null -eq $record) { continue }
        $recordName = Normalize-BridgeName ([string]$record.name)
        $nameMatch = Test-BridgeNameEqual $recordName $name -IgnoreCase
        $aliasMatch = @($record.aliases | Where-Object { Test-BridgeNameEqual ([string]$_) $name -IgnoreCase }).Count -gt 0
        $blueprintAliasMatch = $alias -and (
            (Test-BridgeNameEqual $recordName $alias -IgnoreCase) -or
            @($record.aliases | Where-Object { Test-BridgeNameEqual ([string]$_) $alias -IgnoreCase }).Count -gt 0)
        if ($nameMatch -or (-not $NameOnly -and ($aliasMatch -or $blueprintAliasMatch))) { $record }
    }
    return @($foundRecords)
}

function Get-Mode($Entry) {
    if ($Entry.Contains('mode')) { return [string]$Entry.mode }
    return 'reuse-or-create'
}

function Get-ValueRecords($Vault, $ListRecord) {
    if ($null -eq $ListRecord) { return @() }
    if ($ListRecord.builtIn) { throw 'Refusing to read built-in value-list items.' }
    return @($Vault.ValueListItemOperations.GetValueListItems([int]$ListRecord.id, $true, 0) |
        ForEach-Object { [pscustomobject]@{ id = [int]$_.ID; name = [string]$_.Name; aliases = @() } })
}

# Always returns an array; an empty if-branch would otherwise bind as $null in Add-Decision.
function Get-ValueCandidates($Vault, $ListRecord) {
    if ($null -eq $ListRecord -or $ListRecord.builtIn -or $ListRecord.admin.ObjectType.External) {
        return , ([object[]]@())
    }
    return , ([object[]]@(Get-ValueRecords $Vault $ListRecord))
}

function Get-WorkflowDetail($Vault, $Record) {
    return $Vault.WorkflowOperations.GetWorkflowAdmin([int]$Record.id)
}

function Get-RecordDefinition($Vault, $Record) {
    switch ($Record.kind) {
        'valueList' {
            if ($Record.builtIn) { return [ordered]@{ builtIn = $true } }
            if ($Record.admin.ObjectType.External) { return [ordered]@{ external = $true } }
            $values = @(Get-ValueRecords $Vault $Record | ForEach-Object { [ordered]@{ id = $_.id; name = (Normalize-BridgeName ([string]$_.name)) } } | Sort-Object name, id)
            return [ordered]@{ external = $false; values = $values }
        }
        'objectType' {
            $type = $Record.admin.ObjectType
            return [ordered]@{ plural = (Normalize-BridgeName ([string]$type.NamePlural)); realObjectType = [bool]$type.RealObjectType; external = [bool]$type.External }
        }
        'propertyDef' {
            $property = $Record.admin.PropertyDef
            return [ordered]@{ dataType = [int]$property.DataType; basedOnValueList = [bool]$property.BasedOnValueList; valueList = [int]$property.ValueList }
        }
        'workflow' {
            $detail = Get-WorkflowDetail $Vault $Record
            $states = @($detail.States | ForEach-Object {
                [ordered]@{ id = [int]$_.ID; name = (Normalize-BridgeName ([string]$_.Name)); aliases = @(Get-Aliases $_) }
            } | Sort-Object name, id)
            $transitions = @($detail.StateTransitions | ForEach-Object {
                [ordered]@{ id = [int]$_.ID; name = (Normalize-BridgeName ([string]$_.Name)); aliases = @(Get-Aliases $_); from = [int]$_.FromState; to = [int]$_.ToState; triggerMode = [int]$_.TriggerMode }
            } | Sort-Object name, id)
            return [ordered]@{ states = $states; transitions = $transitions }
        }
        'class' {
            # Effective associations; GetObjectClassAdmin lists only property 0 on this server (docs/d53-run2.txt).
            $class = $Vault.ClassOperations.GetObjectClass([int]$Record.id)
            $ignored = @(0, 20, 21, 22, 23, 24, 25, 30, 31, 32, 89, 101)
            $properties = @($class.AssociatedPropertyDefs | Where-Object { $ignored -notcontains [int]$_.PropertyDef } |
                ForEach-Object { [ordered]@{ id = [int]$_.PropertyDef; required = [bool]$_.Required } } | Sort-Object id)
            return [ordered]@{ objectType = [int]$class.ObjectType; workflow = [int]$class.Workflow; forceWorkflow = [bool]$class.ForceWorkflow; properties = $properties }
        }
    }
    throw "Unsupported inventory kind '$($Record.kind)'."
}

function Test-NameSet($Expected, $Actual) {
    $expectedList = [System.Collections.Generic.List[string]]::new()
    $actualList = [System.Collections.Generic.List[string]]::new()
    foreach ($name in $Expected) { $expectedList.Add((Get-BridgeNameKey ([string]$name))) }
    foreach ($name in $Actual) { $actualList.Add((Get-BridgeNameKey ([string]$name))) }
    $expectedNames = [string[]]$expectedList.ToArray()
    $actualNames = [string[]]$actualList.ToArray()
    [Array]::Sort($expectedNames, [StringComparer]::Ordinal)
    [Array]::Sort($actualNames, [StringComparer]::Ordinal)
    if ($expectedNames.Count -ne $actualNames.Count) { return $false }
    for ($i = 0; $i -lt $expectedNames.Count; $i++) {
        if (-not [string]::Equals($expectedNames[$i], $actualNames[$i], [StringComparison]::Ordinal)) { return $false }
    }
    return $true
}

function Get-ComparisonReason($Vault, $Record, $Entry, $Resolved) {
    $definition = Get-RecordDefinition $Vault $Record
    switch ($Record.kind) {
        'valueList' {
            if ($definition.external) { return 'External value lists require scoping.' }
            if (-not (Test-NameSet @($Entry.values | ForEach-Object { $_.name }) @($definition.values | ForEach-Object { $_.name }))) { return 'Value-list values differ.' }
        }
        'objectType' {
            if (-not (Test-BridgeNameEqual $definition.plural ([string]$Entry.plural) -IgnoreCase) -or -not $definition.realObjectType) { return 'Object-type plural name or real-object-type flag differs.' }
            if ($definition.external) { return 'External object types require scoping.' }
        }
        'propertyDef' {
            $types = @{ Text = 1; Integer = 2; Floating = 3; Date = 5; Timestamp = 7; Boolean = 8; Lookup = 9; MultiSelectLookup = 10; MultiLineText = 13 }
            if ($definition.dataType -ne $types[$Entry.dataType]) { return 'Property data type differs.' }
            if ($Entry.Contains('lookupTarget')) {
                $targetKey = "$($Entry.lookupTarget.kind):$($Entry.lookupTarget.name.Trim())"
                $target = $Resolved[$targetKey]
                if ($null -eq $target -or $target.action -ne 'reuse' -or
                    -not $definition.basedOnValueList -or $definition.valueList -ne $target.vaultId) {
                    return 'Lookup target differs or is not reusable.'
                }
            }
        }
        'workflow' {
            if (-not (Test-NameSet @($Entry.states | ForEach-Object { $_.name }) @($definition.states | ForEach-Object { $_.name }))) { return 'Workflow states differ.' }
            $expectedTransitionNames = @($Entry.transitions | ForEach-Object { $_.name })
            if ($Entry.Contains('entryTransition')) { $expectedTransitionNames += [string]$Entry.entryTransition.name }
            if (-not (Test-NameSet $expectedTransitionNames @($definition.transitions | ForEach-Object { $_.name }))) { return 'Workflow transitions differ.' }
            # Each transition must link the same states (by name) and keep its manual or automatic mode.
            $blueprintStates = @{}
            foreach ($state in $Entry.states) { $blueprintStates[[string]$state.id] = ([string]$state.name).Trim() }
            $vaultStates = @{}
            foreach ($state in $definition.states) { $vaultStates[[int]$state.id] = ([string]$state.name).Trim() }
            foreach ($transition in $Entry.transitions) {
                $found = @($definition.transitions | Where-Object { Test-BridgeNameEqual ([string]$_.name) ([string]$transition.name) })
                if ($found.Count -ne 1) { return "Workflow transition '$($transition.name)' differs." }
                if (-not (Test-BridgeNameEqual $vaultStates[[int]$found[0].from] $blueprintStates[[string]$transition.from]) -or
                    -not (Test-BridgeNameEqual $vaultStates[[int]$found[0].to] $blueprintStates[[string]$transition.to])) {
                    return "Workflow transition '$($transition.name)' differs (from or to state)."
                }
                $automatic = $transition.Contains('automatic') -and [bool]$transition.automatic
                if (($found[0].triggerMode -ne 0) -ne $automatic) { return "Workflow transition '$($transition.name)' differs (manual or automatic)." }
            }
            if ($Entry.Contains('entryTransition')) {
                $entry = $Entry.entryTransition
                $found = @($definition.transitions | Where-Object { Test-BridgeNameEqual ([string]$_.name) ([string]$entry.name) })
                if ($found.Count -ne 1) { return "Workflow entry transition '$($entry.name)' differs." }
                $fromMatches = [int]$found[0].from -eq [int]$EntryTransitionNoStateIdUnverified
                $targetName = $vaultStates[[int]$found[0].to]
                if (-not $fromMatches -or -not (Test-BridgeNameEqual ([string]$targetName) ([string]$entry.to) -IgnoreCase) -or
                    $found[0].triggerMode -ne 0) {
                    return "Workflow entry transition '$($entry.name)' differs (no-state marker, target, or manual mode)."
                }
            }
        }
        'class' {
            $type = $Resolved["objectType:$($Entry.objectType.Trim())"]
            if ($null -eq $type -or $type.action -ne 'reuse' -or $definition.objectType -ne $type.vaultId) { return 'Class object type differs or is not reusable.' }
            if ($definition.forceWorkflow -ne ($Entry.workflowMode -ceq 'forced')) { return 'Class workflow force flag differs.' }
            if ($null -eq $Entry.workflow) {
                if ($definition.workflow -gt 0) { return 'Class workflow differs.' }
            } else {
                $workflow = $Resolved["workflow:$($Entry.workflow.Trim())"]
                if ($null -eq $workflow -or $workflow.action -ne 'reuse' -or $definition.workflow -ne $workflow.vaultId) { return 'Class workflow differs or is not reusable.' }
            }
            $owned = [System.Collections.Generic.List[int]]::new()
            foreach ($association in $Entry.properties) {
                $property = $Resolved["propertyDef:$($association.name.Trim())"]
                if ($null -eq $property -or $property.action -ne 'reuse') { return "Class property '$($association.name)' is not reusable." }
                $owned.Add([int]$property.vaultId)
                $found = @($definition.properties | Where-Object { $_.id -eq $property.vaultId })
                if ($found.Count -ne 1) { return "Class property '$($association.name)' is missing on the class." }
                if ($found[0].required -ne [bool]$association.required) { return "Class property '$($association.name)' required flag differs." }
            }
            # Decision G: an unlisted non-system association is a warning in every mode, never a conflict.
            $extra = @($definition.properties | Where-Object { $owned -notcontains $_.id })
            if ($extra.Count -gt 0) {
                Add-Warning 'W_EXTRA_PROPERTY' "extra property on class ($((@($extra | ForEach-Object { $_.id })) -join ', '))" "class.$($Entry.name)"
            }
        }
    }
    return ''
}

function Add-Decision([string]$Kind, $Entry, $Records, $Vault, $Resolved, [string]$Parent = '', [string]$ParentAction = '') {
    $alias = if ($Entry.Contains('alias')) { Normalize-BridgeName ([string]$Entry.alias) } else { '' }
    $nameOnly = (Get-Mode $Entry) -ceq 'reuse' -and -not $alias
    $candidateRecords = @(Find-Records $Records $Entry.name $alias $nameOnly)
    $action = ''; $reason = ''; $record = $null; $code = ''
    $builtInMatches = @($candidateRecords | Where-Object {
        $Kind -ceq 'valueList' -and $_.kind -ceq 'valueList' -and $_.builtIn -and
        (Test-BridgeNameEqual ([string]$_.name) ([string]$Entry.name) -IgnoreCase)
    })
    if ($builtInMatches.Count -gt 0) {
        $record = $builtInMatches[0]
        $action = 'refuse'; $reason = 'built-in list, never reused'; $code = 'E_DIFFERS'
    } elseif ($candidateRecords.Count -gt 1) {
        $action = 'refuse'; $reason = 'Ambiguous name or alias matches.'; $code = 'E_DUPLICATE'
    } elseif ($candidateRecords.Count -eq 0) {
        if ((Get-Mode $Entry) -ceq 'reuse') {
            $action = 'refuse'; $reason = 'Requested reuse but item is missing.'; $code = 'E_MISSING_DEPENDENCY'
        } else {
            $action = 'create'; $reason = 'No name or alias match.'
        }
    } else {
        $record = $candidateRecords[0]
        if (($Kind -in @('valueList', 'objectType') -and $record.kind -cne $Kind) -or
            -not (Test-BridgeNameEqual ([string]$record.name) ([string]$Entry.name) -IgnoreCase)) {
            $action = 'refuse'; $reason = 'Name or alias belongs to a different definition.'; $code = 'E_DIFFERS'
        } elseif (-not (Test-BridgeNameEqual ([string]$record.name) ([string]$Entry.name))) {
            $action = 'refuse'; $reason = 'differs only in case'; $code = 'E_DIFFERS'
        } elseif ($alias -and @($record.aliases | Where-Object { Test-BridgeNameEqual ([string]$_) $alias -IgnoreCase }).Count -eq 0) {
            $action = 'refuse'; $reason = 'Provided alias does not match the existing item.'; $code = 'E_DIFFERS'
        } elseif ((Get-Mode $Entry) -ceq 'create') {
            $action = 'refuse'; $reason = 'Requested create but item already exists.'; $code = 'E_DUPLICATE'
        } else {
            $reason = if ($Kind -in @('valueList', 'objectType', 'propertyDef', 'workflow', 'class')) {
                Get-ComparisonReason $Vault $record $Entry $Resolved
            } else { '' }
            if ($reason) { $action = 'refuse'; $code = 'E_DIFFERS' }
            else { $action = 'reuse'; $reason = 'Name and definition are compatible.' }
        }
    }
    if ($action -ceq 'create') {
        $dependencies = @()
        if ($ParentAction -ceq 'refuse') { $dependencies += $Parent }
        if ($Kind -ceq 'propertyDef' -and $Entry.Contains('lookupTarget')) {
            $dependencies += "$($Entry.lookupTarget.kind):$((Normalize-BridgeName ([string]$Entry.lookupTarget.name)))"
        }
        if ($Kind -ceq 'class') {
            $dependencies += "objectType:$($Entry.objectType.Trim())"
            if ($null -ne $Entry.workflow) { $dependencies += "workflow:$($Entry.workflow.Trim())" }
            foreach ($association in $Entry.properties) { $dependencies += "propertyDef:$((Normalize-BridgeName ([string]$association.name)))" }
        }
        foreach ($dependency in $dependencies) {
            if ($dependency -ceq $Parent -or $null -eq $Resolved[$dependency] -or $Resolved[$dependency].action -ceq 'refuse') {
                $action = 'refuse'; $reason = "Dependency '$dependency' cannot be used."; $code = 'E_MISSING_DEPENDENCY'
                break
            }
        }
    }
    $item = [ordered]@{
        kind = $Kind; key = if ($Parent) { "$Parent/$($Entry.name)" } else { [string]$Entry.name }
        name = [string]$Entry.name; alias = $alias; action = $action; reason = $reason
    }
    if ($null -ne $record) { $item.vaultId = [int]$record.id }
    $result.items.Add($item)
    if ($code) { Add-Error $code $reason "$Kind.$($item.key)" }
    return [pscustomobject]@{ item = $item; record = $record; candidates = $candidateRecords }
}

function Add-EntryTransitionDecision($EntryTransition, $States, $Candidates, $Vault, $Resolved, [string]$WorkflowName, [string]$WorkflowAction) {
    $decision = Add-Decision 'transition' $EntryTransition $Candidates $Vault $Resolved $WorkflowName $WorkflowAction
    $targetKey = Get-BridgeNameKey ([string]$EntryTransition.to)
    $targets = @($States | Where-Object { (Get-BridgeNameKey ([string]$_.name)) -ceq $targetKey })
    if ($targets.Count -ne 1) {
        $reason = "Entry transition target '$($EntryTransition.to)' is not a unique state in workflow '$WorkflowName'."
        $decision.item.action = 'refuse'
        $decision.item.reason = $reason
        Add-Error 'E_ENTRY_TRANSITION_INVALID' $reason "workflows.$WorkflowName.entryTransition.to"
        return $decision
    }
    if ($null -ne $decision.item) {
        $decision.item.fromRef = $null
        $decision.item.entryTransition = $true
        $decision.item.toRef = [string]$targets[0].name
        $decision.item.reason = "(no state) -> $($targets[0].name)"
    }
    return $decision
}

# Decision F: a new object type implicitly gets a class and a MultiSelectLookup property with its name.
function Add-ImplicitItems($TypeEntry, $TypeDecision, $Inventory, $Resolved, $Declared = @{}) {
    $typeName = $TypeEntry.name.Trim()
    $decisions = @()
    if ($TypeDecision.item.action -ceq 'refuse') { return }
    foreach ($kind in @('propertyDef', 'class')) {
        # An explicit declaration (allowed only for a type in mode reuse) takes precedence.
        if ($Declared.ContainsKey("${kind}:$typeName")) { continue }
        $candidates = @()
        $record = $null
        if ($TypeDecision.item.action -ceq 'create') {
            $action = 'implicit'; $reason = 'created with the object type'
        } else {
            $typeId = [int]$TypeDecision.record.id
            # Verified relationship only: the type's DefaultPropertyDef ID, and the same-named class on the type.
            $defaultId = if ($null -ne $TypeDecision.record.admin) { [int]$TypeDecision.record.admin.ObjectType.DefaultPropertyDef } else { 0 }
            $candidates = @(if ($kind -ceq 'class') {
                $Inventory.class | Where-Object { $_.name.Trim() -ieq $typeName -and [int]$_.admin.ObjectType -eq $typeId }
            } else {
                $Inventory.propertyDef | Where-Object { $defaultId -gt 0 -and [int]$_.id -eq $defaultId }
            })
            if ($candidates.Count -ne 1) {
                Add-Warning 'W_IMPLICIT_MISSING' "Implicit $kind '$typeName' not found on the reused object type ($($candidates.Count) matches)." "objectType.$typeName"
                continue
            }
            $record = $candidates[0]
            $action = 'reuse'; $reason = 'implicit item of the reused object type'
        }
        $item = [ordered]@{ kind = $kind; key = $typeName; name = $typeName; alias = ''; action = $action; reason = $reason }
        if ($null -ne $record) { $item.vaultId = [int]$record.id }
        $result.items.Add($item)
        $Resolved["${kind}:$typeName"] = $item
        $decisions += [pscustomobject]@{ item = $item; record = $record; candidates = $candidates }
    }
    return $decisions
}

function Add-ImplicitClassAssociationDecisions($TypeEntry, $TypeDecision, $Resolved) {
    if ($TypeEntry -isnot [System.Collections.IDictionary] -or -not $TypeEntry.Contains('implicitClassProperties')) { return }
    $associations = $TypeEntry['implicitClassProperties']
    if ($associations -isnot [array]) {
        throw (New-BridgeError 'E_SCHEMA' 'implicitClassProperties must be an array.')
    }
    $typeName = Normalize-BridgeName ([string]$TypeEntry.name)
    foreach ($association in $associations) {
        if ($association -isnot [System.Collections.IDictionary]) {
            throw (New-BridgeError 'E_SCHEMA' 'Each implicitClassProperties entry must be an object.')
        }
        $propertyName = Normalize-BridgeName ([string]$association.name)
        $key = "$typeName/$propertyName"
        $required = $association.Contains('required') -and [bool]$association.required
        $action = 'create'
        $reason = 'Add the declared property to the new object type implicit class.'
        $code = ''

        if ($TypeDecision.item.action -ceq 'reuse') {
            $action = 'refuse'
            $reason = 'Changing an implicit class on a reused object type is outside the approved scope.'
            $code = 'E_UNSUPPORTED'
        } elseif ($TypeDecision.item.action -cne 'create') {
            $action = 'refuse'
            $reason = 'The object type is not being created by this plan.'
            $code = 'E_MISSING_DEPENDENCY'
        } elseif (-not $Resolved.ContainsKey("propertyDef:$propertyName") -or
            $Resolved["propertyDef:$propertyName"].action -cnotin @('create', 'reuse')) {
            $action = 'refuse'
            $reason = "Declared property '$propertyName' was not resolved."
            $code = 'E_MISSING_DEPENDENCY'
        }

        $item = [ordered]@{
            kind = 'implicitClassAssociation'; key = $key; name = $propertyName; alias = ''
            action = $action; reason = $reason; parent = $typeName; required = $required
        }
        $result.items.Add($item)
        if ($code) { Add-Error $code $reason "implicitClassAssociation.$key" }
        [pscustomobject]@{ item = $item; record = $null; candidates = @() }
    }
}

# Decision H: names M-Files generates for a list or type of the blueprint, keyed '<kind>:<lowercase name>'.
function Get-GeneratedNames($Blueprint) {
    $names = @{}
    foreach ($list in @($Blueprint.valueLists)) {
        $listName = $list.name.Trim()
        $names['propertyDef:' + "Owner ($listName)".ToLowerInvariant()] = [pscustomobject]@{ parentKind = 'valueList'; parentName = $listName; role = 'owner' }
    }
    foreach ($type in @($Blueprint.objectTypes)) {
        $typeName = $type.name.Trim()
        $names['propertyDef:' + "Owner ($typeName)".ToLowerInvariant()] = [pscustomobject]@{ parentKind = 'objectType'; parentName = $typeName; role = 'owner' }
        $names['propertyDef:' + $typeName.ToLowerInvariant()] = [pscustomobject]@{ parentKind = 'objectType'; parentName = $typeName; role = 'default' }
        $names['class:' + $typeName.ToLowerInvariant()] = [pscustomobject]@{ parentKind = 'objectType'; parentName = $typeName; role = 'class' }
    }
    return $names
}

# The generated item of a reused list or type, by verified relationship (OwnerPropertyDef, DefaultPropertyDef, class on the type).
function Get-GeneratedId($Generated, $ParentItem, $Inventory) {
    $parentRecords = @($Inventory[$Generated.parentKind] | Where-Object { [int]$_.id -eq [int]$ParentItem.vaultId })
    if ($parentRecords.Count -ne 1 -or $null -eq $parentRecords[0].admin) { return $null }
    $type = $parentRecords[0].admin.ObjectType
    switch ($Generated.role) {
        'owner' { return [int]$type.OwnerPropertyDef }
        'default' { return [int]$type.DefaultPropertyDef }
        'class' {
            $classes = @($Inventory.class | Where-Object { [int]$_.admin.ObjectType -eq [int]$ParentItem.vaultId -and $_.name.Trim() -ieq $Generated.parentName })
            if ($classes.Count -eq 1) { return [int]$classes[0].id }
        }
    }
    return $null
}

# A declared propertyDef or class with a generated name: refused when its list or type is created;
# for a reused list or type it may reuse only the verified generated item, any other same-named item is a collision.
function Test-GeneratedName([string]$Kind, $Decision, $Resolved, $Inventory, $GeneratedNames) {
    $item = $Decision.item
    if ($Kind -notin @('propertyDef', 'class') -or $item.action -ceq 'refuse') { return }
    $generated = $GeneratedNames["${Kind}:" + $item.name.Trim().ToLowerInvariant()]
    if ($null -eq $generated) { return }
    $parent = $Resolved["$($generated.parentKind):$($generated.parentName)"]
    if ($null -eq $parent -or $parent.action -ceq 'refuse') { return }
    $label = "$($generated.parentKind) '$($generated.parentName)'"
    if ($parent.action -ceq 'create') {
        $item.action = 'refuse'
        $item.reason = "name is generated by M-Files for the created $label ($($generated.role)); do not declare it"
        Add-Error 'E_IMPLICIT_DUPLICATE' $item.reason "$Kind.$($item.key)"
        return
    }
    if ($null -eq $Decision.record) { return }
    $generatedId = Get-GeneratedId $generated $parent $Inventory
    if ($null -ne $generatedId -and [int]$Decision.record.id -eq $generatedId) { return }
    $item.action = 'refuse'
    $item.reason = "name collision: '$($Decision.record.name)' (id $($Decision.record.id)) has the generated $($generated.role) name of the reused $label but is not its generated item (id $generatedId)"
    Add-Error 'E_DIFFERS' $item.reason "$Kind.$($item.key)"
}

function Get-Fingerprint($Vault, $Inventory, $Decisions) {
    $records = [System.Collections.Generic.List[string]]::new()
    $createKinds = @{}
    foreach ($decision in $Decisions) {
        if ($decision.item.action -ceq 'create') { $createKinds[$decision.item.kind] = $true }
        foreach ($candidate in $decision.candidates) {
            if ($candidate.kind -in @('valueList', 'objectType', 'propertyDef', 'workflow', 'class')) {
                $record = [ordered]@{ category = 'matched'; kind = $candidate.kind; vaultId = $candidate.id
                    name = (Normalize-BridgeName ([string]$candidate.name))
                    aliases = @($candidate.aliases | ForEach-Object { Normalize-BridgeName ([string]$_) })
                    definition = Get-RecordDefinition $Vault $candidate }
                $records.Add(($record | ConvertTo-Json -Depth 40 -Compress))
            }
        }
    }
    foreach ($kind in @('valueList', 'objectType', 'propertyDef', 'workflow', 'class')) {
        if ($createKinds.ContainsKey($kind) -or
            ($kind -in @('valueList', 'objectType') -and
                ($createKinds.ContainsKey('valueList') -or $createKinds.ContainsKey('objectType')))) {
            foreach ($entry in $Inventory[$kind]) {
                $record = [ordered]@{ category = 'create-inventory'; kind = $kind; vaultId = $entry.id
                    name = (Normalize-BridgeName ([string]$entry.name))
                    aliases = @($entry.aliases | ForEach-Object { Normalize-BridgeName ([string]$_) }) }
                $records.Add(($record | ConvertTo-Json -Depth 10 -Compress))
            }
        }
        if ($Inventory.ContainsKey('user')) {
            foreach ($record in $Inventory.user) {
                $records.Add((ConvertTo-Json -InputObject ([ordered]@{
                    category = 'security'; kind = 'user'; vaultId = $record.id
                    name = (Normalize-BridgeName ([string]$record.name))
                }) -Compress))
            }
            foreach ($record in $Inventory.userGroup) {
                $records.Add((ConvertTo-Json -InputObject ([ordered]@{
                    category = 'security'; kind = 'userGroup'; vaultId = $record.id
                    name = (Normalize-BridgeName ([string]$record.name)); memberIds = @($record.memberIds)
                }) -Compress))
            }
        }
    }
    $lines = [string[]]@($records | Select-Object -Unique)
    [Array]::Sort($lines, [StringComparer]::Ordinal)
    $json = if ($lines.Count -eq 0) { '[]' } else { $lines | ConvertTo-Json -Compress }
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
}

function Add-SecurityChanges($Declarations, $Inventory) {
    $securityItems = [System.Collections.Generic.List[object]]::new()
    $unresolvedMembers = [System.Collections.Generic.List[string]]::new()
    foreach ($declaration in $Declarations) {
        $groupName = Normalize-BridgeName ([string]$declaration.group)
        $groupCandidates = @($Inventory.userGroup | Where-Object {
            Test-BridgeNameEqual ([string]$_.name) $groupName -IgnoreCase
        })
        $groupRecord = $null
        $groupAction = ''
        $groupReason = ''
        if ($groupCandidates.Count -gt 1) {
            $groupAction = 'refuse'
            $groupReason = "More than one existing group matches '$groupName'."
            Add-Error 'E_USER_GROUP_AMBIGUOUS' $groupReason "usersAndGroups.$groupName"
        } elseif ($groupCandidates.Count -eq 1) {
            $groupRecord = $groupCandidates[0]
            if (-not (Test-BridgeNameEqual ([string]$groupRecord.name) $groupName)) {
                $groupAction = 'refuse'
                $groupReason = "Existing group '$($groupRecord.name)' differs only in case from '$groupName'."
                Add-Error 'E_DIFFERS' $groupReason "usersAndGroups.$groupName"
            } else {
                $groupAction = 'reuse'
                $groupReason = 'Exact group name match.'
            }
        } else {
            $groupAction = 'create'
            $groupReason = 'No existing group name match.'
        }
        $groupItem = [ordered]@{
            kind = 'userGroup'; key = $groupName; name = $groupName
            action = $groupAction; reason = $groupReason
        }
        if ($null -ne $groupRecord) { $groupItem.vaultId = [int]$groupRecord.id }
        $result.items.Add($groupItem)
        $securityItems.Add($groupItem)

        foreach ($memberNameValue in $declaration.members) {
            $memberName = Normalize-BridgeName ([string]$memberNameValue)
            $memberCandidates = @($Inventory.user | Where-Object {
                Test-BridgeNameEqual ([string]$_.name) $memberName
            })
            if ($memberCandidates.Count -ne 1) {
                $reason = if ($memberCandidates.Count -eq 0) { 'no exact name match' } else { 'ambiguous exact name match' }
                $unresolvedMembers.Add("'$memberName' ($reason)")
                continue
            }
            $memberRecord = $memberCandidates[0]
            $alreadyMember = $null -ne $groupRecord -and [int]$memberRecord.id -in @($groupRecord.memberIds)
            $memberAction = if ($groupAction -ceq 'refuse') { 'refuse' } elseif ($alreadyMember) { 'reuse' } else { 'create' }
            $memberReason = if ($groupAction -ceq 'refuse') {
                'Group resolution failed.'
            } elseif ($alreadyMember) {
                'User is already a member of this group.'
            } else {
                'Existing vault user is not yet a member of this group.'
            }
            $memberItem = [ordered]@{
                kind = 'userGroupMember'; key = "$groupName/$memberName"; name = $memberName
                group = $groupName; action = $memberAction; reason = $memberReason
                memberVaultId = [int]$memberRecord.id
            }
            if ($null -ne $groupRecord) { $memberItem.groupVaultId = [int]$groupRecord.id }
            $result.items.Add($memberItem)
            $securityItems.Add($memberItem)
        }
    }
    if ($unresolvedMembers.Count -gt 0) {
        Add-Error 'E_MEMBER_NOT_FOUND' ("Could not resolve every declared member: {0}." -f ($unresolvedMembers -join '; ')) 'usersAndGroups.members'
    }
    $groups = @($securityItems | Where-Object { $_.kind -ceq 'userGroup' })
    $memberships = @($securityItems | Where-Object { $_.kind -ceq 'userGroupMember' })
    return [ordered]@{
        title = 'SECURITY CHANGES'
        summary = [ordered]@{
            loginAccounts = [ordered]@{ reuse = 0; create = 0 }
            vaultUsers = [ordered]@{ reuse = 0; create = 0 }
            groups = [ordered]@{
                reuse = @($groups | Where-Object { $_.action -ceq 'reuse' }).Count
                create = @($groups | Where-Object { $_.action -ceq 'create' }).Count
            }
            memberships = [ordered]@{
                reuse = @($memberships | Where-Object { $_.action -ceq 'reuse' }).Count
                create = @($memberships | Where-Object { $_.action -ceq 'create' }).Count
            }
        }
        items = @($securityItems)
    }
}

try {
    if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
    $planDirectory = Join-Path $PSScriptRoot '..\local\plans'
    $storedPlan = $null
    if ($Verify) {
        $parsedId = [guid]::Empty
        if (-not [guid]::TryParse($Verify, [ref]$parsedId)) { throw 'Verify requires a plan GUID.' }
        $planFile = Join-Path $planDirectory "$parsedId.json"
        $storedPlan = Get-Content -LiteralPath $planFile -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
        if ([string]$storedPlan.planId -ine [string]$parsedId) { throw 'Plan ID does not match its filename.' }
        if (-not $BlueprintPath) { $BlueprintPath = $storedPlan.blueprintPath }
    }
    if (-not $BlueprintPath) { throw 'BlueprintPath is required.' }
    $resolvedPath = (Resolve-Path -LiteralPath $BlueprintPath).ProviderPath
    $checksum = (Get-FileHash -LiteralPath $resolvedPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($storedPlan -and ($checksum -cne $storedPlan.blueprintSha256 -or $resolvedPath -ine $storedPlan.blueprintPath)) {
        Add-Error 'E_PLAN_STALE' 'Blueprint checksum or path changed.' 'blueprint'
        Finish-Result
    }
    $checker = Join-Path $PSScriptRoot 'bridge-check.ps1'
    $checkOutput = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -File $checker -BlueprintPath $resolvedPath
    $checkerExit = $LASTEXITCODE
    $check = $checkOutput | ConvertFrom-Json -AsHashtable
    if ($check -isnot [System.Collections.IDictionary] -or -not $check.Contains('ok')) {
        throw 'Blueprint checker returned an invalid result.'
    }
    if ($checkerExit -ne 0 -and $check.ok) { throw 'Blueprint checker failed despite reporting success.' }
    foreach ($warning in $check.warnings) { $result.warnings.Add($warning) }
    if (-not $check.ok) {
        if (@($check.errors).Count -eq 0) { throw 'Blueprint checker failed without an error.' }
        foreach ($errorItem in $check.errors) { $result.errors.Add($errorItem) }
        Finish-Result
    }
    $blueprint = Get-Content -LiteralPath $resolvedPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    $blueprint = Normalize-BridgeBlueprintNames $blueprint
    $result.blueprintVersion = $blueprint.version
    $result.vault = $blueprint.target.vaultName
    $hasSecurityChanges = $blueprint -is [System.Collections.IDictionary] -and $blueprint.Contains('usersAndGroups')
    $connection = Connect-BridgeVault
    $vault = $connection.Vault
    if ($storedPlan -and ($storedPlan.target.vaultName -cne $vault.Name -or
        [guid]$storedPlan.target.vaultGuid -ne [guid]$vault.GetGUID())) {
        Add-Error 'E_PLAN_STALE' 'Target vault changed.' 'target'
        Finish-Result
    }
    $inventory = Get-Inventory $vault $hasSecurityChanges
    $resolved = @{}
    $decisions = [System.Collections.Generic.List[object]]::new()
    $declared = @{}
    foreach ($entry in $blueprint.propertyDefs) { $declared["propertyDef:$($entry.name.Trim())"] = $true }
    foreach ($entry in $blueprint.classes) { $declared["class:$($entry.name.Trim())"] = $true }
    $generatedNames = Get-GeneratedNames $blueprint
    foreach ($group in @(
        @('valueList', 'valueLists'), @('objectType', 'objectTypes'),
        @('propertyDef', 'propertyDefs'), @('workflow', 'workflows'), @('class', 'classes')
    )) {
        $kind = $group[0]
        foreach ($entry in $blueprint[$group[1]]) {
            $records = if ($kind -in @('valueList', 'objectType')) {
                @($inventory.valueList) + @($inventory.objectType)
            } else { @($inventory[$kind]) }
            $decision = Add-Decision $kind $entry $records $vault $resolved
            Test-GeneratedName $kind $decision $resolved $inventory $generatedNames
            $decisions.Add($decision)
            $resolved["${kind}:$($entry.name.Trim())"] = $decision.item
            if ($kind -ceq 'objectType') {
                foreach ($implicit in (Add-ImplicitItems $entry $decision $inventory $resolved $declared)) { $decisions.Add($implicit) }
            }
            if ($kind -ceq 'valueList') {
                $values = Get-ValueCandidates $vault $decision.record
                foreach ($value in $entry.values) {
                    $child = Add-Decision 'value' $value $values $vault $resolved $entry.name $decision.item.action
                    $decisions.Add($child)
                }
            }
            if ($kind -ceq 'workflow') {
                $detail = if ($null -ne $decision.record) { Get-WorkflowDetail $vault $decision.record } else { $null }
                $states = @()
                $transitions = @()
                if ($null -ne $detail) {
                    $states = @($detail.States | ForEach-Object { New-Record 'state' $_.ID $_.Name (Get-Aliases $_) $_ })
                    $transitions = @($detail.StateTransitions | ForEach-Object { New-Record 'transition' $_.ID $_.Name (Get-Aliases $_) $_ })
                }
                foreach ($state in $entry.states) { $decisions.Add((Add-Decision 'state' $state $states $vault $resolved $entry.name $decision.item.action)) }
                foreach ($transition in $entry.transitions) {
                    $decisions.Add((Add-Decision 'transition' $transition $transitions $vault $resolved $entry.name $decision.item.action))
                }
                if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('entryTransition')) {
                    $decisions.Add((Add-EntryTransitionDecision $entry.entryTransition $states $transitions $vault $resolved $entry.name $decision.item.action))
                }
            }
        }
    }
    foreach ($entry in $blueprint.objectTypes) {
        $typeName = Normalize-BridgeName ([string]$entry.name)
        $typeDecision = @($decisions | Where-Object { $_.item.kind -ceq 'objectType' -and $_.item.key -ceq $typeName })
        if ($typeDecision.Count -ne 1) { continue }
        foreach ($association in (Add-ImplicitClassAssociationDecisions $entry $typeDecision[0] $resolved)) {
            $decisions.Add($association)
        }
    }
    $securityChanges = $null
    if ($hasSecurityChanges) {
        $securityChanges = Add-SecurityChanges $blueprint.usersAndGroups $inventory
        $result.securityChanges = $securityChanges
        if (@($result.errors | Where-Object { $_.code -in @('E_MEMBER_NOT_FOUND', 'E_USER_GROUP_AMBIGUOUS') }).Count -gt 0) {
            Finish-Result
        }
    }
    $fingerprint = Get-Fingerprint $vault $inventory $decisions
    $summary = [ordered]@{
        create = @($result.items | Where-Object { $_.action -ceq 'create' }).Count
        reuse = @($result.items | Where-Object { $_.action -ceq 'reuse' }).Count
        implicit = @($result.items | Where-Object { $_.action -ceq 'implicit' }).Count
        conflict = @($result.items | Where-Object { $_.action -ceq 'refuse' }).Count
    }
    if ((Get-FileHash -LiteralPath $resolvedPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $checksum) {
        Add-Error 'E_PLAN_STALE' 'Blueprint changed while the plan was being prepared.' 'blueprint'
        Finish-Result
    }
    if ($storedPlan) {
        $result.errors.Clear()
        $result.planId = [string]$storedPlan.planId
        $result.fingerprint = $fingerprint
        $result.storedFingerprint = [string]$storedPlan.fingerprint
        $result.planPath = [IO.Path]::GetFullPath($planFile)
        $result.summary = $summary
        if ($fingerprint -cne $storedPlan.fingerprint) { Add-Error 'E_PLAN_STALE' 'Vault fingerprint changed.' 'fingerprint' }
        $currentItems = ConvertTo-Json -InputObject @($result.items) -Depth 100 -Compress
        $storedItems = ConvertTo-Json -InputObject @($storedPlan.items) -Depth 100 -Compress
        if ($null -ne $securityChanges) {
            $currentSecurityChanges = ConvertTo-Json -InputObject $securityChanges -Depth 100 -Compress
            $storedSecurityChanges = if ($storedPlan.Contains('securityChanges')) {
                ConvertTo-Json -InputObject $storedPlan.securityChanges -Depth 100 -Compress
            } else { '' }
            if ($currentSecurityChanges -cne $storedSecurityChanges) {
                Add-Error 'E_PLAN_STALE' 'SECURITY CHANGES decisions changed.' 'securityChanges'
            }
        }
        if ($currentItems -cne $storedItems -or [bool]$storedPlan.designApproved -ne [bool]$blueprint.approval.design -or
            $storedPlan.summary.create -ne $summary.create -or $storedPlan.summary.reuse -ne $summary.reuse -or
            $storedPlan.summary.implicit -ne $summary.implicit -or $storedPlan.summary.conflict -ne $summary.conflict) {
            Add-Error 'E_PLAN_STALE' 'Plan decisions or design approval changed.' 'plan'
        }
        Finish-Result
    }
    $planId = [guid]::NewGuid().ToString()
    $plan = [ordered]@{
        planId = $planId; createdAt = [DateTime]::UtcNow.ToString('o')
        blueprintPath = $resolvedPath; blueprintSha256 = $checksum
        target = [ordered]@{ vaultName = $vault.Name; vaultGuid = $vault.GetGUID() }
        fingerprint = $fingerprint; metadataVersion = $vault.GetMetadataStructureVersionID()
        summary = $summary; items = @($result.items); designApproved = [bool]$blueprint.approval.design
        planApproval = [ordered]@{ status = 'pending' }
    }
    if ($null -ne $securityChanges) { $plan.securityChanges = $securityChanges }
    [void](New-Item -ItemType Directory -Path $planDirectory -Force)
    $planPath = [IO.Path]::GetFullPath((Join-Path $planDirectory "$planId.json"))
    $plan | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $planPath -Encoding utf8NoBOM
    $result.planId = $planId
    $result.summary = $summary
    $result.fingerprint = $fingerprint
    $result.planPath = $planPath
    if ($null -ne $securityChanges) { $result.securityChanges = $securityChanges }
} catch {
    $code = $_.Exception.Data['Code']
    if (-not $code) { $code = 'E_API' }
    Add-Error $code $_.Exception.Message 'plan'
}
Finish-Result
