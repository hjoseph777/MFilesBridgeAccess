$ErrorActionPreference = 'Stop'

$repositoryRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$interopPath = Join-Path $repositoryRoot 'IngestionPropertiesMfiles\Interop.MFilesAPI.dll'
if (-not (Test-Path -LiteralPath $interopPath -PathType Leaf)) {
    throw "Interop assembly was not found at '$interopPath'."
}

$script:interopAssembly = [System.Reflection.Assembly]::LoadFrom($interopPath)
$script:reflectionFlags = [System.Reflection.BindingFlags]::Public -bor
    [System.Reflection.BindingFlags]::Instance -bor
    [System.Reflection.BindingFlags]::Static
$script:requiredMissing = [System.Collections.Generic.List[string]]::new()

function Format-ReflectedType([System.Type]$Type) {
    if ($Type.IsByRef) {
        return ((Format-ReflectedType $Type.GetElementType()) + '&')
    }
    if ($Type.IsArray) {
        return ((Format-ReflectedType $Type.GetElementType()) + '[]')
    }
    return $Type.FullName
}

function Format-ReflectedParameter([System.Reflection.ParameterInfo]$Parameter) {
    $modifier = if ($Parameter.IsOut) {
        'out '
    } elseif ($Parameter.IsIn) {
        'in '
    } elseif ($Parameter.ParameterType.IsByRef) {
        'ref '
    } else {
        ''
    }
    return $modifier + (Format-ReflectedType $Parameter.ParameterType)
}

function Get-InteropType([string]$Name) {
    return $script:interopAssembly.GetType("MFilesAPI.$Name", $false)
}

function Write-TypeProbe([string]$Name) {
    $type = Get-InteropType $Name
    if ($null -eq $type) {
        Write-Output "ABSENT: TYPE MFilesAPI.$Name"
    } else {
        Write-Output "PRESENT: TYPE $($type.FullName)"
    }
}

function Write-MemberProbe(
    [string]$TypeName,
    [string]$MemberName,
    [ValidateSet('Property', 'Method')][string]$Kind,
    [bool]$Required
) {
    $type = Get-InteropType $TypeName
    if ($null -eq $type) {
        Write-Output "ABSENT: $Kind MFilesAPI.$TypeName.$MemberName (type not found)"
        if ($Required) {
            $script:requiredMissing.Add("MFilesAPI.$TypeName.$MemberName")
        }
        return
    }

    if ($Kind -ceq 'Property') {
        $members = @($type.GetProperties($script:reflectionFlags) | Where-Object { $_.Name -ceq $MemberName })
        if ($members.Count -eq 0) {
            Write-Output "ABSENT: PROPERTY MFilesAPI.$TypeName.$MemberName"
            if ($Required) {
                $script:requiredMissing.Add("MFilesAPI.$TypeName.$MemberName")
            }
            return
        }

        foreach ($member in $members) {
            $indexTypes = @($member.GetIndexParameters() | ForEach-Object { Format-ReflectedType $_.ParameterType })
            $indexText = if ($indexTypes.Count -gt 0) { '[' + ($indexTypes -join ', ') + ']' } else { '' }
            $accessors = @()
            if ($member.CanRead) { $accessors += 'get' }
            if ($member.CanWrite) { $accessors += 'set' }
            Write-Output ("PRESENT: PROPERTY {0} MFilesAPI.{1}.{2}{3} {{{4}}}" -f
                (Format-ReflectedType $member.PropertyType), $TypeName, $MemberName, $indexText, ($accessors -join ';'))
        }
        return
    }

    $methods = @($type.GetMethods($script:reflectionFlags) |
        Where-Object { $_.Name -ceq $MemberName } |
        Sort-Object MetadataToken)
    if ($methods.Count -eq 0) {
        Write-Output "ABSENT: METHOD MFilesAPI.$TypeName.$MemberName"
        if ($Required) {
            $script:requiredMissing.Add("MFilesAPI.$TypeName.$MemberName")
        }
        return
    }

    foreach ($method in $methods) {
        $parameters = @($method.GetParameters() | ForEach-Object { Format-ReflectedParameter $_ })
        Write-Output ("PRESENT: METHOD {0} MFilesAPI.{1}.{2}({3})" -f
            (Format-ReflectedType $method.ReturnType), $TypeName, $MemberName, ($parameters -join ', '))
    }
}

function Write-EnumProbe([string]$Name) {
    $type = Get-InteropType $Name
    if ($null -eq $type -or -not $type.IsEnum) {
        Write-Output "ABSENT: ENUM MFilesAPI.$Name"
        return
    }

    Write-Output "PRESENT: ENUM MFilesAPI.$Name : $(Format-ReflectedType $type)"
    foreach ($field in ($type.GetFields($script:reflectionFlags) |
            Where-Object { $_.IsLiteral } |
            Sort-Object MetadataToken)) {
        $value = [System.Convert]::ToInt64($field.GetRawConstantValue())
        Write-Output ("  {0}={1}" -f $field.Name, $value)
    }
}

function Write-TypeMemberInventory([string]$Name) {
    $type = Get-InteropType $Name
    if ($null -eq $type) {
        Write-Output "ABSENT: INVENTORY MFilesAPI.$Name"
        return
    }

    Write-Output "INVENTORY: MFilesAPI.$Name"
    foreach ($property in ($type.GetProperties($script:reflectionFlags) | Sort-Object MetadataToken)) {
        $indexTypes = @($property.GetIndexParameters() | ForEach-Object { Format-ReflectedType $_.ParameterType })
        $indexText = if ($indexTypes.Count -gt 0) { '[' + ($indexTypes -join ', ') + ']' } else { '' }
        $accessors = @()
        if ($property.CanRead) { $accessors += 'get' }
        if ($property.CanWrite) { $accessors += 'set' }
        Write-Output ("  PRESENT: PROPERTY {0} MFilesAPI.{1}.{2}{3} {{{4}}}" -f
            (Format-ReflectedType $property.PropertyType), $Name, $property.Name, $indexText, ($accessors -join ';'))
    }

    foreach ($method in ($type.GetMethods($script:reflectionFlags) | Sort-Object MetadataToken)) {
        $parameters = @($method.GetParameters() | ForEach-Object { Format-ReflectedParameter $_ })
        Write-Output ("  PRESENT: METHOD {0} MFilesAPI.{1}.{2}({3})" -f
            (Format-ReflectedType $method.ReturnType), $Name, $method.Name, ($parameters -join ', '))
    }
}

Write-Output "ASSEMBLY: $($script:interopAssembly.FullName)"

$requiredProbes = @(
    @('IObjectClassAdmin', 'AssociatedPropertyDefs', 'Property'),
    @('IVaultClassOperations', 'GetObjectClassesAdmin', 'Method'),
    @('IVaultClassOperations', 'GetObjectClass', 'Method'),
    @('IVaultClassOperations', 'UpdateObjectClassAdmin', 'Method'),
    @('IVaultClassOperations', 'GetObjectClassIDByAlias', 'Method'),
    @('IAssociatedPropertyDefs', 'Add', 'Method'),
    @('IAssociatedPropertyDef', 'PropertyDef', 'Property'),
    @('IAssociatedPropertyDef', 'Required', 'Property'),
    @('IStateTransition', 'FromState', 'Property'),
    @('IStateTransition', 'ToState', 'Property'),
    @('IStateTransition', 'Name', 'Property'),
    @('IStateTransition', 'TriggerMode', 'Property'),
    @('IStateTransitions', 'Add', 'Method'),
    @('IStateTransitions', 'Remove', 'Method'),
    @('IWorkflowAdmin', 'StateTransitions', 'Property'),
    @('IVaultWorkflowOperations', 'GetWorkflowAdmin', 'Method'),
    @('IVaultWorkflowOperations', 'UpdateWorkflowAdmin', 'Method'),
    @('IUserGroup', 'Name', 'Property'),
    @('IUserGroup', 'Members', 'Property'),
    @('IUserGroup', 'AddMember', 'Method'),
    @('IUserGroup', 'RemoveMember', 'Method'),
    @('IUserGroupAdmin', 'UserGroup', 'Property'),
    @('IVaultUserGroupOperations', 'GetUserGroupList', 'Method'),
    @('IVaultUserGroupOperations', 'GetUserGroupAdmin', 'Method'),
    @('IVaultUserGroupOperations', 'AddUserGroupAdmin', 'Method'),
    @('IVaultUserGroupOperations', 'UpdateUserGroupAdmin', 'Method'),
    @('IVaultUserGroupOperations', 'RemoveUserGroupAdmin', 'Method'),
    @('IVaultUserOperations', 'GetUserList', 'Method'),
    @('IKeyNamePairs', 'Count', 'Property'),
    @('IKeyNamePairs', 'Item', 'Property'),
    @('IKeyNamePairs', 'get_Item', 'Method'),
    @('IKeyNamePair', 'Key', 'Property'),
    @('IKeyNamePair', 'Name', 'Property'),
    @('IVaultUserOperationsEx', 'AddMemberToUserGroup', 'Method'),
    @('IVaultUserOperationsEx', 'RemoveMemberFromUserGroup', 'Method')
)

foreach ($probe in $requiredProbes) {
    Write-MemberProbe $probe[0] $probe[1] $probe[2] $true
}

$recordOnlyProbes = @(
    @('IStateAdmin', 'Preconditions', 'Property'),
    @('StateConditions', 'PropertyConditionsDefinition', 'Property'),
    @('IStateTransition', 'TriggerCriteria', 'Property'),
    @('IStateTransition', 'AccessControlList', 'Property'),
    @('IAccessControlEntry', 'IsGroup', 'Property'),
    @('IAccessControlEntry', 'UserOrGroupID', 'Property'),
    @('IAccessControlEntry', 'ReadPermission', 'Property'),
    @('IAccessControlEntry', 'EditPermission', 'Property'),
    @('IAccessControlEntry', 'ChangePermissionsPermission', 'Property'),
    @('IStateAdmin', 'ActionAssignToUser', 'Property'),
    @('IStateAdmin', 'ActionCreateSeparateAssignment', 'Property'),
    @('IStateAdmin', 'ActionSendNotification', 'Property'),
    @('IStateAdmin', 'ActionSendNotificationDefinition', 'Property'),
    @('IStateAdmin', 'ActionConvertToPDF', 'Property'),
    @('IStateAdmin', 'CheckInOutPermissions', 'Property'),
    @('IStateTransition', 'TriggerInDays', 'Property'),
    @('IStateAdmin', 'ActionDefinitions', 'Property'),
    @('IStateAdmin', 'ActionSetPropertiesDefinition', 'Property'),
    @('IStateAdmin', 'ActionDelete', 'Property'),
    @('IValueListItem', 'Icon', 'Property'),
    @('IValueListItem', 'get_Icon', 'Method'),
    @('IValueListItem', 'set_Icon', 'Method'),
    @('IValueListItem', 'GetIconAsPNG', 'Method'),
    @('IVaultValueListItemOperations', 'GetIconAsPNG', 'Method'),
    @('IValueListItems', 'Icon', 'Property'),
    @('IValueListItems', 'Image', 'Property'),
    @('IValueListItems', 'Picture', 'Property'),
    @('IVaultValueListItemOperations', 'Icon', 'Property'),
    @('IVaultValueListItemOperations', 'Image', 'Property'),
    @('IVaultValueListItemOperations', 'Picture', 'Property'),
    @('IStateAdmin', 'Icon', 'Property'),
    @('IStateAdmin', 'Image', 'Property'),
    @('IStateAdmin', 'Picture', 'Property'),
    @('IWorkflowAdmin', 'Icon', 'Property'),
    @('IWorkflowAdmin', 'Image', 'Property'),
    @('IWorkflowAdmin', 'Picture', 'Property'),
    @('IUserAccount', 'LoginName', 'Property'),
    @('IServerLoginAccountOperations', 'AddLoginAccount', 'Method'),
    @('IServerLoginAccountOperations', 'GetLoginAccount', 'Method'),
    @('IServerLoginAccountOperations', 'GetLoginAccounts', 'Method'),
    @('IServerLoginAccountOperations', 'RemoveLoginAccount', 'Method'),
    @('IServerLoginAccountOperations', 'ModifyLoginAccount', 'Method'),
    @('IServerLoginAccountOperations', 'UpdateLoginPassword', 'Method'),
    @('IServerLoginAccountOperations', 'GetPasswordHash', 'Method'),
    @('IServerLoginAccountOperations', 'SetPasswordHash', 'Method'),
    @('IVaultLoginAccountOperations', 'AddLoginAccount', 'Method'),
    @('IVaultLoginAccountOperations', 'GetLoginAccount', 'Method'),
    @('IVaultLoginAccountOperations', 'GetLoginAccounts', 'Method'),
    @('IVaultLoginAccountOperations', 'RemoveLoginAccount', 'Method'),
    @('IVaultLoginAccountOperations', 'ModifyLoginAccount', 'Method'),
    @('IVaultLoginAccountOperations', 'UpdateLoginPassword', 'Method'),
    @('IVaultLoginAccountOperations', 'GetPasswordHash', 'Method'),
    @('IVaultLoginAccountOperations', 'SetPasswordHash', 'Method'),
    @('IVaultUserOperations', 'AddUserAccount', 'Method'),
    @('IVaultUserOperations', 'AddOrUndeleteUserAccount', 'Method'),
    @('IVaultUserOperations', 'GetUserAccounts', 'Method'),
    @('IVaultUserOperations', 'GetUserAccount', 'Method'),
    @('IVaultUserOperations', 'GetUserIDByName', 'Method'),
    @('IVaultUserOperations', 'GetLoginAccountOfUser', 'Method'),
    @('IVaultUserOperations', 'RemoveUserAccount', 'Method'),
    @('IVaultUserOperationsEx', 'SearchForUserAccount', 'Method'),
    @('IVaultUserOperationsEx', 'GetUserIDByName', 'Method'),
    @('ILoginAccount', 'AccountType', 'Property'),
    @('IVaultExtensionAuthenticationOperations', 'GetExtensionAuthenticationTargets', 'Method'),
    @('IVaultExtensionAuthenticationOperations', 'LogInWithExtensionAuthentication', 'Method'),
    @('IVaultExtensionAuthenticationOperations', 'LogOutWithExtensionAuthentication', 'Method'),
    @('IVaultExtensionAuthenticationOperations', 'LogInAsDifferentUserForExtensionAuthentication', 'Method'),
    @('IVaultExtensionAuthenticationOperations', 'GetExtensionAuthenticationStatus', 'Method'),
    @('IVaultExtensionAuthenticationOperations', 'StoreExtensionAuthenticationSpecialCredentials', 'Method'),
    @('IVaultExtensionAuthenticationOperations', 'RemoveExtensionAuthenticationSpecialCredentials', 'Method')
)

foreach ($probe in $recordOnlyProbes) {
    Write-MemberProbe $probe[0] $probe[1] $probe[2] $false
}

foreach ($typeName in @('IValueListAdmin', 'IStateTransitionAdmin')) {
    Write-TypeProbe $typeName
}

Write-Output 'STATE_VALUE_LIST_RELATIONSHIP_INVENTORIES'
foreach ($typeName in @(
        'IStateAdmin',
        'IState',
        'IStateTransition',
        'IValueListItem',
        'IValueListItems',
        'IVaultWorkflowOperations',
        'IVaultValueListItemOperations'
    )) {
    Write-TypeMemberInventory $typeName
}

foreach ($enumName in @(
        'MFAuthType',
        'MFLoginAccountType',
        'MFAutoStateTransitionMode',
        'MFConditionType',
        'MFDataType',
        'MFObjectAccess',
        'MFUserOrUserGroupType',
        'MFPermission',
        'MFLicenseType',
        'MFLoginServerRole',
        'MFUserAccountVaultRole',
        'MFExtensionAuthenticationSpecialUserType'
    )) {
    Write-EnumProbe $enumName
}

if ($script:requiredMissing.Count -gt 0) {
    Write-Output 'REQUIRED_MEMBERS_ABSENT:'
    foreach ($member in $script:requiredMissing) {
        Write-Output "  $member"
    }
    exit 1
}

Write-Output 'REQUIRED_MEMBERS_PRESENT'
