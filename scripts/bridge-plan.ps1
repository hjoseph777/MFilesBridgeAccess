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
    $Message = [regex]::Replace($Message, '(?is)<bin\b[^>]*>.*?(?:</bin\s*>|$)', '')
    $Message = [regex]::Replace($Message, '\s+', ' ').Trim()
    $Message = $Message.Substring(0, [Math]::Min(400, $Message.Length))
    $result.errors.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

function Add-Warning([string]$Code, [string]$Message, [string]$Where) {
    $result.warnings.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

function Assert-FailedCheckerErrors($Check) {
    if (-not $Check.Contains('errors') -or $Check.errors -isnot [array] -or $Check.errors.Count -eq 0) {
        throw 'Blueprint checker failed without a valid error list.'
    }
    foreach ($item in $Check.errors) {
        if ($item -isnot [System.Collections.IDictionary] -or
            $item.code -isnot [string] -or [string]::IsNullOrWhiteSpace($item.code) -or
            $item.message -isnot [string] -or [string]::IsNullOrWhiteSpace($item.message) -or
            $item.where -isnot [string]) {
            throw 'Blueprint checker returned an invalid error.'
        }
    }
}

function Get-SecurityChangeDisplayLines($SecurityChanges, [bool]$IncludeTemporaryValues) {
    $lines = [System.Collections.Generic.List[string]]::new()
    $people = @($SecurityChanges.items | Where-Object { $_.kind -ceq 'personProvisioning' })
    if ($people.Count -eq 0) { return @() }
    if ($IncludeTemporaryValues -and @($people | Where-Object { $_.loginAction -ceq 'create' }).Count -gt 0) {
        $lines.Add('Demo-only convention. Not intended for production use.')
    }
    foreach ($person in $people) {
        $loginAction = [string]$person.loginAction
        $vaultUserAction = [string]$person.vaultUserAction
        if ($loginAction.Length -gt 0) { $loginAction = $loginAction.Substring(0, 1).ToUpperInvariant() + $loginAction.Substring(1) }
        if ($vaultUserAction.Length -gt 0) { $vaultUserAction = $vaultUserAction.Substring(0, 1).ToUpperInvariant() + $vaultUserAction.Substring(1) }
        $loginLine = if ($person.loginAction -ceq 'skip') {
            "Login: $($person.loginName) - Skip (login exists, password not changed)"
        } else {
            "Login: $($person.loginName) - $loginAction"
        }
        $lines.Add("Person: $($person.name)")
        $lines.Add($loginLine)
        $lines.Add("Vault user: $($person.vaultUserName) - $vaultUserAction; association: $($person.association)")
        $memberships = @($SecurityChanges.items | Where-Object {
            $_.kind -ceq 'userGroupMember' -and
            (Test-BridgeNameEqual ([string]$_.name) ([string]$person.name) -IgnoreCase)
        })
        if ($memberships.Count -eq 0) {
            $lines.Add('Memberships: none planned')
        } else {
            $membershipText = @($memberships | ForEach-Object {
                $action = [string]$_.action
                if ($action.Length -gt 0) { $action = $action.Substring(0, 1).ToUpperInvariant() + $action.Substring(1) }
                "$($_.group) - $action; Rollback: $($_.rollback)"
            })
            $lines.Add("Memberships: $($membershipText -join '; ')")
        }
        if ($IncludeTemporaryValues -and $person.loginAction -ceq 'create') {
            $lines.Add("Temporary value: $($person.loginName)")
        }
        $lines.Add("Rollback: $($person.loginRollback) - login")
        $lines.Add("Rollback: $($person.vaultUserRollback) - vault user")
    }
    $lines.Add('Review the SECURITY CHANGES above. Select Allow to continue to the required console approval, or Decline to make no changes.')
    return @($lines)
}

function Get-D60DisplayResult {
    $displayResult = [ordered]@{}
    foreach ($key in $result.Keys) { $displayResult[$key] = $result[$key] }
    if (-not $result.Contains('securityChanges')) { return $displayResult }

    $displaySecurityChanges = [ordered]@{}
    foreach ($key in $result.securityChanges.Keys) {
        if ($key -cne 'items') { $displaySecurityChanges[$key] = $result.securityChanges[$key] }
    }
    $displayItems = [System.Collections.Generic.List[object]]::new()
    foreach ($item in $result.securityChanges.items) {
        $displayItem = [ordered]@{}
        foreach ($key in $item.Keys) { $displayItem[$key] = $item[$key] }
        if ($result.ok -and $item.kind -ceq 'personProvisioning' -and $item.loginAction -ceq 'create') {
            $displayItem.temporaryValue = [string]$item.loginName
        }
        $displayItems.Add($displayItem)
    }
    $displaySecurityChanges.items = @($displayItems)
    if ($result.ok -and @($displayItems | Where-Object {
        $_.kind -ceq 'personProvisioning' -and $_.loginAction -ceq 'create'
    }).Count -gt 0) {
        $displaySecurityChanges.demoOnlyConvention = 'Demo-only convention. Not intended for production use.'
    }
    if (@($displayItems | Where-Object { $_.kind -ceq 'personProvisioning' }).Count -gt 0) {
        $displaySecurityChanges.decision = 'Review the SECURITY CHANGES above. Select Allow to continue to the required console approval, or Decline to make no changes.'
    }
    $displayResult.securityChanges = $displaySecurityChanges
    return $displayResult
}

function Finish-Result {
    $result.ok = $result.errors.Count -eq 0
    if ($Json) {
        (Get-D60DisplayResult) | ConvertTo-Json -Depth 100 -Compress
    } else {
        foreach ($field in @('command', 'ok', 'bridgeVersion', 'blueprintVersion', 'vault', 'startedAt', 'auditFolder', 'planId', 'fingerprint', 'planPath')) {
            if ($result.Contains($field)) { Write-Output ("{0}: {1}" -f $field, $result[$field]) }
        }
        if ($result.Contains('summary')) {
            Write-Output ("summary: create={0}, reuse={1}, implicit={2}, conflict={3}" -f $result.summary.create, $result.summary.reuse, $result.summary.implicit, $result.summary.conflict)
        }
        if ($result.Contains('securityChanges')) {
            Write-Output 'SECURITY CHANGES'
            Write-Output ("Groups: SKIP {0}, CREATE {1}" -f $result.securityChanges.summary.groups.skip, $result.securityChanges.summary.groups.create)
            Write-Output ("Memberships: ADD {0}, REMOVE {1}, RETAIN {2}" -f
                $result.securityChanges.summary.memberships.add, $result.securityChanges.summary.memberships.remove, $result.securityChanges.summary.memberships.retain)
            if ($result.securityChanges.summary.loginAccounts.Contains('skip')) {
                Write-Output ("Login accounts: CREATE {0}, SKIP {1}" -f $result.securityChanges.summary.loginAccounts.create, $result.securityChanges.summary.loginAccounts.skip)
            } else {
                Write-Output ("Login accounts: REUSE {0}, CREATE {1}" -f $result.securityChanges.summary.loginAccounts.reuse, $result.securityChanges.summary.loginAccounts.create)
            }
            if ($result.securityChanges.summary.vaultUsers.Contains('skip')) {
                Write-Output ("Vault users: SKIP {0}, CREATE {1}" -f $result.securityChanges.summary.vaultUsers.skip, $result.securityChanges.summary.vaultUsers.create)
            } else {
                Write-Output ("Vault users: REUSE {0}, CREATE {1}" -f $result.securityChanges.summary.vaultUsers.reuse, $result.securityChanges.summary.vaultUsers.create)
            }
            foreach ($line in (Get-SecurityChangeDisplayLines $result.securityChanges ($result.ok))) { Write-Output $line }
        }
        foreach ($item in $result.items) {
            $id = if ($item.Contains('vaultId')) { $item.vaultId } else { '' }
            $rollback = if ($item.Contains('rollback')) { "; Rollback: $($item.rollback)" } else { '' }
            Write-Output ("item: kind={0}; key={1}; name={2}; alias={3}; action={4}; reason={5}; vaultId={6}{7}" -f
                $item.kind, $item.key, $item.name, $item.alias, $item.action, $item.reason, $id, $rollback)
            foreach ($permission in @($item.permissions | Where-Object { $null -ne $_ })) {
                Write-Output ("permission: item={0}; group={1}; read={2}; edit={3}; delete={4}; changePermissions={5}" -f
                    $item.key, $permission.group, $permission.read, $permission.edit, $permission.delete, $permission.changePermissions)
            }
            foreach ($notification in @($item.notificationActions | Where-Object { $null -ne $_ })) {
                $recipients = @($notification.recipients | ForEach-Object { $_.name }) -join ', '
                Write-Output ("notification: state={0}; subject={1}; message={2}; recipients={3}" -f
                    $item.key, $notification.subject, $notification.message, $recipients)
            }
            if ($item.Contains('setPermissions') -and $null -ne $item.setPermissions) {
                foreach ($permission in @($item.setPermissions.permissions | Where-Object { $null -ne $_ })) {
                    Write-Output ("setPermissions: state={0}; group={1}; read={2}; edit={3}; delete={4}; changePermissions={5}; discardAutomaticPermissions={6}" -f
                        $item.key, $permission.group, $permission.read, $permission.edit, $permission.delete,
                        $permission.changePermissions, $item.setPermissions.discardAutomaticPermissions)
                }
            }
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

function Add-DetachedUserWarnings($Users) {
    $seen = [System.Collections.Generic.HashSet[int]]::new()
    foreach ($user in @($Users | Where-Object detached -EQ $true | Sort-Object id)) {
        if ($seen.Count -ge 10) { break }
        $id = 0
        if (-not [int]::TryParse([string]$user.id, [ref]$id) -or $id -le 0) {
            throw 'Detached vault-user identity is missing or invalid.'
        }
        if ($seen.Add($id)) {
            Add-Warning 'W_DETACHED_USER_PRESENT' ("a detached vault user (ID {0}) has no login and is not a person match." -f $id) 'securityChanges'
        }
    }
}

function Get-Inventory($Vault, [bool]$IncludeSecurity = $false, $Server = $null, [bool]$IncludeProvisioning = $false) {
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
        $userPairs = if ($IncludeProvisioning) {
            foreach ($state in @(Get-BridgeUserInventory $Vault.UserOperations)) {
                [pscustomobject]@{ Key = $state.id; Name = $state.name; state = $state }
            }
        } else { $Vault.UserOperations.GetUserList() }
        foreach ($pair in $userPairs) {
            $user = New-Record 'user' ([int]$pair.Key) ([string]$pair.Name) @() $null
            if ($IncludeProvisioning) {
                $user | Add-Member -NotePropertyName loginName -NotePropertyValue $pair.state.loginName
                $user | Add-Member -NotePropertyName disabled -NotePropertyValue $pair.state.disabled
                if ($pair.state.detached -eq $true) {
                    $user | Add-Member -NotePropertyName association -NotePropertyValue $null
                    $user | Add-Member -NotePropertyName detached -NotePropertyValue $true
                }
            }
            $inventory.user.Add($user)
        }
        if ($IncludeProvisioning) { Add-DetachedUserWarnings $inventory.user }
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
    if ($IncludeProvisioning) {
        if ($null -eq $Server) { throw 'Server inventory is required for user provisioning planning.' }
        $inventory.loginAccount = [System.Collections.Generic.List[object]]::new()
        foreach ($loginAccount in $Server.LoginAccountOperations.GetLoginAccounts()) {
            if ($loginAccount.Enabled -isnot [bool]) { throw 'Login enabled state is unknown.' }
            $inventory.loginAccount.Add([pscustomobject]@{
                kind = 'loginAccount'; name = [string]$loginAccount.AccountName
                fullName = [string]$loginAccount.FullName
                disabled = -not $loginAccount.Enabled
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

# State aliases of every workflow in the vault (state aliases are vault-wide, not per workflow).
function Get-VaultStateAliases($Vault, $Inventory) {
    return @(foreach ($workflow in @($Inventory.workflow)) {
        foreach ($state in @((Get-WorkflowDetail $Vault $workflow).States)) {
            foreach ($alias in @(Get-Aliases $state)) {
                [pscustomobject]@{ alias = [string]$alias; workflowId = [int]$workflow.id; stateId = [int]$state.ID }
            }
        }
    })
}

# A state to create must not take an alias that any existing state in the vault already has.
function Test-StateAliasConflict($Decision, $StateAliases) {
    if ($Decision.item.action -cne 'create' -or -not $Decision.item.alias) { return }
    $hits = @($StateAliases | Where-Object { Test-BridgeNameEqual ([string]$_.alias) ([string]$Decision.item.alias) -IgnoreCase })
    if ($hits.Count -eq 0) { return }
    $reason = "State alias '$($Decision.item.alias)' is already used by state $($hits[0].stateId) in workflow $($hits[0].workflowId)."
    $Decision.item.action = 'refuse'
    $Decision.item.reason = $reason
    Add-Error 'E_DUPLICATE' $reason "state.$($Decision.item.key)"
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
        if ($decision.item.Contains('notificationActions')) {
            $records.Add((ConvertTo-Json -InputObject ([ordered]@{
                category = 'workflow-notification'
                key = [string]$decision.item.key
                actions = @($decision.item.notificationActions)
            }) -Depth 20 -Compress))
        }
        if ($decision.item.Contains('setPermissions')) {
            $records.Add((ConvertTo-Json -InputObject ([ordered]@{
                category = 'workflow-set-permissions'
                key = [string]$decision.item.key
                action = $decision.item.setPermissions
            }) -Depth 20 -Compress))
        }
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
    # Step 17k: existing view names are part of the vault state a view plan is bound to.
    if ($createKinds.ContainsKey('view') -and $null -ne $script:viewInventory) {
        foreach ($view in @($script:viewInventory)) {
            $records.Add((ConvertTo-Json -InputObject ([ordered]@{ category = 'view-inventory'; vaultId = $view.id; name = (Normalize-BridgeName ([string]$view.name)) }) -Compress))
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

function Add-PeopleToProvision($PeopleToProvision, $Inventory) {
    $items = [System.Collections.Generic.List[object]]::new()
    $peopleByName = @{}
    $loginOwners = @{}
    if ($null -eq $PeopleToProvision) { $PeopleToProvision = @() }
    if ($PeopleToProvision -isnot [array]) {
        Add-Error 'E_SCHEMA' 'peopleToProvision must be an array.' 'peopleToProvision'
        return [ordered]@{
            items = @(); peopleByName = @{}
            summary = [ordered]@{
                loginAccounts = [ordered]@{ reuse = 0; create = 0 }
                vaultUsers = [ordered]@{ skip = 0; create = 0 }
            }
        }
    }
    foreach ($declaration in $PeopleToProvision) {
        if ($declaration -isnot [System.Collections.IDictionary] -or
            $declaration.Count -ne 1 -or -not $declaration.Contains('name') -or
            $declaration['name'] -isnot [string] -or
            [string]::IsNullOrWhiteSpace([string]$declaration['name'])) {
            Add-Error 'E_SCHEMA' 'Each peopleToProvision entry must contain only a nonempty person name.' 'peopleToProvision'
            continue
        }
        $personName = Normalize-BridgeName ([string]$declaration['name'])
        $nameParts = @($personName -split '\s+' | Where-Object { $_ -ne '' })
        $loginName = if ($nameParts.Count -ge 2) {
            ("{0}{1}" -f $nameParts[0].Substring(0, 1), $nameParts[-1].Substring(0, 1)).ToLowerInvariant()
        } else { '' }
        if ([string]::IsNullOrWhiteSpace($loginName) -or
            -not [regex]::IsMatch($loginName, '\A\p{L}{2}\z')) {
            Add-Error 'E_LOGIN_IDENTIFIER_INVALID' 'The D60 login identifier is empty or contains characters other than two initials.' "peopleToProvision.$personName"
            continue
        }
        $person = [ordered]@{
            kind = 'personProvisioning'; key = $personName; name = $personName
            loginName = $loginName; loginAction = 'refuse'; loginReason = ''
            loginRollback = 'not applicable (plan refused)'
            vaultUserName = $personName; vaultUserAction = 'refuse'; vaultUserReason = ''
            vaultUserRollback = 'not applicable (plan refused)'
            association = 'not planned'
        }
        if ($loginOwners.ContainsKey($loginName)) {
            $loginOwners[$loginName].Add($person)
        } else {
            $loginOwners[$loginName] = [System.Collections.Generic.List[object]]::new()
            $loginOwners[$loginName].Add($person)
        }
        $peopleByName[(Get-BridgeNameKey $personName)] = $person
    }
    foreach ($loginName in @($loginOwners.Keys)) {
        if ($loginOwners[$loginName].Count -gt 1) {
            $collisionNames = @($loginOwners[$loginName] | ForEach-Object { $_.name })
            Add-Error 'E_PERSON_INITIALS_COLLISION' "People $($collisionNames -join ', ') calculate to the same login identifier '$loginName'." 'peopleToProvision'
        }
    }
    foreach ($person in @($peopleByName.Values)) {
        if ($loginOwners[$person.loginName].Count -gt 1) {
            $person.loginReason = 'Calculated login identifier collides with another declared person.'
            $person.vaultUserReason = 'Provisioning is refused because the login identifier is ambiguous.'
        } else {
            $loginMatches = @($Inventory.loginAccount | Where-Object {
                [string]::Equals([string]$_.name, [string]$person.loginName, [StringComparison]::OrdinalIgnoreCase)
            })
            $fullNameMatches = @($Inventory.loginAccount | Where-Object {
                $_.PSObject.Properties['fullName'] -and
                -not [string]::IsNullOrWhiteSpace([string]$_.fullName) -and
                (Test-BridgeNameEqual ([string]$_.fullName) ([string]$person.name) -IgnoreCase)
            })
            $differentAccountMatches = @($fullNameMatches | Where-Object {
                -not [string]::Equals([string]$_.name, [string]$person.loginName, [StringComparison]::OrdinalIgnoreCase)
            })
            if ($differentAccountMatches.Count -gt 0) {
                $accountNames = @($differentAccountMatches | ForEach-Object { [string]$_.name } | Select-Object -Unique)
                $person.loginReason = "Full name '$($person.name)' already exists under server login account name(s) '$($accountNames -join ', ')', not '$($person.loginName)'."
                $person.vaultUserReason = 'Vault-user planning is refused because the login name conflicts with the existing full-name match.'
                Add-Error 'E_LOGIN_NAME_CONFLICT' $person.loginReason "peopleToProvision.$($person.name)"
            } elseif ($loginMatches.Count -gt 1) {
                $person.loginReason = "More than one server login account matches '$($person.loginName)'."
                $person.vaultUserReason = 'Vault-user planning requires a unique server login.'
                Add-Error 'E_LOGIN_AMBIGUOUS' $person.loginReason "peopleToProvision.$($person.name)"
            } else {
                if ($loginMatches.Count -eq 1) {
                    $existingLogin = $loginMatches[0]
                    if ($existingLogin.PSObject.Properties['fullName'] -and
                        -not [string]::IsNullOrWhiteSpace([string]$existingLogin.fullName) -and
                        -not (Test-BridgeNameEqual ([string]$existingLogin.fullName) ([string]$person.name) -IgnoreCase)) {
                        $person.loginReason = "Calculated login '$($person.loginName)' belongs to full name '$($existingLogin.fullName)', not '$($person.name)'."
                        $person.vaultUserReason = 'Vault-user planning is refused because the login name conflicts with a different full name.'
                        Add-Error 'E_LOGIN_NAME_CONFLICT' $person.loginReason "peopleToProvision.$($person.name)"
                    } else {
                        $person.loginAction = 'skip'
                        if ($existingLogin.disabled -eq $true) {
                            Add-Warning 'W_EXISTING_DISABLED' 'Existing login is disabled; the bridge does not re-enable it.' 'securityChanges'
                        }
                        $person.loginReason = 'Case-insensitive server login account match; existing login will not be changed.'
                        $person.loginRollback = 'no (not created by the bridge)'
                    }
                } else {
                    $person.loginAction = 'create'
                    $person.loginReason = 'No server login account matches the calculated identifier or full name.'
                    $person.loginRollback = 'yes (bridge will create it)'
                }
                if ($person.loginAction -in @('create', 'skip')) {
                    $person.association = [string]$person.loginName
                    $nameMatches = @($Inventory.user | Where-Object {
                        Test-BridgeNameEqual ([string]$_.name) ([string]$person.name) -IgnoreCase
                    })
                    if (@($nameMatches | Where-Object detached -EQ $true).Count -gt 0) {
                        $person.vaultUserReason = 'A detached vault user has this person name; create must not duplicate it.'
                        Add-Error 'E_VAULT_USER_NAME_CONFLICT' $person.vaultUserReason "peopleToProvision.$($person.name)"
                    } elseif ($nameMatches.Count -gt 1) {
                        $person.vaultUserReason = "More than one vault user matches '$($person.name)'."
                        Add-Error 'E_VAULT_USER_AMBIGUOUS' $person.vaultUserReason "peopleToProvision.$($person.name)"
                    } elseif ($nameMatches.Count -eq 1) {
                        $existingUser = $nameMatches[0]
                        if (-not (Test-BridgeNameEqual ([string]$existingUser.name) ([string]$person.name))) {
                            $person.vaultUserReason = "Existing vault-user name '$($existingUser.name)' differs only in case from '$($person.name)'."
                            Add-Error 'E_DIFFERS' $person.vaultUserReason "peopleToProvision.$($person.name)"
                        } elseif (-not $existingUser.PSObject.Properties['loginName'] -or
                            [string]::IsNullOrWhiteSpace([string]$existingUser.loginName)) {
                            $person.vaultUserReason = 'Existing vault-user login association could not be resolved.'
                            Add-Error 'E_API' $person.vaultUserReason "peopleToProvision.$($person.name)"
                        } elseif ([string]::Equals([string]$existingUser.loginName, [string]$person.loginName, [StringComparison]::OrdinalIgnoreCase)) {
                            $person.vaultUserAction = 'skip'
                            if ($existingUser.disabled -eq $true) {
                                Add-Warning 'W_EXISTING_DISABLED' 'Existing vault user is disabled; the bridge does not re-enable it.' 'securityChanges'
                            }
                            $person.vaultUserReason = 'Exact vault-user name and login association already exist.'
                            $person.vaultUserId = [int]$existingUser.id
                            $person.vaultUserRollback = 'no (not created by the bridge)'
                        } else {
                            $person.vaultUserReason = "Existing vault user is associated with '$($existingUser.loginName)'; updating the association is deferred."
                            Add-Error 'E_USER_UPDATE_DEFERRED' $person.vaultUserReason "peopleToProvision.$($person.name)"
                        }
                    } else {
                        $loginUserMatches = @($Inventory.user | Where-Object {
                            -not (Test-BridgeDetachedUser $_) -and $_.PSObject.Properties['loginName'] -and
                            [string]::Equals([string]$_.loginName, [string]$person.loginName, [StringComparison]::OrdinalIgnoreCase)
                        })
                        if ($loginUserMatches.Count -gt 0) {
                            $person.vaultUserReason = "The login '$($person.loginName)' is already associated with another vault user."
                            Add-Error 'E_USER_LOGIN_CONFLICT' $person.vaultUserReason "peopleToProvision.$($person.name)"
                        } else {
                            $person.vaultUserAction = 'create'
                            $person.vaultUserReason = 'No existing vault user matches this person.'
                            $person.vaultUserRollback = 'yes (bridge will create it)'
                        }
                    }
                }
                if ($person.vaultUserAction -notin @('create', 'skip')) { $person.association = 'not planned' }
            }
        }
        $person.action = if ($person.loginAction -in @('create', 'skip') -and $person.vaultUserAction -in @('create', 'skip')) { 'plan' } else { 'refuse' }
        $person.reason = "login=$($person.loginAction); vaultUser=$($person.vaultUserAction); association=$($person.association)"
        $items.Add($person)
        $result.items.Add($person)
    }
    return [ordered]@{
        items = @($items)
        peopleByName = $peopleByName
        summary = [ordered]@{
            loginAccounts = [ordered]@{
                create = @($items | Where-Object { $_.loginAction -ceq 'create' }).Count
                skip = @($items | Where-Object { $_.loginAction -ceq 'skip' }).Count
            }
            vaultUsers = [ordered]@{
                skip = @($items | Where-Object { $_.vaultUserAction -ceq 'skip' }).Count
                create = @($items | Where-Object { $_.vaultUserAction -ceq 'create' }).Count
            }
        }
    }
}

function Add-SecurityChanges($Declarations, $Inventory, $PeopleByName = @{}) {
    $securityItems = [System.Collections.Generic.List[object]]::new()
    $unresolvedMembers = [System.Collections.Generic.List[string]]::new()
    if ($null -eq $Declarations) { $Declarations = @() }
    if ($Declarations -isnot [array]) {
        Add-Error 'E_SCHEMA' 'usersAndGroups must be an array.' 'usersAndGroups'
        return [ordered]@{
            title = 'SECURITY CHANGES'
            summary = [ordered]@{
                loginAccounts = [ordered]@{ reuse = 0; create = 0 }
                vaultUsers = [ordered]@{ reuse = 0; create = 0 }
                groups = [ordered]@{ reuse = 0; skip = 0; create = 0 }
                memberships = [ordered]@{ reuse = 0; create = 0; add = 0; remove = 0; retain = 0 }
            }
            items = @()
        }
    }
    foreach ($declaration in $Declarations) {
        if ($declaration -isnot [System.Collections.IDictionary] -or
            -not $declaration.Contains('group') -or $declaration['group'] -isnot [string] -or
            -not $declaration.Contains('members') -or $declaration['members'] -isnot [array]) {
            Add-Error 'E_SCHEMA' 'Each usersAndGroups entry must have a group name and members array.' 'usersAndGroups'
            continue
        }
        if ($declaration.Contains('membersComplete') -and $declaration['membersComplete'] -isnot [bool]) {
            Add-Error 'E_SCHEMA' 'membersComplete must be a Boolean when supplied.' 'usersAndGroups.membersComplete'
            continue
        }
        if ($declaration.Contains('mode') -and ($declaration.mode -cne 'reuse' -or
            $declaration.members.Count -ne 0 -or $declaration.Contains('membersComplete'))) {
            Add-Error 'E_UNSUPPORTED' 'A reuse-only group cannot declare or reconcile members.' 'usersAndGroups'
            continue
        }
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
                $groupAction = 'skip'
                $groupReason = 'Exact group name match.'
            }
        } else {
            if ($declaration.Contains('mode') -and $declaration.mode -ceq 'reuse') {
                $groupAction = 'refuse'
                $groupReason = "Reuse-only group '$groupName' does not exist."
                Add-Error 'E_MISSING_DEPENDENCY' $groupReason "usersAndGroups.$groupName"
            } else {
                $groupAction = 'create'
                $groupReason = 'No existing group name match.'
            }
        }
        $groupItem = [ordered]@{
            kind = 'userGroup'; key = $groupName; name = $groupName
            action = $groupAction; reason = $groupReason
            rollback = if ($groupAction -ceq 'create') { 'yes (bridge will create it)' }
                elseif ($groupAction -ceq 'skip') { 'no (not created by the bridge)' }
                else { 'not applicable (plan refused)' }
        }
        if ($null -ne $groupRecord) { $groupItem.vaultId = [int]$groupRecord.id }
        $result.items.Add($groupItem)
        $securityItems.Add($groupItem)
        $declaredMemberIds = [System.Collections.Generic.HashSet[int]]::new()

        foreach ($memberNameValue in $declaration.members) {
            if ($memberNameValue -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$memberNameValue)) {
                Add-Error 'E_SCHEMA' 'Each member must be a nonempty user name.' "usersAndGroups.$groupName.members"
                continue
            }
            $memberName = Normalize-BridgeName ([string]$memberNameValue)
            $personKey = Get-BridgeNameKey $memberName
            $personRecord = if ($PeopleByName.ContainsKey($personKey)) { $PeopleByName[$personKey] } else { $null }
            if ($null -ne $personRecord -and
                -not (Test-BridgeNameEqual ([string]$personRecord.name) $memberName)) {
                $unresolvedMembers.Add("'$memberName' (person name differs only in case)")
                continue
            }
            $memberRecord = $null
            if ($null -ne $personRecord -and $personRecord.vaultUserAction -ceq 'skip') {
                $personUsers = @($Inventory.user | Where-Object { [int]$_.id -eq [int]$personRecord.vaultUserId })
                if ($personUsers.Count -eq 1) { $memberRecord = $personUsers[0] }
            } elseif ($null -eq $personRecord) {
                $memberCandidates = @($Inventory.user | Where-Object {
                    -not (Test-BridgeDetachedUser $_) -and (Test-BridgeNameEqual ([string]$_.name) $memberName)
                })
                if ($memberCandidates.Count -eq 1) {
                    $memberRecord = $memberCandidates[0]
                } else {
                    $reason = if ($memberCandidates.Count -eq 0) { 'no exact name match' } else { 'ambiguous exact name match' }
                    $unresolvedMembers.Add("'$memberName' ($reason)")
                    continue
                }
            }
            if ($null -ne $personRecord -and $personRecord.vaultUserAction -notin @('create', 'skip')) {
                $memberAction = 'refuse'
                $memberReason = 'Person provisioning did not resolve to an executable vault-user disposition.'
            } else {
                if ($null -ne $memberRecord) { [void]$declaredMemberIds.Add([int]$memberRecord.id) }
                $alreadyMember = $null -ne $groupRecord -and $null -ne $memberRecord -and
                    [int]$memberRecord.id -in @($groupRecord.memberIds)
                $memberAction = if ($groupAction -ceq 'refuse') { 'refuse' } elseif ($alreadyMember) { 'retain' } else { 'add' }
                $memberReason = if ($groupAction -ceq 'refuse') {
                    'Group resolution failed.'
                } elseif ($alreadyMember) {
                    'User is already a member of this group.'
                } elseif ($null -ne $personRecord -and $personRecord.vaultUserAction -ceq 'create') {
                    'Provisioned vault user is planned for addition to this group.'
                } else {
                    'Existing vault user is not yet a member of this group.'
                }
            }
            if ($null -ne $memberRecord) {
                $memberItem = [ordered]@{
                    kind = 'userGroupMember'; key = "$groupName/$memberName"; name = $memberName
                    group = $groupName; action = $memberAction; reason = $memberReason
                    rollback = if ($memberAction -ceq 'add') { 'yes (bridge will create it)' }
                        elseif ($memberAction -ceq 'remove') { 'yes (restore prior membership)' }
                        elseif ($memberAction -ceq 'retain') { 'no (not created by the bridge)' }
                        else { 'not applicable (plan refused)' }
                    memberVaultId = [int]$memberRecord.id
                    before = [bool]$alreadyMember
                    after = ($groupAction -cne 'refuse' -and $memberAction -cne 'refuse')
                }
            } else {
                $memberItem = [ordered]@{
                    kind = 'userGroupMember'; key = "$groupName/$memberName"; name = $memberName
                    group = $groupName; action = $memberAction; reason = $memberReason
                    rollback = if ($memberAction -ceq 'add') { 'yes (bridge will create it)' }
                        elseif ($memberAction -ceq 'remove') { 'yes (restore prior membership)' }
                        elseif ($memberAction -ceq 'retain') { 'no (not created by the bridge)' }
                        else { 'not applicable (plan refused)' }
                    before = $false
                    after = ($groupAction -cne 'refuse' -and $memberAction -cne 'refuse')
                    memberPersonName = [string]$personRecord.name
                }
            }
            if ($null -ne $groupRecord) { $memberItem.groupVaultId = [int]$groupRecord.id }
            $result.items.Add($memberItem)
            $securityItems.Add($memberItem)
        }
        if ($null -ne $groupRecord -and $groupAction -ceq 'skip' -and
            $declaration.Contains('membersComplete') -and [bool]$declaration.membersComplete) {
            if ($groupRecord.memberIds -isnot [array]) {
                Add-Error 'E_API' "Existing member names for group '$groupName' could not be resolved." "usersAndGroups.$groupName.members"
                continue
            }
            foreach ($existingMemberIdValue in $groupRecord.memberIds) {
                $existingMemberId = [int]$existingMemberIdValue
                if ($declaredMemberIds.Contains($existingMemberId)) { continue }
                $existingMemberCandidates = @($Inventory.user | Where-Object { [int]$_.id -eq $existingMemberId })
                if ($existingMemberCandidates.Count -ne 1) {
                    Add-Error 'E_API' "Existing member name could not be resolved for group '$groupName'." "usersAndGroups.$groupName.members"
                    continue
                }
                $existingMember = $existingMemberCandidates[0]
                $memberItem = [ordered]@{
                    kind = 'userGroupMember'; key = "$groupName/$($existingMember.name)"; name = [string]$existingMember.name
                    group = $groupName; action = 'remove'
                    reason = 'Complete member list omits this existing member.'
                    rollback = 'yes (restore prior membership)'
                    memberVaultId = $existingMemberId; groupVaultId = [int]$groupRecord.id
                    before = $true; after = $false
                }
                $result.items.Add($memberItem)
                $securityItems.Add($memberItem)
            }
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
                reuse = @($groups | Where-Object { $_.action -ceq 'skip' }).Count
                skip = @($groups | Where-Object { $_.action -ceq 'skip' }).Count
                create = @($groups | Where-Object { $_.action -ceq 'create' }).Count
            }
            memberships = [ordered]@{
                reuse = @($memberships | Where-Object { $_.action -ceq 'retain' }).Count
                create = @($memberships | Where-Object { $_.action -ceq 'add' }).Count
                add = @($memberships | Where-Object { $_.action -ceq 'add' }).Count
                remove = @($memberships | Where-Object { $_.action -ceq 'remove' }).Count
                retain = @($memberships | Where-Object { $_.action -ceq 'retain' }).Count
            }
        }
        items = @($securityItems)
    }
}

# Step 17l (PRD D52): automatic values and a class name property, only on items this plan creates. The plan item
# carries the type and the increment or the expression with its placeholder names; IDs are resolved at apply time.
function Add-AutomaticValuePlans($Blueprint, $Decisions, $Resolved) {
    foreach ($property in @($Blueprint.propertyDefs)) {
        if ($property -isnot [System.Collections.IDictionary] -or -not $property.Contains('automaticValue')) { continue }
        $name = Normalize-BridgeName ([string]$property.name)
        $decision = @($Decisions | Where-Object { $_.item.kind -ceq 'propertyDef' -and $_.item.key -ceq $name })
        if ($decision.Count -ne 1 -or $decision[0].item.action -cne 'create') {
            Add-Error 'E_UNSUPPORTED' 'An automatic value requires a property created by this plan.' "propertyDef.$name"
            continue
        }
        $automatic = $property.automaticValue
        $planned = [ordered]@{ type = [string]$automatic.type }
        if ([string]$automatic.type -ceq 'autoNumber') {
            $planned.increment = [int]$automatic.increment
        } else {
            $planned.expression = [string]$automatic.expression
            $planned.placeholders = @([regex]::Matches([string]$automatic.expression, '\{([^{}]+)\}') | ForEach-Object { Normalize-BridgeName $_.Groups[1].Value })
            foreach ($placeholder in $planned.placeholders) {
                $key = "propertyDef:$placeholder"
                if ($null -eq $Resolved[$key] -or $Resolved[$key].action -ceq 'refuse') {
                    Add-Error 'E_MISSING_DEPENDENCY' "Placeholder property '$placeholder' cannot be used." "propertyDef.$name.automaticValue"
                }
            }
        }
        $decision[0].item.automaticValue = $planned
    }
    foreach ($class in @($Blueprint.classes)) {
        if ($class -isnot [System.Collections.IDictionary] -or -not $class.Contains('nameProperty')) { continue }
        $name = Normalize-BridgeName ([string]$class.name)
        $decision = @($Decisions | Where-Object { $_.item.kind -ceq 'class' -and $_.item.key -ceq $name })
        $nameProperty = Normalize-BridgeName ([string]$class.nameProperty)
        $propertyKey = "propertyDef:$nameProperty"
        if ($decision.Count -ne 1 -or $decision[0].item.action -cne 'create' -or $null -eq $Resolved[$propertyKey] -or $Resolved[$propertyKey].action -cne 'create') {
            Add-Error 'E_UNSUPPORTED' 'A class name property requires a class and a property created by this plan.' "class.$name"
            continue
        }
        $decision[0].item.nameProperty = $nameProperty
    }
}

# Step 17k (PRD D52): views. Read the vault's views only when the blueprint has views; a view with the same name
# is a conflict (views are never reused). Dependencies: the workflow of each state and the grouping property must
# be usable in this plan. The plan item carries the resolved shape; IDs are resolved at apply time.
function Get-VaultViewList($Vault) {
    return @($Vault.ViewOperations.GetViews(0, $true, 0) | ForEach-Object { [pscustomobject]@{ id = [int]$_.ID; name = [string]$_.Name } })
}

function Add-ViewDecisions($Blueprint, $Vault, $Decisions, $Resolved) {
    $views = @($Blueprint.views | Where-Object { $null -ne $_ })
    if ($views.Count -eq 0) { return }
    $existing = @()
    try { $existing = @(Get-VaultViewList $Vault) }
    catch { Add-Error 'E_API' "Views could not be read: $($_.Exception.Message)" 'views'; return }
    $script:viewInventory = @($existing)
    foreach ($view in $views) {
        $name = Normalize-BridgeName ([string]$view.name)
        $action = 'create'; $reason = 'No view with this name.'; $code = ''
        $matches = @($existing | Where-Object { Test-BridgeNameEqual ([string]$_.name) $name -IgnoreCase })
        if ($matches.Count -gt 0) { $action = 'refuse'; $reason = 'A view with this name already exists; views are never reused.'; $code = 'E_DUPLICATE' }
        $conditions = [System.Collections.Generic.List[object]]::new()
        foreach ($condition in @($view.conditions)) {
            $stateName = Normalize-BridgeName ([string]$condition.state)
            $owner = $null
            $stateRef = ''
            foreach ($workflow in @($Blueprint.workflows)) {
                $states = @(@($workflow.states) | Where-Object { Test-BridgeNameEqual ([string]$_.name) $stateName })
                if ($states.Count -eq 1) { $owner = $workflow; $stateRef = [string]$states[0].id }
            }
            $workflowKey = if ($null -ne $owner) { "workflow:$((Normalize-BridgeName ([string]$owner.name)))" } else { '' }
            if (-not $workflowKey -or $null -eq $Resolved[$workflowKey] -or $Resolved[$workflowKey].action -cne 'create') {
                if ($action -cne 'refuse') { $action = 'refuse'; $reason = "View state '$stateName' needs a workflow created by this plan."; $code = 'E_MISSING_DEPENDENCY' }
                continue
            }
            $operator = [string]$condition.operator
            $conditions.Add([ordered]@{
                workflow = Normalize-BridgeName ([string]$owner.name); state = $stateName; stateRef = $stateRef
                operator = $operator; conditionType = $(if ($operator -ceq '!=') { 2 } else { 1 })
            })
        }
        $groupBy = ''
        if ($view.Contains('groupBy')) {
            $groupBy = Normalize-BridgeName ([string]$view.groupBy)
            $propertyKey = "propertyDef:$groupBy"
            if ($null -eq $Resolved[$propertyKey] -or $Resolved[$propertyKey].action -cne 'create') {
                if ($action -cne 'refuse') { $action = 'refuse'; $reason = "Grouping property '$groupBy' needs a property created by this plan."; $code = 'E_MISSING_DEPENDENCY' }
            }
        }
        $item = [ordered]@{ kind = 'view'; key = $name; name = $name; alias = ''; action = $action; reason = $reason }
        if ($matches.Count -gt 0) { $item.vaultId = [int]$matches[0].id }
        $item.view = [ordered]@{ common = $true; conditions = @($conditions); groupBy = $groupBy }
        $result.items.Add($item)
        if ($code) { Add-Error $code $reason "view.$name" }
        $Decisions.Add([pscustomobject]@{ item = $item; record = $null; candidates = @() })
    }
}

function Add-WorkflowPermissionPlans($Blueprint, $SecurityChanges, $Decisions) {
    foreach ($workflow in $Blueprint.workflows) {
        foreach ($kind in @('state', 'transition')) {
            $children = if ($kind -ceq 'state') { $workflow.states } else { $workflow.transitions }
            foreach ($child in $children) {
                if (-not $child.Contains('permissions')) { continue }
                $key = "$($workflow.name)/$($child.name)"
                $decisionsForChild = @($Decisions | Where-Object { $_.item.kind -ceq $kind -and $_.item.key -ceq $key })
                if ($decisionsForChild.Count -ne 1 -or $decisionsForChild[0].item.action -cne 'create') {
                    Add-Error 'E_UNSUPPORTED' 'Permissions require a child created by this plan.' "$kind.$key"
                    continue
                }
                $planned = [System.Collections.Generic.List[object]]::new()
                foreach ($permission in $child.permissions) {
                    $groupName = Normalize-BridgeName ([string]$permission.group)
                    $groups = @($SecurityChanges.items | Where-Object {
                        $_.kind -ceq 'userGroup' -and $_.action -ceq 'skip' -and
                        (Test-BridgeNameEqual ([string]$_.name) $groupName)
                    })
                    if ($groups.Count -ne 1 -or -not $groups[0].Contains('vaultId') -or [int]$groups[0].vaultId -le 0) {
                        Add-Error 'E_MISSING_DEPENDENCY' "Permission group '$groupName' did not resolve exactly once." "$kind.$key.permissions"
                        continue
                    }
                    $planned.Add([ordered]@{
                        group = $groupName; vaultId = [int]$groups[0].vaultId
                        read = [string]$permission.read; edit = [string]$permission.edit
                        delete = [string]$permission.delete; changePermissions = [string]$permission.changePermissions
                    })
                }
                if ($planned.Count -eq $child.permissions.Count) {
                    $decisionsForChild[0].item.permissions = @($planned)
                }
            }
        }
    }
}

# Step 17g (PRD D52): an automatic transition with one property-value criterion (no function, no trigger).
# The plan item carries the criterion; the property is a blueprint propertyDef resolved by name at apply time.
# Only a transition created by this plan may carry a criterion; a reused one is refused (no comparison).
function Add-WorkflowCriteriaPlans($Blueprint, $Decisions) {
    $conditionTypes = @{ '=' = 1; '!=' = 2; '>' = 3; '<' = 4; '>=' = 5; '<=' = 6 }
    foreach ($workflow in @($Blueprint.workflows)) {
        foreach ($transition in @($workflow.transitions)) {
            if ($transition -isnot [System.Collections.IDictionary] -or -not $transition.Contains('condition') -or
                -not ($transition.Contains('automatic') -and $transition.automatic -eq $true)) { continue }
            $condition = $transition.condition
            if ($condition -isnot [System.Collections.IDictionary] -or $condition.Contains('function') -or $condition.Contains('trigger')) { continue }
            $key = "$($workflow.name)/$($transition.name)"
            $decisionsForChild = @($Decisions | Where-Object { $_.item.kind -ceq 'transition' -and $_.item.key -ceq $key })
            if ($decisionsForChild.Count -ne 1 -or $decisionsForChild[0].item.action -cne 'create') {
                Add-Error 'E_UNSUPPORTED' 'A transition criterion requires a transition created by this plan.' "transition.$key"
                continue
            }
            $propertyName = Normalize-BridgeName ([string]$condition.property)
            $declared = @(@($Blueprint.propertyDefs) | Where-Object {
                $_ -is [System.Collections.IDictionary] -and (Test-BridgeNameEqual ([string]$_.name) $propertyName)
            })
            $operator = [string]$condition.operator
            if ($declared.Count -ne 1 -or [string]$declared[0].dataType -cnotin @('Integer', 'Floating') -or
                -not $conditionTypes.ContainsKey($operator)) {
                Add-Error 'E_MISSING_DEPENDENCY' "Criterion property '$propertyName' is not one declared Integer or Floating property, or the operator is unsupported." "transition.$key.condition"
                continue
            }
            $dataType = [string]$declared[0].dataType
            $value = if ($dataType -ceq 'Integer') { [long]$condition.value } else { [double]$condition.value }
            $decisionsForChild[0].item.condition = [ordered]@{
                property = Normalize-BridgeName ([string]$declared[0].name); operator = $operator
                conditionType = [int]$conditionTypes[$operator]; dataType = $dataType; value = $value
            }
        }
    }
}

# Step 17j (PRD D52): an automatic transition with one days-to date criterion. The plan item carries the
# property, the function (daysTo, data function 6), the operator, its condition type and the Integer value.
# Only a transition created by this plan may carry it.
function Add-WorkflowDateCriteriaPlans($Blueprint, $Decisions) {
    $conditionTypes = @{ '=' = 1; '!=' = 2; '>' = 3; '<' = 4; '>=' = 5; '<=' = 6 }
    foreach ($workflow in @($Blueprint.workflows)) {
        foreach ($transition in @($workflow.transitions)) {
            if ($transition -isnot [System.Collections.IDictionary] -or $transition.condition -isnot [System.Collections.IDictionary] -or
                -not $transition.condition.Contains('function') -or -not ($transition.Contains('automatic') -and $transition.automatic -eq $true)) { continue }
            $condition = $transition.condition
            $key = "$($workflow.name)/$($transition.name)"
            $decision = @($Decisions | Where-Object { $_.item.kind -ceq 'transition' -and $_.item.key -ceq $key })
            if ($decision.Count -ne 1 -or $decision[0].item.action -cne 'create') {
                Add-Error 'E_UNSUPPORTED' 'A days-to criterion requires a transition created by this plan.' "transition.$key"
                continue
            }
            $propertyName = Normalize-BridgeName ([string]$condition.property)
            $declared = @(@($Blueprint.propertyDefs) | Where-Object {
                $_ -is [System.Collections.IDictionary] -and (Test-BridgeNameEqual ([string]$_.name) $propertyName)
            })
            $operator = [string]$condition.operator
            if ($declared.Count -ne 1 -or [string]$declared[0].dataType -cne 'Date' -or [string]$condition.function -cne 'daysTo' -or
                -not $conditionTypes.ContainsKey($operator) -or -not ($condition.value -is [int] -or $condition.value -is [long])) {
                Add-Error 'E_MISSING_DEPENDENCY' "Days-to criterion on '$propertyName' needs one declared Date property, a supported operator and an integer." "transition.$key.condition"
                continue
            }
            $decision[0].item.condition = [ordered]@{
                property = Normalize-BridgeName ([string]$declared[0].name); function = 'daysTo'; dataFunction = 6
                operator = $operator; conditionType = [int]$conditionTypes[$operator]; dataType = 'Integer'; value = [long]$condition.value
            }
        }
    }
}

# Step 17h (PRD D52): state preconditions "is not missing". The plan item carries each property name, the
# condition type (14) and the data type; the property is a blueprint propertyDef resolved by name at apply time.
# Only a state created by this plan may carry preconditions.
function Add-WorkflowPreconditionPlans($Blueprint, $Decisions) {
    foreach ($workflow in @($Blueprint.workflows)) {
        foreach ($state in @($workflow.states)) {
            if ($state -isnot [System.Collections.IDictionary] -or -not $state.Contains('preconditions')) { continue }
            $key = "$($workflow.name)/$($state.name)"
            $decisionsForChild = @($Decisions | Where-Object { $_.item.kind -ceq 'state' -and $_.item.key -ceq $key })
            if ($decisionsForChild.Count -ne 1 -or $decisionsForChild[0].item.action -cne 'create') {
                Add-Error 'E_UNSUPPORTED' 'Preconditions require a state created by this plan.' "state.$key"
                continue
            }
            $planned = [System.Collections.Generic.List[object]]::new()
            foreach ($precondition in @($state.preconditions)) {
                $propertyName = Normalize-BridgeName ([string]$precondition.property)
                $declared = @(@($Blueprint.propertyDefs) | Where-Object {
                    $_ -is [System.Collections.IDictionary] -and (Test-BridgeNameEqual ([string]$_.name) $propertyName)
                })
                if ($declared.Count -ne 1 -or [string]$precondition.operator -cne 'isNotMissing') {
                    Add-Error 'E_MISSING_DEPENDENCY' "Precondition property '$propertyName' is not one declared property, or the operator is unsupported." "state.$key.preconditions"
                    continue
                }
                $planned.Add([ordered]@{
                    property = Normalize-BridgeName ([string]$declared[0].name); operator = 'isNotMissing'
                    conditionType = 14; dataType = [string]$declared[0].dataType
                })
            }
            if ($planned.Count -eq @($state.preconditions).Count) { $decisionsForChild[0].item.preconditions = @($planned) }
        }
    }
}

# Step 17f (PRD D52): state "Set permissions" action with fixed groups, resolved like Step 17d permissions.
function Add-WorkflowSetPermissionsPlans($Blueprint, $SecurityChanges, $Decisions) {
    foreach ($workflow in @($Blueprint.workflows)) {
        foreach ($state in @($workflow.states)) {
            if ($state -isnot [System.Collections.IDictionary] -or -not $state.Contains('actions')) { continue }
            $actions = @($state.actions | Where-Object { $_ -is [System.Collections.IDictionary] -and $_['type'] -ceq 'setPermissions' })
            if ($actions.Count -eq 0) { continue }
            $stateKey = "$($workflow.name)/$($state.name)"
            if ($actions.Count -ne 1) {
                Add-Error 'E_UNSUPPORTED' 'Only one set-permissions action is supported on a state.' "state.$stateKey"
                continue
            }
            $stateDecision = @($Decisions | Where-Object { $_.item.kind -ceq 'state' -and $_.item.key -ceq $stateKey })
            if ($stateDecision.Count -ne 1 -or $stateDecision[0].item.action -cne 'create') {
                Add-Error 'E_UNSUPPORTED' 'A set-permissions action requires a state created by this plan.' "state.$stateKey"
                continue
            }
            $planned = [System.Collections.Generic.List[object]]::new()
            foreach ($permission in @($actions[0].permissions)) {
                $groupName = Normalize-BridgeName ([string]$permission.group)
                $groups = @()
                if ($null -ne $SecurityChanges) {
                    $groups = @($SecurityChanges.items | Where-Object {
                        $_.kind -ceq 'userGroup' -and $_.action -ceq 'skip' -and (Test-BridgeNameEqual ([string]$_.name) $groupName)
                    })
                }
                if ($groups.Count -ne 1 -or -not $groups[0].Contains('vaultId') -or [int]$groups[0].vaultId -le 0) {
                    Add-Error 'E_MISSING_DEPENDENCY' "Set-permissions group '$groupName' did not resolve exactly once." "state.$stateKey.actions"
                    continue
                }
                $planned.Add([ordered]@{
                    group = $groupName; vaultId = [int]$groups[0].vaultId
                    read = [string]$permission.read; edit = [string]$permission.edit
                    delete = [string]$permission.delete; changePermissions = [string]$permission.changePermissions
                })
            }
            if ($planned.Count -eq @($actions[0].permissions).Count) {
                $stateDecision[0].item.setPermissions = [ordered]@{
                    permissions = @($planned)
                    discardAutomaticPermissions = ($actions[0].Contains('discardAutomaticPermissions') -and [bool]$actions[0].discardAutomaticPermissions)
                }
            }
        }
    }
}

# Step 17i (PRD D52): a state "create separate assignment" action to fixed groups (resolved like Step 17f) and the
# automatic transition on assignment completion (trigger mode 6). Only on items this plan creates.
function Add-WorkflowAssignmentPlans($Blueprint, $SecurityChanges, $Decisions) {
    foreach ($workflow in @($Blueprint.workflows)) {
        foreach ($state in @($workflow.states)) {
            if ($state -isnot [System.Collections.IDictionary] -or -not $state.Contains('actions')) { continue }
            $actions = @($state.actions | Where-Object { $_ -is [System.Collections.IDictionary] -and $_['type'] -ceq 'createAssignment' })
            if ($actions.Count -eq 0) { continue }
            $stateKey = "$($workflow.name)/$($state.name)"
            $stateDecision = @($Decisions | Where-Object { $_.item.kind -ceq 'state' -and $_.item.key -ceq $stateKey })
            if ($actions.Count -ne 1 -or $stateDecision.Count -ne 1 -or $stateDecision[0].item.action -cne 'create') {
                Add-Error 'E_UNSUPPORTED' 'A create-assignment action requires one action on a state created by this plan.' "state.$stateKey"
                continue
            }
            $planned = [System.Collections.Generic.List[object]]::new()
            foreach ($assignee in @($actions[0].assignees)) {
                $groupName = Normalize-BridgeName ([string]$assignee)
                $groups = @()
                if ($null -ne $SecurityChanges) {
                    $groups = @($SecurityChanges.items | Where-Object {
                        $_.kind -ceq 'userGroup' -and $_.action -ceq 'skip' -and (Test-BridgeNameEqual ([string]$_.name) $groupName)
                    })
                }
                if ($groups.Count -ne 1 -or -not $groups[0].Contains('vaultId') -or [int]$groups[0].vaultId -le 0) {
                    Add-Error 'E_MISSING_DEPENDENCY' "Assignee group '$groupName' did not resolve exactly once." "state.$stateKey.actions"
                    continue
                }
                $planned.Add([ordered]@{ group = $groupName; vaultId = [int]$groups[0].vaultId })
            }
            if ($planned.Count -eq @($actions[0].assignees).Count) {
                $description = if ($actions[0].Contains('description')) { [string]$actions[0].description } else { '' }
                $stateDecision[0].item.createAssignment = [ordered]@{
                    title = [string]$actions[0].title; description = $description; assignees = @($planned)
                }
            }
        }
        foreach ($transition in @($workflow.transitions)) {
            if ($transition -isnot [System.Collections.IDictionary] -or $transition.condition -isnot [System.Collections.IDictionary] -or
                -not $transition.condition.Contains('trigger')) { continue }
            $key = "$($workflow.name)/$($transition.name)"
            $decision = @($Decisions | Where-Object { $_.item.kind -ceq 'transition' -and $_.item.key -ceq $key })
            if ($decision.Count -ne 1 -or $decision[0].item.action -cne 'create' -or [string]$transition.condition.trigger -cne 'allAssignmentsCompleted') {
                Add-Error 'E_UNSUPPORTED' 'An assignment trigger requires allAssignmentsCompleted on a transition created by this plan.' "transition.$key"
                continue
            }
            $decision[0].item.trigger = [ordered]@{ name = 'allAssignmentsCompleted'; triggerMode = 6 }
        }
    }
}

function Add-WorkflowNotificationPlans($Blueprint, $Inventory, $SecurityChanges, $PeopleByName, $Decisions) {
    foreach ($workflow in @($Blueprint.workflows)) {
        foreach ($state in @($workflow.states)) {
            if ($state -isnot [System.Collections.IDictionary] -or -not $state.Contains('actions')) { continue }
            # Step 17f: set-permissions actions are planned by Add-WorkflowSetPermissionsPlans.
            $notificationActions = @($state.actions | Where-Object { -not ($_ -is [System.Collections.IDictionary] -and $_['type'] -cin @('setPermissions', 'createAssignment')) })
            if ($notificationActions.Count -eq 0) { continue }
            $stateKey = "$($workflow.name)/$($state.name)"
            $stateDecision = @($Decisions | Where-Object {
                $_.item.kind -ceq 'state' -and $_.item.key -ceq $stateKey
            })
            if ($stateDecision.Count -ne 1 -or $stateDecision[0].item.action -cne 'create') {
                Add-Error 'E_UNSUPPORTED' 'A notification action requires a state created by this plan; existing states must be configured by hand.' "state.$stateKey"
                continue
            }

            $plannedActions = [System.Collections.Generic.List[object]]::new()
            foreach ($action in $notificationActions) {
                $plannedRecipients = [System.Collections.Generic.List[object]]::new()
                foreach ($recipientNameValue in @($action.recipients)) {
                    $recipientName = Normalize-BridgeName ([string]$recipientNameValue)
                    $groupPlan = @()
                    if ($null -ne $SecurityChanges) {
                        $groupPlan = @($SecurityChanges.items | Where-Object {
                            $_.kind -ceq 'userGroup' -and
                            (Test-BridgeNameEqual ([string]$_.name) $recipientName -IgnoreCase)
                        })
                    }
                    $groupRecords = @($Inventory.userGroup | Where-Object {
                        Test-BridgeNameEqual ([string]$_.name) $recipientName -IgnoreCase
                    })
                    $userRecords = @($Inventory.user | Where-Object {
                        Test-BridgeNameEqual ([string]$_.name) $recipientName -IgnoreCase
                    })
                    $identityCount = $groupRecords.Count + $userRecords.Count
                    if ($groupPlan.Count -eq 1 -and $groupPlan[0].action -ceq 'create' -and $groupRecords.Count -eq 0) {
                        $plannedRecipients.Add([ordered]@{
                            name = $recipientName; recipientType = 'group'; planAction = 'create'
                        })
                    } elseif ($identityCount -eq 1 -and $groupRecords.Count -eq 1 -and $groupPlan.Count -le 1) {
                        if (-not (Test-BridgeNameEqual ([string]$groupRecords[0].name) $recipientName)) {
                            Add-Error 'E_NOTIFICATION_RECIPIENT' "Group recipient '$recipientName' differs only in case from its vault name." "state.$stateKey.actions"
                            continue
                        }
                        $plannedRecipients.Add([ordered]@{
                            name = $recipientName; recipientType = 'group'
                            planAction = if ($groupPlan.Count -eq 1) { [string]$groupPlan[0].action } else { 'reuse' }
                            vaultId = [int]$groupRecords[0].id
                        })
                    } elseif ($identityCount -eq 1 -and $userRecords.Count -eq 1) {
                        if (-not (Test-BridgeNameEqual ([string]$userRecords[0].name) $recipientName)) {
                            Add-Error 'E_NOTIFICATION_RECIPIENT' "User recipient '$recipientName' differs only in case from its vault name." "state.$stateKey.actions"
                            continue
                        }
                        $plannedRecipients.Add([ordered]@{
                            name = $recipientName; recipientType = 'user'; planAction = 'reuse'
                            vaultId = [int]$userRecords[0].id
                        })
                    } else {
                        Add-Error 'E_NOTIFICATION_RECIPIENT_NOT_FOUND' "Recipient '$recipientName' did not resolve to exactly one vault user or group by name." "state.$stateKey.actions"
                    }
                }
                if ($plannedRecipients.Count -eq @($action.recipients).Count) {
                    $plannedActions.Add([ordered]@{
                        type = 'notification'
                        subject = [string]$action.subject
                        message = [string]$action.message
                        recipients = @($plannedRecipients)
                    })
                }
            }
            $stateDecision[0].item.notificationActions = @($plannedActions)
        }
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
        Assert-FailedCheckerErrors $check
        foreach ($errorItem in $check.errors) { $result.errors.Add($errorItem) }
        Finish-Result
    }
    $blueprint = Get-Content -LiteralPath $resolvedPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    $blueprint = Normalize-BridgeBlueprintNames $blueprint
    $result.blueprintVersion = $blueprint.version
    $result.vault = $blueprint.target.vaultName
    $hasPeopleToProvision = $blueprint -is [System.Collections.IDictionary] -and $blueprint.Contains('peopleToProvision')
    $hasSecurityChanges = $blueprint -is [System.Collections.IDictionary] -and
        ($blueprint.Contains('usersAndGroups') -or $hasPeopleToProvision)
    $connection = Connect-BridgeVault
    $vault = $connection.Vault
    if ($storedPlan -and ($storedPlan.target.vaultName -cne $vault.Name -or
        [guid]$storedPlan.target.vaultGuid -ne [guid]$vault.GetGUID())) {
        Add-Error 'E_PLAN_STALE' 'Target vault changed.' 'target'
        Finish-Result
    }
    $inventory = Get-Inventory $vault $hasSecurityChanges $connection.Server $hasPeopleToProvision
    $resolved = @{}
    $decisions = [System.Collections.Generic.List[object]]::new()
    $declared = @{}
    foreach ($entry in $blueprint.propertyDefs) { $declared["propertyDef:$($entry.name.Trim())"] = $true }
    foreach ($entry in $blueprint.classes) { $declared["class:$($entry.name.Trim())"] = $true }
    $generatedNames = Get-GeneratedNames $blueprint
    $vaultStateAliases = $null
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
                if (@($entry.states | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.Contains('alias') }).Count -gt 0 -and $null -eq $vaultStateAliases) {
                    $vaultStateAliases = @(Get-VaultStateAliases $vault $inventory)
                }
                foreach ($state in $entry.states) {
                    $stateDecision = Add-Decision 'state' $state $states $vault $resolved $entry.name $decision.item.action
                    if ($null -ne $vaultStateAliases) { Test-StateAliasConflict $stateDecision $vaultStateAliases }
                    $decisions.Add($stateDecision)
                }
                foreach ($transition in $entry.transitions) {
                    $decisions.Add((Add-Decision 'transition' $transition $transitions $vault $resolved $entry.name $decision.item.action))
                }
                if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('entryTransition')) {
                    # Step 18c fix (2026-11-22): the target is a blueprint state; the vault list is empty for a created workflow.
                    $decisions.Add((Add-EntryTransitionDecision $entry.entryTransition @($entry.states) $transitions $vault $resolved $entry.name $decision.item.action))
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
    $peopleByName = @{}
    if ($hasSecurityChanges) {
        $peoplePlan = $null
        if ($hasPeopleToProvision) {
            $peoplePlan = Add-PeopleToProvision $blueprint.peopleToProvision $inventory
        }
        $groupDeclarations = @()
        if ($blueprint.Contains('usersAndGroups')) { $groupDeclarations = $blueprint.usersAndGroups }
        $peopleByName = if ($null -ne $peoplePlan) { $peoplePlan.peopleByName } else { @{} }
        $securityChanges = Add-SecurityChanges $groupDeclarations $inventory $peopleByName
        if ($null -ne $peoplePlan) {
            $securityChanges.items = @($peoplePlan.items) + @($securityChanges.items)
            $securityChanges.summary.loginAccounts = $peoplePlan.summary.loginAccounts
            $securityChanges.summary.vaultUsers = $peoplePlan.summary.vaultUsers
        }
        $result.securityChanges = $securityChanges
        if (@($result.errors | Where-Object {
            $_.code -in @(
                'E_MEMBER_NOT_FOUND', 'E_USER_GROUP_AMBIGUOUS', 'E_LOGIN_NOT_FOUND',
                'E_LOGIN_AMBIGUOUS', 'E_LOGIN_NAME_CONFLICT', 'E_LOGIN_IDENTIFIER_INVALID',
                'E_PERSON_INITIALS_COLLISION', 'E_VAULT_USER_AMBIGUOUS',
                'E_USER_UPDATE_DEFERRED', 'E_USER_LOGIN_CONFLICT', 'E_VAULT_USER_NAME_CONFLICT', 'E_DIFFERS', 'E_API', 'E_MISSING_DEPENDENCY'
            )
        }).Count -gt 0) {
            Finish-Result
        }
    }
    Add-ViewDecisions $blueprint $vault $decisions $resolved
    Add-AutomaticValuePlans $blueprint $decisions $resolved
    Add-WorkflowPermissionPlans $blueprint $securityChanges $decisions
    Add-WorkflowCriteriaPlans $blueprint $decisions
    Add-WorkflowDateCriteriaPlans $blueprint $decisions
    Add-WorkflowPreconditionPlans $blueprint $decisions
    Add-WorkflowSetPermissionsPlans $blueprint $securityChanges $decisions
    Add-WorkflowAssignmentPlans $blueprint $securityChanges $decisions
    Add-WorkflowNotificationPlans $blueprint $inventory $securityChanges $peopleByName $decisions
    if (@($result.errors | Where-Object {
        $_.code -in @('E_NOTIFICATION_RECIPIENT', 'E_NOTIFICATION_RECIPIENT_NOT_FOUND', 'E_UNSUPPORTED', 'E_MISSING_DEPENDENCY')
    }).Count -gt 0) {
        Finish-Result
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
