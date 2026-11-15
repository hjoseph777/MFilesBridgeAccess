param(
    [switch]$Apply
)

. "$PSScriptRoot\..\_mfiles-common.ps1"

$ErrorActionPreference = 'Stop'
$expectedName = 'testVault'
$expectedGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'
$expectedCounts = [pscustomobject]@{ ValueLists = 18; ObjectTypes = 7; Properties = 95; Classes = 7; Workflows = 0 }
$definitions = @(
    [pscustomobject]@{ Name = 'ZZ_SPIKE_Prop_Text'; Type = 1; TypeName = 'Text' }
    [pscustomobject]@{ Name = 'ZZ_SPIKE_Prop_Integer'; Type = 2; TypeName = 'Integer' }
    [pscustomobject]@{ Name = 'ZZ_SPIKE_Prop_Floating'; Type = 3; TypeName = 'Floating' }
    [pscustomobject]@{ Name = 'ZZ_SPIKE_Prop_Date'; Type = 5; TypeName = 'Date' }
    [pscustomobject]@{ Name = 'ZZ_SPIKE_Prop_Timestamp'; Type = 7; TypeName = 'Timestamp' }
    [pscustomobject]@{ Name = 'ZZ_SPIKE_Prop_Boolean'; Type = 8; TypeName = 'Boolean' }
    [pscustomobject]@{ Name = 'ZZ_SPIKE_Prop_MultiLineText'; Type = 13; TypeName = 'MultiLineText' }
    [pscustomobject]@{ Name = 'ZZ_SPIKE_Prop_MultiSelect'; Type = 10; TypeName = 'MultiSelectLookup' }
)
$created = [System.Collections.Generic.List[object]]::new()
$vault = $null
$start = $null
$failure = $null
$cleanupFailed = $false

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

function Assert-Counts($Expected, $Actual) {
    foreach ($field in @('ValueLists', 'ObjectTypes', 'Properties', 'Classes', 'Workflows')) {
        if ($Expected.$field -ne $Actual.$field) {
            throw "Count mismatch for ${field}: expected $($Expected.$field), got $($Actual.$field)."
        }
    }
}

function Track-Created([string]$Kind, [string]$Name, [int]$Id, [int]$ListId = 0) {
    $created.Add([pscustomobject]@{ Kind = $Kind; Name = $Name; Id = $Id; ListId = $ListId })
}

function Find-Recorded($Items, [string]$Name, [int]$Id, [string]$Kind) {
    $byName = @($Items | Where-Object { $_.Name -ceq $Name })
    $matches = @($byName | Where-Object { $_.ID -eq $Id })
    if ($matches.Count -ne 1) {
        throw "Expected one recorded $Kind named '$Name' with ID $Id; found $($matches.Count)."
    }
    return $matches[0]
}

function Remove-Created($Vault, $Item) {
    switch ($Item.Kind) {
        'Property' {
            $properties = @($Vault.PropertyDefOperations.GetPropertyDefsAdmin() | ForEach-Object { $_.PropertyDef })
            [void](Find-Recorded $properties $Item.Name $Item.Id 'property')
            $Vault.PropertyDefOperations.RemovePropertyDefAdmin($Item.Id, $false, 0, $false, $false)
        }
        'Item' {
            $items = @($Vault.ValueListItemOperations.GetValueListItems($Item.ListId, $true, 0))
            [void](Find-Recorded $items $Item.Name $Item.Id 'value-list item')
            $Vault.ValueListItemOperations.RemoveValueListItem($Item.ListId, $Item.Id)
        }
        'ValueList' {
            $lists = @($Vault.ValueListOperations.GetValueListsAdmin() | ForEach-Object {
                [pscustomobject]@{ Name = $_.ObjectType.NameSingular; ID = $_.ObjectType.ID }
            })
            [void](Find-Recorded $lists $Item.Name $Item.Id 'value list')
            $remaining = @($Vault.ValueListItemOperations.GetValueListItems($Item.Id, $true, 0))
            if ($remaining.Count -ne 0) {
                throw "Refusing to remove value list '$($Item.Name)': $($remaining.Count) items remain."
            }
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
    Assert-Counts $expectedCounts $start

    $lists = @($vault.ValueListOperations.GetValueListsAdmin())
    if (@($lists | Where-Object { $_.ObjectType.NameSingular -ceq 'ZZ_SPIKE_List' }).Count -ne 0) {
        throw 'Refusing: value list ZZ_SPIKE_List already exists.'
    }
    foreach ($list in $lists) {
        if (@(([string]$list.SemanticAliases.Value) -split ';' | ForEach-Object { $_.Trim() }) -ccontains 'ZZ_SPIKE_List') {
            throw 'Refusing: value-list alias ZZ_SPIKE_List already exists.'
        }
    }
    $propertyAdmins = @($vault.PropertyDefOperations.GetPropertyDefsAdmin())
    $reservedAliases = @($definitions | ForEach-Object { $_.Name }) + 'ZZ_SPIKE_Duplicate_Text'
    foreach ($admin in $propertyAdmins) {
        if (@($definitions | Where-Object { $_.Name -ceq $admin.PropertyDef.Name }).Count -ne 0) {
            throw "Refusing: property '$($admin.PropertyDef.Name)' already exists."
        }
        $aliases = @(([string]$admin.SemanticAliases.Value) -split ';' | ForEach-Object { $_.Trim() })
        foreach ($alias in $reservedAliases) {
            if ($aliases -ccontains $alias) { throw "Refusing: property alias '$alias' already exists." }
        }
    }

    Write-Host 'PLAN: value list ZZ_SPIKE_List, alias ZZ_SPIKE_List, item ZZ_SPIKE_Item'
    foreach ($definition in $definitions) {
        Write-Host "PLAN: property $($definition.Name), datatype $($definition.TypeName) ($($definition.Type)), alias $($definition.Name)"
    }
    Write-Host 'PLAN: duplicate name ZZ_SPIKE_Prop_Text, distinct alias ZZ_SPIKE_Duplicate_Text'
    Write-Host 'PLAN: read back aliases and datatypes; remove created items in reverse order'
    if (-not $Apply) {
        Write-Host 'DRY RUN: no vault changes.'
    } else {
        if ((Read-Host 'Type testVault to confirm') -cne $expectedName) {
            throw 'Refusing: vault name confirmation did not match exactly.'
        }
        $list = New-Object -ComObject MFilesAPI.ObjTypeAdmin
        $list.ObjectType.NameSingular = 'ZZ_SPIKE_List'
        $list.ObjectType.NamePlural = 'ZZ_SPIKE_List'
        $list.ObjectType.RealObjectType = $false
        $list.SemanticAliases.Value = 'ZZ_SPIKE_List'
        $addedList = $vault.ValueListOperations.AddValueListAdmin($list)
        $listId = [int]$addedList.ObjectType.ID
        Track-Created 'ValueList' 'ZZ_SPIKE_List' $listId
        $readLists = @($vault.ValueListOperations.GetValueListsAdmin() | Where-Object { $_.ObjectType.NameSingular -ceq 'ZZ_SPIKE_List' -and $_.ObjectType.ID -eq $listId })
        if ($readLists.Count -ne 1) { throw 'Value-list readback name or ID mismatch.' }
        $listAliases = @(([string]$readLists[0].SemanticAliases.Value) -split ';' | ForEach-Object { $_.Trim() })
        Write-Host "READ value list name=$($readLists[0].ObjectType.NameSingular) id=$listId alias=$($readLists[0].SemanticAliases.Value)"
        if ($listAliases -cnotcontains 'ZZ_SPIKE_List') { throw 'Value-list alias readback mismatch.' }

        $item = New-Object -ComObject MFilesAPI.ValueListItem
        $item.Name = 'ZZ_SPIKE_Item'
        $item.ValueListID = $listId
        $addedItem = $vault.ValueListItemOperations.AddValueListItem($listId, $item, $true)
        Track-Created 'Item' 'ZZ_SPIKE_Item' $addedItem.ID $listId
        $readItem = Find-Recorded @($vault.ValueListItemOperations.GetValueListItems($listId, $true, 0)) 'ZZ_SPIKE_Item' $addedItem.ID 'value-list item'
        Write-Host "READ value-list item name=$($readItem.Name) id=$($readItem.ID)"

        foreach ($definition in $definitions) {
            $property = New-Object -ComObject MFilesAPI.PropertyDefAdmin
            $property.PropertyDef.Name = $definition.Name
            $property.PropertyDef.DataType = $definition.Type
            $property.SemanticAliases.Value = $definition.Name
            if ($definition.Type -eq 10) {
                $property.PropertyDef.BasedOnValueList = $true
                $property.PropertyDef.ValueList = $listId
            }
            $addedProperty = $vault.PropertyDefOperations.AddPropertyDefAdmin($property, $null)
            $propertyId = [int]$addedProperty.PropertyDef.ID
            Track-Created 'Property' $definition.Name $propertyId
            $readProperties = @($vault.PropertyDefOperations.GetPropertyDefsAdmin() | Where-Object { $_.PropertyDef.Name -ceq $definition.Name -and $_.PropertyDef.ID -eq $propertyId })
            if ($readProperties.Count -ne 1) { throw "Property readback name or ID mismatch for '$($definition.Name)'." }
            $read = $readProperties[0]
            $aliases = @(([string]$read.SemanticAliases.Value) -split ';' | ForEach-Object { $_.Trim() })
            Write-Host "READ property name=$($read.PropertyDef.Name) id=$propertyId datatype=$($read.PropertyDef.DataType) alias=$($read.SemanticAliases.Value)"
            if ([int]$read.PropertyDef.DataType -ne $definition.Type -or $aliases -cnotcontains $definition.Name) {
                throw "Property datatype or alias readback mismatch for '$($definition.Name)'."
            }
            if ($definition.Type -eq 10) {
                Write-Host "  valueList=$($read.PropertyDef.ValueList) basedOnValueList=$($read.PropertyDef.BasedOnValueList)"
                if ($read.PropertyDef.ValueList -ne $listId -or -not $read.PropertyDef.BasedOnValueList) {
                    throw 'Multi-select lookup target readback mismatch.'
                }
            }
        }

        $duplicate = New-Object -ComObject MFilesAPI.PropertyDefAdmin
        $duplicate.PropertyDef.Name = 'ZZ_SPIKE_Prop_Text'
        $duplicate.PropertyDef.DataType = 1
        $duplicate.SemanticAliases.Value = 'ZZ_SPIKE_Duplicate_Text'
        try {
            $addedDuplicate = $vault.PropertyDefOperations.AddPropertyDefAdmin($duplicate, $null)
        } catch {
            [Console]::Error.WriteLine("DUPLICATE ATTEMPT FAILED: $($_.Exception.Message)")
            [Console]::Error.WriteLine('The reason for the failure is not classified.')
            throw
        }
        Track-Created 'Property' 'ZZ_SPIKE_Prop_Text' $addedDuplicate.PropertyDef.ID
        Write-Host "DUPLICATE ACCEPTED: name=$($addedDuplicate.PropertyDef.Name) id=$($addedDuplicate.PropertyDef.ID)"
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
            Assert-Counts $expectedCounts $end
            Assert-Counts $start $end
            Write-Host 'COUNTS MATCH: yes'
        } catch {
            $cleanupFailed = $true
            [Console]::Error.WriteLine("FINAL CHECK ERROR: $($_.Exception.Message)")
        }
    }
}
if ($null -ne $failure -or $cleanupFailed) { exit 1 }
