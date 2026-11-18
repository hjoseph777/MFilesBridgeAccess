function Get-DiscoveryField($Object, [string]$Name) {
    if ($null -eq $Object) { throw 'Metadata record is unavailable.' }
    $value = $Object.$Name
    if ($null -eq $value) { throw 'Metadata field is unavailable.' }
    return , $value
}

function Get-DiscoveryInteger($Value) {
    if ($null -eq $Value -or $Value -is [bool]) { throw 'Metadata integer is unavailable.' }
    $number = 0
    if (-not [int]::TryParse([string]$Value, [ref]$number)) { throw 'Metadata integer is invalid.' }
    return $number
}

function Get-DiscoveryBoolean($Value) {
    if ($Value -isnot [bool]) { throw 'Metadata boolean is unavailable.' }
    return $Value
}

function Get-DiscoveryCollection($Value) {
    if ($null -eq $Value -or ($Value -isnot [Collections.IEnumerable] -and
        -not [Runtime.InteropServices.Marshal]::IsComObject($Value))) {
        throw 'Metadata collection is unavailable.'
    }
    return , $Value
}

function Get-DiscoveryLabel($Value) {
    $text = [string]$Value
    if ([string]::IsNullOrWhiteSpace($text)) { throw 'Metadata name is unavailable.' }
    # Do not expose credential-shaped labels or a standalone demo-initials identifier.
    if ($text -match '(?i)<bin\b|password|passwd|secret|token|credential|api[\s_-]*key|connection[\s_-]*string|login|account[\s_-]*name|[\\/=@]') {
        return '[redacted]'
    }
    $text = [regex]::Replace($text, '\s+', ' ').Trim().Normalize([Text.NormalizationForm]::FormC)
    if ($text -match '^\p{L}{2}$') { return '[redacted]' }
    return $text.Substring(0, [Math]::Min(256, $text.Length))
}

function Get-DiscoveryDataType($Value) {
    $enumType = 'MFilesAPI.MFDataType' -as [type]
    if ($null -eq $enumType) {
        $assembly = [Reflection.Assembly]::LoadFrom(
            (Join-Path $PSScriptRoot '..\..\IngestionPropertiesMfiles\Interop.MFilesAPI.dll'))
        $enumType = $assembly.GetType('MFilesAPI.MFDataType', $true)
    }
    if ($Value -is [Enum]) {
        if ($Value.GetType() -ne $enumType) { throw 'Metadata data type is invalid.' }
        $Value = [int]$Value
    } elseif ($Value -is [string] -and [Enum]::IsDefined($enumType, $Value)) {
        $Value = [int][Enum]::Parse($enumType, $Value)
    }
    $number = Get-DiscoveryInteger $Value
    $name = [Enum]::GetName($enumType, $number)
    return @{
        number = $number
        name = if ($null -eq $name) { "Unknown($number)" } else { $name }
    }
}

function Get-DiscoveryError([Exception]$Exception) {
    $codes = [Collections.Generic.List[string]]::new()
    $exceptionType = $Exception.GetType()
    $type = if ($exceptionType.Assembly -eq [Exception].Assembly -or
        $exceptionType.Assembly -eq [Management.Automation.RuntimeException].Assembly) {
        $exceptionType.Name
    } else { 'Exception' }
    $depth = 0
    while ($null -ne $Exception -and $depth++ -lt 32) {
        $hex = '0x{0:X8}' -f $Exception.HResult
        if (-not $codes.Contains($hex)) { $codes.Add($hex) }
        # Match the planner's bounded, exact-token fallback, without retaining native text.
        $prefix = $Exception.Message.Substring(0, [Math]::Min(600, $Exception.Message.Length))
        $prefix = [regex]::Replace($prefix, '(?is)<bin\b[^>]*>.*?(?:</bin\s*>|$)', '')
        foreach ($match in [regex]::Matches($prefix, '\((0x[0-9a-fA-F]{8})\)')) {
            $hex = '0x' + $match.Groups[1].Value.Substring(2).ToUpperInvariant()
            if (-not $codes.Contains($hex)) { $codes.Add($hex) }
        }
        $Exception = $Exception.InnerException
    }
    $code = if ($codes.Contains('0x80070005')) { 'E_ACCESS_DENIED' }
        elseif ($codes.Contains('0x8004000B')) { 'E_NOT_FOUND' }
        else { 'E_READ' }
    return [ordered]@{
        code = $code; exceptionType = $type; hresults = @($codes)
        message = 'Metadata read unavailable. Native message withheld.'
    }
}

function Test-DiscoveryStageName([string]$Stage) {
    return $Stage -cmatch '^(unknown|startup|output|connect|vault-check|adapter|compare|dependency-map|section-read(?::(?:valueLists(?:\.itemCount)?|objectTypes|propertyDefs|propertyDefsAdmin|propertyFlags|classes|workflows(?:\.states|\.transitions)?|userGroups|namedACLs))?|export(?:\.folder-create|\.prepare|\.write\.(?:inventory|dependencies|summary|diagnostic))?)$'
}

function New-DiscoveryStageException([string]$Stage, [Exception]$Exception) {
    if (-not (Test-DiscoveryStageName $Stage)) { throw 'Invalid discovery stage.' }
    $current = $Exception
    for ($depth = 0; $null -ne $current -and $depth -lt 32; $depth++) {
        $existing = [string]$current.Data['BridgeDiscoveryStage']
        if ($existing -and (Test-DiscoveryStageName $existing)) { return $Exception }
        $current = $current.InnerException
    }
    $wrapped = [InvalidOperationException]::new('Discovery stage failed. Native message withheld.', $Exception)
    $wrapped.Data['BridgeDiscoveryStage'] = $Stage
    return $wrapped
}

function Invoke-DiscoveryStage([string]$Stage, [scriptblock]$Action) {
    try { & $Action } catch { throw (New-DiscoveryStageException $Stage $_.Exception) }
}

function Get-DiscoveryFatalError([Exception]$Exception, [string]$DefaultStage = 'unknown') {
    $stage = if (Test-DiscoveryStageName $DefaultStage) { $DefaultStage } else { 'unknown' }
    $origin = $Exception
    $current = $Exception
    $helperCode = $null
    for ($depth = 0; $null -ne $current -and $depth -lt 32; $depth++) {
        $tag = [string]$current.Data['BridgeDiscoveryStage']
        if ($tag -and (Test-DiscoveryStageName $tag)) {
            $stage = $tag
            if ($null -ne $current.InnerException) { $origin = $current.InnerException }
            break
        }
        $current = $current.InnerException
    }
    $current = $origin
    for ($depth = 0; $null -ne $current -and $depth -lt 32; $depth++) {
        $code = [string]$current.Data['Code']
        if ($code -cin @('E_CONNECT', 'E_VAULT_NOT_ALLOWED')) { $helperCode = $code; break }
        $current = $current.InnerException
    }
    $errorInfo = Get-DiscoveryError $origin
    if ($helperCode) {
        $errorInfo.code = $helperCode
        if ($stage -eq 'connect' -and $helperCode -ceq 'E_VAULT_NOT_ALLOWED') { $stage = 'vault-check' }
    }
    $errorInfo['stage'] = $stage
    return $errorInfo
}

function Format-DiscoveryFatalError([Exception]$Exception, [string]$DefaultStage = 'unknown') {
    $info = Get-DiscoveryFatalError $Exception $DefaultStage
    return ('Discovery failed: {0}; stage={1}; type={2}; hresults=[{3}]. Native message withheld.' -f
        $info.code, $info.stage, $info.exceptionType, ($info.hresults -join ','))
}

function Invoke-DiscoverySection([scriptblock]$Read, [string]$Name = 'unknown') {
    try {
        $items = @(& $Read)
        $ids = [Collections.Generic.HashSet[int]]::new()
        foreach ($item in $items) {
            $id = Get-DiscoveryInteger (Get-DiscoveryField $item 'id')
            if (-not $ids.Add($id)) { throw 'Duplicate metadata key.' }
        }
        return [ordered]@{ status = 'available'; items = $items; error = $null }
    } catch {
        $detail = Get-DiscoveryError $_.Exception
        $detail['stage'] = if (Test-DiscoveryStageName "section-read:$Name") { "section-read:$Name" } else { 'section-read' }
        return [ordered]@{ status = 'unavailable'; items = @(); error = $detail }
    }
}

function New-DiscoveryRecord($Object, [string]$NameField = 'Name') {
    return [ordered]@{
        id = Get-DiscoveryInteger (Get-DiscoveryField $Object 'ID')
        name = Get-DiscoveryLabel (Get-DiscoveryField $Object $NameField)
    }
}

function Add-DiscoveryOwnerFields($Record, $Object, [string]$Section) {
    $Record['hasOwnerType'] = $null
    $Record['ownerTypeId'] = $null
    $Record['ownerReadStatus'] = 'unavailable'
    $Record['ownerReadError'] = $null
    try {
        $hasOwner = Get-DiscoveryBoolean (Get-DiscoveryField $Object 'HasOwnerType')
        $owner = if ($hasOwner) { Get-DiscoveryInteger (Get-DiscoveryField $Object 'OwnerType') } else { $null }
        $Record.hasOwnerType = $hasOwner
        $Record.ownerTypeId = $owner
        $Record.ownerReadStatus = 'available'
    } catch {
        $Record.ownerReadError = Get-DiscoveryError $_.Exception
        $Record.ownerReadError['stage'] = "section-read:$Section"
    }
}

function New-BridgeDiscoveryAdapter($Vault) {
    if ((Get-DiscoveryField $Vault 'Name') -cne 'testVault') { throw 'E_VAULT_NOT_ALLOWED' }
    return @{
        valueLists = {
            foreach ($list in (Get-DiscoveryCollection ($Vault.ValueListOperations.GetValueLists()))) {
                if (Get-DiscoveryBoolean (Get-DiscoveryField $list 'RealObjectType')) { continue }
                $record = New-DiscoveryRecord $list 'NameSingular'
                Add-DiscoveryOwnerFields $record $list 'valueLists'
                $record['itemCount'] = $null
                $record['itemCountStatus'] = 'unavailable'
                $record['itemCountError'] = $null
                try {
                    # Read only Count on the opaque collection; never enumerate value-list items.
                    $count = Get-DiscoveryInteger (Get-DiscoveryField (
                        $Vault.ValueListItemOperations.GetValueListItems($record.id, $true, 0)) 'Count')
                    if ($count -lt 0) { throw 'Metadata count is invalid.' }
                    $record.itemCount = $count
                    $record.itemCountStatus = 'available'
                } catch {
                    $record.itemCountError = Get-DiscoveryError $_.Exception
                    $record.itemCountError['stage'] = 'section-read:valueLists.itemCount'
                }
                $record
            }
        }.GetNewClosure()
        objectTypes = {
            foreach ($type in (Get-DiscoveryCollection ($Vault.ObjectTypeOperations.GetObjectTypes()))) {
                if (-not (Get-DiscoveryBoolean (Get-DiscoveryField $type 'RealObjectType'))) { continue }
                $record = New-DiscoveryRecord $type 'NameSingular'
                Add-DiscoveryOwnerFields $record $type 'objectTypes'
                $record
            }
        }.GetNewClosure()
        propertyDefs = {
            foreach ($admin in (Get-DiscoveryCollection ($Vault.PropertyDefOperations.GetPropertyDefsAdmin()))) {
                $property = Get-DiscoveryField $admin 'PropertyDef'
                $record = New-DiscoveryRecord $property
                $dataType = Get-DiscoveryDataType (Get-DiscoveryField $property 'DataType')
                $record['dataType'] = $dataType.name
                $record['dataTypeNumber'] = $dataType.number
                $record['isOwnerProperty'] = Get-DiscoveryBoolean (Get-DiscoveryField $property 'ThisIsOwnerPD')
                $based = Get-DiscoveryBoolean (Get-DiscoveryField $property 'BasedOnValueList')
                $record['lookupTargetId'] = if ($based) {
                    Get-DiscoveryInteger (Get-DiscoveryField $property 'ValueList')
                } else { $null }
                $record
            }
        }.GetNewClosure()
        classes = {
            foreach ($class in (Get-DiscoveryCollection ($Vault.ClassOperations.GetAllObjectClasses()))) {
                $record = New-DiscoveryRecord $class
                $record['objectTypeId'] = Get-DiscoveryInteger (Get-DiscoveryField $class 'ObjectType')
                $workflow = Get-DiscoveryInteger (Get-DiscoveryField $class 'Workflow')
                $record['workflowId'] = if ($workflow -gt 0) { $workflow } else { $null }
                $record['properties'] = @(
                    foreach ($property in (Get-DiscoveryField $class 'AssociatedPropertyDefs')) {
                        [ordered]@{
                            propertyDefId = Get-DiscoveryInteger (Get-DiscoveryField $property 'PropertyDef')
                            required = Get-DiscoveryBoolean (Get-DiscoveryField $property 'Required')
                        }
                    }
                )
                $record
            }
        }.GetNewClosure()
        workflows = {
            foreach ($admin in (Get-DiscoveryCollection ($Vault.WorkflowOperations.GetWorkflowsAdmin()))) {
                $record = New-DiscoveryRecord (Get-DiscoveryField $admin 'Workflow')
                $record['states'] = Invoke-DiscoverySection -Name 'workflows.states' -Read {
                    foreach ($state in (Get-DiscoveryField $admin 'States')) { New-DiscoveryRecord $state }
                }
                $record['transitions'] = Invoke-DiscoverySection -Name 'workflows.transitions' -Read {
                    foreach ($transition in (Get-DiscoveryField $admin 'StateTransitions')) {
                        $item = New-DiscoveryRecord $transition
                        $item['fromStateId'] = Get-DiscoveryInteger (Get-DiscoveryField $transition 'FromState')
                        $item['toStateId'] = Get-DiscoveryInteger (Get-DiscoveryField $transition 'ToState')
                        $item
                    }
                }
                $record
            }
        }.GetNewClosure()
        userGroups = {
            foreach ($group in (Get-DiscoveryCollection ($Vault.UserGroupOperations.GetUserGroups()))) {
                $record = New-DiscoveryRecord $group
                $count = Get-DiscoveryInteger (Get-DiscoveryField (Get-DiscoveryField $group 'Members') 'Count')
                if ($count -lt 0) { throw 'Metadata count is invalid.' }
                $record['memberCount'] = $count
                $record
            }
        }.GetNewClosure()
        namedACLs = {
            foreach ($acl in (Get-DiscoveryCollection ($Vault.NamedACLOperations.GetNamedACLs()))) { New-DiscoveryRecord $acl }
        }.GetNewClosure()
    }
}

function Get-BridgeDiscoveryInventory([System.Collections.IDictionary]$Adapter) {
    $sections = [ordered]@{}
    foreach ($section in 'valueLists', 'objectTypes', 'propertyDefs', 'classes', 'workflows', 'userGroups', 'namedACLs') {
        $sections[$section] = Invoke-DiscoveryStage "section-read:$section" {
            Invoke-DiscoverySection -Name $section -Read {
                $reader = $Adapter[$section]
                if ($reader -isnot [scriptblock]) { throw 'Metadata reader is unavailable.' }
                & $reader
            }
        }
    }
    return [ordered]@{ schemaVersion = '1.0'; vault = 'testVault'; sections = $sections }
}

function New-BridgeDiscoveryMap($Inventory) {
    $nodes = [Collections.Generic.List[object]]::new()
    $links = [Collections.Generic.List[object]]::new()
    $keys = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $kinds = [ordered]@{
        valueLists = 'valueList'; objectTypes = 'objectType'; propertyDefs = 'propertyDef'
        classes = 'class'; workflows = 'workflow'; userGroups = 'userGroup'; namedACLs = 'namedACL'
    }
    foreach ($section in $kinds.Keys) {
        foreach ($item in $Inventory.sections[$section].items) {
            $key = '{0}:{1}' -f $kinds[$section], $item.id
            if (-not $keys.Add($key)) { throw 'Duplicate metadata key.' }
            $nodes.Add([ordered]@{ key = $key; kind = $kinds[$section]; id = $item.id; name = $item.name })
            if ($section -eq 'workflows') {
                foreach ($childKind in 'states', 'transitions') {
                    $kind = if ($childKind -eq 'states') { 'state' } else { 'transition' }
                    foreach ($child in $item[$childKind].items) {
                        $childKey = 'workflow:{0}:{1}:{2}' -f $item.id, $kind, $child.id
                        if (-not $keys.Add($childKey)) { throw 'Duplicate metadata key.' }
                        $nodes.Add([ordered]@{ key = $childKey; kind = $kind; id = $child.id; name = $child.name })
                    }
                }
            }
        }
    }
    foreach ($class in $Inventory.sections.classes.items) {
        $source = 'class:{0}' -f $class.id
        $links.Add([ordered]@{ relation = 'classUsesObjectType'; from = $source; to = "objectType:$($class.objectTypeId)" })
        if ($null -ne $class.workflowId) {
            $links.Add([ordered]@{ relation = 'classUsesWorkflow'; from = $source; to = "workflow:$($class.workflowId)" })
        }
        foreach ($property in $class.properties) {
            $links.Add([ordered]@{
                relation = 'classUsesProperty'; from = $source
                to = "propertyDef:$($property.propertyDefId)"; required = $property.required
            })
        }
    }
    foreach ($section in 'valueLists', 'objectTypes') {
        $kind = $kinds[$section]
        foreach ($type in $Inventory.sections[$section].items) {
            if ($type.ownerReadStatus -cne 'available' -or -not $type.hasOwnerType) { continue }
            $target = if ($keys.Contains("valueList:$($type.ownerTypeId)")) { "valueList:$($type.ownerTypeId)" }
                elseif ($keys.Contains("objectType:$($type.ownerTypeId)")) { "objectType:$($type.ownerTypeId)" }
                else { "lookupTarget:$($type.ownerTypeId)" }
            $links.Add([ordered]@{ relation = 'ownedBy'; from = "${kind}:$($type.id)"; to = $target })
        }
    }
    foreach ($property in $Inventory.sections.propertyDefs.items) {
        $target = if ($null -eq $property.lookupTargetId) { $null }
            elseif ($keys.Contains("valueList:$($property.lookupTargetId)")) { "valueList:$($property.lookupTargetId)" }
            elseif ($keys.Contains("objectType:$($property.lookupTargetId)")) { "objectType:$($property.lookupTargetId)" }
            else { "lookupTarget:$($property.lookupTargetId)" }
        if ($property.isOwnerProperty) {
            $links.Add([ordered]@{
                relation = 'propertyOwnerRelationship'; from = "propertyDef:$($property.id)"
                to = $target; ownedObjectType = $null; ownerObjectType = $null
            })
            $links.Add([ordered]@{ relation = 'ownerPropertyOf'; from = "propertyDef:$($property.id)"; to = $target })
        }
        if ($null -eq $property.lookupTargetId) { continue }
        $kind = if ($keys.Contains("valueList:$($property.lookupTargetId)")) { 'valueList' }
            elseif ($keys.Contains("objectType:$($property.lookupTargetId)")) { 'objectType' }
            else { 'lookupTarget' }
        $relation = if ($kind -eq 'valueList') { 'propertyUsesValueList' }
            elseif ($kind -eq 'objectType') { 'propertyUsesObjectType' } else { 'propertyUsesLookupTarget' }
        $links.Add([ordered]@{
            relation = $relation; from = "propertyDef:$($property.id)"; to = "${kind}:$($property.lookupTargetId)"
        })
    }
    foreach ($workflow in $Inventory.sections.workflows.items) {
        $source = "workflow:$($workflow.id)"
        foreach ($state in $workflow.states.items) {
            $links.Add([ordered]@{ relation = 'workflowContainsState'; from = $source; to = "${source}:state:$($state.id)" })
        }
        foreach ($transition in $workflow.transitions.items) {
            $transitionKey = "${source}:transition:$($transition.id)"
            $links.Add([ordered]@{ relation = 'workflowContainsTransition'; from = $source; to = $transitionKey })
            $links.Add([ordered]@{ relation = 'transitionFromState'; from = $transitionKey; to = "${source}:state:$($transition.fromStateId)" })
            $links.Add([ordered]@{ relation = 'transitionToState'; from = $transitionKey; to = "${source}:state:$($transition.toStateId)" })
        }
    }
    foreach ($link in $links) {
        $link['status'] = if ($keys.Contains($link.from) -and $keys.Contains($link.to)) { 'resolved' } else { 'unresolved' }
        if ($link.status -ceq 'unresolved') {
            $link['reason'] = 'A dependency endpoint is missing from this run.'
        }
    }
    return [ordered]@{ schemaVersion = '1.0'; nodes = @($nodes); links = @($links) }
}

function Get-DiscoveryOutputPathState([string]$Path) {
    $resolveMethod = [IO.DirectoryInfo].GetMethod('ResolveLinkTarget', [type[]]@([bool]))
    if ($null -eq $resolveMethod -or -not $resolveMethod.IsPublic) {
        throw 'Output link checks are unavailable.'
    }
    try {
        $attributes = [IO.File]::GetAttributes($Path)
    } catch [IO.FileNotFoundException] {
        return @{ exists = $false }
    } catch [IO.DirectoryNotFoundException] {
        return @{ exists = $false }
    }
    # Unlike LinkTarget, immediate resolution propagates native read errors.
    $target = [IO.DirectoryInfo]::new($Path).ResolveLinkTarget($false)
    return @{
        exists = $true
        attributes = $attributes
        linkTarget = if ($null -eq $target) { $null } else { $target.FullName }
    }
}

function Test-DiscoveryOutputDirectory([string]$Path) {
    $state = Get-DiscoveryOutputPathState $Path
    if ($state -isnot [Collections.IDictionary] -or $state.exists -isnot [bool]) {
        throw 'Output link check is inconclusive.'
    }
    if (-not $state.exists) { return $false }
    if (-not $state.Contains('linkTarget') -or
        $state.attributes -isnot [IO.FileAttributes] -or
        [int]$state.attributes -eq -1) {
        throw 'Output link check is inconclusive.'
    }
    if ($null -ne $state.linkTarget -or
        ($state.attributes -band [IO.FileAttributes]::Directory) -eq 0) {
        throw 'Output links or non-directory paths are not allowed.'
    }
    return $true
}

function New-DiscoveryOutputFolder(
    [string]$RepositoryRoot,
    [ValidateSet('discovery', 'discovery-diag', 'impact')][string]$Area = 'discovery'
) {
    try {
        $root = [IO.Path]::GetFullPath($RepositoryRoot)
        if (-not (Test-DiscoveryOutputDirectory $root)) { throw 'Output root is unavailable.' }
        $runId = [guid]::NewGuid().ToString()
        $relative = "local\$Area\$runId"
        $folder = $root
        foreach ($part in 'local', $Area, $runId) {
            $folder = [IO.Path]::GetFullPath((Join-Path $folder $part))
            if (-not $folder.StartsWith($root.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
                throw 'Output must stay under the repository root.'
            }
            $exists = Test-DiscoveryOutputDirectory $folder
            if ($part -ceq $runId -and $exists) { throw 'Output run folder already exists.' }
            [void][IO.Directory]::CreateDirectory($folder)
            if (-not (Test-DiscoveryOutputDirectory $folder)) { throw 'Output directory is unavailable.' }
        }
        return @{ runId = $runId; relative = $relative; path = $folder }
    } catch { throw (New-DiscoveryStageException 'export.folder-create' $_.Exception) }
}

function Export-BridgeDiscovery($Inventory, $Map, [string]$RepositoryRoot) {
    $destination = New-DiscoveryOutputFolder $RepositoryRoot
    $runId = $destination.runId
    $relative = $destination.relative
    $folder = $destination.path
    try {
        $counts = [ordered]@{}
        $lines = [Collections.Generic.List[string]]::new()
        $lines.Add('# Structure discovery')
        $lines.Add('')
        $lines.Add('| Section | Status | Count |')
        $lines.Add('|---|---|---|')
        $unavailable = 0
        foreach ($name in $Inventory.sections.Keys) {
            $section = $Inventory.sections[$name]
            $counts[$name] = if ($section.status -eq 'available') { @($section.items).Count } else { $null }
            if ($section.status -ne 'available') { $unavailable++ }
            $lines.Add("| $name | $($section.status) | $($counts[$name]) |")
        }
        foreach ($list in $Inventory.sections.valueLists.items) {
            if ($list.itemCountStatus -ne 'available') { $unavailable++ }
        }
        foreach ($section in 'valueLists', 'objectTypes') {
            foreach ($item in $Inventory.sections[$section].items) {
                if ($item.ownerReadStatus -ceq 'unavailable') { $unavailable++ }
            }
        }
        foreach ($workflow in $Inventory.sections.workflows.items) {
            if ($workflow.states.status -ne 'available') { $unavailable++ }
            if ($workflow.transitions.status -ne 'available') { $unavailable++ }
        }
        $counts['unavailableReads'] = $unavailable
        $counts['unresolvedLinks'] = @($Map.links | Where-Object status -eq 'unresolved').Count
        $counts['dependencyNodes'] = $Map.nodes.Count
        $counts['dependencyLinks'] = $Map.links.Count
        $status = if ($unavailable -gt 0 -or $counts.unresolvedLinks -gt 0) { 'partial' } else { 'complete' }
        $Inventory['runId'] = $runId
        $Inventory['capturedAt'] = [DateTime]::UtcNow.ToString('o')
        $Inventory['status'] = $status
        $Map['runId'] = $runId
        $Map['status'] = $status
        $lines.Add('')
        $lines.Add("Run status: $status. Missing data is not evidence of absence.")
        $lines.Add("Dependency nodes: $($Map.nodes.Count). Links: $($Map.links.Count).")
        $lines.Add('See inventory.json for unavailable sections and redacted reasons.')
        $encoding = [Text.UTF8Encoding]::new($false)
    } catch { throw (New-DiscoveryStageException 'export.prepare' $_.Exception) }
    Invoke-DiscoveryStage 'export.write.inventory' {
        [IO.File]::WriteAllText((Join-Path $folder 'inventory.json'), ($Inventory | ConvertTo-Json -Depth 40), $encoding)
    }
    Invoke-DiscoveryStage 'export.write.dependencies' {
        [IO.File]::WriteAllText((Join-Path $folder 'dependencies.json'), ($Map | ConvertTo-Json -Depth 40), $encoding)
    }
    Invoke-DiscoveryStage 'export.write.summary' {
        [IO.File]::WriteAllText((Join-Path $folder 'summary.md'), ($lines -join "`r`n") + "`r`n", $encoding)
    }
    return [ordered]@{ counts = $counts; status = $status; folder = $relative }
}

function Invoke-BridgeDiscovery(
    [string]$VaultName,
    [string]$RepositoryRoot,
    [scriptblock]$Connect = { Connect-BridgeVault }
) {
    Invoke-DiscoveryStage 'vault-check' {
        if ($VaultName -cne 'testVault') {
            $failure = [InvalidOperationException]::new('Required vault not allowed.')
            $failure.Data['Code'] = 'E_VAULT_NOT_ALLOWED'
            throw $failure
        }
    }
    $connection = Invoke-DiscoveryStage 'connect' $Connect
    Invoke-DiscoveryStage 'vault-check' {
        if ((Get-DiscoveryField $connection.Vault 'Name') -cne 'testVault') {
            $failure = [InvalidOperationException]::new('Required vault not allowed.')
            $failure.Data['Code'] = 'E_VAULT_NOT_ALLOWED'
            throw $failure
        }
    }
    $adapter = Invoke-DiscoveryStage 'adapter' { New-BridgeDiscoveryAdapter $connection.Vault }
    $inventory = Invoke-DiscoveryStage 'section-read' { Get-BridgeDiscoveryInventory $adapter }
    $map = Invoke-DiscoveryStage 'dependency-map' { New-BridgeDiscoveryMap $inventory }
    return Invoke-DiscoveryStage 'export' { Export-BridgeDiscovery $inventory $map $RepositoryRoot }
}
