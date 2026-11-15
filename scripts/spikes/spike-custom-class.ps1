param(
    [switch]$Apply
)

. "$PSScriptRoot\..\_mfiles-common.ps1"
. "$PSScriptRoot\..\lib\bridge-guard.ps1"

# D53 throwaway spike: classes on ZZ_SPIKE_ custom object types. Not part of the bridge.
$ErrorActionPreference = 'Stop'
$expectedName = 'testVault'
$ignoredProperties = @(0, 20, 21, 22, 23, 24, 25, 30, 31, 32, 89, 101)
$created = [System.Collections.Generic.List[object]]::new()
$failure = $null
$cleanupFailed = $false
$vault = $null
$start = $null

$typeNames = @('ZZ_SPIKE_Vendor', 'ZZ_SPIKE_Company')
$propertyNames = @('ZZ_SPIKE_PropVendorNo', 'ZZ_SPIKE_PropCompanyCode', 'ZZ_SPIKE_PropVendor', 'ZZ_SPIKE_PropCompany', 'ZZ_SPIKE_PropAmount')
$classNames = @('ZZ_SPIKE_VendorClass', 'ZZ_SPIKE_CompanyClass', 'ZZ_SPIKE_InvoiceClass')
$mismatches = [System.Collections.Generic.List[string]]::new()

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
    $found = @($Items | Where-Object { $_.Name -ceq $Name })
    if ($found.Count -ne 1) {
        throw "Expected one $Kind named '$Name'; found $($found.Count)."
    }
    return $found[0]
}

function Track-Created([string]$Kind, [string]$Name, [int]$Id, [int]$ObjectTypeId = -1) {
    $created.Add([pscustomobject]@{ Kind = $Kind; Name = $Name; Id = $Id; ObjectTypeId = $ObjectTypeId })
}

function Get-TypeRecords($Vault) {
    @($Vault.ValueListOperations.GetValueListsAdmin() | ForEach-Object { $_.ObjectType }) +
    @($Vault.ObjectTypeOperations.GetObjectTypesAdmin() | ForEach-Object { $_.ObjectType }) |
        ForEach-Object { [pscustomobject]@{ Name = $_.NameSingular; ID = [int]$_.ID } } |
        Sort-Object -Property ID -Unique
}

function New-Association([int]$PropertyId, [bool]$Required) {
    $association = New-Object -ComObject MFilesAPI.AssociatedPropertyDef
    $association.PropertyDef = $PropertyId
    $association.Required = $Required
    return $association
}

function New-SpikeObjectType($Vault, [string]$Name) {
    $admin = New-Object -ComObject MFilesAPI.ObjTypeAdmin
    $admin.ObjectType.NameSingular = $Name
    $admin.ObjectType.NamePlural = "${Name}s"
    $admin.ObjectType.RealObjectType = $true
    $admin.ObjectType.External = $false
    $admin.ObjectType.CanHaveFiles = $false
    $admin.ObjectType.Hierarchical = $false
    $admin.SemanticAliases.Value = $Name
    $added = $Vault.ObjectTypeOperations.AddObjectTypeAdmin($admin)
    $id = [int]$added.ObjectType.ID
    Track-Created 'ObjectType' $Name $id
    $read = $Vault.ObjectTypeOperations.GetObjectTypeAdmin($id).ObjectType
    Write-Host "READ object type name=$($read.NameSingular) id=$($read.ID) real=$($read.RealObjectType) defaultPropertyDef=$($read.DefaultPropertyDef)"
    if ($read.NameSingular -cne $Name -or -not $read.RealObjectType) { throw "Object-type readback mismatch for '$Name'." }
    $default = $Vault.PropertyDefOperations.GetPropertyDefAdmin([int]$read.DefaultPropertyDef).PropertyDef
    Write-Host ("AUTO property for object type {0}: id={1} name={2} dataType={3} valueList={4} basedOnValueList={5} propertyObjectType={6} allObjectTypes={7} (removed with its object type; END count check covers it)" -f
        $Name, $default.ID, $default.Name, [int]$default.DataType, $default.ValueList, $default.BasedOnValueList, $default.ObjectType, $default.AllObjectTypes)
    return $id
}

function Format-Associations($Class) {
    (@($Class.AssociatedPropertyDefs) | ForEach-Object { "$($_.PropertyDef)$(if ($_.Required) { '*' })" }) -join ','
}

function Show-ClassReads($Vault, [int]$ClassId, [string]$Label) {
    $plain = $Vault.ClassOperations.GetObjectClass($ClassId)
    Write-Host "  $Label GetObjectClass      id=$($plain.ID) name=$($plain.Name) objectType=$($plain.ObjectType) namePropertyDef=$($plain.NamePropertyDef) default=$($plain.DefaultClass) associations=[$(Format-Associations $plain)]"
}

function Register-ExistingClasses($Vault, [int]$ObjectTypeId, [string]$TypeName) {
    $classes = @($Vault.ClassOperations.GetObjectClassesAdmin($ObjectTypeId))
    $names = ($classes | ForEach-Object { "'$($_.Name)' (id=$($_.ID))" }) -join ', '
    Write-Host "PRE-CLASS object type=$TypeName id=$ObjectTypeId count=$($classes.Count) classes=[$names]"
    foreach ($class in $classes) {
        if ([int]$class.ObjectType -ne $ObjectTypeId) { throw "Class $($class.ID) is not on object type $ObjectTypeId." }
        Track-Created 'AutoClass' $class.Name $class.ID $ObjectTypeId
        Write-Host "AUTO class not created by this script: id=$($class.ID) name=$($class.Name) objectType=$($class.ObjectType) namePropertyDef=$($class.NamePropertyDef) (recorded for cleanup)"
        Show-ClassReads $Vault ([int]$class.ID) 'AUTO'
    }
}

function New-SpikeProperty($Vault, [string]$Name, [int]$DataType, [int]$LookupTarget = -1) {
    $admin = New-Object -ComObject MFilesAPI.PropertyDefAdmin
    $admin.PropertyDef.Name = $Name
    $admin.PropertyDef.DataType = $DataType
    if ($LookupTarget -ge 0) {
        $admin.PropertyDef.BasedOnValueList = $true
        $admin.PropertyDef.ValueList = $LookupTarget
    }
    $admin.SemanticAliases.Value = $Name
    $added = $Vault.PropertyDefOperations.AddPropertyDefAdmin($admin, $null)
    $id = [int]$added.PropertyDef.ID
    Track-Created 'Property' $Name $id
    $read = $Vault.PropertyDefOperations.GetPropertyDefAdmin($id).PropertyDef
    Write-Host "READ property name=$($read.Name) id=$($read.ID) type=$([int]$read.DataType) valueList=$($read.ValueList) basedOnValueList=$($read.BasedOnValueList)"
    if ($read.Name -cne $Name -or [int]$read.DataType -ne $DataType -or
        ($LookupTarget -ge 0 -and ($read.ValueList -ne $LookupTarget -or -not $read.BasedOnValueList))) {
        throw "Property readback mismatch for '$Name'."
    }
    return $id
}

function New-SpikeClass($Vault, [string]$Name, [int]$ObjectTypeId, [int]$TitleId, [object[]]$Expected) {
    $admin = New-Object -ComObject MFilesAPI.ObjectClassAdmin
    $admin.Name = $Name
    $admin.SemanticAliases.Value = $Name
    $admin.ObjectType = $ObjectTypeId
    $admin.NamePropertyDef = $TitleId
    $associations = New-Object -ComObject MFilesAPI.AssociatedPropertyDefs
    $associations.Add(-1, (New-Association $TitleId $true))
    foreach ($entry in $Expected) { $associations.Add(-1, (New-Association $entry[0] $entry[1])) }
    $admin.AssociatedPropertyDefs = $associations
    $sent = @(, @([int]$TitleId, $true)) + @($Expected | ForEach-Object { , @([int]$_[0], [bool]$_[1]) })
    $added = $Vault.ClassOperations.AddObjectClassAdmin($admin)
    Track-Created 'Class' $Name $added.ID $ObjectTypeId
    # GetObjectClass returns the effective associations; GetObjectClassAdmin lists only property 0 on this server (docs/d53-run2.txt).
    $read = $Vault.ClassOperations.GetObjectClass($added.ID)
    Write-Host "READ class name=$($read.Name) id=$($read.ID) objectType=$($read.ObjectType) namePropertyDef=$($read.NamePropertyDef) workflow=$($read.Workflow) force=$($read.ForceWorkflow)"
    $actual = @{}
    foreach ($association in $read.AssociatedPropertyDefs) {
        $id = [int]$association.PropertyDef
        $tag = if ($ignoredProperties -contains $id) { ' (system)' } else { '' }
        Write-Host "  property=$id required=$($association.Required)$tag"
        $actual[$id] = [bool]$association.Required
    }
    if ($read.Name -cne $Name -or [int]$read.ObjectType -ne $ObjectTypeId) { throw "Class readback mismatch for '$Name'." }
    if ([int]$read.Workflow -gt 0 -or $read.ForceWorkflow) { throw "Class '$Name' has a workflow link; expected none." }
    $problems = @(foreach ($entry in $sent) {
        if (-not $actual.ContainsKey($entry[0])) { "property $($entry[0]) missing" }
        elseif ($actual[$entry[0]] -ne $entry[1]) { "property $($entry[0]) required=$($actual[$entry[0]]), sent $($entry[1])" }
    })
    if ($problems.Count -gt 0) {
        # Not fatal at once: record, print what was sent, finish the remaining steps, then fail into cleanup.
        $mismatches.Add("Class '$Name' (id=$($added.ID)): $($problems -join '; ')")
        Write-Host "MISMATCH class '$Name' id=$($added.ID): $($problems -join '; ')"
        Write-Host "  sent=[$(($sent | ForEach-Object { "$($_[0])$(if ($_[1]) { '*' })" }) -join ',')]"
    } else {
        Write-Host "OK class '$Name': all $($sent.Count) sent associations present with the sent required flags"
    }
}
function Remove-Created($Vault, $Item) {
    switch -Regex ($Item.Kind) {
        '^(Class|AutoClass)$' {
            $current = Find-Unique @($Vault.ClassOperations.GetObjectClassesAdmin($Item.ObjectTypeId)) $Item.Name 'class'
            if ($current.ID -ne $Item.Id) { throw "Class ID changed for '$($Item.Name)'." }
            $Vault.ClassOperations.RemoveObjectClassAdmin($Item.Id)
        }
        '^Property$' {
            $current = Find-Unique @($Vault.PropertyDefOperations.GetPropertyDefsAdmin() | ForEach-Object { $_.PropertyDef }) $Item.Name 'property'
            if ($current.ID -ne $Item.Id) { throw "Property ID changed for '$($Item.Name)'." }
            $Vault.PropertyDefOperations.RemovePropertyDefAdmin($Item.Id, $false, 0, $false, $false)
        }
        '^ObjectType$' {
            $current = Find-Unique @(Get-TypeRecords $Vault) $Item.Name 'object type'
            if ($current.ID -ne $Item.Id) { throw "Object type ID changed for '$($Item.Name)'." }
            $Vault.ObjectTypeOperations.RemoveObjectTypeAdmin($Item.Id)
        }
        default { throw "Unknown cleanup kind '$($Item.Kind)'." }
    }
    Write-Host "CLEANUP $($Item.Kind) name=$($Item.Name) id=$($Item.Id)"
}

try {
    $connection = Connect-BridgeVault
    $vault = $connection.Vault
    $start = Get-Counts $vault
    Show-Counts 'START' $start
    $typeRecords = @(Get-TypeRecords $vault)
    $propertyEntries = @($vault.PropertyDefOperations.GetPropertyDefsAdmin() | ForEach-Object { $_.PropertyDef })
    $classEntries = @($vault.ClassOperations.GetAllObjectClasses())
    $document = Find-Unique $typeRecords 'Document' 'object type'
    if ([int]$document.ID -ne 0) { throw "Refusing: object type 'Document' has ID $($document.ID), expected 0." }
    $title = Find-Unique $propertyEntries 'Name or title' 'property'
    foreach ($name in $typeNames) {
        if (@($typeRecords | Where-Object { $_.Name -ceq $name }).Count -ne 0) { throw "Refusing: value-list or object-type name '$name' already exists." }
    }
    foreach ($name in $propertyNames) {
        if (@($propertyEntries | Where-Object { $_.Name -ceq $name }).Count -ne 0) { throw "Refusing: property '$name' already exists." }
    }
    foreach ($name in $classNames) {
        if (@($classEntries | Where-Object { $_.Name -ceq $name }).Count -ne 0) { throw "Refusing: class '$name' already exists." }
    }
    Write-Host 'PLAN: object types ZZ_SPIKE_Vendor and ZZ_SPIKE_Company (RealObjectType true)'
    Write-Host 'PLAN: read the classes of each new object type before creating any class; record any found for cleanup'
    Write-Host 'PLAN: Text properties ZZ_SPIKE_PropVendorNo and ZZ_SPIKE_PropCompanyCode'
    Write-Host 'PLAN: class ZZ_SPIKE_VendorClass on ZZ_SPIKE_Vendor with ZZ_SPIKE_PropVendorNo required'
    Write-Host 'PLAN: class readback uses GetObjectClass (effective associations); only the associations sent (name property included) are compared with their required flags; a mismatch is recorded, the remaining steps finish, then the run fails into cleanup'
    Write-Host 'PLAN: class ZZ_SPIKE_CompanyClass on ZZ_SPIKE_Company with ZZ_SPIKE_PropCompanyCode optional'
    Write-Host 'PLAN: Lookup properties ZZ_SPIKE_PropVendor -> ZZ_SPIKE_Vendor and ZZ_SPIKE_PropCompany -> ZZ_SPIKE_Company; Floating property ZZ_SPIKE_PropAmount'
    Write-Host "PLAN: class ZZ_SPIKE_InvoiceClass on Document (id $($document.ID)) with ZZ_SPIKE_PropVendor required, ZZ_SPIKE_PropCompany optional, ZZ_SPIKE_PropAmount optional"
    Write-Host "PLAN: every class also gets 'Name or title' (id $($title.ID)) required as name property; no workflow link"
    Write-Host "PLAN: readback lists every association and marks the system properties $($ignoredProperties -join ', ')"
    Write-Host 'PLAN: clean up everything recorded, in reverse order by ID; assert END counts equal START counts'
    if (-not $Apply) {
        Write-Host 'DRY RUN: no vault changes.'
    } else {
        $confirmation = Read-Host 'Type testVault to confirm'
        if ($confirmation -cne $expectedName) { throw 'Refusing: vault name confirmation did not match exactly.' }
        $vendorType = New-SpikeObjectType $vault 'ZZ_SPIKE_Vendor'
        $companyType = New-SpikeObjectType $vault 'ZZ_SPIKE_Company'
        Register-ExistingClasses $vault $vendorType 'ZZ_SPIKE_Vendor'
        Register-ExistingClasses $vault $companyType 'ZZ_SPIKE_Company'
        $vendorNo = New-SpikeProperty $vault 'ZZ_SPIKE_PropVendorNo' 1
        $companyCode = New-SpikeProperty $vault 'ZZ_SPIKE_PropCompanyCode' 1
        New-SpikeClass $vault 'ZZ_SPIKE_VendorClass' $vendorType $title.ID @(, @($vendorNo, $true))
        New-SpikeClass $vault 'ZZ_SPIKE_CompanyClass' $companyType $title.ID @(, @($companyCode, $false))
        $vendorLookup = New-SpikeProperty $vault 'ZZ_SPIKE_PropVendor' 9 $vendorType
        $companyLookup = New-SpikeProperty $vault 'ZZ_SPIKE_PropCompany' 9 $companyType
        $amount = New-SpikeProperty $vault 'ZZ_SPIKE_PropAmount' 3
        New-SpikeClass $vault 'ZZ_SPIKE_InvoiceClass' ([int]$document.ID) $title.ID @(
            @($vendorLookup, $true), @($companyLookup, $false), @($amount, $false))
        if ($mismatches.Count -gt 0) {
            throw "Association mismatches ($($mismatches.Count)): $($mismatches -join ' | ')"
        }
    }
} catch {
    $failure = $_
    [Console]::Error.WriteLine("ERROR: $($_.Exception.Message)")
} finally {
    $deferred = [System.Collections.Generic.List[object]]::new()
    for ($i = $created.Count - 1; $i -ge 0; $i--) {
        try { Remove-Created $vault $created[$i] }
        catch {
            if ($created[$i].Kind -ceq 'AutoClass') {
                $deferred.Add($created[$i])
                Write-Host "CLEANUP DEFERRED AutoClass name=$($created[$i].Name) id=$($created[$i].Id): $($_.Exception.Message)"
            } else {
                $cleanupFailed = $true
                [Console]::Error.WriteLine("CLEANUP ERROR: $($_.Exception.Message)")
            }
        }
    }
    foreach ($item in $deferred) {
        try {
            $remaining = @($vault.ClassOperations.GetAllObjectClassesAdmin() | Where-Object { $_.ID -eq $item.Id })
            if ($remaining.Count -ne 0) { throw "AutoClass '$($item.Name)' id=$($item.Id) still exists." }
            Write-Host "CLEANUP AutoClass name=$($item.Name) id=$($item.Id) removed together with its object type"
        } catch {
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
