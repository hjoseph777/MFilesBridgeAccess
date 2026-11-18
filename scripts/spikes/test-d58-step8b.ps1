$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
$planner = Join-Path $repoRoot 'scripts\bridge-plan.ps1'
$checker = Join-Path $repoRoot 'scripts\bridge-check.ps1'
$pwsh = (Get-Command pwsh -ErrorAction Stop).Source
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($planner, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw 'Planner has syntax errors.' }
foreach ($name in @('Add-Error', 'Add-PeopleToProvision', 'Add-SecurityChanges')) {
    $functions = @($ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
    }, $true))
    if ($functions.Count -ne 1) { throw "Expected one planner function named $name." }
    . ([scriptblock]::Create($functions[0].Extent.Text))
}
$securityBlocks = @($ast.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.IfStatementAst] -and
    $node.Clauses[0].Item1.Extent.Text -ceq '$hasSecurityChanges'
}, $true))
if ($securityBlocks.Count -ne 1) { throw 'Expected one production security planning block.' }
$securityBlock = [scriptblock]::Create($securityBlocks[0].Extent.Text)

function Assert-Condition([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    Write-Output "PASS: $Label"
}

function Reset-PlanResult {
    $script:result = [ordered]@{
        items = [System.Collections.Generic.List[object]]::new()
        errors = [System.Collections.Generic.List[object]]::new()
    }
}

function New-TestBlueprint([bool]$WithPerson = $true) {
    $blueprint = [ordered]@{
        version = '1.0'
        target = [ordered]@{ vaultName = 'testVault' }
        approval = [ordered]@{ design = $false; approvedBy = $null; date = $null }
        valueLists = @(); objectTypes = @(); propertyDefs = @(); workflows = @(); classes = @()
    }
    if ($WithPerson) {
        $blueprint.peopleToProvision = @([ordered]@{ name = 'ZZ_SPIKE_Morgan Wexler' })
    }
    return $blueprint
}

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) "ZZ_SPIKE_D58_STEP8B_$([guid]::NewGuid().ToString('N'))"
[void][IO.Directory]::CreateDirectory($tempRoot)
try {
    $inventory = @{ loginAccount = @(); user = @(); userGroup = @() }
    foreach ($case in @('absent groups', 'empty groups', 'null groups', 'no person and no group', 'one group')) {
        $blueprint = New-TestBlueprint ($case -cne 'no person and no group')
        switch -CaseSensitive ($case) {
            'empty groups' { $blueprint.usersAndGroups = @() }
            'null groups' { $blueprint.usersAndGroups = $null }
            'one group' {
                $blueprint.usersAndGroups = @([ordered]@{ group = 'ZZ_SPIKE_Team'; members = @() })
            }
        }
        $fixturePath = Join-Path $tempRoot 'blueprint.json'
        $blueprint | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $fixturePath -Encoding ascii
        $output = & $pwsh -NoProfile -File $checker -BlueprintPath $fixturePath
        $exitCode = $LASTEXITCODE
        $check = ($output -join "`n") | ConvertFrom-Json -AsHashtable
        Assert-Condition "$case passes offline checker" ($exitCode -eq 0 -and $check.ok)

        Reset-PlanResult
        $hasPeopleToProvision = $blueprint.Contains('peopleToProvision')
        $hasSecurityChanges = $blueprint.Contains('usersAndGroups') -or $hasPeopleToProvision
        . $securityBlock
        $people = @($result.items | Where-Object { $_.kind -ceq 'personProvisioning' })
        $groups = @($result.items | Where-Object { $_.kind -ceq 'userGroup' })
        $expectedPeople = if ($hasPeopleToProvision) { 1 } else { 0 }
        $expectedGroups = if ($case -ceq 'one group') { 1 } else { 0 }
        Assert-Condition "$case plans without a schema error" (
            $result.errors.Count -eq 0 -and $people.Count -eq $expectedPeople -and $groups.Count -eq $expectedGroups
        )
        if ($hasPeopleToProvision) {
            Assert-Condition "$case preserves person Create dispositions" (
                $people[0].loginAction -ceq 'create' -and $people[0].vaultUserAction -ceq 'create'
            )
        }
    }

    foreach ($invalid in @('invalid list', [ordered]@{ group = 'ZZ_SPIKE_Team' })) {
        Reset-PlanResult
        [void](Add-SecurityChanges $invalid $inventory)
        Assert-Condition 'non-array groups retain planner E_SCHEMA' (
            $result.errors.Count -eq 1 -and $result.errors[0].code -ceq 'E_SCHEMA'
        )
        $blueprint = New-TestBlueprint
        $blueprint.usersAndGroups = $invalid
        $blueprint | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $fixturePath -Encoding ascii
        $output = & $pwsh -NoProfile -File $checker -BlueprintPath $fixturePath
        $exitCode = $LASTEXITCODE
        $check = ($output -join "`n") | ConvertFrom-Json -AsHashtable
        Assert-Condition 'non-array groups retain checker E_SCHEMA' (
            $exitCode -eq 1 -and -not $check.ok -and @($check.errors.code) -contains 'E_SCHEMA'
        )
    }

    foreach ($emptyPeople in @(
        [pscustomobject]@{ value = $null },
        [pscustomobject]@{ value = @() }
    )) {
        Reset-PlanResult
        $peoplePlan = Add-PeopleToProvision $emptyPeople.value $inventory
        $groupPlan = Add-SecurityChanges $null $inventory $peoplePlan.peopleByName
        Assert-Condition 'empty optional-list parameters plan no items' (
            $result.errors.Count -eq 0 -and @($peoplePlan.items).Count -eq 0 -and @($groupPlan.items).Count -eq 0
        )
    }
    foreach ($invalid in @('invalid list', [ordered]@{ name = 'ZZ_SPIKE_Morgan Wexler' })) {
        Reset-PlanResult
        [void](Add-PeopleToProvision $invalid $inventory)
        Assert-Condition 'non-array people retain planner E_SCHEMA' (
            $result.errors.Count -eq 1 -and $result.errors[0].code -ceq 'E_SCHEMA'
        )
    }
    $blueprint = New-TestBlueprint
    $blueprint.peopleToProvision = $null
    $blueprint | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $fixturePath -Encoding ascii
    $output = & $pwsh -NoProfile -File $checker -BlueprintPath $fixturePath
    $exitCode = $LASTEXITCODE
    $check = ($output -join "`n") | ConvertFrom-Json -AsHashtable
    Assert-Condition 'explicit null people retain checker E_SCHEMA' (
        $exitCode -eq 1 -and -not $check.ok -and @($check.errors.code) -contains 'E_SCHEMA'
    )
    Write-Output 'PASS: D58 step 8b optional-list tests completed offline.'
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}
