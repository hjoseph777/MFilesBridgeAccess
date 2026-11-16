$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\_mfiles-common.ps1"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$checker = Join-Path $repoRoot 'scripts\bridge-check.ps1'
$planner = Join-Path $repoRoot 'scripts\bridge-plan.ps1'
$apply = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$fixturePath = Join-Path $repoRoot 'blueprints\spikes\user-groups.json'
$demoPath = Join-Path $repoRoot 'blueprints\demo-acme\acme-demo-1.0.json'
$pwsh = (Get-Command pwsh -ErrorAction Stop).Source
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-user-groups-" + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $tempRoot -Force)
$failures = [System.Collections.Generic.List[string]]::new()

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
    catch { throw "Checker output for '$Label' was not JSON: $output" }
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

try {
    $fixture = Get-Content -LiteralPath $fixturePath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    Assert-Check 'usersAndGroups fixture follows the PRD shape' $fixture $true
    $testDeclarations = @([ordered]@{
        group = 'ZZ_SPIKE_Reviewers'
        members = @('Taylor North')
    })

    $malformed = Copy-Blueprint $fixture
    $malformed.usersAndGroups[0].members = 'not-an-array'
    Assert-Check 'usersAndGroups requires a members array' $malformed $false 'E_SCHEMA'

    $duplicateGroup = Copy-Blueprint $fixture
    $duplicateGroup.usersAndGroups += [ordered]@{ group = 'zz_spike_reviewers'; members = @() }
    Assert-Check 'duplicate group names are rejected case-insensitively' $duplicateGroup $false 'E_DUPLICATE'

    $duplicateMember = Copy-Blueprint $fixture
    $duplicateMember.usersAndGroups[0].members = @('Person One', ' person one ')
    Assert-Check 'duplicate members in a group are rejected' $duplicateMember $false 'E_DUPLICATE'

    $demo = Get-Content -LiteralPath $demoPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    $demoCheck = Invoke-Checker $demo 'existing-acme-without-users-and-groups'
    if ($demoCheck.exitCode -ne 0 -or -not $demoCheck.result.ok) {
        $failures.Add('existing Acme blueprint without usersAndGroups no longer checks')
    } else { Write-Output 'PASS: existing Acme blueprint without usersAndGroups remains valid' }

    $plannerTokens = $null
    $plannerErrors = $null
    $plannerAst = [System.Management.Automation.Language.Parser]::ParseFile($planner, [ref]$plannerTokens, [ref]$plannerErrors)
    if ($plannerErrors.Count -gt 0) { throw 'Planner has syntax errors.' }
    foreach ($name in @('Add-SecurityChanges', 'Get-Fingerprint')) {
        $functions = @($plannerAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($functions.Count -ne 1) { throw "Expected one planner function named '$name'." }
        . ([scriptblock]::Create($functions[0].Extent.Text))
    }

    Reset-PlanResult
    $existingInventory = @{
        user = @([pscustomobject]@{ id = 71; name = 'Taylor North' })
        userGroup = @([pscustomobject]@{ id = 21; name = 'ZZ_SPIKE_Reviewers'; memberIds = @(71) })
    }
    $existingPlan = Add-SecurityChanges $testDeclarations $existingInventory
    if ($existingPlan.summary.groups.reuse -ne 1 -or $existingPlan.summary.memberships.reuse -ne 1 -or
        @($existingPlan.items | Where-Object { $_.action -ceq 'create' }).Count -ne 0) {
        $failures.Add('existing group and existing member were not both classified REUSE')
    } else { Write-Output 'PASS: existing group and existing member are both REUSE' }

    Reset-PlanResult
    $newGroupInventory = @{
        user = @([pscustomobject]@{ id = 71; name = 'Taylor North' })
        userGroup = @()
    }
    $newGroupPlan = Add-SecurityChanges $testDeclarations $newGroupInventory
    if ($newGroupPlan.summary.groups.create -ne 1 -or $newGroupPlan.summary.memberships.create -ne 1 -or
        $newGroupPlan.summary.vaultUsers.create -ne 0 -or $newGroupPlan.summary.loginAccounts.create -ne 0) {
        $failures.Add('new group and existing member were not classified as group/member CREATE without user/login creation')
    } else { Write-Output 'PASS: new group and existing member are CREATE; no user or login creation is planned' }

    Reset-PlanResult
    $unresolvedDeclarations = @(
        [ordered]@{ group = 'Group A'; members = @('Missing Person', 'Duplicate Person') },
        [ordered]@{ group = 'Group B'; members = @('Missing Person Two') }
    )
    $unresolvedInventory = @{
        user = @(
            [pscustomobject]@{ id = 72; name = 'Duplicate Person' },
            [pscustomobject]@{ id = 73; name = 'Duplicate Person' }
        )
        userGroup = @()
    }
    [void](Add-SecurityChanges $unresolvedDeclarations $unresolvedInventory)
    $memberError = @($result.errors | Where-Object { $_.code -ceq 'E_MEMBER_NOT_FOUND' })
    if ($memberError.Count -ne 1 -or
        $memberError[0].message -notmatch 'Missing Person' -or
        $memberError[0].message -notmatch 'Duplicate Person' -or
        $memberError[0].message -notmatch 'Missing Person Two' -or
        $memberError[0].message -notmatch 'ambiguous exact name match' -or
        @($result.errors).Count -ne 1) {
        $failures.Add("unresolved members did not fail the whole plan listing every name: $($result.errors | ConvertTo-Json -Depth 10 -Compress)")
    } else { Write-Output 'PASS: E_MEMBER_NOT_FOUND lists every missing and ambiguous member and fails the whole plan' }

    Reset-PlanResult
    $ambiguousGroupDeclarations = @([ordered]@{ group = 'Duplicate Group'; members = @('Taylor North') })
    $ambiguousGroupInventory = @{
        user = @([pscustomobject]@{ id = 71; name = 'Taylor North' })
        userGroup = @(
            [pscustomobject]@{ id = 21; name = 'Duplicate Group'; memberIds = @() },
            [pscustomobject]@{ id = 22; name = 'Duplicate Group'; memberIds = @() }
        )
    }
    [void](Add-SecurityChanges $ambiguousGroupDeclarations $ambiguousGroupInventory)
    if (@($result.errors | Where-Object { $_.code -ceq 'E_USER_GROUP_AMBIGUOUS' }).Count -ne 1) {
        $failures.Add('ambiguous existing groups did not return E_USER_GROUP_AMBIGUOUS')
    } else { Write-Output 'PASS: ambiguous existing group is refused with E_USER_GROUP_AMBIGUOUS' }

    $fingerprintInventory = @{
        valueList = @(); objectType = @(); propertyDef = @(); workflow = @(); class = @()
        user = @([pscustomobject]@{ id = 71; name = 'Taylor North' })
        userGroup = @([pscustomobject]@{ id = 21; name = 'ZZ_SPIKE_Reviewers'; memberIds = @(71) })
    }
    $fingerprintBefore = Get-Fingerprint $null $fingerprintInventory @()
    $fingerprintInventory.userGroup[0].memberIds = @()
    $fingerprintAfter = Get-Fingerprint $null $fingerprintInventory @()
    if ($fingerprintBefore -ceq $fingerprintAfter) {
        $failures.Add('security fingerprint did not change when group membership changed')
    } else { Write-Output 'PASS: security fingerprint changes when group membership changes' }

    $applyTokens = $null
    $applyErrors = $null
    $applyAst = [System.Management.Automation.Language.Parser]::ParseFile($apply, [ref]$applyTokens, [ref]$applyErrors)
    if ($applyErrors.Count -gt 0) { throw 'Apply script has syntax errors.' }
    foreach ($name in @('New-BridgeError', 'Assert-UserGroupApplyGuard')) {
        $functions = @($applyAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($functions.Count -ne 1) { throw "Expected one apply function named '$name'." }
        . ([scriptblock]::Create($functions[0].Extent.Text))
    }
    try {
        Assert-UserGroupApplyGuard @{ items = @([ordered]@{ kind = 'userGroup'; action = 'create' }) }
        $failures.Add('group plan passed the closed apply guard')
    } catch {
        if ($_.Exception.Data['Code'] -cne 'E_USER_GROUP_APPLY_GUARD_CLOSED') {
            $failures.Add("group apply guard returned unexpected code '$($_.Exception.Data['Code'])'")
        } else { Write-Output 'PASS: group apply is refused before plan verification or vault connection' }
    }
    Assert-UserGroupApplyGuard @{ items = @() }
    Write-Output 'PASS: plans without group items pass the group apply guard'
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ }
    exit 1
}
Write-Output 'All user-group tests passed.'
