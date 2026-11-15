$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\_mfiles-common.ps1"

$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).ProviderPath
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("bridge-encoding-test-" + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $tempRoot -Force)
$assertions = [System.Collections.Generic.List[string]]::new()

function Assert-True([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:assertions.Add("PASS: $Label")
}

function Invoke-Checker([string]$Path) {
    $psi = [Diagnostics.ProcessStartInfo]::new((Get-Command pwsh).Source)
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    foreach ($arg in @('-NoProfile', '-File', (Join-Path $repo 'scripts\bridge-check.ps1'), '-BlueprintPath', $Path)) {
        [void]$psi.ArgumentList.Add($arg)
    }
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $psi
    [void]$process.Start()
    $stdout = [IO.MemoryStream]::new()
    $stderr = [IO.MemoryStream]::new()
    $process.StandardOutput.BaseStream.CopyTo($stdout)
    $process.StandardError.BaseStream.CopyTo($stderr)
    $process.WaitForExit()
    $text = [Text.UTF8Encoding]::new($false, $true).GetString($stdout.ToArray())
    return [pscustomobject]@{ exitCode = $process.ExitCode; result = ($text | ConvertFrom-Json); stderr = $stderr.ToArray() }
}

try {
    $name = ('{"name":"Societe \u00e9 \u00e7 \u00e8"}' | ConvertFrom-Json).name
    $blueprint = [ordered]@{
        version = '1.0'
        target = [ordered]@{ vaultName = 'testVault' }
        approval = [ordered]@{ design = $false; approvedBy = $null; date = $null }
        valueLists = @()
        objectTypes = @([ordered]@{ name = $name; plural = 'Societes'; mode = 'reuse'; source = 'Derived' })
        propertyDefs = @()
        workflows = @()
        classes = @()
    }
    $json = ConvertTo-Json -InputObject $blueprint -Depth 20
    foreach ($bom in @($false, $true)) {
        $file = Join-Path $tempRoot $(if ($bom) { 'with-bom.json' } else { 'without-bom.json' })
        [IO.File]::WriteAllText($file, $json, [Text.UTF8Encoding]::new($bom))
        $checked = Invoke-Checker $file
        Assert-True $(if ($bom) { 'checker reads UTF-8 BOM JSON' } else { 'checker reads UTF-8 no-BOM JSON' }) `
            ($checked.exitCode -eq 0 -and $checked.result.ok -and $checked.result.items[0].name -ceq $name)
    }

    $duplicate = ConvertFrom-Json -InputObject $json -AsHashtable
    $duplicateName = $name.Normalize([Text.NormalizationForm]::FormD)
    $duplicate.objectTypes = @($duplicate.objectTypes) + @([ordered]@{
        name = $duplicateName; plural = 'Other Names'; mode = 'reuse'; source = 'Derived'
    })
    $duplicatePath = Join-Path $tempRoot 'normalization-duplicate.json'
    [IO.File]::WriteAllText($duplicatePath, (ConvertTo-Json -InputObject $duplicate -Depth 20), [Text.UTF8Encoding]::new($false))
    $duplicateResult = Invoke-Checker $duplicatePath
    Assert-True 'checker rejects NFC/NFD duplicate names' `
        ($duplicateResult.exitCode -eq 1 -and -not $duplicateResult.result.ok -and
            @($duplicateResult.result.errors | Where-Object { $_.code -ceq 'E_DUPLICATE' }).Count -gt 0)

    $plannerPath = Join-Path $repo 'scripts\bridge-plan.ps1'
    $tokens = $null
    $parseErrors = $null
    $plannerAst = [Management.Automation.Language.Parser]::ParseFile($plannerPath, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) { throw 'Planner has syntax errors.' }
    foreach ($functionName in @('Add-Error', 'Add-Warning', 'Get-Aliases', 'New-Record', 'Find-Records',
            'Get-Mode', 'Get-RecordDefinition', 'Test-NameSet', 'Get-ComparisonReason', 'Add-Decision', 'Get-Fingerprint')) {
        $functions = @($plannerAst.FindAll({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $functionName
        }, $true))
        if ($functions.Count -ne 1) { throw "Expected one function named '$functionName'." }
        . ([scriptblock]::Create($functions[0].Extent.Text))
    }
    $result = @{
        items = [System.Collections.Generic.List[object]]::new()
        errors = [System.Collections.Generic.List[object]]::new()
        warnings = [System.Collections.Generic.List[object]]::new()
    }
    $entry = [ordered]@{ name = $name; plural = 'Societes'; mode = 'reuse' }
    $record = [pscustomobject]@{
        kind = 'objectType'; id = 7; name = $duplicateName; aliases = @(); builtIn = $false
        admin = [pscustomobject]@{ ObjectType = [pscustomobject]@{ NamePlural = 'Societes'; RealObjectType = $true; External = $false } }
    }
    $decision = Add-Decision 'objectType' $entry @($record) $null @{}
    Assert-True 'planner matches NFC blueprint to NFD vault name' ($decision.item.action -ceq 'reuse')
    Assert-True 'name sets and vault fingerprints are NFC/NFD stable' `
        ((Test-NameSet @($name) @($duplicateName)) -and
            (Get-Fingerprint $null @{ valueList = @(); objectType = @(); propertyDef = @(); workflow = @(); class = @() } @($decision)) -ceq
            (Get-Fingerprint $null @{ valueList = @(); objectType = @(); propertyDef = @(); workflow = @(); class = @() } @(
                [pscustomobject]@{ item = $decision.item; candidates = @([pscustomobject]@{
                    kind = 'objectType'; id = 7; name = $name; aliases = @(); builtIn = $false
                    admin = $record.admin
                }) }
            )))
    $caseRecord = [pscustomobject]@{
        kind = 'objectType'; id = 7; name = $name.ToUpperInvariant(); aliases = @(); builtIn = $false; admin = $record.admin
    }
    $caseDecision = Add-Decision 'objectType' $entry @($caseRecord) $null @{}
    Assert-True 'accented case-only name difference is a conflict' `
        ($caseDecision.item.action -ceq 'refuse' -and $caseDecision.item.reason -ceq 'differs only in case')

    $applyPath = Join-Path $repo 'scripts\bridge-apply.ps1'
    $applyTokens = $null
    $applyErrors = $null
    $applyAst = [Management.Automation.Language.Parser]::ParseFile($applyPath, [ref]$applyTokens, [ref]$applyErrors)
    if ($applyErrors.Count -gt 0) { throw 'Apply has syntax errors.' }
    foreach ($function in @($applyAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] })) {
        . ([scriptblock]::Create($function.Extent.Text))
    }
    $invokeCreateAst = @($applyAst.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Invoke-Create'
    }, $true))
    if ($invokeCreateAst.Count -ne 1) { throw 'Expected one Invoke-Create function.' }
    $invokeCreateText = $invokeCreateAst[0].Extent.Text.
        Replace('function Invoke-Create(', 'function Invoke-UnicodeCreate(').
        Replace('New-Object -ComObject MFilesAPI.ObjTypeAdmin', "New-MockComObject 'ObjTypeAdmin'")
    . ([scriptblock]::Create($invokeCreateText))
    function New-MockComObject([string]$Kind) {
        if ($Kind -ceq 'ObjTypeAdmin') {
            return [pscustomobject]@{
                ObjectType = [pscustomobject]@{ NameSingular = ''; NamePlural = ''; RealObjectType = $false; External = $false; CanHaveFiles = $false; Hierarchical = $false }
                SemanticAliases = [pscustomobject]@{ Value = '' }
            }
        }
        throw "Unexpected mock COM type '$Kind'."
    }
    $script:capturedAdmin = $null
    $objectTypeOperations = [pscustomobject]@{}
    $objectTypeOperations | Add-Member ScriptMethod AddObjectTypeAdmin {
        param($admin)
        $script:capturedAdmin = $admin
        return [pscustomobject]@{ ObjectType = [pscustomobject]@{ ID = 77 } }
    }
    $mockVault = [pscustomobject]@{ ObjectTypeOperations = $objectTypeOperations }
    $work = [pscustomobject]@{
        kind = 'objectType'; name = $duplicateName
        entry = [ordered]@{ name = $duplicateName; plural = $duplicateName; alias = 'Test.Accent' }
    }
    [void](Invoke-UnicodeCreate $mockVault $work 0 0)
    Assert-True 'COM create arguments use NFC names' `
        ($script:capturedAdmin.ObjectType.NameSingular -ceq $name -and
            $script:capturedAdmin.ObjectType.NamePlural -ceq $name -and
            $script:capturedAdmin.SemanticAliases.Value -ceq 'Test.Accent')

    $script:readbackAdmin = [pscustomobject]@{
        ObjectType = [pscustomobject]@{ NameSingular = $name; NamePlural = $name; RealObjectType = $true; External = $false }
        SemanticAliases = [pscustomobject]@{ Value = '' }
    }
    $readbackOperations = [pscustomobject]@{}
    $readbackOperations | Add-Member ScriptMethod GetObjectTypeAdmin { param($id) return $script:readbackAdmin }
    $mockVault = [pscustomobject]@{ ObjectTypeOperations = $readbackOperations }
    $DataTypes = @{ Text = 1 }
    $readbackEntry = @{ kind = 'objectType'; vaultId = 7; name = $duplicateName }
    $readbackWork = [pscustomobject]@{ entry = [ordered]@{ name = $duplicateName; plural = $duplicateName } }
    Assert-True 'readback ignores NFC/NFD differences' `
        ([string]::IsNullOrEmpty((Test-Readback $mockVault $readbackEntry $readbackWork @{})))
    $script:readbackAdmin.ObjectType.NameSingular = $name.ToUpperInvariant()
    Assert-True 'readback still detects an accented case change' `
        (-not [string]::IsNullOrEmpty((Test-Readback $mockVault $readbackEntry $readbackWork @{})))

    $JournalDirectory = Join-Path $tempRoot 'applied'
    $PlanDirectory = Join-Path $tempRoot 'plans'
    [void](New-Item -ItemType Directory -Path $PlanDirectory -Force)
    $planId = [guid]::NewGuid().ToString()
    $journal = [ordered]@{
        planId = $planId; status = 'complete'; name = $name
        entries = [System.Collections.Generic.List[object]]::new()
    }
    [void](Save-Journal $journal)
    $journalRead = Get-Journal $planId
    Assert-True 'journal write and re-read preserve UTF-8 names without BOM' `
        ($journalRead.name -ceq $name -and
            -not ([Convert]::ToHexString([IO.File]::ReadAllBytes((Get-JournalPath $planId))[0..2]) -ceq 'EFBBBF'))
    $planPath = Join-Path $PlanDirectory "$planId.json"
    $plan = [ordered]@{ planId = $planId; blueprintPath = $name; fingerprint = 'test' }
    $plan | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $planPath -Encoding utf8NoBOM
    $planRead = Get-Content -LiteralPath $planPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    Assert-True 'plan-shaped JSON write and re-read preserve UTF-8 names without BOM' `
        ($planRead.blueprintPath -ceq $name -and
            -not ([Convert]::ToHexString([IO.File]::ReadAllBytes($planPath)[0..2]) -ceq 'EFBBBF'))

    $assertions | ForEach-Object { Write-Output $_ }
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}
