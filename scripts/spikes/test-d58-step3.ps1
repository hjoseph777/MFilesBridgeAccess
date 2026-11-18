$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$planner = Join-Path $repoRoot 'scripts\bridge-plan.ps1'
$apply = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$pwsh = (Get-Command pwsh -ErrorAction Stop).Source
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-d58-step3-" + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $tempRoot -Force)
$failures = [System.Collections.Generic.List[string]]::new()
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')

function Reset-PlanResult {
    $script:result = [ordered]@{
        ok = $false
        items = [System.Collections.Generic.List[object]]::new()
        errors = [System.Collections.Generic.List[object]]::new()
    }
}

function Add-Error([string]$Code, [string]$Message, [string]$Where) {
    $result.errors.Add([ordered]@{ code = $Code; message = $Message; where = $Where })
}

function Assert-PlanError([string]$Label, [string]$ExpectedCode) {
    $codes = @($result.errors | ForEach-Object { [string]$_.code })
    if ($codes -cnotcontains $ExpectedCode) {
        $failures.Add("$Label expected code=$ExpectedCode; got codes=$($codes -join ',')")
    } else {
        Write-Output "PASS: $Label -> $ExpectedCode"
    }
}

function Invoke-Guard([string]$Name, $InputObject, [string]$ExpectedCode) {
    try {
        & $Name $InputObject
        $failures.Add("$Name allowed a user-provisioning item")
    } catch {
        if ($_.Exception.Data['Code'] -cne $ExpectedCode) {
            $failures.Add("$Name expected $ExpectedCode; got $($_.Exception.Data['Code'])")
        } else {
            Write-Output "PASS: $Name remains closed -> $ExpectedCode"
        }
    }
}

try {
    $plannerTokens = $null
    $plannerErrors = $null
    $plannerAst = [System.Management.Automation.Language.Parser]::ParseFile($planner, [ref]$plannerTokens, [ref]$plannerErrors)
    if ($plannerErrors.Count -gt 0) { throw 'Planner has syntax errors.' }
    foreach ($name in @(
        'Get-SecurityChangeDisplayLines', 'Get-D60DisplayResult',
        'Add-PeopleToProvision', 'Add-SecurityChanges'
    )) {
        $functions = @($plannerAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($functions.Count -ne 1) { throw "Expected one planner function named '$name'." }
        . ([scriptblock]::Create($functions[0].Extent.Text))
    }

    $personName = 'ZZ_SPIKE_Quinn Xanthus'
    $person = [ordered]@{ name = $personName }
    $nameParts = @($personName -split '\s+' | Where-Object { $_ -ne '' })
    $identifier = ("{0}{1}" -f $nameParts[0].Substring(0, 1), $nameParts[-1].Substring(0, 1)).ToLowerInvariant()
    $baseInventory = @{
        loginAccount = @()
        user = @()
        userGroup = @()
    }

    Reset-PlanResult
    $createPlan = Add-PeopleToProvision @($person) $baseInventory
    $createItem = @($createPlan.items | Where-Object { $_.name -ceq $personName })[0]
    if ($result.errors.Count -ne 0 -or $createItem.loginName -cne $identifier -or
        $createItem.loginAction -cne 'create' -or $createItem.vaultUserAction -cne 'create' -or
        $createItem.association -cne $identifier -or
        $createPlan.summary.loginAccounts.create -ne 1 -or $createPlan.summary.loginAccounts.skip -ne 0) {
        $failures.Add('missing login did not plan login Create, vault-user Create, and association')
    } else {
        Write-Output 'PASS: missing login plans Create and the new-login association'
    }

    $loginSkipInventory = @{
        loginAccount = @([pscustomobject]@{ name = $identifier.ToUpperInvariant(); fullName = $personName })
        user = @()
        userGroup = @()
    }
    Reset-PlanResult
    $skipPlan = Add-PeopleToProvision @($person) $loginSkipInventory
    $skipItem = @($skipPlan.items | Where-Object { $_.name -ceq $personName })[0]
    if ($skipItem.loginAction -cne 'skip' -or $skipItem.loginRollback -cne 'no (not created by the bridge)' -or
        $skipPlan.summary.loginAccounts.skip -ne 1) {
        $failures.Add('case-insensitive existing login did not plan Skip')
    } else {
        Write-Output 'PASS: case-insensitive existing login plans Skip without modification'
    }

    $createSecurity = Add-SecurityChanges @(
        [ordered]@{ group = 'ZZ_SPIKE_Existing Reviewers'; members = @($personName, 'ZZ_SPIKE_Existing User') },
        [ordered]@{ group = 'ZZ_SPIKE_New Reviewers'; members = @($personName) },
        [ordered]@{ group = 'ZZ_SPIKE_Authors'; members = @($personName); membersComplete = $true }
    ) @{
        loginAccount = @()
        user = @(
            [pscustomobject]@{ id = 301; name = 'ZZ_SPIKE_Existing User'; loginName = 'ue' },
            [pscustomobject]@{ id = 302; name = 'ZZ_SPIKE_Removed User'; loginName = 'ru' }
        )
        userGroup = @(
            [pscustomobject]@{ id = 31; name = 'ZZ_SPIKE_Existing Reviewers'; memberIds = @(301) },
            [pscustomobject]@{ id = 32; name = 'ZZ_SPIKE_Authors'; memberIds = @(302) }
        )
    } $createPlan.peopleByName
    $createSecurity.items = @($createPlan.items) + @($createSecurity.items)
    $createSecurity.summary.loginAccounts = $createPlan.summary.loginAccounts
    $createSecurity.summary.vaultUsers = $createPlan.summary.vaultUsers
    $createLines = @(Get-SecurityChangeDisplayLines $createSecurity $true)
    $createPersonLine = @($createSecurity.items | Where-Object { $_.kind -ceq 'personProvisioning' })[0]
    $createdGroup = @($createSecurity.items | Where-Object { $_.kind -ceq 'userGroup' -and $_.name -ceq 'ZZ_SPIKE_New Reviewers' })[0]
    $addedMembership = @($createSecurity.items | Where-Object {
        $_.kind -ceq 'userGroupMember' -and $_.group -ceq 'ZZ_SPIKE_Existing Reviewers' -and $_.name -ceq $personName
    })[0]
    $retainedMembership = @($createSecurity.items | Where-Object {
        $_.kind -ceq 'userGroupMember' -and $_.group -ceq 'ZZ_SPIKE_Existing Reviewers' -and $_.name -ceq 'ZZ_SPIKE_Existing User'
    })[0]
    $removedMembership = @($createSecurity.items | Where-Object {
        $_.kind -ceq 'userGroupMember' -and $_.group -ceq 'ZZ_SPIKE_Authors' -and $_.name -ceq 'ZZ_SPIKE_Removed User'
    })[0]
    $temporaryLine = "Temporary value: $identifier"
    if ($createLines -cnotcontains $temporaryLine -or
        $createLines -cnotcontains 'Demo-only convention. Not intended for production use.' -or
        $createLines -cnotcontains 'Review the SECURITY CHANGES above. Select Allow to continue to the required console approval, or Decline to make no changes.' -or
        $createLines -notcontains "Rollback: yes (bridge will create it) - login" -or
        $createPersonLine.loginRollback -cne 'yes (bridge will create it)' -or
        $createPersonLine.vaultUserRollback -cne 'yes (bridge will create it)' -or
        $createdGroup.rollback -cne 'yes (bridge will create it)' -or
        $addedMembership.rollback -cne 'yes (bridge will create it)' -or
        $retainedMembership.rollback -cne 'no (not created by the bridge)' -or
        $removedMembership.rollback -cne 'yes (restore prior membership)' -or
        ($createLines -join "`n") -notmatch 'Memberships: .* - add') {
        $failures.Add('Create plan is missing required display wording or rollback labels')
    } else {
        Write-Output 'PASS: Create display includes D60 label, Allow/Decline, memberships, and rollback labels'
    }
    if ($createPersonLine.Contains('temporaryValue')) {
        $failures.Add('persistable person item contains a temporaryValue field')
    } else {
        Write-Output 'PASS: persisted person item has no temporary-value field'
    }

    Reset-PlanResult
    $result.ok = $true
    $result.securityChanges = $createSecurity
    $createDisplay = Get-D60DisplayResult
    $displayPerson = @($createDisplay.securityChanges.items | Where-Object { $_.kind -ceq 'personProvisioning' })[0]
    if (-not $displayPerson.Contains('temporaryValue') -or $displayPerson.temporaryValue -cne $identifier) {
        $failures.Add('successful JSON plan output does not display the Create-only temporary value')
    } else {
        Write-Output 'PASS: JSON plan display carries the Create-only value in memory'
    }
    if ((ConvertTo-Json -InputObject $result.securityChanges -Depth 40 -Compress) -match '"temporaryValue"') {
        $failures.Add('stored security changes contain a temporary-value field')
    }

    $skipSecurity = Add-SecurityChanges @() $loginSkipInventory $skipPlan.peopleByName
    $skipSecurity.items = @($skipPlan.items) + @($skipSecurity.items)
    $skipSecurity.summary.loginAccounts = $skipPlan.summary.loginAccounts
    $skipLines = @(Get-SecurityChangeDisplayLines $skipSecurity $true)
    $skipJsonResult = [ordered]@{
        ok = $true
        items = @()
        errors = @()
        securityChanges = $skipSecurity
    }
    $script:result = $skipJsonResult
    $skipDisplay = Get-D60DisplayResult
    $skipDisplayPerson = @($skipDisplay.securityChanges.items | Where-Object { $_.kind -ceq 'personProvisioning' })[0]
    if (($skipLines -join "`n") -notmatch 'login exists, password not changed' -or
        ($skipLines -join "`n") -match '(?m)^Temporary value:' -or
        $skipDisplayPerson.Contains('temporaryValue')) {
        $failures.Add('login Skip did not state the password is unchanged without displaying a value')
    } else {
        Write-Output 'PASS: Skip says password not changed and contains no temporary-value display'
    }
    if ($skipItem.loginRollback -cne 'no (not created by the bridge)' -or
        $skipItem.vaultUserRollback -cne 'yes (bridge will create it)') {
        $failures.Add('Skip/Create rollback labels are incorrect')
    } else {
        Write-Output 'PASS: Skip and Create rollback ownership labels are correct'
    }

    Reset-PlanResult
    $updatePlan = Add-PeopleToProvision @($person) @{
        loginAccount = @([pscustomobject]@{ name = $identifier; fullName = $personName })
        user = @([pscustomobject]@{ id = 303; name = $personName; loginName = 'old-login' })
        userGroup = @()
    }
    Assert-PlanError 'vault-user Update remains deferred' 'E_USER_UPDATE_DEFERRED'
    if (@($updatePlan.items | Where-Object { $_.vaultUserAction -in @('create', 'skip') }).Count -ne 0) {
        $failures.Add('deferred vault-user Update was planned as executable')
    } else {
        Write-Output 'PASS: deferred vault-user Update is not executable'
    }

    Reset-PlanResult
    $conflictPlan = Add-PeopleToProvision @([ordered]@{ name = 'John Harding' }) @{
        loginAccount = @([pscustomobject]@{ name = 'JohnH'; fullName = 'John Harding' })
        user = @()
        userGroup = @()
    }
    Assert-PlanError 'same full name under a different account name fails' 'E_LOGIN_NAME_CONFLICT'
    if (($result.errors | Where-Object { $_.code -ceq 'E_LOGIN_NAME_CONFLICT' } | Select-Object -First 1).message -notmatch 'John Harding.*JohnH') {
        $failures.Add('full-name conflict does not show both the person and existing account names')
    }

    Reset-PlanResult
    [void](Add-PeopleToProvision @(
        [ordered]@{ name = 'ZZ_SPIKE_Quinn Xanthus' },
        [ordered]@{ name = 'ZZ_SPIKE_Quincy Xander' }
    ) $baseInventory)
    Assert-PlanError 'duplicate initials fail the whole plan' 'E_PERSON_INITIALS_COLLISION'

    Reset-PlanResult
    [void](Add-PeopleToProvision @([ordered]@{ name = 'ZZ_SPIKE_Solo' }) $baseInventory)
    Assert-PlanError 'empty calculated identifier fails clearly' 'E_LOGIN_IDENTIFIER_INVALID'

    Reset-PlanResult
    [void](Add-PeopleToProvision @([ordered]@{ name = 'ZZ_SPIKE_Quinn !' }) $baseInventory)
    Assert-PlanError 'disallowed identifier characters fail clearly' 'E_LOGIN_IDENTIFIER_INVALID'

    $fixturePath = Join-Path $tempRoot 'mock-person.json'
    [IO.File]::WriteAllText($fixturePath, (ConvertTo-Json -InputObject $person -Depth 10), [Text.UTF8Encoding]::new($false))
    $valuePattern = '(?i)(?<![a-z])' + [regex]::Escape($identifier) + '(?![a-z])'
    foreach ($file in Get-ChildItem -LiteralPath $tempRoot -File -Recurse) {
        if ([regex]::IsMatch([IO.File]::ReadAllText($file.FullName), $valuePattern)) {
            $failures.Add('temporary value was written to a test fixture file')
        }
    }
    if ($failures.Count -eq 0) { Write-Output 'PASS: temporary value was not written to any test fixture file' }

    $applyTokens = $null
    $applyErrors = $null
    $applyAst = [System.Management.Automation.Language.Parser]::ParseFile($apply, [ref]$applyTokens, [ref]$applyErrors)
    if ($applyErrors.Count -gt 0) { throw 'Apply script has syntax errors.' }
    foreach ($name in @('New-BridgeError', 'Assert-UserGroupApplyGuard', 'Assert-UserGroupReadbackGuard', 'Assert-UserGroupRollbackGuard')) {
        $functions = @($applyAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($functions.Count -ne 1) { throw "Expected one apply function named '$name'." }
        . ([scriptblock]::Create($functions[0].Extent.Text))
    }
    Invoke-Guard 'Assert-UserGroupApplyGuard' @{ items = @([ordered]@{ kind = 'personProvisioning' }) } 'E_USER_PROVISIONING_APPLY_GUARD_CLOSED'
    Invoke-Guard 'Assert-UserGroupReadbackGuard' @{ entries = @([ordered]@{ kind = 'personProvisioning' }) } 'E_USER_PROVISIONING_READBACK_GUARD_CLOSED'
    Invoke-Guard 'Assert-UserGroupRollbackGuard' @{ entries = @([ordered]@{ kind = 'personProvisioning' }) } 'E_USER_PROVISIONING_ROLLBACK_GUARD_CLOSED'

    foreach ($entryPoint in @(
        [pscustomobject]@{ name = 'Invoke-ApplyPlan'; guard = 'Assert-UserGroupApplyGuard'; connection = 'Connect-BridgeVault' },
        [pscustomobject]@{ name = 'Invoke-ReadbackPlan'; guard = 'Assert-UserGroupReadbackGuard'; connection = 'Connect-BridgeVault' },
        [pscustomobject]@{ name = 'Invoke-RollbackPlan'; guard = 'Assert-UserGroupRollbackGuard'; connection = 'Connect-BridgeVault' }
    )) {
        $entryFunctions = @($applyAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -ceq $entryPoint.name
        }, $true))
        if ($entryFunctions.Count -ne 1) { throw "Expected one apply function named '$($entryPoint.name)'." }
        $body = $entryFunctions[0].Extent.Text
        if ($body.IndexOf($entryPoint.guard, [StringComparison]::Ordinal) -lt 0 -or
            $body.IndexOf($entryPoint.connection, [StringComparison]::Ordinal) -lt 0 -or
            $body.IndexOf($entryPoint.guard, [StringComparison]::Ordinal) -gt
                $body.IndexOf($entryPoint.connection, [StringComparison]::Ordinal)) {
            $failures.Add("$($entryPoint.name) does not check the closed guard before vault connection")
        } else {
            Write-Output "PASS: $($entryPoint.name) checks its closed guard before vault connection"
        }
    }
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ }
    exit 1
}
Write-Output 'All D58 step 3 tests passed.'
