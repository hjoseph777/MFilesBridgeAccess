param(
    [switch]$Apply,
    [string]$WorkflowName
)

. "$PSScriptRoot\..\_mfiles-common.ps1"

$ErrorActionPreference = 'Stop'
$expectedName = 'testVault'
$expectedGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'
$created = [System.Collections.Generic.List[object]]::new()
$failure = $null
$cleanupFailed = $false
$vault = $null
$start = $null

function Get-Counts($Vault) {
    [pscustomobject]@{
        ValueLists = $Vault.ValueListOperations.GetValueListsAdmin().Count
        ObjectTypes = $Vault.ObjectTypeOperations.GetObjectTypesAdmin().Count
        Properties = $Vault.PropertyDefOperations.GetPropertyDefsAdmin().Count
        Classes = $Vault.ClassOperations.GetAllObjectClasses().Count
        Workflows = $Vault.WorkflowOperations.GetWorkflowsAdmin().Count
        Version = $Vault.GetMetadataStructureVersionID()
    }
}

function Show-Counts($Label, $Counts) {
    Write-Host ("{0}: value lists={1}, object types={2}, properties={3}, classes={4}, workflows={5}, metadata version={6}" -f
        $Label, $Counts.ValueLists, $Counts.ObjectTypes, $Counts.Properties, $Counts.Classes, $Counts.Workflows, $Counts.Version)
}

function Assert-CountsMatch($Expected, $Actual) {
    foreach ($field in @('ValueLists', 'ObjectTypes', 'Properties', 'Classes', 'Workflows')) {
        if ($Expected.$field -ne $Actual.$field) {
            throw "Count mismatch for ${field}: expected $($Expected.$field), got $($Actual.$field)."
        }
    }
}

function Find-Unique($Items, [string]$Name, [string]$Kind) {
    $matches = @($Items | Where-Object { $_.Name -ceq $Name })
    if ($matches.Count -ne 1) {
        throw "Expected one $Kind named '$Name'; found $($matches.Count)."
    }
    return $matches[0]
}

function Track-Created([string]$Kind, [string]$Name, [int]$Id, [int]$ListId = 0) {
    $created.Add([pscustomobject]@{ Kind = $Kind; Name = $Name; Id = $Id; ListId = $ListId })
}

function New-Association([int]$PropertyId, [bool]$Required) {
    $association = New-Object -ComObject MFilesAPI.AssociatedPropertyDef
    $association.PropertyDef = $PropertyId
    $association.Required = $Required
    return $association
}

function New-SpikeClass($Vault, [string]$Name, [int]$DocumentId, [int]$TitleId,
    [int]$RegionId, [int]$EmployeeId, $Workflow, [bool]$Force) {
    $admin = New-Object -ComObject MFilesAPI.ObjectClassAdmin
    $admin.Name = $Name
    $admin.SemanticAliases.Value = $Name
    $admin.ObjectType = $DocumentId
    $admin.NamePropertyDef = $TitleId
    if ($null -ne $Workflow) {
        $admin.Workflow = $Workflow.ID
        $admin.ForceWorkflow = $Force
    }
    $associations = New-Object -ComObject MFilesAPI.AssociatedPropertyDefs
    $associations.Add(-1, (New-Association $TitleId $true))
    $associations.Add(-1, (New-Association $RegionId $true))
    $associations.Add(-1, (New-Association $EmployeeId $false))
    $admin.AssociatedPropertyDefs = $associations
    $added = $Vault.ClassOperations.AddObjectClassAdmin($admin)
    Track-Created 'Class' $Name $added.ID
    $read = $Vault.ClassOperations.GetObjectClass($added.ID)
    Write-Host "READ class name=$($read.Name) id=$($read.ID) workflow=$($read.Workflow) force=$($read.ForceWorkflow)"
    foreach ($association in $read.AssociatedPropertyDefs) {
        Write-Host "  property=$($association.PropertyDef) required=$($association.Required)"
    }
    if ($read.Name -cne $Name -or ($null -ne $Workflow -and
        ($read.Workflow -ne $Workflow.ID -or $read.ForceWorkflow -ne $Force))) {
        throw "Class readback mismatch for '$Name'."
    }
    foreach ($entry in @(@($RegionId, $true), @($EmployeeId, $false))) {
        $found = @($read.AssociatedPropertyDefs | Where-Object { $_.PropertyDef -eq $entry[0] })
        if ($found.Count -ne 1 -or $found[0].Required -ne $entry[1]) {
            throw "Class association readback mismatch for '$Name', property $($entry[0])."
        }
    }
}

function Remove-Created($Vault, $Item) {
    switch ($Item.Kind) {
        'Class' {
            $current = Find-Unique @($Vault.ClassOperations.GetAllObjectClasses()) $Item.Name 'class'
            if ($current.ID -ne $Item.Id) { throw "Class ID changed for '$($Item.Name)'." }
            $Vault.ClassOperations.RemoveObjectClassAdmin($Item.Id)
        }
        'Property' {
            $current = Find-Unique @($Vault.PropertyDefOperations.GetPropertyDefsAdmin() | ForEach-Object { $_.PropertyDef }) $Item.Name 'property'
            if ($current.ID -ne $Item.Id) { throw "Property ID changed for '$($Item.Name)'." }
            $Vault.PropertyDefOperations.RemovePropertyDefAdmin($Item.Id, $false, 0, $false, $false)
        }
        'ObjectType' {
            $current = Find-Unique @($Vault.ObjectTypeOperations.GetObjectTypesAdmin() | ForEach-Object { $_.ObjectType } | ForEach-Object {
                [pscustomobject]@{ Name = $_.NameSingular; ID = $_.ID }
            }) $Item.Name 'object type'
            if ($current.ID -ne $Item.Id) { throw "Object type ID changed for '$($Item.Name)'." }
            $Vault.ObjectTypeOperations.RemoveObjectTypeAdmin($Item.Id)
        }
        'Item' {
            $current = Find-Unique @($Vault.ValueListItemOperations.GetValueListItems($Item.ListId, $true, 0)) $Item.Name 'value-list item'
            if ($current.ID -ne $Item.Id) { throw "Value-list item ID changed for '$($Item.Name)'." }
            $Vault.ValueListItemOperations.RemoveValueListItem($Item.ListId, $Item.Id)
        }
        'ValueList' {
            $current = Find-Unique @($Vault.ValueListOperations.GetValueListsAdmin() | ForEach-Object { $_.ObjectType } | ForEach-Object {
                [pscustomobject]@{ Name = $_.NameSingular; ID = $_.ID }
            }) $Item.Name 'value list'
            if ($current.ID -ne $Item.Id) { throw "Value-list ID changed for '$($Item.Name)'." }
            $Vault.ValueListOperations.RemoveValueListAdmin($Item.Id)
        }
        default { throw "Unknown cleanup kind '$($Item.Kind)'." }
    }
    Write-Host "CLEANUP $($Item.Kind) name=$($Item.Name) id=$($Item.Id)"
}

try {
    $server = New-Object -ComObject MFilesAPI.MFilesServerApplication
    [void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', 'localhost', '2266', $env:COMPUTERNAME)
    $target = $server.GetVaults().GetVaultByName($expectedName)
    if ($null -eq $target -or $target.Name -cne $expectedName -or [guid]$target.GUID -ne $expectedGuid) {
        throw 'Refusing: target vault name or GUID mismatch.'
    }
    $vault = $server.LogInToVaultAdministrative($target.GUID)
    if ($vault.Name -cne $expectedName -or [guid]$vault.GetGUID() -ne $expectedGuid) {
        throw 'Refusing: logged-in vault name or GUID mismatch.'
    }
    $start = Get-Counts $vault
    Show-Counts 'START' $start
    if ([string]::IsNullOrWhiteSpace($WorkflowName)) {
        Assert-CountsMatch ([pscustomobject]@{ ValueLists = 18; ObjectTypes = 7; Properties = 95; Classes = 7; Workflows = 0 }) $start
        $workflow = $null
    } else {
        $workflow = Find-Unique @($vault.WorkflowOperations.GetWorkflowsAdmin() | ForEach-Object { $_.Workflow }) $WorkflowName 'workflow'
    }
    $listEntries = @($vault.ValueListOperations.GetValueListsAdmin() | ForEach-Object { $_.ObjectType })
    $typeEntries = @($vault.ObjectTypeOperations.GetObjectTypesAdmin() | ForEach-Object { $_.ObjectType })
    $propertyEntries = @($vault.PropertyDefOperations.GetPropertyDefsAdmin() | ForEach-Object { $_.PropertyDef })
    $classEntries = @($vault.ClassOperations.GetAllObjectClasses())
    $document = Find-Unique @($typeEntries | ForEach-Object {
        [pscustomobject]@{ Name = $_.NameSingular; ID = $_.ID; ObjectType = $_ }
    }) 'Document' 'object type'
    $title = Find-Unique $propertyEntries 'Name or title' 'property'
    $classNames = if ($null -eq $workflow) { @('ZZ_SPIKE_Class') } else { @('ZZ_SPIKE_ClassDefault', 'ZZ_SPIKE_ClassForced') }
    foreach ($name in @('ZZ_SPIKE_Region', 'ZZ_SPIKE_Employee')) {
        if (@($listEntries | Where-Object { $_.NameSingular -ceq $name }).Count -ne 0) {
            throw "Refusing: value-list or object-type name '$name' already exists."
        }
    }
    foreach ($name in @('ZZ_SPIKE_PropRegion', 'ZZ_SPIKE_PropEmployee')) {
        if (@($propertyEntries | Where-Object { $_.Name -ceq $name }).Count -ne 0) {
            throw "Refusing: property '$name' already exists."
        }
    }
    foreach ($name in $classNames) {
        if (@($classEntries | Where-Object { $_.Name -ceq $name }).Count -ne 0) {
            throw "Refusing: class '$name' already exists."
        }
    }
    Write-Host 'PLAN: value list ZZ_SPIKE_Region; items ZZ_SPIKE_APAC, ZZ_SPIKE_EMEA, ZZ_SPIKE_AMER'
    Write-Host 'PLAN: object type ZZ_SPIKE_Employee; lookup properties ZZ_SPIKE_PropRegion and ZZ_SPIKE_PropEmployee'
    if ($null -eq $workflow) {
        Write-Host 'PLAN: class ZZ_SPIKE_Class, no workflow; default and forced workflow-link variants skipped'
    } else {
        Write-Host "PLAN: classes ZZ_SPIKE_ClassDefault and ZZ_SPIKE_ClassForced with workflow $WorkflowName"
    }
    Write-Host 'PLAN: Region required; Employee optional; read back; clean up in reverse order'
    if (-not $Apply) {
        Write-Host 'DRY RUN: no vault changes.'
    } else {
        $confirmation = Read-Host 'Type testVault to confirm'
        if ($confirmation -cne $expectedName) { throw 'Refusing: vault name confirmation did not match exactly.' }
        $list = New-Object -ComObject MFilesAPI.ObjTypeAdmin
        $list.ObjectType.NameSingular = 'ZZ_SPIKE_Region'
        $list.ObjectType.NamePlural = 'ZZ_SPIKE_Region'
        $list.ObjectType.RealObjectType = $false
        $list.SemanticAliases.Value = 'ZZ_SPIKE_Region'
        $newList = $vault.ValueListOperations.AddValueListAdmin($list)
        $listId = [int]$newList.ObjectType.ID
        Track-Created 'ValueList' 'ZZ_SPIKE_Region' $listId
        $readList = $vault.ValueListOperations.GetValueListAdmin($listId).ObjectType
        Write-Host "READ value list name=$($readList.NameSingular) id=$($readList.ID)"
        if ($readList.NameSingular -cne 'ZZ_SPIKE_Region' -or $readList.RealObjectType) { throw 'Value-list readback mismatch.' }
        foreach ($name in @('ZZ_SPIKE_APAC', 'ZZ_SPIKE_EMEA', 'ZZ_SPIKE_AMER')) {
            $item = New-Object -ComObject MFilesAPI.ValueListItem
            $item.Name = $name
            $item.ValueListID = $listId
            $added = $vault.ValueListItemOperations.AddValueListItem($listId, $item, $true)
            Track-Created 'Item' $name $added.ID $listId
            $readItem = Find-Unique @($vault.ValueListItemOperations.GetValueListItems($listId, $true, 0)) $name 'value-list item'
            if ($readItem.ID -ne $added.ID) { throw "Value-list item readback mismatch for '$name'." }
            Write-Host "READ value-list item name=$($readItem.Name) id=$($readItem.ID)"
        }
        $object = New-Object -ComObject MFilesAPI.ObjTypeAdmin
        $object.ObjectType.NameSingular = 'ZZ_SPIKE_Employee'
        $object.ObjectType.NamePlural = 'ZZ_SPIKE_Employees'
        $object.ObjectType.RealObjectType = $true
        $object.ObjectType.External = $false
        $object.ObjectType.CanHaveFiles = $false
        $object.ObjectType.Hierarchical = $false
        $object.SemanticAliases.Value = 'ZZ_SPIKE_Employee'
        $addedObject = $vault.ObjectTypeOperations.AddObjectTypeAdmin($object)
        $objectId = [int]$addedObject.ObjectType.ID
        Track-Created 'ObjectType' 'ZZ_SPIKE_Employee' $objectId
        $readObject = $vault.ObjectTypeOperations.GetObjectTypeAdmin($objectId).ObjectType
        Write-Host "READ object type name=$($readObject.NameSingular) id=$($readObject.ID) real=$($readObject.RealObjectType)"
        if ($readObject.NameSingular -cne 'ZZ_SPIKE_Employee' -or -not $readObject.RealObjectType) { throw 'Object-type readback mismatch.' }
        $propertyIds = @{}
        foreach ($definition in @(@('ZZ_SPIKE_PropRegion', $listId), @('ZZ_SPIKE_PropEmployee', $objectId))) {
            $property = New-Object -ComObject MFilesAPI.PropertyDefAdmin
            $property.PropertyDef.Name = $definition[0]
            $property.PropertyDef.DataType = 9
            $property.PropertyDef.BasedOnValueList = $true
            $property.PropertyDef.ValueList = $definition[1]
            $property.SemanticAliases.Value = $definition[0]
            $addedProperty = $vault.PropertyDefOperations.AddPropertyDefAdmin($property, $null)
            $propertyId = [int]$addedProperty.PropertyDef.ID
            Track-Created 'Property' $definition[0] $propertyId
            $readProperty = $vault.PropertyDefOperations.GetPropertyDefAdmin($propertyId).PropertyDef
            Write-Host "READ property name=$($readProperty.Name) id=$($readProperty.ID) type=$($readProperty.DataType) valueList=$($readProperty.ValueList) basedOnValueList=$($readProperty.BasedOnValueList)"
            if ($readProperty.Name -cne $definition[0] -or [int]$readProperty.DataType -ne 9 -or
                $readProperty.ValueList -ne $definition[1] -or -not $readProperty.BasedOnValueList) { throw "Property readback mismatch for '$($definition[0])'." }
            $propertyIds[$definition[0]] = $propertyId
        }
        foreach ($name in $classNames) {
            New-SpikeClass $vault $name $document.ID $title.ID $propertyIds['ZZ_SPIKE_PropRegion'] $propertyIds['ZZ_SPIKE_PropEmployee'] $workflow ($name -ceq 'ZZ_SPIKE_ClassForced')
        }
    }
} catch {
    $failure = $_
    [Console]::Error.WriteLine("ERROR: $($_.Exception.Message)")
} finally {
    for ($i = $created.Count - 1; $i -ge 0; $i--) {
        try { Remove-Created $vault $created[$i] }
        catch {
            $cleanupFailed = $true
            [Console]::Error.WriteLine("CLEANUP ERROR: $($_.Exception.Message)")
        }
    }
    if ($null -ne $start) {
        try {
            $end = Get-Counts $vault
            Show-Counts 'END' $end
            Assert-CountsMatch $start $end
            Write-Host 'COUNTS MATCH: yes'
        } catch {
            $cleanupFailed = $true
            [Console]::Error.WriteLine("FINAL CHECK ERROR: $($_.Exception.Message)")
        }
    }
}
if ($null -ne $failure -or $cleanupFailed) { exit 1 }
