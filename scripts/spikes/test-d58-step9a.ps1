$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-apply.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-recovery.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-live.ps1')

function Read-TestAst([string]$Path) {
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) { throw 'Production source has syntax errors.' }
    return $ast
}

function Get-TestAssignment($Ast, [string]$Name) {
    $nodes = @($Ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $node.Left.Extent.Text -ceq $Name -and $node.Right.Extent.Text.StartsWith('[ordered]@{')
    }, $true))
    if ($nodes.Count -ne 1) { throw "Expected one production assignment for $Name." }
    return [scriptblock]::Create($nodes[0].Extent.Text)
}

$plannerAst = Read-TestAst (Join-Path $repoRoot 'scripts\bridge-plan.ps1')
foreach ($name in @('Add-PeopleToProvision', 'Add-SecurityChanges', 'Get-Fingerprint')) {
    $node = @($plannerAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
    }, $true))
    if ($node.Count -ne 1) { throw "Expected one planner function named $name." }
    . ([scriptblock]::Create($node[0].Extent.Text))
}
$securityNodes = @($plannerAst.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.IfStatementAst] -and
    $node.Clauses[0].Item1.Extent.Text -ceq '$hasSecurityChanges'
}, $true))
if ($securityNodes.Count -ne 1) { throw 'Expected one production security planning block.' }
$securityBlock = [scriptblock]::Create($securityNodes[0].Extent.Text)
$plannerResultCode = Get-TestAssignment $plannerAst '$result'
$summaryCode = Get-TestAssignment $plannerAst '$summary'
$planCode = Get-TestAssignment $plannerAst '$plan'
$bridgeAst = Read-TestAst (Join-Path $repoRoot 'scripts\bridge-apply.ps1')
$applyResultCode = Get-TestAssignment $bridgeAst '$result'
foreach ($node in $bridgeAst.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst]
}, $true)) {
    . ([scriptblock]::Create($node.Extent.Text.Replace('$PSScriptRoot', '$script:commandRoot')))
}
${function:Invoke-ProvisioningLiveRollback} = ${function:Invoke-ProvisioningLegacyLiveRollback}
$finish = @($bridgeAst.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Finish-Result'
}, $true))[0]
# Execute the production JSON output statements without the command's process exit.
$jsonCode = [scriptblock]::Create(($finish.Body.EndBlock.Statements[0..1].Extent.Text -join "`n"))
$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
$SupportedKinds = @('valueList', 'value', 'objectType', 'propertyDef', 'implicitClassAssociation',
    'workflow', 'state', 'transition', 'class')
$testVault = [pscustomobject]@{ Name = $ExpectedVaultName }
$testVault | Add-Member ScriptMethod GetGUID { return 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2' }
$testVault | Add-Member ScriptMethod GetMetadataStructureVersionID { return 487 }
$checks = 0

function Assert-Condition([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

function Assert-Code([string]$Label, [string]$Code, [scriptblock]$Command) {
    $actual = ''
    try { & $Command } catch { $actual = [string]$_.Exception.Data['Code'] }
    Assert-Condition $Label ($actual -ceq $Code)
}

function Copy-TestValue($Value) {
    return (ConvertTo-Json -InputObject $Value -Depth 100 | ConvertFrom-Json -AsHashtable)
}

function New-RealPlannerPlan {
    $resolvedPath = Join-Path $repoRoot 'blueprints\spikes\provision-one-person.json'
    $checksum = (Get-FileHash -LiteralPath $resolvedPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $blueprint = Get-Content -LiteralPath $resolvedPath -Raw | ConvertFrom-Json -AsHashtable
    $inventory = @{ loginAccount = @(); user = @(); userGroup = @() }
    . $plannerResultCode
    $hasPeopleToProvision = $blueprint.Contains('peopleToProvision')
    $hasSecurityChanges = $blueprint.Contains('usersAndGroups') -or $hasPeopleToProvision
    . $securityBlock
    if ($result.errors.Count -ne 0) { throw 'The real planner refused the offline fixture.' }
    $vault = $testVault
    $fingerprint = Get-Fingerprint $vault $inventory @()
    . $summaryCode
    $planId = [guid]::NewGuid().ToString()
    . $planCode
    if ($null -ne $securityChanges) { $plan.securityChanges = $securityChanges }
    return $plan
}

# External operations are mocks. File writers use only the generated temporary directory.
function Get-StoredPlan([string]$Id) { return $script:testPlan }
function Get-Journal([string]$Id) { return $null }
function Test-ConsoleAvailable { return $true }
function Read-Host([string]$Prompt) { return 'yes' }
function Invoke-PlanVerify([string]$Id) { return @{ ok = $true; errors = @() } }
function Connect-BridgeVault {
    $script:connections++
    return @{ Server = $null; Vault = $testVault }
}
function New-ProvisioningMFilesAdapter($Server, $Vault) { return @{} }
function Get-Counts($Vault) { return @{ metadataVersion = 487 } }
function Use-ApprovalFile([string]$Action, [string]$Id, [string]$Hash) {
    $script:approvalCalls++
    if (-not $script:allowApproval) {
        Add-Error 'E_NOT_APPROVED' 'ZZ_SPIKE mock expired approval.' 'approval'
        return $null
    }
    return @{ action = $Action; planId = $Id }
}
function Get-JournalSha256([string]$Id) { return 'ZZ_SPIKE_mock_hash' }
function Save-Journal($Journal) { $script:savedJournal = $Journal }
function Get-JournalPath([string]$Id) { return (Join-Path $tempRoot 'ZZ_SPIKE_memory_only.json') }
function New-ProvisioningApplyAdapter($RealAdapter, $Fields, [string]$AssemblyPath) {
    return @{
        GetSnapshot = { return $script:state }
        AddLoginAccount = {
            param($Payload, $Password)
            $script:state.loginAccounts = @(@{ name = $Payload.plannedIdentifier; fullName = $Payload.fullName })
        }
        AddUserAccount = {
            param($Payload)
            if ($script:failUser) { throw 'ZZ_SPIKE mock user creation failure' }
            $script:state.users = @(@{ id = 701; name = $Payload.plannedName; loginName = $Payload.LoginName })
            return @{ ID = 701 }
        }
        GetLoginAccountOfUser = {
            param($Id)
            return @{ AccountName = $script:testPlan.securityChanges.items[0].loginName }
        }
    }
}
function New-ProvisioningRecoveryAdapter($RealAdapter) {
    return @{
        GetLoginAccounts = { $script:state.loginAccounts | ForEach-Object { @{ AccountName = $_.name; FullName = $_.fullName } } }
        GetUserAccounts = { $script:state.users | ForEach-Object { @{ ID = $_.id; LoginName = $_.loginName } } }
        GetUserGroupList = { return @() }
        GetUserGroupAdmin = { throw 'ZZ_SPIKE unexpected group operation' }
        GetLoginAccountOfUser = { param($Id) return @{ AccountName = $script:state.users[0].loginName } }
        GetUserDependencies = { return @{ known = $true; objects = @(); createdObjects = @(); memberships = @(); references = @() } }
        GetGroupDependencies = { throw 'ZZ_SPIKE unexpected group dependency operation' }
        GetLoginDependencies = { return @{ known = $true; otherVaultUsers = @(); otherVaults = @(); references = @() } }
        RemoveUserAccount = { param($Id) $script:state.users = @() }
        RemoveLoginAccount = { param($Name) $script:state.loginAccounts = @() }
    }
}

function Reset-TestResult {
    . $applyResultCode
    $script:result = $result
    $script:connections = 0
    $script:approvalCalls = 0
}

function Get-TestJson {
    $Json = $true
    . $jsonCode
}

function Assert-SafeOutput([string]$Label, [string]$Text) {
    $person = $script:testPlan.securityChanges.items[0]
    $values = @([string]$person.loginName, (Get-ProvisioningD60Value $person.name $person.loginName))
    foreach ($value in $values) {
        if ($Text -match ('(?<![A-Za-z0-9])' + [regex]::Escape($value) + '(?![A-Za-z0-9])')) {
            throw "FAIL: $Label"
        }
    }
    Assert-Condition $Label $true
}

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) "ZZ_SPIKE_D58_STEP9A_$([guid]::NewGuid().ToString('N'))"
$docsDirectory = Join-Path $tempRoot 'docs'
$script:commandRoot = Join-Path $tempRoot 'scripts'
[void][IO.Directory]::CreateDirectory($docsDirectory)
try {
    $script:testPlan = New-RealPlannerPlan
    $script:state = @{ loginAccounts = @(); users = @(); userGroups = @() }
    $script:ApprovalFile = 'ZZ_SPIKE_IN_MEMORY_APPROVAL'
    $script:failUser = $false
    $script:allowApproval = $false
    Reset-TestResult
    Invoke-ProvisioningGuardScope $true $true 'testVault' { Invoke-ApplyPlan $testPlan.planId $true }
    Assert-Condition 'expired mock approval leaves evidence but creates no account' (
        @($result.errors.code) -contains 'E_NOT_APPROVED' -and $state.loginAccounts.Count -eq 0
    )
    $firstEvidence = Get-ProvisioningLatestEvidencePath $docsDirectory $testPlan.planId
    $firstHash = (Get-FileHash -LiteralPath $firstEvidence).Hash
    Assert-SafeOutput 'failed attempt output omits runtime values' (Get-TestJson)

    $script:allowApproval = $true
    Reset-TestResult
    Invoke-ProvisioningGuardScope $true $true 'testVault' { Invoke-ApplyPlan $testPlan.planId $true }
    $successJson = Get-TestJson
    $success = $successJson | ConvertFrom-Json -AsHashtable
    $successJournal = Copy-TestValue $savedJournal
    $successState = Copy-TestValue $state
    $evidenceFiles = @(Get-ChildItem -LiteralPath $docsDirectory -Filter "d58-step7-evidence-$($testPlan.planId)-*.json" -File)
    $runFiles = @(Get-ChildItem -LiteralPath $docsDirectory -Filter "d58-step7-run-$($testPlan.planId)-*.json" -File)
    Assert-Condition 'two attempts for the same real-planner plan create two distinct file pairs' (
        $success.ok -and $evidenceFiles.Count -eq 2 -and $runFiles.Count -eq 2
    )
    foreach ($file in @($evidenceFiles) + @($runFiles)) {
        Assert-Condition 'attempt suffix has UTC seconds and a short random part' (
            $file.Name -cmatch ('-' + [regex]::Escape($testPlan.planId) + '-\d{8}T\d{6}Z-[0-9a-f]{12}\.json\z')
        )
        Assert-SafeOutput 'run record or evidence file omits runtime values' ([IO.File]::ReadAllText($file.FullName))
    }
    $latestEvidence = [string]$savedJournal.evidencePath
    Assert-Condition 'successful attempt records its new evidence path in the journal' (
        $latestEvidence -cne $firstEvidence -and [IO.File]::Exists($latestEvidence)
    )
    Assert-Condition 'mock success has the exact top-level summary' (
        $success.summary.Count -eq 4 -and $success.summary.loginCreatedCount -eq 1 -and
        $success.summary.vaultUserCreatedCount -eq 1 -and $success.summary.status -ceq 'complete' -and
        $success.summary.evidenceFile -ceq [IO.Path]::GetFileName($latestEvidence)
    )
    Assert-Condition 'existing apply JSON fields stay present and unchanged' (
        $success.items.Count -eq 0 -and $success.counts.Count -eq 0 -and
        $success.provisioning.writtenCount -eq 2 -and $success.provisioning.status -ceq 'complete'
    )
    Assert-SafeOutput 'successful apply JSON omits runtime values' $successJson
    Assert-Condition 'a retry does not overwrite the failed attempt evidence' ((Get-FileHash -LiteralPath $firstEvidence).Hash -ceq $firstHash)
    Assert-Code 'evidence CreateNew protection stays in place' 'E_EVIDENCE_EXISTS' {
        Write-ProvisioningEvidenceFile $latestEvidence @{}
    }
    $beforeRunHash = (Get-FileHash -LiteralPath $runFiles[0].FullName).Hash
    $runCollisionRefused = $false
    try { Write-ProvisioningRunRecord $testPlan @{} $runFiles[0].FullName } catch [IO.IOException] { $runCollisionRefused = $true }
    Assert-Condition 'run record CreateNew protection stays in place' (
        $runCollisionRefused -and (Get-FileHash -LiteralPath $runFiles[0].FullName).Hash -ceq $beforeRunHash
    )

    [IO.File]::SetLastWriteTimeUtc($firstEvidence, [DateTime]::UtcNow.AddMinutes(-2))
    [IO.File]::SetLastWriteTimeUtc($latestEvidence, [DateTime]::UtcNow.AddMinutes(-1))
    $successJournal.evidencePath = $firstEvidence
    Reset-TestResult
    Invoke-ProvisioningGuardScope $true $true 'testVault' {
        Invoke-ProvisioningLiveReadback $testPlan.planId $successJournal
    }
    Assert-Condition 'readback selects newest evidence instead of the older journal path' (
        $result.errors.Count -eq 0 -and $result.provisioning.ok -and
        $result.provisioning.evidenceFile -ceq [IO.Path]::GetFileName($latestEvidence) -and
        $result.provisioning.summary.matched -eq 2
    )
    Assert-SafeOutput 'readback JSON omits runtime values' (Get-TestJson)
    Reset-TestResult
    Invoke-ProvisioningGuardScope $true $true 'testVault' {
        Invoke-ProvisioningLiveRollback $testPlan.planId $successJournal $false
    }
    Assert-Condition 'rollback dry run selects newest evidence without approval or connection' (
        $result.provisioning.evidenceFile -ceq [IO.Path]::GetFileName($latestEvidence) -and
        $connections -eq 0 -and $approvalCalls -eq 0
    )
    Reset-TestResult
    Invoke-ProvisioningGuardScope $true $true 'testVault' {
        Invoke-ProvisioningLiveRollback $testPlan.planId $successJournal $true
    }
    $latestDocument = [IO.File]::ReadAllText($latestEvidence) | ConvertFrom-Json -AsHashtable
    Assert-Condition 'rollback updates newest evidence and keeps the original mock recovery result' (
        $result.errors.Count -eq 0 -and $result.provisioning.ok -and $result.provisioning.summary.removed -eq 2 -and
        $result.provisioning.evidenceFile -ceq [IO.Path]::GetFileName($latestEvidence) -and
        $null -ne $latestDocument.after -and $latestDocument.comparison.different -eq 0
    )
    Assert-Condition 'rollback leaves the older evidence unchanged' ((Get-FileHash -LiteralPath $firstEvidence).Hash -ceq $firstHash)
    Assert-SafeOutput 'rollback JSON omits runtime values' (Get-TestJson)

    $missingPlan = New-RealPlannerPlan
    $missingJournal = Copy-TestValue $successJournal
    $missingJournal.planId = $missingPlan.planId
    foreach ($command in @('readback', 'rollback', 'rollback dry run')) {
        Reset-TestResult
        Assert-Code "$command refuses missing evidence for the exact plan" 'E_EVIDENCE_MISSING' {
            Invoke-ProvisioningGuardScope $true $true 'testVault' {
                if ($command -ceq 'readback') {
                    Invoke-ProvisioningLiveReadback $missingPlan.planId $missingJournal
                } else {
                    Invoke-ProvisioningLiveRollback $missingPlan.planId $missingJournal ($command -ceq 'rollback')
                }
            }
        }
        Assert-Condition "$command fails before approval or connection" ($connections -eq 0 -and $approvalCalls -eq 0)
    }
    $legacy = Join-Path $docsDirectory "d58-step7-evidence-$($missingPlan.planId).json"
    [void](Write-ProvisioningEvidenceFile $legacy @{})
    Assert-Condition 'legacy unsuffixed evidence remains eligible without renaming' (
        (Get-ProvisioningLatestEvidencePath $docsDirectory $missingPlan.planId) -ceq $legacy
    )

    $script:testPlan = New-RealPlannerPlan
    $script:state = @{ loginAccounts = @(); users = @(); userGroups = @() }
    $script:failUser = $true
    Reset-TestResult
    Invoke-ProvisioningGuardScope $true $true 'testVault' { Invoke-ApplyPlan $testPlan.planId $true }
    $partialJson = Get-TestJson
    $partial = $partialJson | ConvertFrom-Json -AsHashtable
    Assert-Condition 'partial failure summary counts only the created login' (
        -not $partial.ok -and $partial.summary.loginCreatedCount -eq 1 -and $partial.summary.vaultUserCreatedCount -eq 0 -and
        $partial.summary.status -ceq 'partial' -and
        $partial.summary.evidenceFile -ceq [IO.Path]::GetFileName([string]$savedJournal.evidencePath) -and
        $partial.provisioning.writtenCount -eq 1 -and @($partial.errors.code) -contains 'E_APPLY_FAILED'
    )
    Assert-SafeOutput 'partial failure JSON omits runtime values' $partialJson
    Assert-Condition 'production guard ends closed' (-not (Test-ProvisioningGuardOpen))
    Write-Output "PASS: D58 step 9a completed offline ($checks checks; temporary files only; real planner and mock adapters)."
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}
