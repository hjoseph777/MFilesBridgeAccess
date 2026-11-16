$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\_mfiles-common.ps1"
# Offline, mocked tests for bridge-apply.ps1. No vault access: every COM-facing function is replaced.
$applyScript = Join-Path $PSScriptRoot '..\bridge-apply.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($applyScript, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw 'bridge-apply.ps1 has syntax errors.' }
foreach ($function in @($ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] })) {
    . ([scriptblock]::Create($function.Extent.Text))
}

$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'
$SupportedKinds = @('valueList', 'value', 'objectType', 'propertyDef', 'implicitClassAssociation', 'workflow', 'state', 'transition', 'class')
$SystemPropertyIds = @(0, 20, 21, 22, 23, 24, 25, 30, 31, 32, 89, 101)
$NamePropertyName = 'Name or title'
$ChildKinds = @('value', 'state', 'transition')
$WorkflowKinds = @('workflow', 'state', 'transition', 'automaticState', 'automaticTransition')
$DataTypes = @{ Text = 1; Integer = 2; Floating = 3; Date = 5; Timestamp = 7; Boolean = 8; Lookup = 9; MultiSelectLookup = 10; MultiLineText = 13 }
$Json = $false
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-apply-test-" + [guid]::NewGuid().ToString('N'))
$PlanDirectory = Join-Path $tempRoot 'plans'
$JournalDirectory = Join-Path $tempRoot 'applied'
$ApprovalDirectory = Join-Path $tempRoot 'approvals'
$ApprovalMinutes = 15
$ApprovalFile = ''
[void](New-Item -ItemType Directory -Path $ApprovalDirectory -Force)
[void](New-Item -ItemType Directory -Path $PlanDirectory -Force)

function New-TestResult {
    return [ordered]@{
        command = ''; ok = $false; bridgeVersion = '0.1.0'; blueprintVersion = ''; vault = ''; startedAt = ''; planId = ''; dryRun = $true
        items = [System.Collections.Generic.List[object]]::new(); readback = [System.Collections.Generic.List[object]]::new()
        observations = [System.Collections.Generic.List[object]]::new(); counts = [ordered]@{}
        rollbackRemoved = [System.Collections.Generic.List[object]]::new(); rollbackRemaining = [System.Collections.Generic.List[object]]::new(); countsCheck = $null
        errors = [System.Collections.Generic.List[object]]::new(); warnings = [System.Collections.Generic.List[object]]::new(); auditFolder = ''
    }
}

# Mock vault state.
function Reset-Store {
    $script:store = [System.Collections.Generic.List[object]]::new()
    $script:nextId = 500
    $script:creates = [System.Collections.Generic.List[object]]::new()
    $script:removes = [System.Collections.Generic.List[object]]::new()
    $script:connects = 0
    $script:vaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'
    $script:verifyResult = @{ ok = $true; errors = @() }
    $script:confirmation = 'testVault'
    $script:noOwner = $false
    $script:autoState = $false
    $script:badDefault = $false
    $script:leaveChildren = $false
    $script:console = $true
    $script:userName = 'TESTDOMAIN\harry'
    $script:readCount = 0
    $script:ApprovalFile = ''
    $script:consumedApproval = $null
    $script:rollbackJournal = $null
}
# Every property is kind 'propertyDef' with a role: declared, owner (OwnerPropertyDef), default (DefaultPropertyDef) or foreign.
# Workflow children (state, transition) carry parentId = workflow ID; a transition carries from and to state IDs.
# A class carries parentId = object type ID, lookupTo = workflow ID, force, nameProp and assocs (propertyId, required).
function Add-StoreRecord([string]$Kind, [string]$Name, [string]$Alias = '', [int]$ListId = 0, [int]$ParentId = 0, [int]$LookupTo = 0, [string]$Role = 'declared', [int]$From = 0, [int]$To = 0) {
    $script:nextId++
    $record = [pscustomobject]@{ kind = $Kind; id = $script:nextId; name = $Name; alias = $Alias; listId = $ListId; parentId = $ParentId; lookupTo = $LookupTo; role = $Role; from = $From; to = $To
        force = $false; nameProp = 0; assocs = @() }
    $script:store.Add($record)
    return $record
}
function Get-StoreKind([string]$EntryKind) {
    if ($EntryKind -in @('propertyDef', 'implicitPropertyDef', 'ownerPropertyDef')) { return 'propertyDef' }
    if ($EntryKind -ceq 'implicitClass') { return 'class' }
    if ($EntryKind -ceq 'automaticState') { return 'state' }
    if ($EntryKind -ceq 'automaticTransition') { return 'transition' }
    return $EntryKind
}
function Connect-BridgeVault {
    $script:connects++
    $vault = [pscustomobject]@{ Name = 'testVault' }
    $vault | Add-Member -MemberType ScriptMethod -Name GetGUID -Value { return $script:vaultGuid }
    return [pscustomobject]@{ Vault = $vault }
}
function Invoke-PlanVerify([string]$Id) { return $script:verifyResult }
function Read-Confirmation { $script:readCount++; return $script:confirmation }
function Test-ConsoleAvailable { return $script:console }
function Get-CurrentUserName { return $script:userName }
function Find-VaultMatches($Vault, [string]$Kind, [string]$Name, [string]$Alias, [int]$ListId = 0) {
    $kinds = if ($Kind -in @('valueList', 'objectType')) { @('valueList', 'objectType') } else { @($Kind) }
    return @($script:store | Where-Object { $kinds -ccontains $_.kind -and ($Kind -cne 'value' -or $_.listId -eq $ListId) -and ($Kind -notin @('state', 'transition') -or $_.parentId -eq $ListId) } | Where-Object {
        $_.name.Trim() -ieq $Name.Trim() -or ($Alias -and $_.alias -ieq $Alias.Trim()) -or ($_.alias -and $_.alias -ieq $Name.Trim())
    } | ForEach-Object { [pscustomobject]@{ id = $_.id; name = $_.name; aliases = @($_.alias) } })
}
function Invoke-Create($Vault, $Work, [int]$ParentId, [int]$TargetId, [int]$SecondId = 0) {
    if ($Work.kind -ceq 'class') {
        $binding = $Work.binding
        $record = Add-StoreRecord 'class' $Work.name (Get-EntryAlias $Work.entry) 0 $binding.objectTypeId $binding.workflowId 'created'
        $record.force = $binding.forceWorkflow
        $record.nameProp = $binding.namePropertyDef
        # Effective associations as GetObjectClass shows them: name property, the listed ones, then system properties.
        $record.assocs = @(@([pscustomobject]@{ propertyId = $binding.namePropertyDef; required = $true }) +
            @($binding.associations | ForEach-Object { [pscustomobject]@{ propertyId = [int]$_.propertyId; required = [bool]$_.required } }) +
            @(@(20, 21, 25, 89) | ForEach-Object { [pscustomobject]@{ propertyId = $_; required = $false } }))
        $script:creates.Add([pscustomobject]@{ kind = 'class'; name = $Work.name; id = $record.id; binding = $binding })
        return $record.id
    }
    if ($Work.kind -in @('state', 'transition')) {
        $record = Add-StoreRecord $Work.kind $Work.name '' 0 $ParentId 0 'declared' $TargetId $SecondId
        $script:creates.Add([pscustomobject]@{ kind = $Work.kind; name = $Work.name; id = $record.id; parentId = $ParentId; targetId = $TargetId; secondId = $SecondId; ref = [string]$Work.entry.id; from = [string]$Work.entry.from; to = [string]$Work.entry.to })
        return $record.id
    }
    $record = Add-StoreRecord $Work.kind $Work.name (Get-EntryAlias $Work.entry) $ParentId 0 $TargetId
    $script:creates.Add([pscustomobject]@{ kind = $Work.kind; name = $Work.name; id = $record.id; parentId = $ParentId; targetId = $TargetId })
    if ($Work.kind -ceq 'workflow' -and $script:autoState) {
        [void](Add-StoreRecord 'state' 'Auto State' '' 0 $record.id 0 'automatic')
    }
    if ($Work.kind -in @('valueList', 'objectType') -and -not $script:noOwner) {
        [void](Add-StoreRecord 'propertyDef' "Owner ($($Work.name))" '' 0 $record.id $record.id 'owner')
    }
    if ($Work.kind -ceq 'objectType') {
        $implicitClass = Add-StoreRecord 'class' $Work.name '' 0 $record.id
        $implicitClass.assocs = @(
            [pscustomobject]@{ propertyId = 20; required = $false },
            [pscustomobject]@{ propertyId = 101; required = $true }
        )
        [void](Add-StoreRecord 'propertyDef' $Work.name '' 0 $record.id $record.id 'default')
    }
    return $record.id
}
function Get-PropertyIds($Vault) { return @($script:store | Where-Object { $_.kind -ceq 'propertyDef' } | ForEach-Object { $_.id }) }
function Get-PropertyName($Vault, [int]$PropertyId) { return [string]($script:store | Where-Object { $_.id -eq $PropertyId }).name }
function Get-ImplicitItems($Vault, [int]$TypeId, [string]$TypeName) {
    $class = @($script:store | Where-Object { $_.kind -ceq 'class' -and $_.parentId -eq $TypeId })
    $property = @($script:store | Where-Object { $_.role -ceq 'default' -and $_.parentId -eq $TypeId })
    $owner = @($script:store | Where-Object { $_.role -ceq 'owner' -and $_.parentId -eq $TypeId })
    return [pscustomobject]@{
        classes = @($class | ForEach-Object { [pscustomobject]@{ id = $_.id; name = $_.name } })
        property = if ($property.Count -gt 0) { [pscustomobject]@{ id = $property[0].id; name = $property[0].name; dataType = 10; valueList = $TypeId } } else { $null }
        owner = if ($owner.Count -gt 0) { [pscustomobject]@{ id = $owner[0].id; name = $owner[0].name; dataType = 9; valueList = $TypeId } } else { $null }
    }
}
function Get-Counts($Vault) {
    return [ordered]@{
        valueLists = @($script:store | Where-Object { $_.kind -in @('valueList', 'objectType') }).Count
        objectTypes = @($script:store | Where-Object { $_.kind -ceq 'objectType' }).Count
        properties = @($script:store | Where-Object { $_.kind -ceq 'propertyDef' }).Count
        classes = @($script:store | Where-Object { $_.kind -ceq 'class' }).Count
        workflows = @($script:store | Where-Object { $_.kind -ceq 'workflow' }).Count; metadataVersion = 1
    }
}
function Get-WorkflowSnapshot($Vault, [int]$Id) {
    $workflow = @($script:store | Where-Object { $_.kind -ceq 'workflow' -and $_.id -eq $Id })
    if ($workflow.Count -ne 1) { return $null }
    return [pscustomobject]@{
        id = $Id; name = $workflow[0].name; aliases = @()
        states = @($script:store | Where-Object { $_.kind -ceq 'state' -and $_.parentId -eq $Id } | ForEach-Object { [pscustomobject]@{ id = $_.id; name = $_.name } })
        transitions = @($script:store | Where-Object { $_.kind -ceq 'transition' -and $_.parentId -eq $Id } | ForEach-Object { [pscustomobject]@{ id = $_.id; name = $_.name; from = $_.from; to = $_.to; triggerMode = 0 } })
    }
}
function Get-ClassesUsingWorkflow($Vault, [int]$WorkflowId) { return @($script:store | Where-Object { $_.kind -ceq 'class' -and $WorkflowId -gt 0 -and $_.lookupTo -eq $WorkflowId } | ForEach-Object { [pscustomobject]@{ id = $_.id; name = $_.name } }) }
function Get-NamePropertyId($Vault) { return 0 }
function Get-TypeDefaultProperty($Vault, [int]$TypeId) {
    $found = @($script:store | Where-Object { $_.role -ceq 'default' -and $_.parentId -eq $TypeId })
    if ($found.Count -eq 0) { return $null }
    $dataType = if ($script:badDefault) { 9 } else { 10 }
    return [pscustomobject]@{ id = $found[0].id; name = $found[0].name; dataType = $dataType; valueList = $TypeId }
}
function Get-ClassSnapshot($Vault, [int]$Id) {
    $found = @($script:store | Where-Object { $_.kind -ceq 'class' -and $_.id -eq $Id })
    if ($found.Count -ne 1) { return $null }
    $class = $found[0]
    return [pscustomobject]@{ id = $Id; name = $class.name; objectType = $class.parentId; workflow = $class.lookupTo; forceWorkflow = [bool]$class.force
        namePropertyDef = $class.nameProp; aliases = @($class.alias | Where-Object { $_ }); associations = @($class.assocs) }
}
function Set-ImplicitClassAssociations($Vault, [int]$ObjectTypeId, [int]$ClassId, $Associations) {
    $class = @($script:store | Where-Object { $_.kind -ceq 'class' -and $_.id -eq $ClassId -and $_.parentId -eq $ObjectTypeId })
    if ($class.Count -ne 1) { throw 'mock: implicit class not found on object type' }
    $class[0].assocs = @($Associations | ForEach-Object {
        [pscustomobject]@{ propertyId = [int]$_.propertyId; required = [bool]$_.required }
    })
}
function Get-StateReferences($Vault, [int]$StateId) { return @($script:store | Where-Object { $_.kind -ceq 'transition' -and ($_.from -eq $StateId -or $_.to -eq $StateId) } | ForEach-Object { [pscustomobject]@{ id = $_.id; name = $_.name } }) }
function Test-Readback($Vault, $Entry, $Work, $Ids) {
    if ($Entry.kind -ceq 'implicitClassAssociation') {
        $snapshot = Get-ClassSnapshot $Vault ([int]$Entry.vaultId)
        if ($null -eq $snapshot -or $snapshot.objectType -ne [int]$Entry.parentId) { return 'implicit class not found on expected object type' }
        $before = Get-JournalAssociationList $Entry 'associationsBefore'
        $added = Get-JournalAssociationList $Entry 'associationsAdded'
        if ($added.Count -ne 1) { return 'journal does not contain exactly one added association' }
        $expected = @($before) + @($added)
        if (-not (Test-ClassAssociationListsEqual $snapshot.associations $expected)) { return 'association snapshot differs' }
        return ''
    }
    if (@($script:store | Where-Object { $_.id -eq [int]$Entry.vaultId }).Count -ne 1) { return 'not found' }
    return ''
}
function Get-CurrentRecord($Vault, $Entry) {
    if ($Entry.kind -ceq 'implicitClassAssociation') {
        $added = Get-JournalAssociationList $Entry 'associationsAdded'
        if ($added.Count -ne 1) { throw 'mock: journal does not contain exactly one added association' }
        $snapshot = Get-ClassSnapshot $Vault ([int]$Entry.vaultId)
        if ($null -eq $snapshot -or $snapshot.objectType -ne [int]$Entry.parentId) { return $null }
        $propertyId = [int]$added[0].propertyId
        if (@($snapshot.associations | Where-Object { [int]$_.propertyId -eq $propertyId }).Count -gt 0) {
            return [pscustomobject]@{ id = [int]$Entry.vaultId; name = [string]$Entry.name }
        }
        return $null
    }
    $kind = Get-StoreKind $Entry.kind
    $found = @($script:store | Where-Object { $_.id -eq [int]$Entry.vaultId -and $_.kind -ceq $kind })
    if ($found.Count -eq 0) { return $null }
    return [pscustomobject]@{ id = $found[0].id; name = $found[0].name }
}
# Accessors used by the real Test-InUse.
function Get-ClassesUsingProperty($Vault, [int]$PropertyId) { return @($script:store | Where-Object { $_.kind -ceq 'class' -and @($_.assocs | Where-Object { $_.propertyId -eq $PropertyId }).Count -gt 0 } | ForEach-Object { [pscustomobject]@{ id = $_.id; name = $_.name } }) }
function Get-TypeClasses($Vault, [int]$TypeId) { return @($script:store | Where-Object { $_.kind -ceq 'class' -and $_.parentId -eq $TypeId } | ForEach-Object { [pscustomobject]@{ id = $_.id; name = $_.name } }) }
function Get-LookupProperties($Vault, [int]$ListId) { return @($script:store | Where-Object { $_.kind -ceq 'propertyDef' -and $_.lookupTo -eq $ListId } | ForEach-Object { [pscustomobject]@{ id = $_.id; name = $_.name } }) }
function Get-AutomaticPropertyIds($Vault, [string]$Kind, [int]$Id) { return @($script:store | Where-Object { $_.parentId -eq $Id -and $_.role -in @('owner', 'default') } | ForEach-Object { $_.id }) }
function Invoke-Remove($Vault, $Entry) {
    if ($Entry.kind -ceq 'implicitClassAssociation') {
        Restore-ImplicitClassAssociation $Vault $script:rollbackJournal $Entry
        $script:removes.Add([pscustomobject]@{ kind = $Entry.kind; id = [int]$Entry.vaultId })
        return
    }
    if ($Entry.kind -notin @('propertyDef', 'objectType', 'value', 'valueList', 'workflow', 'state', 'transition', 'class')) { throw 'mock: tried to remove a non-removable kind' }
    $id = [int]$Entry.vaultId
    $script:removes.Add([pscustomobject]@{ kind = $Entry.kind; id = $id })
    # leaveChildren simulates a workflow removal that leaves its states and transitions behind (fallback path).
    $cascade = $Entry.kind -in @('objectType', 'valueList') -or ($Entry.kind -ceq 'workflow' -and -not $script:leaveChildren)
    foreach ($record in @($script:store | Where-Object { ($_.id -eq $id -and $_.kind -ceq $Entry.kind) -or ($cascade -and $_.parentId -eq $id) })) { [void]$script:store.Remove($record) }
}

# Test blueprint and plan.
function New-TestPlan([bool]$Design = $true, [string]$VaultName = 'testVault', [hashtable]$Actions = @{}, [switch]$WithClass, [switch]$WithImplicitClassProperties) {
    $objectType = [ordered]@{ name = 'Vendor'; plural = 'Vendors'; alias = 'T.Vendor' }
    if ($WithImplicitClassProperties) {
        $objectType.implicitClassProperties = @([ordered]@{ name = 'Invoice Number'; required = $true })
    }
    $blueprint = [ordered]@{
        version = '1.0'
        approval = if ($Design) { [ordered]@{ design = $true; approvedBy = 'test'; date = '2026-11-12' } } else { [ordered]@{ design = $false } }
        valueLists = @([ordered]@{ name = 'Region'; alias = 'T.Region'; values = @([ordered]@{ name = 'APAC' }, [ordered]@{ name = 'EMEA' }) })
        objectTypes = @($objectType)
        propertyDefs = @(
            [ordered]@{ name = 'Region'; alias = 'T.PropRegion'; dataType = 'Lookup'; lookupTarget = [ordered]@{ kind = 'valueList'; name = 'Region' } },
            [ordered]@{ name = 'Vendor Ref'; alias = 'T.VendorRef'; dataType = 'Lookup'; lookupTarget = [ordered]@{ kind = 'objectType'; name = 'Vendor' } },
            [ordered]@{ name = 'Invoice Number'; alias = 'T.InvoiceNo'; dataType = 'Text' }
        )
        classes = @(); workflows = @()
    }
    $id = [guid]::NewGuid().ToString()
    $blueprintPath = Join-Path $tempRoot "$id.blueprint.json"
    $blueprint | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $blueprintPath -Encoding utf8NoBOM
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($pair in @(@('valueList', 'Region'), @('value', 'Region/APAC'), @('value', 'Region/EMEA'), @('objectType', 'Vendor'),
        @('propertyDef', 'Region'), @('propertyDef', 'Vendor Ref'), @('propertyDef', 'Invoice Number'))) {
        $action = if ($Actions.ContainsKey("$($pair[0]):$($pair[1])")) { $Actions["$($pair[0]):$($pair[1])"] } else { 'create' }
        $item = [ordered]@{ kind = $pair[0]; key = $pair[1]; name = ($pair[1] -split '/')[-1]; alias = ''; action = $action; reason = '' }
        if ($action -ceq 'reuse') {
            $kind = $pair[0]
            $name = ($pair[1] -split '/')[-1]
            $hit = @($script:store | Where-Object { $_.kind -ceq $kind -and $_.name -ceq $name })
            if ($hit.Count -gt 0) { $item.vaultId = $hit[0].id }
        }
        $items.Add($item)
    }
    $items.Add([ordered]@{ kind = 'class'; key = 'Vendor'; name = 'Vendor'; alias = ''; action = 'implicit'; reason = 'Created with the object type.' })
    $items.Add([ordered]@{ kind = 'propertyDef'; key = 'Vendor'; name = 'Vendor'; alias = ''; action = 'implicit'; reason = 'Created with the object type.' })
    if ($WithImplicitClassProperties) {
        $items.Add([ordered]@{ kind = 'implicitClassAssociation'; key = 'Vendor/Invoice Number'; name = 'Invoice Number'; alias = ''; action = 'create'; reason = 'Add to created implicit class.' })
    }
    if ($WithClass) { $items.Add([ordered]@{ kind = 'class'; key = 'Invoice'; name = 'Invoice'; alias = ''; action = 'create'; reason = '' }) }
    $plan = [ordered]@{
        planId = $id; blueprintPath = $blueprintPath
        blueprintSha256 = (Get-FileHash -LiteralPath $blueprintPath -Algorithm SHA256).Hash.ToLowerInvariant()
        target = [ordered]@{ vaultName = $VaultName; vaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }
        fingerprint = 'x'; summary = [ordered]@{ create = 0; reuse = 0; implicit = 2; conflict = @($items | Where-Object { $_.action -ceq 'refuse' }).Count }
        items = @($items); designApproved = $Design
    }
    $plan | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $PlanDirectory "$id.json") -Encoding utf8NoBOM
    return $id
}

$failures = [System.Collections.Generic.List[string]]::new()
function Assert-True([string]$Label, [bool]$Condition, [string]$Detail = '') {
    if ($Condition) { Write-Output "PASS: $Label" } else { $failures.Add("$Label $Detail") ; Write-Output "FAIL: $Label $Detail" }
}
function Get-ErrorCodes { return @($result.errors | ForEach-Object { $_.code }) }
function Invoke-Apply([string]$Id, [bool]$DoApply) {
    $script:result = New-TestResult
    try { Invoke-ApplyPlan $Id $DoApply } catch { $code = $_.Exception.Data['Code']; if (-not $code) { $code = 'E_API' }; Add-Error $code $_.Exception.Message 'apply' }
}
function Invoke-Rollback([string]$Id, [bool]$DoApply) {
    $script:result = New-TestResult
    try { Invoke-RollbackPlan $Id $DoApply } catch { $code = $_.Exception.Data['Code']; if (-not $code) { $code = 'E_API' }; Add-Error $code $_.Exception.Message 'rollback' }
}

# 1. Stale plan refused.
Reset-Store
$id = New-TestPlan
$script:verifyResult = @{ ok = $false; errors = @(@{ code = 'E_PLAN_STALE'; message = 'Vault fingerprint changed.'; where = 'fingerprint' }) }
Invoke-Apply $id $true
Assert-True 'stale plan refused' ((Get-ErrorCodes) -ccontains 'E_PLAN_STALE' -and $creates.Count -eq 0 -and -not (Test-Path (Get-JournalPath $id))) "errors=$((Get-ErrorCodes) -join ',') creates=$($creates.Count)"

# 1b. Blueprint changed after planning (checksum) refused.
Reset-Store
$id = New-TestPlan
$plan = Get-StoredPlan $id
Add-Content -LiteralPath $plan.blueprintPath -Value ' '
Invoke-Apply $id $true
Assert-True 'changed blueprint refused' ((Get-ErrorCodes) -ccontains 'E_PLAN_STALE' -and $creates.Count -eq 0) "errors=$((Get-ErrorCodes) -join ',')"

# 2. Conflict plan refused.
Reset-Store
$id = New-TestPlan -Actions @{ 'propertyDef:Invoice Number' = 'refuse' }
Invoke-Apply $id $true
Assert-True 'conflict plan refused' ((Get-ErrorCodes) -ccontains 'E_DIFFERS' -and $creates.Count -eq 0 -and -not (Test-Path (Get-JournalPath $id))) "errors=$((Get-ErrorCodes) -join ',') creates=$($creates.Count)"

# 3. Unapproved design refused.
Reset-Store
$id = New-TestPlan -Design $false
Invoke-Apply $id $true
Assert-True 'unapproved design refused' ((Get-ErrorCodes) -ccontains 'E_NOT_APPROVED' -and $creates.Count -eq 0 -and -not (Test-Path (Get-JournalPath $id))) "errors=$((Get-ErrorCodes) -join ',')"

# 4. Wrong vault refused: plan target, then connected GUID.
Reset-Store
$id = New-TestPlan -VaultName 'CONFORMITY_3.05'
Invoke-Apply $id $true
Assert-True 'wrong plan target refused before connecting' ((Get-ErrorCodes) -ccontains 'E_VAULT_NOT_ALLOWED' -and $connects -eq 0 -and $creates.Count -eq 0) "errors=$((Get-ErrorCodes) -join ',') connects=$connects"
Reset-Store
$id = New-TestPlan
$script:vaultGuid = '{00000000-0000-0000-0000-000000000001}'
Invoke-Apply $id $true
Assert-True 'wrong connected vault GUID refused' ((Get-ErrorCodes) -ccontains 'E_VAULT_NOT_ALLOWED' -and $creates.Count -eq 0 -and -not (Test-Path (Get-JournalPath $id))) "errors=$((Get-ErrorCodes) -join ',')"
Reset-Store
$id = New-TestPlan
$script:confirmation = 'testvault'
Invoke-Apply $id $true
Assert-True 'confirmation must match exactly' ((Get-ErrorCodes) -ccontains 'E_VAULT_NOT_ALLOWED' -and $creates.Count -eq 0 -and -not (Test-Path (Get-JournalPath $id))) "errors=$((Get-ErrorCodes) -join ',')"

# 5. Plan create item without a blueprint entry refused (classes are supported from 8d on).
Reset-Store
$id = New-TestPlan -WithClass
Invoke-Apply $id $true
$orphan = @($result.errors | Where-Object { $_.code -ceq 'E_PLAN_STALE' -and $_.where -ceq 'class.Invoice' })
Assert-True 'class create item without a blueprint entry refused' ($orphan.Count -eq 1 -and $creates.Count -eq 0 -and -not (Test-Path (Get-JournalPath $id))) "errors=$((Get-ErrorCodes) -join ',')"

# 6. Dry run writes nothing.
Reset-Store
$id = New-TestPlan
Invoke-Apply $id $false
$wouldCreate = @($result.items | Where-Object { $_.action -ceq 'create' }).Count
Assert-True 'dry run writes nothing and lists 7 creates' ($creates.Count -eq 0 -and $wouldCreate -eq 7 -and -not (Test-Path (Get-JournalPath $id)) -and $result.errors.Count -eq 0) "creates=$($creates.Count) wouldCreate=$wouldCreate"

# 7. Apply: order, lookup targets, journal, implicit entries.
Reset-Store
$id = New-TestPlan
Invoke-Apply $id $true
$order = ($creates | ForEach-Object { $_.kind }) -join ','
Assert-True 'apply ok' ($result.errors.Count -eq 0) "errors=$((Get-ErrorCodes) -join ',')"
Assert-True 'apply order lists, values, types, properties' ($order -ceq 'valueList,value,value,objectType,propertyDef,propertyDef,propertyDef') $order
$listId = ($creates | Where-Object { $_.kind -ceq 'valueList' }).id
$typeId = ($creates | Where-Object { $_.kind -ceq 'objectType' }).id
Assert-True 'values created under the new list' (@($creates | Where-Object { $_.kind -ceq 'value' -and $_.parentId -eq $listId }).Count -eq 2)
Assert-True 'lookup targets resolve to IDs created in the run' ((($creates | Where-Object { $_.name -ceq 'Region' -and $_.kind -ceq 'propertyDef' }).targetId -eq $listId) -and (($creates | Where-Object { $_.name -ceq 'Vendor Ref' }).targetId -eq $typeId))
$journal = Get-Journal $id
$rollbackEntries = @($journal.entries | Where-Object { $_.rollback })
$implicitEntries = @($journal.entries | Where-Object { -not $_.rollback })
Assert-True 'journal has 7 rollback entries and status complete' ($rollbackEntries.Count -eq 7 -and $journal.status -ceq 'complete') "entries=$($rollbackEntries.Count) status=$($journal.status)"
Assert-True 'journal records the automatic items, not for rollback' ($implicitEntries.Count -eq 4 -and @($implicitEntries | Where-Object { $_.kind -ceq 'implicitClass' }).Count -eq 1 -and
    @($implicitEntries | Where-Object { $_.kind -ceq 'ownerPropertyDef' -and [int]$_.parentId -eq $typeId }).Count -eq 1 -and
    @($implicitEntries | Where-Object { $_.kind -ceq 'implicitPropertyDef' -and $_.parentKind -ceq 'valueList' -and $_.name -ceq 'Owner (Region)' }).Count -eq 1) "entries=$(($implicitEntries | ForEach-Object { $_.kind }) -join ',')"
Assert-True 'implicit items never created by the bridge' (@($creates | Where-Object { $_.kind -like 'implicit*' -or $_.kind -ceq 'class' }).Count -eq 0)
$question = @($result.observations | Where-Object { $_.question -ceq 'value list implicit property' })
Assert-True 'value-list property count recorded before and after (+1 owner)' ($question.Count -eq 1 -and $question[0].propertyCountAfter -eq $question[0].propertyCountBefore + 1)
Assert-True 'readback all match' (@($result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0 -and $result.readback.Count -eq 11) "readback=$($result.readback.Count)"
Assert-True 'no W_IMPLICIT_MISSING when the owner property exists' (@($result.warnings | Where-Object { $_.code -ceq 'W_IMPLICIT_MISSING' }).Count -eq 0)

# 8. Second run is a no-op: same plan refused with zero writes; fresh all-reuse plan creates nothing.
$before = $creates.Count
$journalText = Get-Content -LiteralPath (Get-JournalPath $id) -Raw
Invoke-Apply $id $true
Assert-True 'second run of the same plan writes nothing' ($creates.Count -eq $before -and (Get-ErrorCodes) -ccontains 'E_PLAN_STALE' -and (Get-Content -LiteralPath (Get-JournalPath $id) -Raw) -ceq $journalText)
$allReuse = @{}
foreach ($key in @('valueList:Region', 'value:Region/APAC', 'value:Region/EMEA', 'objectType:Vendor', 'propertyDef:Region', 'propertyDef:Vendor Ref', 'propertyDef:Invoice Number')) { $allReuse[$key] = 'reuse' }
$id2 = New-TestPlan -Actions $allReuse
Invoke-Apply $id2 $true
Assert-True 'fresh plan after apply (all reuse) creates nothing' ($creates.Count -eq $before -and $result.errors.Count -eq 0) "creates=$($creates.Count) errors=$((Get-ErrorCodes) -join ',')"

# 9. Recheck before each create stops on a foreign match.
Reset-Store
$id = New-TestPlan
[void](Add-StoreRecord 'propertyDef' 'invoice number ')
Invoke-Apply $id $true
$journal = Get-Journal $id
Assert-True 'foreign match found at recheck stops the run' ((Get-ErrorCodes) -ccontains 'E_PLAN_STALE' -and $creates.Count -eq 6 -and $journal.status -ceq 'failed' -and @($journal.entries | Where-Object { $_.rollback }).Count -eq 6) "creates=$($creates.Count) status=$($journal.status)"

# 10. Rollback touches only journal IDs, in order.
Reset-Store
$id = New-TestPlan
Invoke-Apply $id $true
$foreign = Add-StoreRecord 'propertyDef' 'Not Ours'
$journal = Get-Journal $id
Invoke-Rollback $id $false
Assert-True 'rollback dry run removes nothing' ($removes.Count -eq 0 -and @($result.items | Where-Object { $_.action -ceq 'delete' }).Count -eq 7)
Invoke-Rollback $id $true
$journalIds = @($journal.entries | Where-Object { $_.rollback } | ForEach-Object { [int]$_.vaultId })
$removedIds = @($removes | ForEach-Object { $_.id })
Assert-True 'rollback ok' ($result.errors.Count -eq 0) "errors=$((Get-ErrorCodes) -join ',')"
Assert-True 'rollback removes only journal IDs' (@($removedIds | Where-Object { $journalIds -notcontains $_ }).Count -eq 0 -and $removedIds.Count -eq 7)
Assert-True 'rollback leaves the foreign item' (@($store | Where-Object { $_.id -eq $foreign.id }).Count -eq 1)
$removeOrder = ($removes | ForEach-Object { $_.kind }) -join ','
Assert-True 'rollback order properties, types, values, lists' ($removeOrder -ceq 'propertyDef,propertyDef,propertyDef,objectType,value,value,valueList') $removeOrder
Assert-True 'implicit items not removed separately, gone with their parent' (@($removes | Where-Object { $_.kind -like 'implicit*' }).Count -eq 0 -and @($store | Where-Object { $_.kind -ceq 'class' -or $_.role -in @('owner', 'default') }).Count -eq 0)
Assert-True 'counts back to before, except the foreign item' (([int]$result.counts.after.properties -eq [int]$journal.countsBefore.properties + 1) -and
    ([int]$result.counts.after.objectTypes -eq [int]$journal.countsBefore.objectTypes) -and ([int]$result.counts.after.valueLists -eq [int]$journal.countsBefore.valueLists) -and
    (@($result.warnings | Where-Object { $_.code -ceq 'W_COUNTS_DIFFER' }).Count -eq 1))
$removedBefore = $removes.Count
Invoke-Rollback $id $true
Assert-True 'second rollback removes nothing' ($removes.Count -eq $removedBefore)
Reset-Store
$id = New-TestPlan
Invoke-Apply $id $true
Invoke-Rollback $id $true
$journal = Get-Journal $id
Assert-True 'counts back to the pre-apply state' (@($result.observations | Where-Object { $_.question -ceq 'counts back to the pre-apply state' -and $_.match }).Count -eq 1 -and $store.Count -eq 0)

# 10b. Full lifecycle with automatic items: report groups and counts check.
$removedKinds = @($result.rollbackRemoved | Where-Object { $_.kind -in @('valueList', 'value', 'objectType', 'propertyDef') })
$removedAuto = @($result.rollbackRemoved | Where-Object { $_.kind -in @('implicitClass', 'implicitPropertyDef', 'ownerPropertyDef') })
Assert-True 'apply then rollback: counts equal countsBefore' ($result.countsCheck.match -and $result.countsCheck.delta.Count -eq 0 -and
    [int]$result.counts.after.properties -eq [int]$journal.countsBefore.properties -and [int]$result.counts.after.classes -eq [int]$journal.countsBefore.classes) "delta=$($result.countsCheck.delta | ConvertTo-Json -Compress)"
Assert-True 'rollback groups: 7 removed, 4 automatic gone, 0 remaining' ($removedKinds.Count -eq 7 -and $removedAuto.Count -eq 4 -and $result.rollbackRemaining.Count -eq 0) "removed=$($removedKinds.Count) auto=$($removedAuto.Count) remaining=$($result.rollbackRemaining.Count)"

# 10c. Foreign lookup to a created type: E_IN_USE, groups and counts delta still reported.
function Test-ForeignOnType([string]$Label, [string]$ForeignName, [string]$Role = 'foreign') {
    Reset-Store
    $testId = New-TestPlan
    Invoke-Apply $testId $true
    $type = $script:creates | Where-Object { $_.kind -ceq 'objectType' }
    $foreignRecord = Add-StoreRecord 'propertyDef' $ForeignName '' 0 0 $type.id $Role
    Invoke-Rollback $testId $true
    $stopped = @($result.rollbackRemaining | Where-Object { $_.kind -ceq 'objectType' -and $_.reason -like 'stopped here: E_IN_USE*' })
    $notReached = @($result.rollbackRemaining | Where-Object { $_.reason -ceq 'not reached: rollback stopped earlier' })
    Assert-True $Label ((Get-ErrorCodes) -ccontains 'E_IN_USE' -and @($script:removes | Where-Object { $_.kind -ceq 'objectType' }).Count -eq 0 -and
        @($script:store | Where-Object { $_.id -eq $foreignRecord.id }).Count -eq 1 -and $stopped.Count -eq 1 -and $notReached.Count -eq 3 -and
        $result.rollbackRemoved.Count -eq 3 -and -not $result.countsCheck.match -and @($result.warnings | Where-Object { $_.code -ceq 'W_COUNTS_DIFFER' }).Count -eq 1) "errors=$((Get-ErrorCodes) -join ',') stopped=$($stopped.Count) notReached=$($notReached.Count) removed=$($result.rollbackRemoved.Count)"
}
Test-ForeignOnType 'foreign lookup to a created type gives E_IN_USE with groups' 'Vendor Link'
Test-ForeignOnType 'foreign "Owner (Other)" to a created type gives E_IN_USE' 'Owner (Other)'
Test-ForeignOnType 'foreign "Owner (Vendor)" to the type (name only) gives E_IN_USE' 'Owner (Vendor)'

# 10d. Foreign lookup to a created value list: E_IN_USE.
Reset-Store
$id = New-TestPlan
Invoke-Apply $id $true
$list = $creates | Where-Object { $_.kind -ceq 'valueList' }
[void](Add-StoreRecord 'propertyDef' 'Owner (Region)' '' 0 0 $list.id 'foreign')
Invoke-Rollback $id $true
Assert-True 'foreign lookup to a created value list gives E_IN_USE' ((Get-ErrorCodes) -ccontains 'E_IN_USE' -and @($removes | Where-Object { $_.kind -ceq 'valueList' }).Count -eq 0) "errors=$((Get-ErrorCodes) -join ',')"

# 10e. Journal written before ownerPropertyDef entries existed: the live OwnerPropertyDef is still exempt.
Reset-Store
$id = New-TestPlan
Invoke-Apply $id $true
$old = Get-Journal $id
$old.entries = @($old.entries | Where-Object { $_.kind -cne 'ownerPropertyDef' })
$old | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath (Get-JournalPath $id) -Encoding utf8NoBOM
Invoke-Rollback $id $true
Assert-True 'old journal without owner entries rolls back to the pre-apply counts' ($result.errors.Count -eq 0 -and $result.countsCheck.match -and $store.Count -eq 0) "errors=$((Get-ErrorCodes) -join ',')"

# 10f. Created object type without an owner property: W_IMPLICIT_MISSING.
Reset-Store
$script:noOwner = $true
$id = New-TestPlan
Invoke-Apply $id $true
Assert-True 'missing owner property gives W_IMPLICIT_MISSING' (@($result.warnings | Where-Object { $_.code -ceq 'W_IMPLICIT_MISSING' }).Count -eq 1)

# 11. Rollback name check.
Reset-Store
$id = New-TestPlan
Invoke-Apply $id $true
($store | Where-Object { $_.kind -ceq 'propertyDef' -and $_.name -ceq 'Invoice Number' }).name = 'Renamed'
Invoke-Rollback $id $true
Assert-True 'rollback refused on name mismatch, nothing removed' ((Get-ErrorCodes) -ccontains 'E_NAME_CHECK' -and $removes.Count -eq 0) "errors=$((Get-ErrorCodes) -join ',') removes=$($removes.Count)"

# 12. Rollback without a journal touches nothing.
Reset-Store
$id = New-TestPlan
Invoke-Rollback $id $true
Assert-True 'rollback without journal refused' ((Get-ErrorCodes) -ccontains 'E_NOT_OURS' -and $removes.Count -eq 0 -and $connects -eq 0)

# 13. Step 8c: workflows, states and manual transitions.
function New-WorkflowPlan([hashtable]$Actions = @{}, [hashtable]$TransitionExtra = @{}, [hashtable]$StateExtra = @{}, [switch]$WithUnsupported) {
    $workflows = foreach ($prefix in @('A', 'B')) {
        $states = @('Draft', 'Review', 'Done') | ForEach-Object { [ordered]@{ id = "$prefix-$($_.ToLowerInvariant())"; name = "$prefix $_"; x = 0; y = 0; source = 'Extracted' } }
        $transitions = @(
            [ordered]@{ from = "$prefix-draft"; to = "$prefix-review"; name = "$prefix Submit"; automatic = $false; source = 'Extracted' },
            [ordered]@{ from = "$prefix-review"; to = "$prefix-done"; name = "$prefix Complete"; automatic = $false; source = 'Extracted' })
        [ordered]@{ name = "Flow $prefix"; states = @($states); transitions = $transitions; source = 'Extracted' }
    }
    foreach ($field in $TransitionExtra.Keys) { $workflows[0].transitions[0][$field] = $TransitionExtra[$field] }
    foreach ($field in $StateExtra.Keys) { $workflows[0].states[0][$field] = $StateExtra[$field] }
    $blueprint = [ordered]@{
        version = '1.0'; approval = [ordered]@{ design = $true; approvedBy = 'test'; date = '2026-11-12' }
        valueLists = @(); objectTypes = @(); propertyDefs = @(); classes = @(); workflows = @($workflows)
    }
    $id = [guid]::NewGuid().ToString()
    $blueprintPath = Join-Path $tempRoot "$id.blueprint.json"
    $blueprint | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $blueprintPath -Encoding utf8NoBOM
    $items = [System.Collections.Generic.List[object]]::new()
    $pairs = foreach ($wf in $workflows) { , @('workflow', $wf.name) }
    $pairs += foreach ($wf in $workflows) { foreach ($s in $wf.states) { , @('state', "$($wf.name)/$($s.name)") } }
    $pairs += foreach ($wf in $workflows) { foreach ($t in $wf.transitions) { , @('transition', "$($wf.name)/$($t.name)") } }
    foreach ($pair in $pairs) {
        $action = if ($Actions.ContainsKey("$($pair[0]):$($pair[1])")) { $Actions["$($pair[0]):$($pair[1])"] } else { 'create' }
        $item = [ordered]@{ kind = $pair[0]; key = $pair[1]; name = ($pair[1] -split '/')[-1]; alias = ''; action = $action; reason = '' }
        if ($action -ceq 'reuse') {
            $hit = @($script:store | Where-Object { $_.kind -ceq $pair[0] -and $_.name -ceq $item.name })
            if ($hit.Count -gt 0) { $item.vaultId = $hit[0].id }
        }
        $items.Add($item)
    }
    if ($WithUnsupported) { $items.Add([ordered]@{ kind = 'view'; key = 'All Agreements'; name = 'All Agreements'; alias = ''; action = 'create'; reason = '' }) }
    $plan = [ordered]@{
        planId = $id; blueprintPath = $blueprintPath
        blueprintSha256 = (Get-FileHash -LiteralPath $blueprintPath -Algorithm SHA256).Hash.ToLowerInvariant()
        target = [ordered]@{ vaultName = 'testVault'; vaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }
        fingerprint = 'x'; summary = [ordered]@{ create = 0; reuse = 0; implicit = 0; conflict = 0 }
        items = @($items); designApproved = $true
    }
    $plan | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $PlanDirectory "$id.json") -Encoding utf8NoBOM
    return $id
}

# 13a. Dry run on a workflow plan writes nothing.
Reset-Store
$id = New-WorkflowPlan
Invoke-Apply $id $false
$wouldCreate = @($result.items | Where-Object { $_.action -ceq 'create' }).Count
Assert-True 'workflow dry run: 12 would-create, nothing written' ($creates.Count -eq 0 -and $wouldCreate -eq 12 -and $result.errors.Count -eq 0 -and -not (Test-Path (Get-JournalPath $id))) "wouldCreate=$wouldCreate errors=$((Get-ErrorCodes) -join ',')"

# 13b. Apply workflows only: order, journal, readback.
Reset-Store
$id = New-WorkflowPlan
Invoke-Apply $id $true
$order = ($creates | ForEach-Object { $_.kind }) -join ','
Assert-True 'workflow apply ok' ($result.errors.Count -eq 0) "errors=$((Get-ErrorCodes) -join ',')"
Assert-True 'apply order workflows, states, transitions' ($order -ceq 'workflow,workflow,state,state,state,state,state,state,transition,transition,transition,transition') $order
$wfA = ($creates | Where-Object { $_.kind -ceq 'workflow' -and $_.name -ceq 'Flow A' }).id
Assert-True 'states created in their own workflow' (@($creates | Where-Object { $_.kind -ceq 'state' -and $_.name -like 'A *' -and $_.parentId -eq $wfA }).Count -eq 3)
$transitionsOk = @($creates | Where-Object { $_.kind -ceq 'transition' } | Where-Object {
    $t = $_
    $fromState = $creates | Where-Object { $_.kind -ceq 'state' -and $_.ref -ceq $t.from }
    $toState = $creates | Where-Object { $_.kind -ceq 'state' -and $_.ref -ceq $t.to }
    $t.targetId -eq $fromState.id -and $t.secondId -eq $toState.id -and $fromState.parentId -eq $t.parentId
}).Count
Assert-True 'each transition references the right from and to states' ($transitionsOk -eq 4) "ok=$transitionsOk"
$journal = Get-Journal $id
Assert-True 'workflow journal: 12 rollback entries, status complete, parent IDs' (@($journal.entries | Where-Object { $_.rollback }).Count -eq 12 -and $journal.status -ceq 'complete' -and
    @($journal.entries | Where-Object { $_.kind -in @('state', 'transition') -and [int]$_.workflowId -le 0 }).Count -eq 0 -and
    @($journal.entries | Where-Object { $_.kind -ceq 'transition' -and $_.fromRef -and $_.toRef -and [int]$_.fromStateId -gt 0 -and [int]$_.toStateId -gt 0 }).Count -eq 4)
Assert-True 'workflow readback 12 match' ($result.readback.Count -eq 12 -and @($result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0) "readback=$(($result.readback | ForEach-Object { "$($_.key)=$($_.status) $($_.detail)" }) -join '; ')"
Assert-True 'no automatic workflow items in the mock, observation recorded' (@($journal.entries | Where-Object { $_.kind -like 'automatic*' }).Count -eq 0 -and
    @($result.observations | Where-Object { $_.question -ceq 'workflow automatic items' -and $_.statesAfterShell -eq 0 -and $_.transitionsAfterShell -eq 0 }).Count -eq 2)
Assert-True 'counts: workflows +2' ([int]$result.counts.after.workflows -eq [int]$result.counts.before.workflows + 2)

# 13c. Readback catches a transition moved to another state.
$moved = $store | Where-Object { $_.kind -ceq 'transition' -and $_.name -ceq 'A Submit' }
$saved = $moved.to
$moved.to = $moved.from
$script:result = New-TestResult
Invoke-ReadbackPlan $id
Assert-True 'readback reports a transition with a wrong to state' (@($result.readback | Where-Object { $_.status -ceq 'mismatch' -and $_.key -ceq 'Flow A/A Submit' }).Count -eq 1)
$moved.to = $saved

# 13d. Second apply of the same plan refused; fresh all-reuse plan creates nothing.
$before = $creates.Count
Invoke-Apply $id $true
Assert-True 'second workflow apply refused (journal exists)' ($creates.Count -eq $before -and (Get-ErrorCodes) -ccontains 'E_PLAN_STALE')
$allReuse = @{}
foreach ($record in @($store | Where-Object { $_.kind -ceq 'workflow' })) {
    $allReuse["workflow:$($record.name)"] = 'reuse'
    foreach ($child in @($store | Where-Object { $_.parentId -eq $record.id })) { $allReuse["$($child.kind):$($record.name)/$($child.name)"] = 'reuse' }
}
$id2 = New-WorkflowPlan -Actions $allReuse
Invoke-Apply $id2 $true
Assert-True 'fresh workflow plan after apply (all reuse) creates nothing' ($creates.Count -eq $before -and $result.errors.Count -eq 0) "errors=$((Get-ErrorCodes) -join ',')"

# 13e. Rollback: journal IDs only; each workflow removed whole, its states and transitions checked gone; counts back.
$foreignWorkflow = Add-StoreRecord 'workflow' 'Foreign Flow'
Invoke-Rollback $id $true
$journal = Get-Journal $id
$journalIds = @($journal.entries | Where-Object { $_.rollback } | ForEach-Object { [int]$_.vaultId })
$removeOrder = (($removes | ForEach-Object { $_.kind }) | Select-Object -Unique) -join ','
Assert-True 'workflow rollback ok' ($result.errors.Count -eq 0) "errors=$((Get-ErrorCodes) -join ',')"
Assert-True 'workflow rollback removes only journal IDs' ($removes.Count -eq 2 -and @($removes | Where-Object { $journalIds -notcontains $_.id }).Count -eq 0 -and @($store | Where-Object { $_.id -eq $foreignWorkflow.id }).Count -eq 1)
Assert-True 'workflows removed whole (RemoveWorkflowAdmin only), no per-child removal' ($removeOrder -ceq 'workflow') $removeOrder
Assert-True 'states and transitions reported removed with their workflow, journal marked' (@($result.items | Where-Object { $_.reason -ceq 'removed with its workflow' }).Count -eq 10 -and
    @($journal.entries | Where-Object { $_.kind -in @('state', 'transition') -and $_.removedWith -ceq 'workflow' -and $_.removedAt }).Count -eq 10 -and
    @($result.warnings | Where-Object { $_.code -ceq 'W_IMPLICIT_REMAINS' }).Count -eq 0 -and $result.rollbackRemoved.Count -eq 12) "removed=$($result.rollbackRemoved.Count)"
Assert-True 'observation: workflow children gone after workflow removal' (@($result.observations | Where-Object { $_.question -ceq 'workflow children gone after workflow removal' -and $_.stillFound -eq 0 }).Count -eq 2)
Assert-True 'workflow rollback counts: workflows delta +1 (foreign only)' ($result.countsCheck.delta.Count -eq 1 -and [int]$result.countsCheck.delta.workflows -eq 1 -and $result.rollbackRemaining.Count -eq 0)

# 13f. Foreign workflow named like the second workflow: E_PLAN_STALE after the creates before it.
Reset-Store
$id = New-WorkflowPlan
[void](Add-StoreRecord 'workflow' ' flow b')
Invoke-Apply $id $true
$journal = Get-Journal $id
Assert-True 'foreign workflow name stops the run after the first workflow' ((Get-ErrorCodes) -ccontains 'E_PLAN_STALE' -and $creates.Count -eq 1 -and $creates[0].name -ceq 'Flow A' -and $journal.status -ceq 'failed' -and @($journal.entries | Where-Object { $_.rollback }).Count -eq 1) "creates=$($creates.Count) status=$($journal.status)"

# 13g. Stale plan refused.
Reset-Store
$id = New-WorkflowPlan
$script:verifyResult = @{ ok = $false; errors = @(@{ code = 'E_PLAN_STALE'; message = 'Vault fingerprint changed.'; where = 'fingerprint' }) }
Invoke-Apply $id $true
Assert-True 'stale workflow plan refused' ((Get-ErrorCodes) -ccontains 'E_PLAN_STALE' -and $creates.Count -eq 0 -and -not (Test-Path (Get-JournalPath $id)))

# 13h. A class using the created workflow: E_IN_USE, nothing of the workflow removed.
Reset-Store
$id = New-WorkflowPlan
Invoke-Apply $id $true
$wfA = ($creates | Where-Object { $_.kind -ceq 'workflow' -and $_.name -ceq 'Flow A' }).id
[void](Add-StoreRecord 'class' 'Agreement' '' 0 0 $wfA 'workflowUser')
Invoke-Rollback $id $true
Assert-True 'class using the workflow gives E_IN_USE before any child of it is removed' ((Get-ErrorCodes) -ccontains 'E_IN_USE' -and
    @($removes | Where-Object { $_.id -eq $wfA -or @($store | Where-Object { $_.parentId -eq $wfA }).Count -lt 5 }).Count -eq 0 -and $result.rollbackRemaining.Count -gt 0) "errors=$((Get-ErrorCodes) -join ',') removes=$($removes.Count)"

# 13i. Create of an unsupported kind refused next to workflow creates.
Reset-Store
$id = New-WorkflowPlan -WithUnsupported
Invoke-Apply $id $true
Assert-True 'unsupported kind refused in a workflow plan' (@($result.errors | Where-Object { $_.code -ceq 'E_UNSUPPORTED' -and $_.message -ceq 'Create of view is not supported.' }).Count -eq 1 -and $creates.Count -eq 0)

# 13j. Fields outside the 8c scope refused with E_UNSUPPORTED.
foreach ($case in @(
    @{ label = 'automatic transition'; transition = @{ automatic = $true }; state = @{} },
    @{ label = 'transition condition'; transition = @{ condition = @{ trigger = 'x' } }; state = @{} },
    @{ label = 'transition description'; transition = @{ description = 'text' }; state = @{} },
    @{ label = 'state description'; transition = @{}; state = @{ description = 'text' } })) {
    Reset-Store
    $id = New-WorkflowPlan -TransitionExtra $case.transition -StateExtra $case.state
    Invoke-Apply $id $true
    Assert-True "out-of-scope $($case.label) refused" ((Get-ErrorCodes) -ccontains 'E_UNSUPPORTED' -and $creates.Count -eq 0 -and -not (Test-Path (Get-JournalPath $id))) "errors=$((Get-ErrorCodes) -join ',')"
}

# 13k. State added to an existing (reused) workflow refused.
Reset-Store
$existing = Add-StoreRecord 'workflow' 'Flow A'
$id = New-WorkflowPlan -Actions @{ 'workflow:Flow A' = 'reuse' }
Invoke-Apply $id $true
Assert-True 'state create in an existing workflow refused' (@($result.errors | Where-Object { $_.code -ceq 'E_UNSUPPORTED' -and $_.where -like 'state.Flow A/*' }).Count -eq 3 -and $creates.Count -eq 0)

# 13l. Automatic state added by M-Files: journaled rollback false, gone with its workflow.
Reset-Store
$script:autoState = $true
$id = New-WorkflowPlan
Invoke-Apply $id $true
$journal = Get-Journal $id
$auto = @($journal.entries | Where-Object { $_.kind -ceq 'automaticState' })
Assert-True 'automatic state journaled with rollback false and W_AUTOMATIC_ITEM' ($auto.Count -eq 2 -and @($auto | Where-Object { $_.rollback }).Count -eq 0 -and
    @($result.warnings | Where-Object { $_.code -ceq 'W_AUTOMATIC_ITEM' }).Count -eq 2 -and @($result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0) "auto=$($auto.Count) readback=$(($result.readback | Where-Object { $_.status -cne 'match' } | ForEach-Object { "$($_.key) $($_.detail)" }) -join '; ')"
Invoke-Rollback $id $true
Assert-True 'automatic state not removed separately, gone with its workflow, counts match' ($result.errors.Count -eq 0 -and @($removes | Where-Object { $auto.vaultId -contains $_.id }).Count -eq 0 -and
    @($store | Where-Object { $_.kind -ceq 'state' }).Count -eq 0 -and $result.countsCheck.match -and @($result.rollbackRemoved | Where-Object { $_.kind -ceq 'automaticState' }).Count -eq 2) "errors=$((Get-ErrorCodes) -join ',')"

# 13m. Fallback: journal children still found after the workflow is gone are removed by ID with W_IMPLICIT_REMAINS.
Reset-Store
$id = New-WorkflowPlan
Invoke-Apply $id $true
$script:leaveChildren = $true
Invoke-Rollback $id $true
$journal = Get-Journal $id
Assert-True 'fallback: children left after workflow removal are removed by ID' ($result.errors.Count -eq 0 -and
    @($removes | Where-Object { $_.kind -ceq 'workflow' }).Count -eq 2 -and @($removes | Where-Object { $_.kind -in @('state', 'transition') }).Count -eq 10 -and
    @($result.warnings | Where-Object { $_.code -ceq 'W_IMPLICIT_REMAINS' }).Count -eq 10 -and
    @($result.items | Where-Object { $_.reason -ceq 'removed by ID (fallback)' }).Count -eq 10 -and
    @($store | Where-Object { $_.kind -in @('state', 'transition') }).Count -eq 0 -and $journal.status -ceq 'rolledBack') "errors=$((Get-ErrorCodes) -join ',') removes=$($removes.Count)"
Assert-True 'fallback: observation records children still found' (@($result.observations | Where-Object { $_.question -ceq 'workflow children gone after workflow removal' -and $_.stillFound -gt 0 }).Count -eq 2)

# 13n-13o. A foreign state or transition inside a created workflow blocks its removal (E_IN_USE).
foreach ($case in @(@{ label = 'state'; kind = 'state' }, @{ label = 'transition'; kind = 'transition' })) {
    Reset-Store
    $id = New-WorkflowPlan
    Invoke-Apply $id $true
    $wfA = ($creates | Where-Object { $_.kind -ceq 'workflow' -and $_.name -ceq 'Flow A' }).id
    $stateA = ($creates | Where-Object { $_.kind -ceq 'state' -and $_.parentId -eq $wfA } | Select-Object -First 1).id
    $foreign = if ($case.kind -ceq 'state') { Add-StoreRecord 'state' 'Foreign State' '' 0 $wfA } else { Add-StoreRecord 'transition' 'Foreign Step' '' 0 $wfA 0 'foreign' $stateA $stateA }
    Invoke-Rollback $id $true
    $stopped = @($result.rollbackRemaining | Where-Object { $_.kind -ceq 'workflow' -and $_.reason -like 'stopped here: E_IN_USE*' })
    Assert-True "foreign $($case.label) in a created workflow gives E_IN_USE; workflow and children kept" ((Get-ErrorCodes) -ccontains 'E_IN_USE' -and
        @($removes | Where-Object { $_.id -eq $wfA }).Count -eq 0 -and @($store | Where-Object { $_.parentId -eq $wfA }).Count -eq 6 -and
        @($store | Where-Object { $_.id -eq $foreign.id }).Count -eq 1 -and $stopped.Count -eq 1) "errors=$((Get-ErrorCodes) -join ',') stopped=$($stopped.Count)"
}

# 14. Step 8d: classes with associated properties and workflow links.
function New-ClassPlan([hashtable]$ClassExtra = @{}, [hashtable]$AssocExtra = @{}, [object[]]$ExtraAssoc = @()) {
    $classes = @(
        [ordered]@{ name = 'Agreement'; alias = 'T.Agreement'; objectType = 'Document'; workflow = 'Flow A'; workflowMode = 'forced'
            properties = @([ordered]@{ name = 'Region' }, [ordered]@{ name = 'Invoice Number'; required = $true }) },
        [ordered]@{ name = 'Vendor Contract'; alias = 'T.VendorContract'; objectType = 'Vendor'; workflow = $null; workflowMode = 'default'
            properties = @([ordered]@{ name = 'Customer' }, [ordered]@{ name = 'Due Date'; required = $true }) },
        [ordered]@{ name = 'Invoice'; alias = 'T.Invoice'; objectType = 'Document'; workflow = $null
            properties = @([ordered]@{ name = 'Invoice Number'; required = $true }, [ordered]@{ name = 'Due Date' }) })
    foreach ($field in $ClassExtra.Keys) { $classes[0][$field] = $ClassExtra[$field] }
    foreach ($field in $AssocExtra.Keys) { $classes[0].properties[0][$field] = $AssocExtra[$field] }
    $classes[0].properties = @($classes[0].properties) + @($ExtraAssoc)
    $blueprint = [ordered]@{
        version = '1.0'; approval = [ordered]@{ design = $true; approvedBy = 'test'; date = '2026-11-12' }
        valueLists = @([ordered]@{ name = 'Region'; alias = 'T.Region'; values = @([ordered]@{ name = 'APAC' }) })
        objectTypes = @([ordered]@{ name = 'Document'; mode = 'reuse' }, [ordered]@{ name = 'Vendor'; plural = 'Vendors'; alias = 'T.Vendor' },
            [ordered]@{ name = 'Customer'; plural = 'Customers'; alias = 'T.Customer' })
        propertyDefs = @(
            [ordered]@{ name = 'Region'; alias = 'T.PropRegion'; dataType = 'Lookup'; lookupTarget = [ordered]@{ kind = 'valueList'; name = 'Region' } },
            [ordered]@{ name = 'Invoice Number'; alias = 'T.InvoiceNo'; dataType = 'Text' },
            [ordered]@{ name = 'Due Date'; alias = 'T.DueDate'; dataType = 'Date' })
        workflows = @([ordered]@{ name = 'Flow A'; states = @([ordered]@{ id = 'a-draft'; name = 'A Draft' }, [ordered]@{ id = 'a-done'; name = 'A Done' })
            transitions = @([ordered]@{ from = 'a-draft'; to = 'a-done'; name = 'A Finish' }) })
        classes = $classes
    }
    $id = [guid]::NewGuid().ToString()
    $blueprintPath = Join-Path $tempRoot "$id.blueprint.json"
    $blueprint | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $blueprintPath -Encoding utf8NoBOM
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($pair in @(@('valueList', 'Region'), @('value', 'Region/APAC'), @('objectType', 'Vendor'), @('objectType', 'Customer'),
        @('propertyDef', 'Region'), @('propertyDef', 'Invoice Number'), @('propertyDef', 'Due Date'), @('workflow', 'Flow A'),
        @('state', 'Flow A/A Draft'), @('state', 'Flow A/A Done'), @('transition', 'Flow A/A Finish'),
        @('class', 'Agreement'), @('class', 'Vendor Contract'), @('class', 'Invoice'))) {
        $items.Add([ordered]@{ kind = $pair[0]; key = $pair[1]; name = ($pair[1] -split '/')[-1]; alias = ''; action = 'create'; reason = '' })
    }
    $items.Add([ordered]@{ kind = 'objectType'; key = 'Document'; name = 'Document'; alias = ''; action = 'reuse'; reason = ''; vaultId = 0 })
    foreach ($type in @('Vendor', 'Customer')) {
        foreach ($kind in @('class', 'propertyDef')) { $items.Add([ordered]@{ kind = $kind; key = $type; name = $type; alias = ''; action = 'implicit'; reason = 'Created with the object type.' }) }
    }
    $plan = [ordered]@{
        planId = $id; blueprintPath = $blueprintPath
        blueprintSha256 = (Get-FileHash -LiteralPath $blueprintPath -Algorithm SHA256).Hash.ToLowerInvariant()
        target = [ordered]@{ vaultName = 'testVault'; vaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }
        fingerprint = 'x'; summary = [ordered]@{ create = 14; reuse = 1; implicit = 4; conflict = 0 }
        items = @($items); designApproved = $true
    }
    $plan | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $PlanDirectory "$id.json") -Encoding utf8NoBOM
    return $id
}
function Get-StoreId([string]$Kind, [string]$Name) { return [int]($script:store | Where-Object { $_.kind -ceq $Kind -and $_.name -ceq $Name -and $_.role -cne 'default' -and $_.role -cne 'owner' } | Select-Object -First 1).id }

# 14a. Dry run writes nothing.
Reset-Store
$id = New-ClassPlan
Invoke-Apply $id $false
$wouldCreate = @($result.items | Where-Object { $_.action -ceq 'create' }).Count
Assert-True 'class dry run: 14 would-create, nothing written' ($creates.Count -eq 0 -and $wouldCreate -eq 14 -and $result.errors.Count -eq 0 -and -not (Test-Path (Get-JournalPath $id))) "wouldCreate=$wouldCreate errors=$((Get-ErrorCodes) -join ',')"

# 14b. Apply: order, bindings, journal, readback.
Reset-Store
$id = New-ClassPlan
Invoke-Apply $id $true
$order = ($creates | ForEach-Object { $_.kind }) -join ','
Assert-True 'class apply ok' ($result.errors.Count -eq 0) "errors=$((Get-ErrorCodes) -join ',')"
Assert-True 'apply order ends with classes after workflows' ($order -ceq 'valueList,value,objectType,objectType,propertyDef,propertyDef,propertyDef,workflow,state,state,transition,class,class,class') $order
$invoice = ($creates | Where-Object { $_.kind -ceq 'class' -and $_.name -ceq 'Invoice' }).binding
Assert-True 'Invoice on Document, no workflow, two associations, required flag' ($invoice.objectTypeId -eq 0 -and $invoice.workflowId -eq 0 -and -not $invoice.forceWorkflow -and
    (($invoice.associations | ForEach-Object { $_.name }) -join '|') -ceq 'Invoice Number|Due Date' -and (($invoice.associations | ForEach-Object { [bool]$_.required }) -join '|') -ceq 'True|False' -and
    $invoice.associations[0].propertyId -eq (Get-StoreId 'propertyDef' 'Invoice Number')) "assocs=$($invoice.associations | ConvertTo-Json -Compress)"
$vendorContract = ($creates | Where-Object { $_.kind -ceq 'class' -and $_.name -ceq 'Vendor Contract' }).binding
$customerTypeId = Get-StoreId 'objectType' 'Customer'
$customerDefault = ($store | Where-Object { $_.role -ceq 'default' -and $_.parentId -eq $customerTypeId }).id
Assert-True 'class on a created custom type binds the implicit property by DefaultPropertyDef ID' ($vendorContract.objectTypeId -eq (Get-StoreId 'objectType' 'Vendor') -and
    $vendorContract.associations[0].propertyId -eq $customerDefault -and $vendorContract.associations[0].source -ceq 'implicit' -and [bool]$vendorContract.associations[1].required) "assocs=$($vendorContract.associations | ConvertTo-Json -Compress)"
$agreement = ($creates | Where-Object { $_.kind -ceq 'class' -and $_.name -ceq 'Agreement' }).binding
Assert-True 'class linked to a created workflow, forced' ($agreement.workflowId -eq (Get-StoreId 'workflow' 'Flow A') -and $agreement.forceWorkflow -and $agreement.namePropertyDef -eq 0)
$journal = Get-Journal $id
$classEntries = @($journal.entries | Where-Object { $_.kind -ceq 'class' })
Assert-True 'journal: 3 class entries with object type, workflow, forced flag, associations in blueprint order' ($classEntries.Count -eq 3 -and $journal.status -ceq 'complete' -and
    @($classEntries | Where-Object { $_.rollback -and $_.Contains('objectTypeId') -and $_.Contains('workflowId') -and $_.Contains('forceWorkflow') -and @($_.associations).Count -eq 2 }).Count -eq 3 -and
    ((@($classEntries | Where-Object { $_.name -ceq 'Agreement' })[0].associations | ForEach-Object { "$($_.name)=$([bool]$_.required)" }) -join '|') -ceq 'Region=False|Invoice Number=True')
$classReadback = @($result.readback | Where-Object { $_.kind -ceq 'class' })
Assert-True 'class readback: 3 match (workflow and ForceWorkflow read back), all 21 entries match' ($classReadback.Count -eq 3 -and @($classReadback | Where-Object { $_.status -cne 'match' }).Count -eq 0 -and
    $result.readback.Count -eq 21 -and @($result.readback | Where-Object { $_.status -cne 'match' }).Count -eq 0) "readback=$(($result.readback | Where-Object { $_.status -cne 'match' } | ForEach-Object { "$($_.key) $($_.detail)" }) -join '; ') count=$($result.readback.Count)"
Assert-True 'system properties ignored: no W_EXTRA_PROPERTY' (@($result.warnings | Where-Object { $_.code -ceq 'W_EXTRA_PROPERTY' }).Count -eq 0)
$implicitClassIds = @($journal.entries | Where-Object { $_.kind -ceq 'implicitClass' -and -not $_.rollback } | ForEach-Object { [int]$_.vaultId })
Assert-True 'implicit classes journaled (rollback false), not created by the bridge' ($implicitClassIds.Count -eq 2 -and
    @($creates | Where-Object { $_.kind -ceq 'class' -and $implicitClassIds -contains $_.id }).Count -eq 0 -and @($creates | Where-Object { $_.kind -ceq 'class' -and $_.name -in @('Vendor', 'Customer') }).Count -eq 0)
Assert-True 'counts: classes +5 (3 created, 2 implicit), workflows +1' ([int]$result.counts.after.classes -eq [int]$result.counts.before.classes + 5 -and [int]$result.counts.after.workflows -eq [int]$result.counts.before.workflows + 1)

# 14c. Readback mismatch on a wrong required flag; extra property only warns.
$invoiceRecord = $store | Where-Object { $_.kind -ceq 'class' -and $_.name -ceq 'Invoice' }
$invoiceNumberId = Get-StoreId 'propertyDef' 'Invoice Number'
($invoiceRecord.assocs | Where-Object { $_.propertyId -eq $invoiceNumberId }).required = $false
$agreementRecord = $store | Where-Object { $_.kind -ceq 'class' -and $_.name -ceq 'Agreement' }
$agreementRecord.assocs = @($agreementRecord.assocs) + @([pscustomobject]@{ propertyId = 999; required = $false })
$script:result = New-TestResult
Invoke-ReadbackPlan $id
Assert-True 'readback reports a wrong required flag as a mismatch' (@($result.readback | Where-Object { $_.status -ceq 'mismatch' -and $_.key -ceq 'Invoice' -and $_.detail -like '*required*' }).Count -eq 1) "readback=$(($result.readback | Where-Object { $_.status -cne 'match' } | ForEach-Object { "$($_.key) $($_.detail)" }) -join '; ')"
Assert-True 'unlisted extra property gives W_EXTRA_PROPERTY, class still matches' (@($result.warnings | Where-Object { $_.code -ceq 'W_EXTRA_PROPERTY' -and $_.where -ceq 'class.Agreement' }).Count -eq 1 -and
    @($result.readback | Where-Object { $_.key -ceq 'Agreement' -and $_.kind -ceq 'class' -and $_.status -ceq 'match' }).Count -eq 1)
($invoiceRecord.assocs | Where-Object { $_.propertyId -eq $invoiceNumberId }).required = $true
$agreementRecord.assocs = @($agreementRecord.assocs | Where-Object { $_.propertyId -ne 999 })

# 14d. Second apply of the same plan refused.
$before = $creates.Count
Invoke-Apply $id $true
Assert-True 'second class apply refused (journal exists)' ($creates.Count -eq $before -and (Get-ErrorCodes) -ccontains 'E_PLAN_STALE')

# 14e. Rollback by journal only: classes first, implicit classes not removed separately, counts back.
Invoke-Rollback $id $true
$removeOrder = (($removes | ForEach-Object { $_.kind }) | Select-Object -Unique) -join ','
Assert-True 'class rollback ok' ($result.errors.Count -eq 0) "errors=$((Get-ErrorCodes) -join ',')"
Assert-True 'rollback order classes, workflows (whole), properties, types, values, lists' ($removeOrder -ceq 'class,workflow,propertyDef,objectType,value,valueList') $removeOrder
Assert-True 'implicit classes not removed separately, gone with their type' (@($removes | Where-Object { $implicitClassIds -contains $_.id }).Count -eq 0 -and
    @($result.rollbackRemoved | Where-Object { $_.kind -ceq 'implicitClass' }).Count -eq 2 -and $store.Count -eq 0)
Assert-True 'class rollback countsCheck match, W_OBJECTS_NOT_CHECKED per class' ($result.countsCheck.match -and $result.rollbackRemaining.Count -eq 0 -and
    @($result.warnings | Where-Object { $_.code -ceq 'W_OBJECTS_NOT_CHECKED' }).Count -eq 3)

# 14f. Stale plan refused.
Reset-Store
$id = New-ClassPlan
$script:verifyResult = @{ ok = $false; errors = @(@{ code = 'E_PLAN_STALE'; message = 'Vault fingerprint changed.'; where = 'fingerprint' }) }
Invoke-Apply $id $true
Assert-True 'stale class plan refused' ((Get-ErrorCodes) -ccontains 'E_PLAN_STALE' -and $creates.Count -eq 0 -and -not (Test-Path (Get-JournalPath $id)))

# 14g. Foreign class with the same name found at recheck: E_PLAN_STALE after the creates before it, journal failed.
Reset-Store
$id = New-ClassPlan
[void](Add-StoreRecord 'class' ' invoice')
Invoke-Apply $id $true
$journal = Get-Journal $id
Assert-True 'foreign class name stops the run before the Invoice create' ((Get-ErrorCodes) -ccontains 'E_PLAN_STALE' -and $creates.Count -eq 13 -and $creates[-1].name -ceq 'Vendor Contract' -and
    $journal.status -ceq 'failed' -and @($journal.entries | Where-Object { $_.rollback }).Count -eq 13) "creates=$($creates.Count) status=$($journal.status)"

# 14h. A class not in the journal using the created workflow blocks the workflow removal.
Reset-Store
$id = New-ClassPlan
Invoke-Apply $id $true
$wfId = Get-StoreId 'workflow' 'Flow A'
$foreignClass = Add-StoreRecord 'class' 'Foreign Agreement' '' 0 0 $wfId
Invoke-Rollback $id $true
Assert-True 'foreign class using the workflow gives E_IN_USE; journal classes removed, workflow kept' ((Get-ErrorCodes) -ccontains 'E_IN_USE' -and
    @($removes | Where-Object { $_.kind -ceq 'class' }).Count -eq 3 -and @($removes | Where-Object { $_.kind -in @('workflow', 'state', 'transition') }).Count -eq 0 -and
    @($store | Where-Object { $_.id -eq $foreignClass.id }).Count -eq 1) "errors=$((Get-ErrorCodes) -join ',') removes=$(($removes | ForEach-Object { $_.kind }) -join ',')"

# 14i. Fields outside the 8d scope refused with E_UNSUPPORTED before any write.
foreach ($case in @(
    @{ label = 'extra class field'; class = @{ namePropertyDef = 'Title' }; assoc = @{}; extra = @() },
    @{ label = 'extra association field'; class = @{}; assoc = @{ defaultValue = 'x' }; extra = @() },
    @{ label = 'listed name property'; class = @{}; assoc = @{}; extra = @([ordered]@{ name = 'Name or title' }) },
    @{ label = 'duplicate association'; class = @{}; assoc = @{}; extra = @([ordered]@{ name = 'region ' }) })) {
    Reset-Store
    $id = New-ClassPlan -ClassExtra $case.class -AssocExtra $case.assoc -ExtraAssoc $case.extra
    Invoke-Apply $id $true
    Assert-True "out-of-scope $($case.label) refused" (@($result.errors | Where-Object { $_.code -ceq 'E_UNSUPPORTED' -and $_.where -like 'class.Agreement*' }).Count -ge 1 -and $creates.Count -eq 0 -and -not (Test-Path (Get-JournalPath $id))) "errors=$((Get-ErrorCodes) -join ',')"
}

# 14j. Implicit property that cannot be verified by DefaultPropertyDef: E_MISSING_DEPENDENCY, class not created.
Reset-Store
$script:badDefault = $true
$id = New-ClassPlan
Invoke-Apply $id $true
$journal = Get-Journal $id
Assert-True 'unverified implicit property stops before the class create' ((Get-ErrorCodes) -ccontains 'E_MISSING_DEPENDENCY' -and
    @($creates | Where-Object { $_.kind -ceq 'class' -and $_.name -ceq 'Vendor Contract' }).Count -eq 0 -and $journal.status -ceq 'failed') "errors=$((Get-ErrorCodes) -join ',') creates=$($creates.Count)"
# 15. Approval file (step 9): validation, single use, no console.
function New-Approval([string]$Id, [string]$Action = 'apply', [hashtable]$Override = @{}, [string]$FileName = '') {
    $now = [DateTime]::UtcNow
    $data = [ordered]@{ approvalId = [guid]::NewGuid().ToString(); planId = $Id; action = $Action; vaultName = 'testVault'
        vaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}' }
    if ($Action -ceq 'apply') { $data.planFingerprint = 'x' } else { $data.journalId = $Id; $data.journalSha256 = Get-JournalSha256 $Id }
    $data.approvedBy = 'TESTDOMAIN\harry'; $data.approvedAt = $now.AddMinutes(-1).ToString('o'); $data.expiresAt = $now.AddMinutes(14).ToString('o'); $data.used = $false
    foreach ($key in $Override.Keys) { $data[$key] = $Override[$key] }
    if (-not $FileName) { $FileName = Join-Path $ApprovalDirectory "$Id.$Action.json" }
    $data | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $FileName -Encoding utf8NoBOM
    return $FileName
}
function Read-Approval([string]$Path) { return (Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable) }

# 15a. Every refusal case: nothing written, no journal, no typed prompt, approval not consumed.
$outside = Join-Path $tempRoot 'outside'
[void](New-Item -ItemType Directory -Path $outside -Force)
$approvalCases = @(
    @{ label = 'missing file'; code = 'E_NOT_APPROVED'; make = { param($i) Join-Path $ApprovalDirectory "$i.apply.json" } },
    @{ label = 'file outside local\approvals'; code = 'E_NOT_APPROVED'; make = { param($i) New-Approval $i -FileName (Join-Path $outside "$i.apply.json") } },
    @{ label = 'wrong file name'; code = 'E_NOT_APPROVED'; make = { param($i) New-Approval $i -FileName (Join-Path $ApprovalDirectory "$i.rollback.json") } },
    @{ label = 'wrong plan'; code = 'E_NOT_APPROVED'; make = { param($i) New-Approval $i -Override @{ planId = [guid]::NewGuid().ToString() } } },
    @{ label = 'wrong action'; code = 'E_NOT_APPROVED'; make = { param($i) New-Approval $i -Override @{ action = 'rollback' } } },
    @{ label = 'wrong vault name'; code = 'E_VAULT_NOT_ALLOWED'; make = { param($i) New-Approval $i -Override @{ vaultName = 'testvault' } } },
    @{ label = 'wrong vault GUID'; code = 'E_VAULT_NOT_ALLOWED'; make = { param($i) New-Approval $i -Override @{ vaultGuid = '{00000000-0000-0000-0000-000000000001}' } } },
    @{ label = 'wrong fingerprint'; code = 'E_NOT_APPROVED'; make = { param($i) New-Approval $i -Override @{ planFingerprint = 'y' } } },
    @{ label = 'expired'; code = 'E_NOT_APPROVED'; make = { param($i) New-Approval $i -Override @{ approvedAt = [DateTime]::UtcNow.AddMinutes(-20).ToString('o'); expiresAt = [DateTime]::UtcNow.AddMinutes(-5).ToString('o') } } },
    @{ label = 'window longer than 15 minutes'; code = 'E_NOT_APPROVED'; make = { param($i) New-Approval $i -Override @{ expiresAt = [DateTime]::UtcNow.AddMinutes(60).ToString('o') } } },
    @{ label = 'used true'; code = 'E_NOT_APPROVED'; make = { param($i) New-Approval $i -Override @{ used = $true } } },
    @{ label = 'wrong user'; code = 'E_NOT_APPROVED'; make = { param($i) New-Approval $i -Override @{ approvedBy = 'TESTDOMAIN\someoneelse' } } },
    @{ label = 'not JSON'; code = 'E_NOT_APPROVED'; make = { param($i) $p = Join-Path $ApprovalDirectory "$i.apply.json"; Set-Content -LiteralPath $p -Value 'not json'; $p } }
)
foreach ($case in $approvalCases) {
    Reset-Store
    $id = New-TestPlan
    $script:ApprovalFile = & $case.make $id
    Invoke-Apply $id $true
    $notConsumed = -not (Test-Path -LiteralPath $script:ApprovalFile) -or -not (Get-Content -LiteralPath $script:ApprovalFile -Raw).Contains('"usedAt"')
    Assert-True "approval refused: $($case.label)" ((Get-ErrorCodes) -ccontains $case.code -and $creates.Count -eq 0 -and $readCount -eq 0 -and
        -not (Test-Path (Get-JournalPath $id)) -and $notConsumed -and $null -eq $script:consumedApproval) "errors=$((Get-ErrorCodes) -join ',') creates=$($creates.Count)"
    Get-ChildItem -LiteralPath $ApprovalDirectory -File | Remove-Item -Force
}

# 15b. Valid approval: apply runs without the typed prompt, journal records the approval, file marked used and outcome ok.
Reset-Store
$id = New-TestPlan
$script:ApprovalFile = New-Approval $id
Invoke-Apply $id $true
Complete-Approval ($result.errors.Count -eq 0)
$journal = Get-Journal $id
$approvalData = Read-Approval $script:ApprovalFile
Assert-True 'valid approval applies without the typed prompt' ($result.errors.Count -eq 0 -and $creates.Count -eq 7 -and $readCount -eq 0 -and
    $journal.status -ceq 'complete' -and $journal.approval.method -ceq 'approvalFile' -and $journal.approval.approvalId -ceq $approvalData.approvalId) "errors=$((Get-ErrorCodes) -join ',') status=$($journal.status)"
Assert-True 'approval marked used with outcome ok and a marker file' ($approvalData.used -eq $true -and $approvalData.outcome -ceq 'ok' -and $approvalData.usedAt -and
    (Test-Path -LiteralPath (Join-Path $ApprovalDirectory "$id.apply.$($approvalData.approvalId).used"))) "used=$($approvalData.used) outcome=$($approvalData.outcome)"

# 15c. Single use: the same approval is refused a second time, also when only the marker shows the use.
$script:result = New-TestResult
$second = Use-ApprovalFile 'apply' $id 'x'
Assert-True 'used approval refused on reuse' ($null -eq $second -and (Get-ErrorCodes) -ccontains 'E_NOT_APPROVED') "errors=$((Get-ErrorCodes) -join ',')"
$restored = Read-Approval $script:ApprovalFile
$restored.used = $false
$restored | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:ApprovalFile -Encoding utf8NoBOM
$script:result = New-TestResult
$third = Use-ApprovalFile 'apply' $id 'x'
Assert-True 'reset used flag still refused by the marker file' ($null -eq $third -and (Get-ErrorCodes) -ccontains 'E_NOT_APPROVED') "errors=$((Get-ErrorCodes) -join ',')"

# 15d. Rollback with an approval: journal SHA binding; a changed journal is refused, a fresh approval removes.
$script:ApprovalFile = New-Approval $id 'rollback' -Override @{ journalSha256 = 'stale' }
Invoke-Rollback $id $true
Assert-True 'rollback approval with a changed journal refused' ((Get-ErrorCodes) -ccontains 'E_NOT_APPROVED' -and $removes.Count -eq 0 -and $readCount -eq 0) "errors=$((Get-ErrorCodes) -join ',') removes=$($removes.Count)"
$script:ApprovalFile = New-Approval $id 'rollback'
Invoke-Rollback $id $true
Complete-Approval ($result.errors.Count -eq 0)
$journal = Get-Journal $id
$approvalData = Read-Approval $script:ApprovalFile
Assert-True 'valid rollback approval removes by journal' ($result.errors.Count -eq 0 -and $removes.Count -gt 0 -and $readCount -eq 0 -and $journal.status -ceq 'rolledBack' -and
    $journal.rollbackApproval.method -ceq 'approvalFile' -and $approvalData.used -eq $true -and $approvalData.outcome -ceq 'ok') "errors=$((Get-ErrorCodes) -join ',') status=$($journal.status)"

# 15e. A run that fails after the approval was consumed: file stays used, outcome failed.
Reset-Store
$script:badDefault = $true
$id = New-ClassPlan
$script:ApprovalFile = New-Approval $id -Override @{ planFingerprint = [string](Get-StoredPlan $id).fingerprint }
Invoke-Apply $id $true
Complete-Approval ($result.errors.Count -eq 0)
$approvalData = Read-Approval $script:ApprovalFile
Assert-True 'approval marked used with outcome failed after a failed run' ($result.errors.Count -gt 0 -and $approvalData.used -eq $true -and $approvalData.outcome -ceq 'failed' -and
    (Get-Journal $id).status -ceq 'failed') "used=$($approvalData.used) outcome=$($approvalData.outcome) errors=$(($result.errors | ForEach-Object { "$($_.code) $($_.where) $($_.message)" }) -join ' | ')"

# 15f. No console and no approval file: apply and rollback refuse, the prompt is never shown.
Reset-Store
$id = New-TestPlan
$script:console = $false
Invoke-Apply $id $true
Assert-True 'apply without a console and without an approval file refused' ((Get-ErrorCodes) -ccontains 'E_NOT_APPROVED' -and $creates.Count -eq 0 -and $readCount -eq 0 -and -not (Test-Path (Get-JournalPath $id))) "errors=$((Get-ErrorCodes) -join ',')"
$script:console = $true
Invoke-Apply $id $true
$script:console = $false
$removesBefore = $removes.Count
Invoke-Rollback $id $true
Assert-True 'rollback without a console and without an approval file refused' ((Get-ErrorCodes) -ccontains 'E_NOT_APPROVED' -and $removes.Count -eq $removesBefore -and (Get-Journal $id).status -ceq 'complete') "errors=$((Get-ErrorCodes) -join ',')"

# 15g. Command-line combinations (real script, refused before any vault access).
$applyPath = (Resolve-Path $applyScript).Path
$pwshPath = Join-Path $PSHOME 'pwsh.exe'
foreach ($combo in @(
    @{ label = '-ApprovalFile without -Apply'; args = @('-PlanId', [guid]::NewGuid().ToString(), '-ApprovalFile', 'x.json') },
    @{ label = '-Readback with -ApprovalFile'; args = @('-Readback', [guid]::NewGuid().ToString(), '-Apply', '-ApprovalFile', 'x.json') },
    @{ label = '-Status with -Apply'; args = @('-Status', '-Apply') })) {
    $out = & $pwshPath -NoProfile -NonInteractive -File $applyPath @($combo.args) -Json
    $parsed = ($out -join "`n") | ConvertFrom-Json -AsHashtable
    Assert-True "refused combination: $($combo.label)" ($LASTEXITCODE -eq 1 -and @($parsed.errors | ForEach-Object { $_.code }) -ccontains 'E_SCHEMA') "exit=$LASTEXITCODE"
}

# WP2: apply journals the added association separately from its full prior snapshot.
Reset-Store
$id = New-TestPlan -WithImplicitClassProperties
$script:ApprovalFile = New-Approval $id -Override @{ planFingerprint = [string](Get-StoredPlan $id).fingerprint }
Invoke-Apply $id $true
Complete-Approval ($result.errors.Count -eq 0)
$journal = Get-Journal $id
$associationEntry = @($journal.entries | Where-Object { $_.kind -ceq 'implicitClassAssociation' })
$classSnapshot = if ($associationEntry.Count -eq 1) { Get-ClassSnapshot $null ([int]$associationEntry[0].vaultId) } else { $null }
Assert-True 'implicit-class association apply and readback' ($result.errors.Count -eq 0 -and $associationEntry.Count -eq 1 -and
    @($result.readback | Where-Object { $_.kind -ceq 'implicitClassAssociation' -and $_.status -ceq 'match' }).Count -eq 1) "errors=$((Get-ErrorCodes) -join ',')"
Assert-True 'journal separates the added association from the complete prior snapshot' ($associationEntry.Count -eq 1 -and
    $associationEntry[0].associationsAdded.Count -eq 1 -and $associationEntry[0].associationsBefore.Count -eq 2 -and
    -not $associationEntry[0].Contains('associations') -and (Test-ClassAssociationListsEqual $classSnapshot.associations (@($associationEntry[0].associationsBefore) + @($associationEntry[0].associationsAdded))))
$script:rollbackJournal = $journal
Invoke-Remove $null $associationEntry[0]
$restoredClass = Get-ClassSnapshot $null ([int]$associationEntry[0].vaultId)
Assert-True 'association-only rollback restores the full prior list and leaves its parent type' (
    (Test-ClassAssociationListsEqual $restoredClass.associations $associationEntry[0].associationsBefore) -and
    @($store | Where-Object { $_.kind -ceq 'objectType' -and $_.id -eq [int]$associationEntry[0].parentId }).Count -eq 1
)

# WP2 cascade model: if parent removal already removed the implicit class, rollback reports the association absent.
Reset-Store
$id = New-TestPlan -WithImplicitClassProperties
$script:ApprovalFile = New-Approval $id -Override @{ planFingerprint = [string](Get-StoredPlan $id).fingerprint }
Invoke-Apply $id $true
Complete-Approval ($result.errors.Count -eq 0)
$journal = Get-Journal $id
$associationEntry = @($journal.entries | Where-Object { $_.kind -ceq 'implicitClassAssociation' })
$typeEntry = @($journal.entries | Where-Object { $_.kind -ceq 'objectType' -and $_.rollback })
Invoke-Remove $null $typeEntry[0]
$script:ApprovalFile = New-Approval $id 'rollback'
Invoke-Rollback $id $true
Complete-Approval ($result.errors.Count -eq 0)
Assert-True 'object-type cascade leaves association already absent without a separate class write' (
    $result.errors.Count -eq 0 -and @($result.warnings | Where-Object { $_.code -ceq 'W_ALREADY_ABSENT' -and $_.where -ceq 'implicitClassAssociation.Vendor/Invoice Number' }).Count -eq 1 -and
    @($store | Where-Object { $_.kind -ceq 'class' -and $_.parentId -eq [int]$associationEntry[0].parentId }).Count -eq 0
) "errors=$((Get-ErrorCodes) -join ',') warnings=$(($result.warnings | ForEach-Object { $_.code }) -join ',')"

Remove-Item -LiteralPath $tempRoot -Recurse -Force
if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Output "FAIL: $_" }
    exit 1
}
Write-Output 'All apply tests passed.'
