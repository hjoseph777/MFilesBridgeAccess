$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\_mfiles-common.ps1"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$checker = Join-Path $repoRoot 'scripts\bridge-check.ps1'
$planner = Join-Path $repoRoot 'scripts\bridge-plan.ps1'
$apply = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$schemaPath = Join-Path $repoRoot 'schema\blueprint-1.0.schema.json'
$fixturePath = Join-Path $repoRoot 'blueprints\spikes\user-groups-complete.json'
$pwsh = (Get-Command pwsh -ErrorAction Stop).Source
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-d58-step1-" + [guid]::NewGuid().ToString('N'))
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

try {
    $schema = Get-Content -LiteralPath $schemaPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if ($schema.definitions.userAndGroup.properties.membersComplete.type -cne 'boolean') {
        $failures.Add('blueprint schema does not declare membersComplete as a Boolean')
    } else { Write-Output 'PASS: blueprint schema parses and declares membersComplete as Boolean' }

    $fixture = Get-Content -LiteralPath $fixturePath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    Assert-Check 'complete-membership fixture checks' $fixture $true

    $invalidMarker = Copy-Blueprint $fixture
    $invalidMarker.usersAndGroups[0].membersComplete = 'true'
    Assert-Check 'membersComplete rejects non-Boolean values' $invalidMarker $false 'E_SCHEMA'

    $nullList = Copy-Blueprint $fixture
    $nullList.usersAndGroups = $null
    Assert-Check 'usersAndGroups rejects null instead of iterating it' $nullList $false 'E_SCHEMA'

    $nullEntry = Copy-Blueprint $fixture
    $nullEntry.usersAndGroups = @($null)
    Assert-Check 'usersAndGroups rejects null entries' $nullEntry $false 'E_SCHEMA'

    $nullMember = Copy-Blueprint $fixture
    $nullMember.usersAndGroups[0].members = @($null)
    Assert-Check 'members rejects null entries' $nullMember $false 'E_SCHEMA'

    $plannerTokens = $null
    $plannerErrors = $null
    $plannerAst = [System.Management.Automation.Language.Parser]::ParseFile($planner, [ref]$plannerTokens, [ref]$plannerErrors)
    if ($plannerErrors.Count -gt 0) { throw 'Planner has syntax errors.' }
    $plannerFunctions = @($plannerAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
            $node.Name -ceq 'Add-SecurityChanges'
    }, $true))
    if ($plannerFunctions.Count -ne 1) { throw 'Expected one planner function named Add-SecurityChanges.' }
    . ([scriptblock]::Create($plannerFunctions[0].Extent.Text))

    $completeDeclaration = @([ordered]@{
        group = 'ZZ_SPIKE_Reviewers'
        members = @('ZZ_SPIKE_MemberOne')
        membersComplete = $true
    })
    $inventory = @{
        user = @(
            [pscustomobject]@{ id = 71; name = 'ZZ_SPIKE_MemberOne' },
            [pscustomobject]@{ id = 72; name = 'ZZ_SPIKE_MemberTwo' }
        )
        userGroup = @([pscustomobject]@{ id = 21; name = 'ZZ_SPIKE_Reviewers'; memberIds = @(71, 72) })
    }
    Reset-PlanResult
    $completePlan = Add-SecurityChanges $completeDeclaration $inventory
    $retained = @($completePlan.items | Where-Object { $_.action -ceq 'retain' })
    $removed = @($completePlan.items | Where-Object { $_.action -ceq 'remove' })
    if ($completePlan.summary.groups.skip -ne 1 -or $completePlan.summary.memberships.retain -ne 1 -or
        $completePlan.summary.memberships.remove -ne 1 -or $retained.Count -ne 1 -or $removed.Count -ne 1 -or
        -not $retained[0].before -or -not $retained[0].after -or
        -not $removed[0].before -or $removed[0].after) {
        $failures.Add('complete membership did not plan Skip, Retain and Remove with before/after state')
    } else { Write-Output 'PASS: complete membership plans group Skip, member Retain and omitted member Remove' }

    $additiveDeclaration = @([ordered]@{
        group = 'ZZ_SPIKE_Reviewers'
        members = @('ZZ_SPIKE_MemberOne')
    })
    Reset-PlanResult
    $additivePlan = Add-SecurityChanges $additiveDeclaration $inventory
    if ($additivePlan.summary.memberships.remove -ne 0 -or $additivePlan.summary.memberships.retain -ne 1) {
        $failures.Add('missing membersComplete did not preserve additive-only behavior')
    } else { Write-Output 'PASS: absent membersComplete preserves additive behavior and never plans Remove' }

    $unknownMembershipInventory = @{
        user = @([pscustomobject]@{ id = 71; name = 'ZZ_SPIKE_MemberOne' })
        userGroup = @([pscustomobject]@{ id = 21; name = 'ZZ_SPIKE_Reviewers' })
    }
    Reset-PlanResult
    [void](Add-SecurityChanges $completeDeclaration $unknownMembershipInventory)
    if (@($result.errors | Where-Object { $_.code -ceq 'E_API' }).Count -ne 1) {
        $failures.Add('complete membership did not fail when existing member names could not be resolved')
    } else { Write-Output 'PASS: unresolved existing membership names fail closed with E_API' }

    $unknownMemberInventory = @{
        user = @([pscustomobject]@{ id = 71; name = 'ZZ_SPIKE_MemberOne' })
        userGroup = @([pscustomobject]@{ id = 21; name = 'ZZ_SPIKE_Reviewers'; memberIds = @(71, 99) })
    }
    Reset-PlanResult
    [void](Add-SecurityChanges $completeDeclaration $unknownMemberInventory)
    if (@($result.errors | Where-Object { $_.code -ceq 'E_API' }).Count -ne 1) {
        $failures.Add('complete membership did not fail when a current membership had no resolvable user name')
    } else { Write-Output 'PASS: membership without a resolvable user name fails closed with E_API' }

    $newGroupInventory = @{
        user = @([pscustomobject]@{ id = 71; name = 'ZZ_SPIKE_MemberOne' })
        userGroup = @()
    }
    Reset-PlanResult
    $newGroupPlan = Add-SecurityChanges $completeDeclaration $newGroupInventory
    if ($newGroupPlan.summary.groups.create -ne 1 -or $newGroupPlan.summary.memberships.add -ne 1) {
        $failures.Add('new group and member were not planned as Create and Add')
    } else { Write-Output 'PASS: missing group plans Create and member Add' }

    $applyTokens = $null
    $applyErrors = $null
    $applyAst = [System.Management.Automation.Language.Parser]::ParseFile($apply, [ref]$applyTokens, [ref]$applyErrors)
    if ($applyErrors.Count -gt 0) { throw 'Apply script has syntax errors.' }
    foreach ($name in @('New-BridgeError', 'Assert-UserGroupApplyGuard', 'Get-UserGroupJournalEntries', 'Assert-UserGroupReadbackGuard', 'Assert-UserGroupRollbackGuard')) {
        $functions = @($applyAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
        }, $true))
        if ($functions.Count -ne 1) { throw "Expected one apply function named '$name'." }
        . ([scriptblock]::Create($functions[0].Extent.Text))
    }
    $securityPlan = @{ items = @([ordered]@{ kind = 'userGroupMember'; action = 'remove' }) }
    try {
        Assert-UserGroupApplyGuard $securityPlan
        $failures.Add('membership change passed the closed apply guard')
    } catch {
        if ($_.Exception.Data['Code'] -cne 'E_USER_GROUP_APPLY_GUARD_CLOSED') {
            $failures.Add("apply guard returned unexpected code '$($_.Exception.Data['Code'])'")
        } else { Write-Output 'PASS: membership apply remains guarded closed' }
    }

    $securityJournal = @{ entries = @([ordered]@{ kind = 'userGroupMember'; rollback = $true }) }
    foreach ($guard in @(
        [pscustomobject]@{ name = 'Assert-UserGroupReadbackGuard'; code = 'E_USER_GROUP_READBACK_GUARD_CLOSED' },
        [pscustomobject]@{ name = 'Assert-UserGroupRollbackGuard'; code = 'E_USER_GROUP_ROLLBACK_GUARD_CLOSED' }
    )) {
        try {
            if ($guard.name -ceq 'Assert-UserGroupReadbackGuard') {
                Assert-UserGroupReadbackGuard $securityJournal
            } else {
                Assert-UserGroupRollbackGuard $securityJournal
            }
            $failures.Add("$($guard.name) allowed a security journal")
        } catch {
            if ($_.Exception.Data['Code'] -cne $guard.code) {
                $failures.Add("$($guard.name) returned unexpected code '$($_.Exception.Data['Code'])'")
            } else { Write-Output "PASS: $($guard.name) remains guarded closed" }
        }
    }

    foreach ($entryPoint in @(
        [pscustomobject]@{ name = 'Invoke-ReadbackPlan'; guard = 'Assert-UserGroupReadbackGuard' },
        [pscustomobject]@{ name = 'Invoke-RollbackPlan'; guard = 'Assert-UserGroupRollbackGuard' }
    )) {
        $entryFunctions = @($applyAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -ceq $entryPoint.name
        }, $true))
        if ($entryFunctions.Count -ne 1) { throw "Expected one apply function named '$($entryPoint.name)'." }
        $body = $entryFunctions[0].Extent.Text
        if ($body.IndexOf($entryPoint.guard, [StringComparison]::Ordinal) -lt 0 -or
            $body.IndexOf('Connect-BridgeVault', [StringComparison]::Ordinal) -lt 0 -or
            $body.IndexOf($entryPoint.guard, [StringComparison]::Ordinal) -gt
                $body.IndexOf('Connect-BridgeVault', [StringComparison]::Ordinal)) {
            $failures.Add("$($entryPoint.name) does not check the closed security guard before vault connection")
        } else { Write-Output "PASS: $($entryPoint.name) checks its closed guard before vault connection" }
    }
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ }
    exit 1
}
Write-Output 'All D58 step 1 tests passed.'
