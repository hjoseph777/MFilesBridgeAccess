. (Join-Path $PSScriptRoot 'user-association.ps1')

function Get-ProvisioningField($Object, [string]$Name, $Default = $null) {
    if ($Object -is [System.Collections.IDictionary] -and $Object.Contains($Name)) {
        return $Object[$Name]
    }
    if ($null -ne $Object) {
        $property = $Object.PSObject.Properties[$Name]
        if ($null -ne $property) { return $property.Value }
    }
    return $Default
}

function Get-UnverifiedProvisioningApiFields {
    # UNVERIFIED: Harry must supply unresolved dialog values before a live apply can run.
    return [ordered]@{
        LoginAccount = [ordered]@{
            RequiredFields = '{{UNVERIFIED_LOGIN_REQUIRED_FIELDS}}'
            AccountName = '{{UNVERIFIED_ACCOUNT_NAME_CONSTRUCTION}}'
            UserName = '{{UNVERIFIED_LOGIN_USER_NAME}}'
            DomainName = '{{UNVERIFIED_LOGIN_DOMAIN_NAME}}'
            AccountType = 'MFLoginAccountTypeMFiles'
            LicenseType = 'MFLicenseTypeNone'
            ServerRoles = 'MFLoginServerRoleNone'
        }
        UserAccount = [ordered]@{
            RequiredFields = '{{UNVERIFIED_VAULT_USER_REQUIRED_FIELDS}}'
            VaultRoles = 'MFUserAccountVaultRoleNone'
        }
        UserGroupAdmin = [ordered]@{
            RequiredFields = '{{UNVERIFIED_USER_GROUP_ADMIN_REQUIRED_FIELDS}}'
        }
    }
}

function Get-ProvisioningFirstPassApiFields {
    return [ordered]@{
        LoginAccount = [ordered]@{
            AccountName = 'not applicable'
            UserName = 'runtime'
            DomainName = 'not applicable'
            EmailAddress = 'not applicable'
            AccountType = 'MFLoginAccountTypeMFiles'
            LicenseType = 'MFLicenseTypeNone'
            ServerRoles = 'MFLoginServerRoleNone'
            Enabled = $true
        }
        UserAccount = [ordered]@{
            LoginName = 'runtime'
            VaultRoles = 'MFUserAccountVaultRoleNone'
            InternalUser = $true
            Enabled = $true
        }
        UserGroupAdmin = 'not applicable'
    }
}

function Add-ProvisioningApplyError($Result, [string]$Code, [string]$Message, [string]$Where) {
    $Result.errors.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

function Get-ProvisioningRedactedErrorText([string]$Message, [string]$Secret) {
    if ([string]::IsNullOrEmpty($Secret)) { return $Message }
    return [regex]::Replace($Message, [regex]::Escape($Secret), '[REDACTED]', [Text.RegularExpressions.RegexOptions]::IgnoreCase)
}

function Set-ProvisioningWrittenEntries($Result) {
    foreach ($entry in @($Result.journal.entries | Where-Object {
        $_.bridgeCreated -or ($_.action -ceq 'remove' -and $_.status -ceq 'complete')
    })) {
        if (-not [object]::ReferenceEquals($Result.written, $entry)) {
            $Result.written.Add($entry)
        }
    }
}

function Get-ProvisioningPlanItems($Plan) {
    $securityChanges = Get-ProvisioningField $Plan 'securityChanges'
    if ($null -ne $securityChanges) {
        return @(Get-ProvisioningField $securityChanges 'items' @())
    }
    return @((Get-ProvisioningField $Plan 'items' @()) | Where-Object {
        $_.kind -in @('personProvisioning', 'userGroup', 'userGroupMember')
    })
}

function Test-ProvisioningApiFields($Fields, $Items = @()) {
    $sections = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    if (@($Items).Count -eq 0) {
        foreach ($sectionName in @('LoginAccount', 'UserAccount', 'UserGroupAdmin')) { [void]$sections.Add($sectionName) }
    } else {
        foreach ($item in @($Items)) {
            if ($item.kind -ceq 'personProvisioning' -and $item.loginAction -ceq 'create') {
                [void]$sections.Add('LoginAccount')
            }
            if ($item.kind -ceq 'personProvisioning' -and $item.vaultUserAction -ceq 'create') {
                [void]$sections.Add('UserAccount')
            }
            if ($item.kind -ceq 'userGroup' -and $item.action -ceq 'create') {
                [void]$sections.Add('UserGroupAdmin')
            }
        }
    }
    foreach ($sectionName in $sections) {
        $section = Get-ProvisioningField $Fields $sectionName
        if ($section -isnot [System.Collections.IDictionary]) { return $false }
        foreach ($fieldName in $section.Keys) {
            $value = [string]$section[$fieldName]
            if ([string]::IsNullOrWhiteSpace($value) -or
                $value -match '\{\{UNVERIFIED_[^}]+\}\}' -or
                $value -match '(?i)\bUNVERIFIED\b' -or
                ($value -ceq 'not applicable' -and
                    $fieldName -notin @('AccountName', 'DomainName', 'EmailAddress'))) {
                return $false
            }
        }
    }
    $requiredFields = [System.Collections.Generic.List[object]]::new()
    if ($sections.Contains('LoginAccount')) {
        foreach ($field in @('AccountName', 'UserName', 'DomainName', 'AccountType', 'LicenseType')) {
            $requiredFields.Add(@('LoginAccount', $field))
        }
    }
    if ($sections.Contains('UserAccount')) {
        foreach ($field in @('VaultRoles')) {
            $requiredFields.Add(@('UserAccount', $field))
        }
    }
    if ($sections.Contains('UserGroupAdmin')) { $requiredFields.Add(@('UserGroupAdmin', 'RequiredFields')) }
    foreach ($requiredField in $requiredFields) {
        $section = Get-ProvisioningField $Fields $requiredField[0]
        $value = Get-ProvisioningField $section $requiredField[1]
        if ([string]::IsNullOrWhiteSpace([string]$value)) { return $false }
    }
    return $true
}

function Test-ProvisioningFirstPassApiFields($Fields, $Items) {
    $itemList = @($Items)
    if ($itemList.Count -ne 1 -or $itemList[0].kind -cne 'personProvisioning' -or
        $itemList[0].loginAction -cne 'create' -or $itemList[0].vaultUserAction -cne 'create') {
        return $false
    }
    if (-not (Test-ProvisioningApiFields $Fields $itemList)) { return $false }

    $expectedLogin = [ordered]@{
        AccountName = 'not applicable'
        UserName = 'runtime'
        DomainName = 'not applicable'
        EmailAddress = 'not applicable'
        AccountType = 'MFLoginAccountTypeMFiles'
        LicenseType = 'MFLicenseTypeNone'
        ServerRoles = 'MFLoginServerRoleNone'
        Enabled = $true
    }
    $expectedUser = [ordered]@{
        LoginName = 'runtime'
        VaultRoles = 'MFUserAccountVaultRoleNone'
        InternalUser = $true
        Enabled = $true
    }
    $sections = @(
        [pscustomobject]@{ actual = Get-ProvisioningField $Fields 'LoginAccount'; expected = $expectedLogin }
        [pscustomobject]@{ actual = Get-ProvisioningField $Fields 'UserAccount'; expected = $expectedUser }
    )
    foreach ($section in $sections) {
        $actual = $section.actual
        $expected = $section.expected
        if ($actual -isnot [System.Collections.IDictionary] -or $actual.Count -ne $expected.Count) {
            return $false
        }
        foreach ($key in $expected.Keys) {
            if (-not $actual.Contains($key)) { return $false }
            if ($expected[$key] -is [bool]) {
                if ($actual[$key] -isnot [bool] -or $actual[$key] -ne $expected[$key]) { return $false }
            } elseif ($actual[$key] -isnot [string] -or $actual[$key] -cne $expected[$key]) {
                return $false
            }
        }
    }
    return (Get-ProvisioningField $Fields 'UserGroupAdmin') -ceq 'not applicable'
}

function Invoke-ProvisioningAdapter($Adapter, [string]$Method, [object[]]$Arguments = @()) {
    return & $Adapter[$Method] @Arguments
}

function Test-ProvisioningAdapterMethods($Items, $Adapter) {
    if ($Adapter -isnot [System.Collections.IDictionary]) { return $false }
    $required = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    [void]$required.Add('GetSnapshot')
    [void]$required.Add('GetLoginAccountOfUser')
    foreach ($item in $Items) {
        switch ([string]$item.kind) {
            'personProvisioning' {
                if ($item.loginAction -ceq 'create') { [void]$required.Add('AddLoginAccount') }
                if ($item.vaultUserAction -ceq 'create') { [void]$required.Add('AddUserAccount') }
            }
            'userGroup' {
                if ($item.action -ceq 'create') { [void]$required.Add('AddUserGroupAdmin') }
            }
            'userGroupMember' {
                if ($item.action -ceq 'add') { [void]$required.Add('AddMemberToUserGroup') }
                if ($item.action -ceq 'remove') { [void]$required.Add('RemoveMemberFromUserGroup') }
            }
        }
    }
    foreach ($method in $required) {
        if (-not $Adapter.Contains($method) -or $Adapter[$method] -isnot [scriptblock]) {
            return $false
        }
    }
    return $true
}

function Get-ProvisioningNameMatches($Records, [string]$Field, [string]$Name) {
    return @($Records | Where-Object {
        [string]::Equals(
            [string](Get-ProvisioningField $_ $Field ''),
            $Name,
            [StringComparison]::OrdinalIgnoreCase
        )
    })
}

function Get-ProvisioningSnapshot($Adapter) {
    $source = Invoke-ProvisioningAdapter $Adapter 'GetSnapshot'
    if ($null -eq $source) { return $null }

    $logins = [System.Collections.Generic.List[object]]::new()
    foreach ($login in @(Get-ProvisioningField $source 'loginAccounts' @())) {
        $logins.Add([ordered]@{
            name = [string](Get-ProvisioningField $login 'name' (Get-ProvisioningField $login 'AccountName' ''))
            fullName = [string](Get-ProvisioningField $login 'fullName' (Get-ProvisioningField $login 'FullName' ''))
        })
        $disabled = Get-ProvisioningField $login 'disabled'
        if ($disabled -is [bool]) { $logins[$logins.Count - 1]['disabled'] = $disabled }
    }

    $users = [System.Collections.Generic.List[object]]::new()
    foreach ($user in @(Get-ProvisioningField $source 'users' @())) {
        $userIdValue = Get-ProvisioningField $user 'id' (Get-ProvisioningField $user 'ID')
        $userId = 0
        if (-not [int]::TryParse([string]$userIdValue, [ref]$userId) -or $userId -le 0) {
            return $null
        }
        $loginAccount = Invoke-BridgeUserLoginRead {
            param($Value, $Id)
            Invoke-ProvisioningAdapter $Value 'GetLoginAccountOfUser' @($Id)
        } @($Adapter, $userId) -UserId $userId
        $detached = (Test-BridgeDetachedUser $user) -or (Test-BridgeDetachedUser $loginAccount)
        $loginName = [string](Get-ProvisioningField $loginAccount 'AccountName' (Get-ProvisioningField $loginAccount 'name' ''))
        if ($null -eq $loginAccount -and -not $detached) { return $null }
        if (-not $detached -and [string]::IsNullOrWhiteSpace($loginName)) { return $null }
        $users.Add([ordered]@{
            id = $userId
            name = [string](Get-ProvisioningField $user 'name' '')
            loginName = $loginName
        })
        $disabled = Get-ProvisioningField $user 'disabled'
        if ($disabled -is [bool]) { $users[$users.Count - 1]['disabled'] = $disabled }
        if ($detached) {
            $users[$users.Count - 1]['loginName'] = $null
            $users[$users.Count - 1]['association'] = $null
            $users[$users.Count - 1]['detached'] = $true
        }
    }

    $groups = [System.Collections.Generic.List[object]]::new()
    foreach ($group in @(Get-ProvisioningField $source 'userGroups' @())) {
        $groupIdValue = Get-ProvisioningField $group 'id' (Get-ProvisioningField $group 'ID')
        $groupId = 0
        if (-not [int]::TryParse([string]$groupIdValue, [ref]$groupId) -or $groupId -le 0) {
            return $null
        }
        $groups.Add([ordered]@{
            id = $groupId
            name = [string](Get-ProvisioningField $group 'name' (Get-ProvisioningField $group 'Name' ''))
            memberIds = @((Get-ProvisioningField $group 'memberIds' @()))
        })
    }

    return [ordered]@{
        loginAccounts = @($logins)
        users = @($users)
        userGroups = @($groups)
    }
}

function Get-ProvisioningD60Value([string]$PersonName, [string]$Identifier) {
    $parts = @($PersonName -split '\s+' | Where-Object { $_ -ne '' })
    if ($parts.Count -lt 2) { return $null }
    $expected = ("{0}{1}" -f $parts[0].Substring(0, 1), $parts[-1].Substring(0, 1)).ToLowerInvariant()
    if ($Identifier -cne $expected -or
        -not [regex]::IsMatch($Identifier, '\A\p{L}{2}\z') -or
        [string]::IsNullOrWhiteSpace($Identifier)) {
        return $null
    }
    return ($Identifier.Substring(0, 1) + $Identifier.Substring(1, 1)).ToLowerInvariant()
}

function Get-ProvisioningPreflightError($Items, $Snapshot) {
    $people = @($Items | Where-Object { $_.kind -ceq 'personProvisioning' })
    $groups = @($Items | Where-Object { $_.kind -ceq 'userGroup' })
    $memberships = @($Items | Where-Object { $_.kind -ceq 'userGroupMember' })
    $identifiers = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)

    foreach ($person in $people) {
        if ($person.vaultUserAction -ceq 'update' -or
            [string]$person.vaultUserAction -match '(?i)update') {
            return [ordered]@{ code = 'E_USER_UPDATE_DEFERRED'; message = 'Vault-user Update remains deferred.'; where = 'securityChanges' }
        }
        if ($person.loginAction -notin @('create', 'skip') -or
            $person.vaultUserAction -notin @('create', 'skip')) {
            return [ordered]@{ code = 'E_PLAN_INVALID'; message = 'A person has no executable login and vault-user disposition.'; where = 'securityChanges' }
        }
        $identifier = [string]$person.loginName
        if ($null -eq (Get-ProvisioningD60Value ([string]$person.name) $identifier)) {
            return [ordered]@{ code = 'E_LOGIN_IDENTIFIER_INVALID'; message = 'A person has an empty or invalid D60 login identifier.'; where = 'securityChanges' }
        }
        if ($identifiers.ContainsKey($identifier)) {
            return [ordered]@{ code = 'E_PERSON_INITIALS_COLLISION'; message = 'Two people resolve to the same login identifier.'; where = 'securityChanges' }
        }
        $identifiers[$identifier] = [string]$person.name

        $loginMatches = @(Get-ProvisioningNameMatches $Snapshot.loginAccounts 'name' $identifier)
        $fullNameMatches = @($Snapshot.loginAccounts | Where-Object {
            [string]::Equals([string]$_.fullName, [string]$person.name, [StringComparison]::OrdinalIgnoreCase)
        })
        if ($person.loginAction -ceq 'create') {
            if ($loginMatches.Count -ne 0 -or $fullNameMatches.Count -ne 0) {
                return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A planned new login is no longer absent.'; where = 'securityChanges' }
            }
        } elseif ($loginMatches.Count -ne 1 -or
            -not [string]::Equals([string]$loginMatches[0].fullName, [string]$person.name, [StringComparison]::OrdinalIgnoreCase)) {
            return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A planned existing login no longer matches uniquely.'; where = 'securityChanges' }
        }

        $userMatches = @(Get-ProvisioningNameMatches $Snapshot.users 'name' ([string]$person.vaultUserName))
        if ($person.vaultUserAction -ceq 'create') {
            if ($userMatches.Count -ne 0) {
                return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A planned new vault user is no longer absent.'; where = 'securityChanges' }
            }
        } elseif ($userMatches.Count -ne 1 -or
            [int]$userMatches[0].id -ne [int]$person.vaultUserId -or
            -not [string]::Equals([string]$userMatches[0].loginName, $identifier, [StringComparison]::OrdinalIgnoreCase)) {
            return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A planned existing vault user or login association changed.'; where = 'securityChanges' }
        }
    }

    foreach ($group in $groups) {
        if ($group.action -notin @('create', 'skip')) {
            return [ordered]@{ code = 'E_PLAN_INVALID'; message = 'A group has no executable disposition.'; where = 'securityChanges' }
        }
        $matches = @(Get-ProvisioningNameMatches $Snapshot.userGroups 'name' ([string]$group.name))
        if ($group.action -ceq 'create') {
            if ($matches.Count -ne 0) {
                return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A planned new group is no longer absent.'; where = 'securityChanges' }
            }
        } elseif ($matches.Count -ne 1 -or
            ($group.Contains('vaultId') -and [int]$matches[0].id -ne [int]$group.vaultId)) {
            return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A planned existing group no longer matches uniquely.'; where = 'securityChanges' }
        }
    }

    foreach ($membership in $memberships) {
        if ($membership.action -notin @('add', 'remove', 'retain')) {
            return [ordered]@{ code = 'E_PLAN_INVALID'; message = 'A membership has no executable disposition.'; where = 'securityChanges' }
        }
        $groupMatches = @(Get-ProvisioningNameMatches $groups 'name' ([string]$membership.group))
        if ($groupMatches.Count -ne 1) {
            return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A membership group is not uniquely planned.'; where = 'securityChanges' }
        }
        $groupPlan = $groupMatches[0]
        $groupState = @(Get-ProvisioningNameMatches $Snapshot.userGroups 'name' ([string]$membership.group))
        $actualMember = $false
        $memberId = $null
        if ($membership.Contains('memberVaultId') -and [int]$membership.memberVaultId -gt 0) {
            $memberMatches = @($Snapshot.users | Where-Object { [int]$_.id -eq [int]$membership.memberVaultId })
            if ($memberMatches.Count -ne 1) {
                return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A planned membership user is no longer present uniquely.'; where = 'securityChanges' }
            }
            $memberId = [int]$memberMatches[0].id
        } elseif ($membership.Contains('memberPersonName')) {
            $personMatches = @($people | Where-Object {
                [string]::Equals([string]$_.name, [string]$membership.memberPersonName, [StringComparison]::OrdinalIgnoreCase)
            })
            if ($personMatches.Count -ne 1) {
                return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A planned membership person is not uniquely resolved.'; where = 'securityChanges' }
            }
            if ($personMatches[0].vaultUserAction -ceq 'skip') {
                $memberId = [int]$personMatches[0].vaultUserId
            } elseif ($personMatches[0].vaultUserAction -ceq 'create') {
                $memberId = $null
            }
        } else {
            return [ordered]@{ code = 'E_PLAN_INVALID'; message = 'A membership has no resolved vault user.'; where = 'securityChanges' }
        }
        if ($groupState.Count -eq 1 -and $null -ne $memberId) {
            $actualMember = [int]$memberId -in @($groupState[0].memberIds)
        } elseif ($groupState.Count -gt 1) {
            return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A membership group now matches more than once.'; where = 'securityChanges' }
        }
        if (-not $membership.Contains('before') -or [bool]$membership.before -ne $actualMember) {
            return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A membership before-state changed.'; where = 'securityChanges' }
        }
        if (($membership.action -ceq 'add' -and $actualMember) -or
            ($membership.action -in @('remove', 'retain') -and -not $actualMember)) {
            return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A membership disposition no longer matches its before-state.'; where = 'securityChanges' }
        }
    }
    return $null
}

function Add-ProvisioningJournalEntry($Journal, [string]$Kind, [string]$Key, [string]$Name,
    [string]$Action, [bool]$PriorAbsence, $BeforeState, $AfterState, [bool]$RollbackOwned) {
    $entry = [ordered]@{
        sequence = $Journal.entries.Count + 1
        kind = $Kind
        key = $Key
        name = $Name
        action = $Action
        bridgeCreated = $false
        priorAbsence = $PriorAbsence
        beforeState = $BeforeState
        afterState = $AfterState
        rollbackOwned = $RollbackOwned
        status = 'planned'
    }
    $Journal.entries.Add($entry)
    return $entry
}

function Get-ProvisioningCreatedId($Created) {
    $idValue = Get-ProvisioningField $Created 'id' (Get-ProvisioningField $Created 'ID')
    if ($null -eq $idValue) {
        $group = Get-ProvisioningField $Created 'UserGroup'
        $idValue = Get-ProvisioningField $group 'id' (Get-ProvisioningField $group 'ID')
    }
    $id = 0
    if (-not [int]::TryParse([string]$idValue, [ref]$id) -or $id -le 0) { return $null }
    return $id
}

function Invoke-ProvisioningApplyWithAdapter($Plan, $Adapter, $ApiFields = $null) {
    $result = [ordered]@{
        ok = $false
        errors = [System.Collections.Generic.List[object]]::new()
        written = [System.Collections.Generic.List[object]]::new()
        journal = [ordered]@{
            planId = [string](Get-ProvisioningField $Plan 'planId' '')
            status = 'notStarted'
            startedAt = [DateTime]::UtcNow.ToString('o')
            finishedAt = ''
            entries = [System.Collections.Generic.List[object]]::new()
        }
    }
    $items = @(Get-ProvisioningPlanItems $Plan)
    if ($items.Count -eq 0) {
        Add-ProvisioningApplyError $result 'E_PLAN_INVALID' 'No executable SECURITY CHANGES items were supplied.' 'securityChanges'
        return $result
    }
    $allowedKinds = @('personProvisioning', 'userGroup', 'userGroupMember')
    if (@($items | Where-Object { $_.kind -notin $allowedKinds }).Count -gt 0) {
        Add-ProvisioningApplyError $result 'E_SECURITY_PLAN_REQUIRED' 'Provisioning apply accepts only SECURITY CHANGES items.' 'securityChanges'
        return $result
    }
    foreach ($item in $items) {
        if ($item.kind -ceq 'personProvisioning' -and
            [string]$item.vaultUserAction -match '(?i)update') {
            Add-ProvisioningApplyError $result 'E_USER_UPDATE_DEFERRED' 'Vault-user Update remains deferred.' 'securityChanges'
            return $result
        }
    }
    if ($null -eq $ApiFields) { $ApiFields = Get-UnverifiedProvisioningApiFields }
    if (-not (Test-ProvisioningApiFields $ApiFields $items)) {
        Add-ProvisioningApplyError $result 'E_UNVERIFIED_PROVISIONING_FIELDS' 'UNVERIFIED provisioning API fields still contain placeholders or empty values.' 'unverifiedApiFields'
        return $result
    }
    if (-not (Test-ProvisioningAdapterMethods $items $Adapter)) {
        Add-ProvisioningApplyError $result 'E_API' 'The injected adapter is missing a required mock operation.' 'adapter'
        return $result
    }

    $snapshot = $null
    try {
        $snapshot = Get-ProvisioningSnapshot $Adapter
    } catch {
        Add-ProvisioningApplyError $result 'E_API_READ' 'The injected adapter could not read the before-state.' 'securityChanges'
        return $result
    }
    if ($null -eq $snapshot) {
        Add-ProvisioningApplyError $result 'E_API_READ' 'The injected adapter returned an incomplete before-state.' 'securityChanges'
        return $result
    }
    $preflightError = Get-ProvisioningPreflightError $items $snapshot
    if ($null -ne $preflightError) {
        Add-ProvisioningApplyError $result $preflightError.code $preflightError.message $preflightError.where
        return $result
    }

    $result.journal.status = 'running'
    $personIds = @{}
    $groupIds = @{}

    foreach ($groupPlan in @($items | Where-Object { $_.kind -ceq 'userGroup' })) {
        if ($groupPlan.action -ceq 'skip') {
            $current = @(Get-ProvisioningNameMatches $snapshot.userGroups 'name' ([string]$groupPlan.name))[0]
            $groupIds[[string]$groupPlan.name] = [int]$current.id
            [void](Add-ProvisioningJournalEntry $result.journal 'group' ([string]$groupPlan.name) ([string]$groupPlan.name) 'skip' $false `
                ([ordered]@{ exists = $true; id = [int]$current.id; name = [string]$current.name; memberIds = @($current.memberIds) }) `
                ([ordered]@{ exists = $true; id = [int]$current.id; name = [string]$current.name; memberIds = @($current.memberIds) }) $false)
            continue
        }
        $entry = Add-ProvisioningJournalEntry $result.journal 'group' ([string]$groupPlan.name) ([string]$groupPlan.name) 'create' $true `
            ([ordered]@{ exists = $false; memberIds = @() }) ([ordered]@{ status = 'pending'; memberIds = @() }) $true
        $entry.status = 'attempted'
        try {
            $payload = [ordered]@{
                name = [string]$groupPlan.name
                requiredFields = [string]$ApiFields.UserGroupAdmin.RequiredFields
            }
            $created = Invoke-ProvisioningAdapter $Adapter 'AddUserGroupAdmin' @($payload)
        } catch {
            $entry.afterState = [ordered]@{ status = 'unknown' }
            $entry.status = 'failed'
            $result.journal.status = 'partial'
            Add-ProvisioningApplyError $result 'E_APPLY_FAILED' 'Group creation failed; apply stopped with a partial journal.' 'securityChanges'
            $result.journal.finishedAt = [DateTime]::UtcNow.ToString('o')
            Set-ProvisioningWrittenEntries $result
            return $result
        }
        $entry.bridgeCreated = $true
        $groupId = Get-ProvisioningCreatedId $created
        if ($null -eq $groupId) {
            $entry.afterState = [ordered]@{ status = 'created; ID not returned' }
            $entry.status = 'partial'
            $result.journal.status = 'partial'
            Add-ProvisioningApplyError $result 'E_API' 'Group creation returned no usable ID; apply stopped with a partial journal.' 'securityChanges'
            $result.journal.finishedAt = [DateTime]::UtcNow.ToString('o')
            Set-ProvisioningWrittenEntries $result
            return $result
        }
        $groupIds[[string]$groupPlan.name] = [int]$groupId
        $entry.afterState = [ordered]@{ exists = $true; id = [int]$groupId; name = [string]$groupPlan.name; memberIds = @() }
        $entry.status = 'complete'
    }

    foreach ($person in @($items | Where-Object { $_.kind -ceq 'personProvisioning' -and $_.loginAction -ceq 'skip' })) {
        $current = @(Get-ProvisioningNameMatches $snapshot.loginAccounts 'name' ([string]$person.loginName))[0]
        [void](Add-ProvisioningJournalEntry $result.journal 'login' ([string]$person.loginName) ([string]$person.loginName) 'skip' $false `
            ([ordered]@{ exists = $true; identifier = [string]$current.name; fullName = [string]$current.fullName }) `
            ([ordered]@{ exists = $true; identifier = [string]$current.name; fullName = [string]$current.fullName }) $false)
    }
    foreach ($person in @($items | Where-Object { $_.kind -ceq 'personProvisioning' -and $_.loginAction -ceq 'create' })) {
        $identifier = [string]$person.loginName
        $entry = Add-ProvisioningJournalEntry $result.journal 'login' $identifier $identifier 'create' $true `
            ([ordered]@{ exists = $false }) ([ordered]@{ status = 'pending'; fullName = [string]$person.name }) $true
        $entry.status = 'attempted'
        $password = Get-ProvisioningD60Value ([string]$person.name) $identifier
        try {
            $payload = [ordered]@{
                plannedIdentifier = $identifier
                fullName = [string]$person.name
            }
            [void](Invoke-ProvisioningAdapter $Adapter 'AddLoginAccount' @($payload, $password))
        } catch {
            $entry.afterState = [ordered]@{ status = 'unknown' }
            $entry.status = 'failed'
            $result.journal.status = 'partial'
            $apiError = Get-ProvisioningRedactedErrorText $_.Exception.Message $password
            Add-ProvisioningApplyError $result 'E_APPLY_FAILED' "Login creation failed. API error: $apiError" 'securityChanges'
            $result.journal.finishedAt = [DateTime]::UtcNow.ToString('o')
            Set-ProvisioningWrittenEntries $result
            return $result
        } finally {
            $password = $null
        }
        $entry.bridgeCreated = $true
        $entry.afterState = [ordered]@{
            exists = $true
            identifier = $identifier
            fullName = [string]$person.name
            verification = 'adapter accepted create; runtime not verified'
        }
        $entry.status = 'complete'
    }

    foreach ($person in @($items | Where-Object { $_.kind -ceq 'personProvisioning' })) {
        if ($person.vaultUserAction -ceq 'skip') {
            $current = @(Get-ProvisioningNameMatches $snapshot.users 'name' ([string]$person.vaultUserName))[0]
            $personIds[[string]$person.name] = [int]$current.id
            [void](Add-ProvisioningJournalEntry $result.journal 'vaultUser' ([string]$person.name) ([string]$person.vaultUserName) 'skip' $false `
                ([ordered]@{ exists = $true; id = [int]$current.id; loginName = [string]$current.loginName }) `
                ([ordered]@{ exists = $true; id = [int]$current.id; loginName = [string]$current.loginName }) $false)
            continue
        }
        $entry = Add-ProvisioningJournalEntry $result.journal 'vaultUser' ([string]$person.name) ([string]$person.vaultUserName) 'create' $true `
            ([ordered]@{ exists = $false }) ([ordered]@{ status = 'pending'; loginName = [string]$person.loginName }) $true
        $entry.status = 'attempted'
        try {
            $payload = [ordered]@{
                plannedName = [string]$person.vaultUserName
                LoginName = [string]$person.loginName
                VaultRoles = [string]$ApiFields.UserAccount.VaultRoles
                requiredFields = [string]$ApiFields.UserAccount.RequiredFields
            }
            $created = Invoke-ProvisioningAdapter $Adapter 'AddUserAccount' @($payload)
        } catch {
            $entry.afterState = [ordered]@{ status = 'unknown' }
            $entry.status = 'failed'
            $result.journal.status = 'partial'
            Add-ProvisioningApplyError $result 'E_APPLY_FAILED' 'Vault-user creation failed; apply stopped with a partial journal.' 'securityChanges'
            $result.journal.finishedAt = [DateTime]::UtcNow.ToString('o')
            Set-ProvisioningWrittenEntries $result
            return $result
        }
        $entry.bridgeCreated = $true
        $userId = Get-ProvisioningCreatedId $created
        if ($null -eq $userId) {
            $entry.afterState = [ordered]@{ status = 'created; ID not returned' }
            $entry.status = 'partial'
            $result.journal.status = 'partial'
            Add-ProvisioningApplyError $result 'E_API' 'Vault-user creation returned no usable ID; apply stopped with a partial journal.' 'securityChanges'
            $result.journal.finishedAt = [DateTime]::UtcNow.ToString('o')
            Set-ProvisioningWrittenEntries $result
            return $result
        }
        $personIds[[string]$person.name] = [int]$userId
        $actualLogin = $null
        try {
            $actualLogin = Invoke-BridgeUserLoginRead {
                param($Value, $Id)
                Invoke-ProvisioningAdapter $Value 'GetLoginAccountOfUser' @($Id)
            } @($Adapter, [int]$userId) -UserId ([int]$userId)
        } catch {
            $entry.afterState = [ordered]@{ exists = $true; id = [int]$userId; association = 'unknown' }
            $entry.status = 'partial'
            $result.journal.status = 'partial'
            Add-ProvisioningApplyError $result 'E_API_READ' 'Vault-user association readback failed; apply stopped with a partial journal.' 'securityChanges'
            $result.journal.finishedAt = [DateTime]::UtcNow.ToString('o')
            Set-ProvisioningWrittenEntries $result
            return $result
        }
        $actualLoginName = [string](Get-ProvisioningField $actualLogin 'AccountName' (Get-ProvisioningField $actualLogin 'name' ''))
        if (-not [string]::Equals($actualLoginName, [string]$person.loginName, [StringComparison]::OrdinalIgnoreCase)) {
            $entry.afterState = [ordered]@{ exists = $true; id = [int]$userId; association = $actualLoginName }
            if (Test-BridgeDetachedUser $actualLogin) {
                $entry.afterState.association = $null
                $entry.afterState['detached'] = $true
                $entry.rollbackOwned = $false
            }
            $entry.status = 'partial'
            $result.journal.status = 'partial'
            Add-ProvisioningApplyError $result 'E_ASSOCIATION_MISMATCH' 'Vault-user association did not match the planned login; apply stopped with a partial journal.' 'securityChanges'
            $result.journal.finishedAt = [DateTime]::UtcNow.ToString('o')
            Set-ProvisioningWrittenEntries $result
            return $result
        }
        $entry.afterState = [ordered]@{ exists = $true; id = [int]$userId; loginName = $actualLoginName }
        $entry.status = 'complete'
    }

    foreach ($membership in @($items | Where-Object { $_.kind -ceq 'userGroupMember' })) {
        $groupName = [string]$membership.group
        $groupId = [int]$groupIds[$groupName]
        $memberId = $null
        if ($membership.Contains('memberVaultId') -and [int]$membership.memberVaultId -gt 0) {
            $memberId = [int]$membership.memberVaultId
        } elseif ($membership.Contains('memberPersonName')) {
            $memberId = [int]$personIds[[string]$membership.memberPersonName]
        }
        $before = [bool]$membership.before
        $after = if ($membership.action -ceq 'add') { $true } elseif ($membership.action -ceq 'remove') { $false } else { $before }
        $entry = Add-ProvisioningJournalEntry $result.journal 'membership' ([string]$membership.key) ([string]$membership.name) ([string]$membership.action) `
            ($membership.action -ceq 'add') ([ordered]@{ member = $before; group = $groupName; groupId = $groupId; memberId = $memberId }) `
            ([ordered]@{ member = $after; group = $groupName; groupId = $groupId; memberId = $memberId }) ($membership.action -in @('add', 'remove'))
        if ($membership.action -ceq 'retain') {
            $entry.status = 'retained'
            continue
        }
        $entry.status = 'attempted'
        try {
            if ($membership.action -ceq 'add') {
                [void](Invoke-ProvisioningAdapter $Adapter 'AddMemberToUserGroup' @($groupId, $memberId))
            } else {
                [void](Invoke-ProvisioningAdapter $Adapter 'RemoveMemberFromUserGroup' @($groupId, $memberId))
            }
        } catch {
            $entry.afterState = [ordered]@{ status = 'unknown'; group = $groupName }
            $entry.status = 'failed'
            $result.journal.status = 'partial'
            Add-ProvisioningApplyError $result 'E_APPLY_FAILED' 'Membership update failed; apply stopped with a partial journal.' 'securityChanges'
            $result.journal.finishedAt = [DateTime]::UtcNow.ToString('o')
            Set-ProvisioningWrittenEntries $result
            return $result
        }
        if ($membership.action -ceq 'add') { $entry.bridgeCreated = $true }
        $entry.status = 'complete'
    }

    $result.journal.status = 'complete'
    $result.journal.finishedAt = [DateTime]::UtcNow.ToString('o')
    Set-ProvisioningWrittenEntries $result
    $result.ok = $true
    return $result
}
