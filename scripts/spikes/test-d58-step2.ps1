$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$checker = Join-Path $repoRoot 'scripts\bridge-check.ps1'
$planner = Join-Path $repoRoot 'scripts\bridge-plan.ps1'
$apply = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$schemaPath = Join-Path $repoRoot 'schema\blueprint-1.0.schema.json'
$fixturePath = Join-Path $repoRoot 'blueprints\spikes\user-groups-complete.json'
$pwsh = (Get-Command pwsh -ErrorAction Stop).Source
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-d58-step2-" + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $tempRoot -Force)
$failures = [System.Collections.Generic.List[string]]::new()
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')

function Copy-Blueprint($Blueprint) {
    return (ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Blueprint -Depth 100) -AsHashtable)
}

function Invoke-Checker($Blueprint, [string]$Label) {
    $path = Join-Path $tempRoot ($Label + '.json')
    $json = ConvertTo-Json -InputObject $Blueprint -Depth 100
    [IO.File]::WriteAllText($path, $json, [Text.UTF8Encoding]::new($false))
    $output = & $pwsh -NoProfile -File $checker -BlueprintPath $path 2>&1 | Out-String
    $exitCode = $LASTEXITCODE
    try { $check = $output | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
    catch { throw "Checker output for '$Label' was not JSON." }
    return [pscustomobject]@{ exitCode = $exitCode; result = $check }
}

function Assert-Check([string]$Label, $Blueprint, [bool]$ExpectedOk, [string]$ExpectedCode = '') {
    $check = Invoke-Checker $Blueprint $Label
    $codes = @($check.result.errors | ForEach-Object { [string]$_.code })
    if (($check.exitCode -eq 0) -ne $ExpectedOk -or [bool]$check.result.ok -ne $ExpectedOk -or
        ($ExpectedCode -and $codes -cnotcontains $ExpectedCode)) {
        $failures.Add("$Label expected ok=$ExpectedOk code=$ExpectedCode; got exit=$($check.exitCode) ok=$($check.result.ok) codes=$($codes -join ',')")
    } else {
        Write-Output "PASS: $Label -> ok=$ExpectedOk codes=$($codes -join ',')"
    }
}

function Reset-PlanResult {
    $script:result = [ordered]@{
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
    $schema = Get-Content -LiteralPath $schemaPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if ($schema.required -ccontains 'peopleToProvision' -or
        $schema.properties.peopleToProvision.items.'$ref' -cne '#/definitions/provisionPerson') {
        $failures.Add('peopleToProvision is not optional or does not reference its person definition')
    } else {
        Write-Output 'PASS: peopleToProvision is optional and has a named person definition'
    }

    $fixture = Get-Content -LiteralPath $fixturePath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    Assert-Check 'absent peopleToProvision preserves checker behavior' $fixture $true

    foreach ($case in @(
        [pscustomobject]@{ label = 'null peopleToProvision'; value = $null },
        [pscustomobject]@{ label = 'null person entry'; value = @($null) },
        [pscustomobject]@{ label = 'person entry missing name'; value = @([ordered]@{}) },
        [pscustomobject]@{ label = 'person entry includes login identifier'; value = @([ordered]@{ name = 'ZZ_SPIKE_Alice Example'; loginName = 'ze' }) },
        [pscustomobject]@{ label = 'person entry includes credential'; value = @([ordered]@{ name = 'ZZ_SPIKE_Alice Example'; credential = '{{CREDENTIAL}}' }) },
        [pscustomobject]@{ label = 'person name has one word'; value = @([ordered]@{ name = 'ZZ_SPIKE_Alice' }) }
    )) {
        $invalid = Copy-Blueprint $fixture
        $invalid['peopleToProvision'] = $case.value
        Assert-Check $case.label $invalid $false 'E_SCHEMA'
    }

    $valid = Copy-Blueprint $fixture
    $valid['peopleToProvision'] = @([ordered]@{ name = 'ZZ_SPIKE_Alice Example' })
    Assert-Check 'person-name-only entry checks' $valid $true

    $plannerTokens = $null
    $plannerErrors = $null
    $plannerAst = [System.Management.Automation.Language.Parser]::ParseFile($planner, [ref]$plannerTokens, [ref]$plannerErrors)
    if ($plannerErrors.Count -gt 0) { throw 'Planner has syntax errors.' }
    foreach ($name in @('Add-PeopleToProvision', 'Add-SecurityChanges')) {
        $functions = @($plannerAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($functions.Count -ne 1) { throw "Expected one planner function named '$name'." }
        . ([scriptblock]::Create($functions[0].Extent.Text))
    }

    $newPerson = @([ordered]@{ name = 'ZZ_SPIKE_Alice Example' })
    $baseInventory = @{
        loginAccount = @([pscustomobject]@{ name = 'ze' })
        user = @()
        userGroup = @()
    }
    Reset-PlanResult
    $createPlan = Add-PeopleToProvision $newPerson $baseInventory
    $createItem = @($createPlan.items | Where-Object { $_.name -ceq 'ZZ_SPIKE_Alice Example' })[0]
    if ($createItem.loginName -cne 'ze' -or $createItem.loginAction -cne 'reuse' -or
        $createItem.vaultUserAction -cne 'create' -or $createItem.association -cne 'ze' -or
        $createPlan.summary.loginAccounts.create -ne 0 -or $createPlan.summary.vaultUsers.create -ne 1) {
        $failures.Add('existing login did not plan reuse, vault-user Create, and association')
    } else {
        Write-Output 'PASS: existing server login plans Reuse and a vault-user Create association'
    }
    if ((ConvertTo-Json -InputObject $createPlan -Depth 30 -Compress) -match '(?i)password|credential') {
        $failures.Add('provisioning plan contains a password or credential field')
    } else {
        Write-Output 'PASS: step 2 plan contains no temporary value or credential field'
    }

    $skipInventory = @{
        loginAccount = @([pscustomobject]@{ name = 'ze' })
        user = @([pscustomobject]@{ id = 301; name = 'ZZ_SPIKE_Alice Example'; loginName = 'ze' })
        userGroup = @()
    }
    Reset-PlanResult
    $skipPlan = Add-PeopleToProvision $newPerson $skipInventory
    $skipItem = @($skipPlan.items | Where-Object { $_.name -ceq 'ZZ_SPIKE_Alice Example' })[0]
    if ($skipItem.vaultUserAction -cne 'skip' -or $skipItem.vaultUserId -ne 301 -or
        $skipPlan.summary.vaultUsers.skip -ne 1 -or $skipItem.association -cne 'ze') {
        $failures.Add('existing user with the exact login association did not plan Skip')
    } else {
        Write-Output 'PASS: exact existing vault-user association plans Skip'
    }

    $groupFixture = @([ordered]@{
        group = 'ZZ_SPIKE_Reviewers'
        members = @('ZZ_SPIKE_Alice Example', 'ZZ_SPIKE_Existing User')
    })
    $groupInventory = @{
        loginAccount = @([pscustomobject]@{ name = 'ze' })
        user = @([pscustomobject]@{ id = 302; name = 'ZZ_SPIKE_Existing User'; loginName = 'zu' })
        userGroup = @([pscustomobject]@{ id = 21; name = 'ZZ_SPIKE_Reviewers'; memberIds = @(302) })
    }
    Reset-PlanResult
    $plannedPeople = Add-PeopleToProvision $newPerson $groupInventory
    $groupPlan = Add-SecurityChanges $groupFixture $groupInventory $plannedPeople.peopleByName
    $createdMember = @($groupPlan.items | Where-Object { $_.kind -ceq 'userGroupMember' -and $_.name -ceq 'ZZ_SPIKE_Alice Example' })[0]
    $existingMember = @($groupPlan.items | Where-Object { $_.kind -ceq 'userGroupMember' -and $_.name -ceq 'ZZ_SPIKE_Existing User' })[0]
    if ($createdMember.action -cne 'add' -or $createdMember.memberPersonName -cne 'ZZ_SPIKE_Alice Example' -or
        $existingMember.action -cne 'retain' -or $existingMember.memberVaultId -ne 302) {
        $failures.Add('group members did not uniquely resolve to the planned person and existing vault user')
    } else {
        Write-Output 'PASS: group membership resolves to a planned person or an existing vault user'
    }

    Reset-PlanResult
    $noLogin = Add-PeopleToProvision $newPerson @{ loginAccount = @(); user = @(); userGroup = @() }
    Assert-PlanError 'missing server login fails planning without a login Create' 'E_LOGIN_NOT_FOUND'
    if ($noLogin.summary.loginAccounts.create -ne 0 -or @($noLogin.items | Where-Object { $_.loginAction -ceq 'create' }).Count -ne 0) {
        $failures.Add('missing login was planned for creation')
    }

    Reset-PlanResult
    $collisionPeople = @(
        [ordered]@{ name = 'ZZ_SPIKE_Alice Example' },
        [ordered]@{ name = 'ZZ_SPIKE_Anna Example' }
    )
    $collisionPlan = Add-PeopleToProvision $collisionPeople $baseInventory
    Assert-PlanError 'duplicate calculated initials fail the whole plan' 'E_PERSON_INITIALS_COLLISION'
    if (@($collisionPlan.items | Where-Object { $_.action -cne 'refuse' }).Count -ne 0) {
        $failures.Add('initials collision left an executable person disposition')
    }

    Reset-PlanResult
    $updateInventory = @{
        loginAccount = @([pscustomobject]@{ name = 'ze' })
        user = @([pscustomobject]@{ id = 303; name = 'ZZ_SPIKE_Alice Example'; loginName = 'old' })
        userGroup = @()
    }
    $updatePlan = Add-PeopleToProvision $newPerson $updateInventory
    Assert-PlanError 'wrong existing user association defers Update' 'E_USER_UPDATE_DEFERRED'
    if (@($updatePlan.items | Where-Object { $_.vaultUserAction -ceq 'create' -or $_.vaultUserAction -ceq 'skip' }).Count -ne 0) {
        $failures.Add('deferred vault-user Update was planned as executable')
    }

    $ambiguousMemberInventory = @{
        loginAccount = @()
        user = @(
            [pscustomobject]@{ id = 401; name = 'ZZ_SPIKE_Duplicate User'; loginName = 'du' },
            [pscustomobject]@{ id = 402; name = 'ZZ_SPIKE_Duplicate User'; loginName = 'du' }
        )
        userGroup = @()
    }
    Reset-PlanResult
    [void](Add-SecurityChanges @([ordered]@{ group = 'ZZ_SPIKE_Reviewers'; members = @('ZZ_SPIKE_Duplicate User') }) $ambiguousMemberInventory)
    Assert-PlanError 'ambiguous existing member name retains E_MEMBER_NOT_FOUND' 'E_MEMBER_NOT_FOUND'

    $ambiguousGroupInventory = @{
        loginAccount = @()
        user = @([pscustomobject]@{ id = 411; name = 'ZZ_SPIKE_Existing User'; loginName = 'zu' })
        userGroup = @(
            [pscustomobject]@{ id = 31; name = 'ZZ_SPIKE_Reviewers'; memberIds = @(411) },
            [pscustomobject]@{ id = 32; name = 'ZZ_SPIKE_Reviewers'; memberIds = @() }
        )
    }
    Reset-PlanResult
    [void](Add-SecurityChanges @([ordered]@{ group = 'ZZ_SPIKE_Reviewers'; members = @('ZZ_SPIKE_Existing User') }) $ambiguousGroupInventory)
    Assert-PlanError 'ambiguous group retains E_USER_GROUP_AMBIGUOUS' 'E_USER_GROUP_AMBIGUOUS'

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
    $personJournal = @{ entries = @([ordered]@{ kind = 'personProvisioning' }) }
    Invoke-Guard 'Assert-UserGroupReadbackGuard' $personJournal 'E_USER_PROVISIONING_READBACK_GUARD_CLOSED'
    Invoke-Guard 'Assert-UserGroupRollbackGuard' $personJournal 'E_USER_PROVISIONING_ROLLBACK_GUARD_CLOSED'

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
            $failures.Add("$($entryPoint.name) does not check the closed security guard before vault connection")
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
Write-Output 'All D58 step 2 tests passed.'
