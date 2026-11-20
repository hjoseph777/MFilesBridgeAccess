. (Join-Path $PSScriptRoot 'user-association.ps1')

function New-ProvisioningMFilesAdapter($Server, $Vault,
    [ValidateSet('FirstPass', 'PersonGroup')][string]$ProvisioningProfile = 'FirstPass') {
    $serverLoginOperations = $Server.LoginAccountOperations
    $vaultUserOperations = $Vault.UserOperations
    $vaultGroupOperations = $Vault.UserGroupOperations
    $vaultUserOperationsEx = $Vault.UserOperationsEx

    return [ordered]@{
        ReadServerLogins = {
            return $serverLoginOperations.GetLoginAccounts()
        }.GetNewClosure()
        ReadVaultUsers = {
            foreach ($user in @(Get-BridgeUserInventory $vaultUserOperations)) {
                if (Test-BridgeDetachedUser $user) { $user } else { $user.account }
            }
        }.GetNewClosure()
        ReadUserGroups = {
            return $vaultGroupOperations.GetUserGroupList()
        }.GetNewClosure()
        ReadUserGroup = {
            param($GroupId)
            return $vaultGroupOperations.GetUserGroupAdmin([int]$GroupId)
        }.GetNewClosure()
        ReadGroupMembers = {
            param($UserGroup)
            return $UserGroup.Members
        }.GetNewClosure()
        CreateLogin = {
            param($LoginAccount, [string]$Password)
            [void]$serverLoginOperations.AddLoginAccount($LoginAccount, $Password)
        }.GetNewClosure()
        CreateVaultUser = {
            param($UserAccount)
            return $vaultUserOperations.AddUserAccount($UserAccount)
        }.GetNewClosure()
        ReadUserLogin = {
            param($UserId)
            return (Get-BridgeUserLogin $vaultUserOperations ([int]$UserId))
        }.GetNewClosure()
        CreateGroup = {
            param($UserGroupAdmin)
            Assert-ProvisioningGroupWrite $ProvisioningProfile
            return $vaultGroupOperations.AddUserGroupAdmin($UserGroupAdmin)
        }.GetNewClosure()
        AddMembership = {
            param([int]$GroupId, [int]$MemberId)
            Assert-ProvisioningGroupWrite $ProvisioningProfile
            [void]$vaultUserOperationsEx.AddMemberToUserGroup($GroupId, $MemberId)
        }.GetNewClosure()
        RemoveMembership = {
            param([int]$GroupId, [int]$MemberId)
            Assert-ProvisioningGroupWrite $ProvisioningProfile
            [void]$vaultUserOperationsEx.RemoveMemberFromUserGroup($GroupId, $MemberId)
        }.GetNewClosure()
        RemoveVaultUser = {
            param([int]$UserId)
            throw (New-ProvisioningLiveError 'E_USER_DELETE_GUARD_CLOSED' 'Vault-user deletion is permanently disabled.')
        }.GetNewClosure()
        RemoveGroup = {
            param([int]$GroupId)
            throw (New-ProvisioningLiveError 'E_GROUP_DELETE_GUARD_CLOSED' 'PersonGroup rollback retains the group.')
        }.GetNewClosure()
        RemoveLogin = {
            param([string]$AccountName)
            throw (New-ProvisioningLiveError 'E_LOGIN_DELETE_GUARD_CLOSED' 'Login deletion is permanently disabled.')
        }.GetNewClosure()
        DisableUser = {
            param($User)
            if ((Get-ProvisioningField $User 'detached') -eq $true) {
                throw (New-ProvisioningLiveError 'E_NOT_OURS' 'A detached vault user cannot be disabled by the bridge.')
            }
            $User.Enabled = $false
            [void]$vaultUserOperations.ModifyUserAccount($User)
        }.GetNewClosure()
        DisableLogin = {
            param($Login)
            $Login.Enabled = $false
            [void]$serverLoginOperations.ModifyLoginAccount($Login)
        }.GetNewClosure()
        # PRD D62: delete-first person rollback. Both writes need the open provisioning guard and the
        # explicit delete gate of an approved delete-first rollback; otherwise they throw before any call.
        DeleteOwnedUser = {
            param([int]$UserId)
            Assert-ProvisioningDeleteGate
            [void]$vaultUserOperations.RemoveUserAccount($UserId)
        }.GetNewClosure()
        DeleteOwnedLogin = {
            param([string]$AccountName)
            Assert-ProvisioningDeleteGate
            [void]$serverLoginOperations.RemoveLoginAccount($AccountName)
        }.GetNewClosure()
        GetLoginSessions = {
            try {
                $names = [System.Collections.Generic.List[string]]::new()
                foreach ($login in @($serverLoginOperations.GetLoginAccountsWithSessions())) {
                    $name = [string](Get-ProvisioningField $login 'AccountName' '')
                    if ([string]::IsNullOrWhiteSpace($name)) { return @{ known = $false } }
                    $names.Add($name)
                }
                return @{ known = $true; accountNames = @($names) }
            } catch { return @{ known = $false } }
        }.GetNewClosure()
        GetUserGroupMemberships = {
            param([int]$UserId)
            try {
                $groupIds = [System.Collections.Generic.List[int]]::new()
                foreach ($item in @($vaultGroupOperations.GetUserGroupList())) {
                    $groupId = [int](Get-ProvisioningField $item 'Key' 0)
                    if ($groupId -le 0) { return @{ known = $false } }
                    $admin = $vaultGroupOperations.GetUserGroupAdmin($groupId)
                    $group = Get-ProvisioningField $admin 'UserGroup'
                    if ($null -eq $group) { return @{ known = $false } }
                    foreach ($member in @($group.Members)) {
                        if ([int]$member -eq $UserId) { $groupIds.Add($groupId); break }
                    }
                }
                return @{ known = $true; groupIds = @($groupIds) }
            } catch { return @{ known = $false } }
        }.GetNewClosure()
        GetOperator = {
            $id = $Vault.CurrentLoggedInUserID
            $account = Get-BridgeUserLogin $vaultUserOperations $id
            if (Test-BridgeDetachedUser $account) { return @{ known = $false } }
            return @{ known = $true; id = $id; loginName = $account.AccountName }
        }.GetNewClosure()
        GetLoginUse = {
            param([string]$AccountName)
            $others = [System.Collections.Generic.List[object]]::new()
            $users = [System.Collections.Generic.List[object]]::new()
            $vaults = @($Server.GetVaults())
            $online = [System.Collections.Generic.HashSet[guid]]::new()
            foreach ($item in @($Server.GetOnlineVaults())) {
                $guid = [guid]::Empty
                if (-not [guid]::TryParse([string]$item.GUID, [ref]$guid) -or -not $online.Add($guid)) {
                    return @{ known = $false }
                }
            }
            $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            $target = [string]$Vault.GetGUID()
            foreach ($item in $vaults) {
                if ([string]::IsNullOrWhiteSpace([string]$item.GUID) -or -not $seen.Add([string]$item.GUID)) {
                    return @{ known = $false }
                }
                if (-not $online.Contains([guid]$item.GUID)) { return @{ known = $false } }
                $other = if ([guid]$item.GUID -eq [guid]$target) { $Vault } else { $Server.LogInToVault($item.GUID) }
                foreach ($user in @($other.UserOperations.GetUserAccounts())) {
                    $login = Get-BridgeUserLogin $other.UserOperations ([int]$user.ID)
                    if (Test-BridgeDetachedUser $login) { continue }
                    $enabled = Get-ProvisioningField $user 'Enabled'
                    if ($enabled -isnot [bool]) { return @{ known = $false } }
                    if ([string]::IsNullOrWhiteSpace([string]$login.AccountName)) { return @{ known = $false } }
                    if (-not [string]::Equals([string]$login.AccountName, $AccountName,
                        [StringComparison]::OrdinalIgnoreCase)) { continue }
                    if ($enabled) { $others.Add($true) }
                    $users.Add(@{ vaultGuid = ([guid]$item.GUID).ToString(); id = [int]$user.ID; enabled = $enabled })
                }
            }
            if (@($vaults | Where-Object { [guid]$_.GUID -eq [guid]$target }).Count -ne 1) {
                return @{ known = $false }
            }
            return @{ known = $true; otherEnabledUsers = @($others); users = @($users); targetVaultGuid = ([guid]$target).ToString() }
        }.GetNewClosure()
    }
}

function Assert-ProvisioningGroupWrite([string]$Profile) {
    if ($Profile -cne 'PersonGroup' -or -not (Test-ProvisioningGuardOpen)) {
        throw (New-ProvisioningLiveError 'E_USER_GROUP_APPLY_GUARD_CLOSED' 'Group writes require the PersonGroup profile and open provisioning guard.')
    }
}

function New-ProvisioningApplyAdapter($RealAdapter, $Fields, [string]$AssemblyPath, [switch]$PersonGroup) {
    $readServerLogins = $RealAdapter.ReadServerLogins
    $readVaultUsers = $RealAdapter.ReadVaultUsers
    $readUserGroups = $RealAdapter.ReadUserGroups
    $readUserGroup = $RealAdapter.ReadUserGroup
    $readGroupMembers = $RealAdapter.ReadGroupMembers
    $readUserLogin = $RealAdapter.ReadUserLogin
    $createLogin = $RealAdapter.CreateLogin
    $createVaultUser = $RealAdapter.CreateVaultUser
    $createGroup = $RealAdapter.CreateGroup
    $addMembership = $RealAdapter.AddMembership
    $removeMembership = $RealAdapter.RemoveMembership

    return [ordered]@{
        GetSnapshot = {
            $logins = @(& $readServerLogins | ForEach-Object {
                [ordered]@{
                    name = [string](Get-ProvisioningField $_ 'AccountName' '')
                    fullName = [string](Get-ProvisioningField $_ 'FullName' '')
                    disabled = Get-ProvisioningDisabledState $_
                }
            })
            $users = @(& $readVaultUsers | ForEach-Object {
                $userId = [int](Get-ProvisioningField $_ 'ID' 0)
                $login = & $readUserLogin $userId
                $value = [ordered]@{
                    id = $userId
                    name = [string](Get-ProvisioningField $login 'FullName' '')
                    loginName = [string](Get-ProvisioningField $login 'AccountName' '')
                    disabled = Get-ProvisioningDisabledState $_
                }
                if ((Get-ProvisioningField $login 'detached') -eq $true) {
                    $value.loginName = $null
                    $value['association'] = $null
                    $value['detached'] = $true
                }
                $value
            })
            $groups = @(& $readUserGroups | ForEach-Object {
                $groupId = [int](Get-ProvisioningField $_ 'Key' (Get-ProvisioningField $_ 'ID' 0))
                $admin = & $readUserGroup $groupId
                $group = Get-ProvisioningField $admin 'UserGroup' $admin
                $members = & $readGroupMembers $group
                [ordered]@{
                    id = $groupId
                    name = [string](Get-ProvisioningField $group 'Name' '')
                    memberIds = @($members | ForEach-Object { [int]$_ })
                }
            })
            return [ordered]@{ loginAccounts = $logins; users = $users; userGroups = $groups }
        }.GetNewClosure()
        GetLoginAccountOfUser = {
            param($UserId)
            return & $readUserLogin ([int]$UserId)
        }.GetNewClosure()
        AddLoginAccount = {
            param($Payload, [string]$Password)
            $account = New-ProvisioningLoginAccountObject $Fields.LoginAccount `
                ([string]$Payload.plannedIdentifier) ([string]$Payload.fullName) $AssemblyPath
            & $createLogin $account $Password
        }.GetNewClosure()
        AddUserAccount = {
            param($Payload)
            $account = New-ProvisioningUserAccountObject $Fields.UserAccount ([string]$Payload.LoginName) $AssemblyPath
            return & $createVaultUser $account
        }.GetNewClosure()
        AddUserGroupAdmin = {
            param($Payload)
            if (-not $PersonGroup) {
                throw (New-ProvisioningLiveError 'E_UNVERIFIED_PROVISIONING_FIELDS' 'UserGroupAdmin object construction is not verified.')
            }
            $group = New-ProvisioningUserGroupObject ([string]$Payload.name) $AssemblyPath
            return & $createGroup $group
        }.GetNewClosure()
        AddMemberToUserGroup = {
            param($GroupId, $MemberId)
            & $addMembership ([int]$GroupId) ([int]$MemberId)
        }.GetNewClosure()
        RemoveMemberFromUserGroup = {
            param($GroupId, $MemberId)
            & $removeMembership ([int]$GroupId) ([int]$MemberId)
        }.GetNewClosure()
    }
}

function Get-ProvisioningDisabledState($Account) {
    $enabled = Get-ProvisioningField $Account 'Enabled'
    if ($enabled -isnot [bool]) {
        throw (New-ProvisioningLiveError 'E_API_READ' 'Account enabled state is unknown.')
    }
    return -not $enabled
}

function New-ProvisioningDisableAdapter($RealAdapter, [switch]$PersonGroup, [switch]$DeleteFirst) {
    $adapter = @{
        GetUserAccounts = $RealAdapter.ReadVaultUsers
        GetLoginAccounts = $RealAdapter.ReadServerLogins
        GetLoginAccountOfUser = $RealAdapter.ReadUserLogin
        GetOperator = $RealAdapter.GetOperator
        GetLoginUse = $RealAdapter.GetLoginUse
        DisableUser = $RealAdapter.DisableUser
        DisableLogin = $RealAdapter.DisableLogin
    }
    if ($DeleteFirst) {
        foreach ($key in @('DeleteOwnedUser', 'DeleteOwnedLogin', 'GetLoginSessions', 'GetUserGroupMemberships')) {
            $adapter[$key] = $RealAdapter[$key]
        }
        $adapter['DeleteFirst'] = { return $true }
    }
    if ($PersonGroup) {
        $adapter['GetUserGroupList'] = $RealAdapter.ReadUserGroups
        $adapter['GetUserGroupAdmin'] = $RealAdapter.ReadUserGroup
        $adapter['RemoveMemberFromUserGroup'] = $RealAdapter.RemoveMembership
    }
    return $adapter
}

function New-ProvisioningRecoveryAdapter($RealAdapter) {
    $readServerLogins = $RealAdapter.ReadServerLogins
    $readVaultUsers = $RealAdapter.ReadVaultUsers
    $readUserGroups = $RealAdapter.ReadUserGroups
    $readUserGroup = $RealAdapter.ReadUserGroup
    $readUserLogin = $RealAdapter.ReadUserLogin
    $addMembership = $RealAdapter.AddMembership
    $removeMembership = $RealAdapter.RemoveMembership
    $removeVaultUser = $RealAdapter.RemoveVaultUser
    $removeGroup = $RealAdapter.RemoveGroup
    $removeLogin = $RealAdapter.RemoveLogin

    return [ordered]@{
        GetLoginAccounts = { return & $readServerLogins }.GetNewClosure()
        GetUserAccounts = { return & $readVaultUsers }.GetNewClosure()
        GetUserGroupList = { return & $readUserGroups }.GetNewClosure()
        GetUserGroupAdmin = {
            param($GroupId)
            return & $readUserGroup ([int]$GroupId)
        }.GetNewClosure()
        GetLoginAccountOfUser = {
            param($UserId)
            return & $readUserLogin ([int]$UserId)
        }.GetNewClosure()
        GetUserDependencies = { return [ordered]@{ known = $false } }.GetNewClosure()
        GetGroupDependencies = { return [ordered]@{ known = $false } }.GetNewClosure()
        GetLoginDependencies = { return [ordered]@{ known = $false } }.GetNewClosure()
        AddMemberToUserGroup = {
            param($GroupId, $MemberId)
            & $addMembership ([int]$GroupId) ([int]$MemberId)
        }.GetNewClosure()
        RemoveMemberFromUserGroup = {
            param($GroupId, $MemberId)
            & $removeMembership ([int]$GroupId) ([int]$MemberId)
        }.GetNewClosure()
        RemoveUserAccount = {
            param($UserId)
            & $removeVaultUser ([int]$UserId)
        }.GetNewClosure()
        RemoveUserGroupAdmin = {
            param($GroupId)
            & $removeGroup ([int]$GroupId)
        }.GetNewClosure()
        RemoveLoginAccount = {
            param($AccountName)
            & $removeLogin ([string]$AccountName)
        }.GetNewClosure()
    }
}

function New-ProvisioningLoginAccountObject($Fields, [string]$Identifier, [string]$FullName, [string]$AssemblyPath) {
    $assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $AssemblyPath).ProviderPath)
    $type = $assembly.GetType('MFilesAPI.LoginAccountClass', $true)
    $account = [Activator]::CreateInstance($type)
    $domainName = [string]$Fields.DomainName
    if ($domainName -ceq 'not applicable') { $domainName = '' }
    $emailAddress = [string]$Fields.EmailAddress
    if ($emailAddress -ceq 'not applicable') { $emailAddress = '' }
    $account.FullName = $FullName
    $account.EmailAddress = $emailAddress
    $account.UserName = $Identifier
    $account.DomainName = $domainName
    $account.AccountType = [Enum]::Parse($assembly.GetType('MFilesAPI.MFLoginAccountType', $true), [string]$Fields.AccountType)
    $account.LicenseType = [Enum]::Parse($assembly.GetType('MFilesAPI.MFLicenseType', $true), [string]$Fields.LicenseType)
    $account.ServerRoles = [Enum]::Parse($assembly.GetType('MFilesAPI.MFLoginServerRole', $true), [string]$Fields.ServerRoles)
    $account.Enabled = [bool]$Fields.Enabled
    return $account
}

function New-ProvisioningUserAccountObject($Fields, [string]$LoginName, [string]$AssemblyPath) {
    $assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $AssemblyPath).ProviderPath)
    $type = $assembly.GetType('MFilesAPI.UserAccountClass', $true)
    $account = [Activator]::CreateInstance($type)
    $account.LoginName = $LoginName
    $account.VaultRoles = [Enum]::Parse($assembly.GetType('MFilesAPI.MFUserAccountVaultRole', $true), [string]$Fields.VaultRoles)
    $account.InternalUser = [bool]$Fields.InternalUser
    $account.Enabled = [bool]$Fields.Enabled
    return $account
}

function New-ProvisioningUserGroupObject([string]$Name, [string]$AssemblyPath) {
    if (-not $Name.StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal)) {
        throw (New-ProvisioningLiveError 'E_PROVISIONING_PERSON_GROUP_SCOPE' 'Group name must start with ZZ_SPIKE_.')
    }
    $assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $AssemblyPath).ProviderPath)
    $group = [Activator]::CreateInstance($assembly.GetType('MFilesAPI.UserGroupClass', $true))
    $group.Name = $Name
    $group.Members = [Activator]::CreateInstance($assembly.GetType('MFilesAPI.IDsClass', $true))
    $admin = [Activator]::CreateInstance($assembly.GetType('MFilesAPI.UserGroupAdminClass', $true))
    $admin.UserGroup = $group
    return $admin
}
