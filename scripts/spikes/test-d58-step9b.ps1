$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-apply.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-recovery.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-live.ps1')

# Reuse pure fixture builders without executing an existing test.
$tokens = $null
$parseErrors = $null
$helpers = [System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $PSScriptRoot 'test-d58-step9a.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw 'Fixture helpers have syntax errors.' }
foreach ($name in @('Read-TestAst', 'Get-TestAssignment', 'Copy-TestValue', 'New-RealPlannerPlan')) {
    $nodes = @($helpers.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
    }, $true))
    if ($nodes.Count -ne 1) { throw "Expected one fixture helper named $name." }
    . ([scriptblock]::Create($nodes[0].Extent.Text))
}
$plannerAst = Read-TestAst (Join-Path $repoRoot 'scripts\bridge-plan.ps1')
foreach ($name in @('Add-PeopleToProvision', 'Add-SecurityChanges', 'Get-Fingerprint')) {
    $nodes = @($plannerAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
    }, $true))
    if ($nodes.Count -ne 1) { throw "Expected one real planner function named $name." }
    . ([scriptblock]::Create($nodes[0].Extent.Text))
}
$securityNodes = @($plannerAst.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.IfStatementAst] -and
    $node.Clauses[0].Item1.Extent.Text -ceq '$hasSecurityChanges'
}, $true))
if ($securityNodes.Count -ne 1) { throw 'Expected one production security block.' }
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
$mainNodes = @($bridgeAst.EndBlock.Statements | Where-Object {
    $_ -is [System.Management.Automation.Language.TryStatementAst] -and $_.Extent.Text.Contains('$typedGuardVault')
})
if ($mainNodes.Count -ne 1) { throw 'Expected one production apply dispatcher.' }
$applyMainCode = [scriptblock]::Create($mainNodes[0].Extent.Text)
$finish = @($bridgeAst.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Finish-Result'
}, $true))[0]
$jsonCode = [scriptblock]::Create(($finish.Body.EndBlock.Statements[0..1].Extent.Text -join "`n"))
$approveAst = Read-TestAst (Join-Path $repoRoot 'scripts\bridge-approve.ps1')
$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
$ApprovalMinutes = 15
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

function Assert-Safe([string]$Label, [string]$Text) {
    if ($Text -match ('(?<![A-Za-z0-9])' + [regex]::Escape($script:identifier) + '(?![A-Za-z0-9])')) {
        throw "FAIL: $Label"
    }
    Assert-Condition $Label $true
}

function Write-SafeFixture([string]$Path, $Value) {
    $json = ConvertTo-Json -InputObject $Value -Depth 100
    $json = [regex]::Replace($json, [regex]::Escape($script:identifier), '{{ZZ_SPIKE_RUNTIME_LOGIN}}',
        [Text.RegularExpressions.RegexOptions]::IgnoreCase)
    [IO.File]::WriteAllText($Path, $json, [Text.UTF8Encoding]::new($false))
}

# Keep real plan and journal identities in memory. Persist redacted storage fixtures only.
function Get-Content {
    param([string]$LiteralPath, [switch]$Raw, [string]$Encoding)
    if ($LiteralPath -ceq $script:planFile) { return (ConvertTo-Json -InputObject $script:memoryPlan -Depth 100) }
    if ($LiteralPath -ceq $script:journalFile) { return (ConvertTo-Json -InputObject $script:memoryJournal -Depth 100) }
    Microsoft.PowerShell.Management\Get-Content @PSBoundParameters
}
function Save-Journal($Journal) {
    $script:memoryJournal = $Journal
    Write-SafeFixture $script:journalFile $Journal
    return $script:journalFile
}
function Read-Host([string]$Prompt) {
    $script:prompts.Add($Prompt)
    if ($Prompt -like 'Type testVault to approve*') { return $script:approvalText }
    if ($Prompt -like 'Type testVault to open*') { return $script:guardText }
    return 'yes'
}
function Test-ConsoleAvailable { return $script:interactive }
function Test-ProvisioningInteractiveConsole { return $script:interactive }
function Invoke-PlanVerify([string]$Id) { return @{ ok = $true; errors = @() } }
function Connect-BridgeVault {
    $script:connections++
    return @{ Server = $null; Vault = $testVault }
}
function New-ProvisioningMFilesAdapter($Server, $Vault) { return @{} }
function Get-Counts($Vault) {
    return @{ valueLists = 18; objectTypes = 7; properties = 95; classes = 7; workflows = 0; metadataVersion = 487 }
}
function New-ProvisioningApplyAdapter($RealAdapter, $Fields, [string]$AssemblyPath) {
    return @{
        GetSnapshot = { if ($script:missingSnapshot) { return $null }; return $script:state }
        AddLoginAccount = {
            param($Payload, $Password)
            $script:state.loginAccounts = @(@{ name = $Payload.plannedIdentifier; fullName = $Payload.fullName })
        }
        AddUserAccount = {
            param($Payload)
            $script:state.users = @(@{ id = 701; name = $Payload.plannedName; loginName = $Payload.LoginName })
            return @{ ID = 701 }
        }
        GetLoginAccountOfUser = { param($Id) return @{ AccountName = $script:identifier } }
    }
}
function New-ProvisioningRecoveryAdapter($RealAdapter) {
    return @{
        GetLoginAccounts = { $script:state.loginAccounts | ForEach-Object { @{ AccountName = $_.name; FullName = $_.fullName } } }
        GetUserAccounts = { $script:state.users | ForEach-Object { @{ ID = $_.id; LoginName = $_.loginName } } }
        GetUserGroupList = { return @() }
        GetUserGroupAdmin = { throw 'ZZ_SPIKE unexpected group operation' }
        GetLoginAccountOfUser = { param($Id) return @{ AccountName = $script:identifier } }
        GetUserDependencies = {
            if ($script:inUse) { return @{ known = $false } }
            return @{ known = $true; objects = @(); createdObjects = @(); memberships = @(); references = @() }
        }
        GetGroupDependencies = { throw 'ZZ_SPIKE unexpected group dependency operation' }
        GetLoginDependencies = {
            if ($script:inUse) { return @{ known = $false } }
            return @{ known = $true; otherVaultUsers = @(); otherVaults = @(); references = @() }
        }
        RemoveUserAccount = { param($Id) $script:removals.Add('vaultUser'); $script:state.users = @() }
        RemoveLoginAccount = { param($Name) $script:removals.Add('login'); $script:state.loginAccounts = @() }
    }
}

function Invoke-TestApplyCommand {
    param([string]$PlanId, [string]$Rollback, [string]$Readback, [switch]$Status,
        [switch]$Apply, [string]$ApprovalFile, [switch]$OpenProvisioningGuard)
    . $applyResultCode
    . $applyMainCode
    $Json = $true
    $script:lastCommand = $result
    . $jsonCode
}

function Invoke-TestApproval([switch]$ForRollback, [switch]$Open) {
    $PlanId = [string]$script:memoryPlan.planId
    [switch]$Rollback = $ForRollback
    [switch]$OpenProvisioningGuard = $Open
    # Execute every approval statement; replace only external transport and console input boundaries.
    foreach ($node in $approveAst.EndBlock.Statements | Where-Object {
        $_ -is [System.Management.Automation.Language.FunctionDefinitionAst]
    }) {
        $text = $node.Extent.Text.Replace('exit 1', "throw [OperationCanceledException]::new('ZZ_SPIKE_APPROVAL_EXIT')")
        if ($node.Name -ceq 'Invoke-BridgeJson') {
            $text = $text.Replace(
                '& $Pwsh -NoProfile -File (Join-Path $PSScriptRoot $Script) @Arguments -Json',
                'Invoke-TestBridgeCommand $Script $Arguments').Replace(
                '& (Join-Path $PSScriptRoot $Script) @guardedParameters',
                'Invoke-TestBridgeCommand $Script $Arguments -InProcess')
            if ($text.Contains('& ')) { throw 'ZZ_SPIKE unmocked command transport' }
        }
        . ([scriptblock]::Create($text))
    }
    function Invoke-TestBridgeCommand([string]$Script, [string[]]$Arguments, [switch]$InProcess) {
        $script:transport.Add("$Script $($Arguments -join ' ')")
        if ($Script -ceq 'bridge-plan.ps1') { return (ConvertTo-Json -InputObject @{ ok = $true; errors = @() }) }
        if ($Script -cne 'bridge-apply.ps1') { throw 'ZZ_SPIKE unexpected command' }
        if ($Arguments -contains '-OpenProvisioningGuard') {
            $script:guardDispatch = $InProcess.IsPresent
            if (-not $InProcess) { throw 'ZZ_SPIKE guard command must retain the current console' }
        }
        $parameters = @{}
        for ($i = 0; $i -lt $Arguments.Count; $i++) {
            switch -CaseSensitive ($Arguments[$i]) {
                '-Rollback' { $parameters.Rollback = $Arguments[++$i] }
                '-OpenProvisioningGuard' { $parameters.OpenProvisioningGuard = $true }
                '-Status' { $parameters.Status = $true }
                default { throw 'ZZ_SPIKE unexpected command argument' }
            }
        }
        return (Invoke-TestApplyCommand @parameters)
    }
    $script:approvalExit = 0
    try {
        foreach ($node in $approveAst.EndBlock.Statements | Where-Object {
            $_ -isnot [System.Management.Automation.Language.FunctionDefinitionAst]
        }) {
            if ($node -is [System.Management.Automation.Language.ExitStatementAst]) { break }
            $text = $node.Extent.Text.Replace('$PSScriptRoot', '$script:commandRoot').
                Replace('[Console]::IsInputRedirected', '(-not $script:interactive)').
                Replace('[Environment]::UserInteractive', '$script:interactive')
            . ([scriptblock]::Create($text))
        }
    } catch [OperationCanceledException] {
        if ($_.Exception.Message -cne 'ZZ_SPIKE_APPROVAL_EXIT') { throw }
        $script:approvalExit = 1
    }
}

function New-RollbackApproval {
    $script:transport.Clear()
    $script:prompts.Clear()
    $output = @(Invoke-TestApproval -ForRollback -Open) -join "`n"
    Assert-Condition 'guarded rollback approval completes end to end' ($script:approvalExit -eq 0)
    Assert-Condition 'dry run receives the deliberate guard switch' (
        @($script:transport | Where-Object { $_ -like 'bridge-apply.ps1 -Rollback * -OpenProvisioningGuard' }).Count -eq 1
    )
    Assert-Condition 'real transport dispatch keeps the guarded command in the current console' $script:guardDispatch
    Assert-Condition 'guard prompt and separate approval prompt both run' (
        @($script:prompts | Where-Object { $_ -like 'Type testVault to open*' }).Count -eq 1 -and
        @($script:prompts | Where-Object { $_ -like 'Type testVault to approve*' }).Count -eq 1
    )
    Assert-Safe 'rollback approval output omits runtime values' $output
    return $output
}

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) "ZZ_SPIKE_D58_STEP9B_$([guid]::NewGuid().ToString('N'))"
$script:commandRoot = Join-Path $tempRoot 'scripts'
$PlanDirectory = Join-Path $tempRoot 'local\plans'
$JournalDirectory = Join-Path $tempRoot 'local\applied'
$ApprovalDirectory = Join-Path $tempRoot 'local\approvals'
$docsDirectory = Join-Path $tempRoot 'docs'
foreach ($directory in @($PlanDirectory, $JournalDirectory, $ApprovalDirectory, $docsDirectory)) {
    [void][IO.Directory]::CreateDirectory($directory)
}
try {
    $script:interactive = $true
    $script:approvalText = 'testVault'
    $script:guardText = 'testVault'
    $script:missingSnapshot = $false
    $script:inUse = $false
    $script:connections = 0
    $script:transport = [System.Collections.Generic.List[string]]::new()
    $script:prompts = [System.Collections.Generic.List[string]]::new()
    $script:removals = [System.Collections.Generic.List[string]]::new()
    $script:state = @{ loginAccounts = @(); users = @(); userGroups = @() }
    $script:memoryPlan = New-RealPlannerPlan
    $id = [string]$memoryPlan.planId
    $script:identifier = [string]$memoryPlan.securityChanges.items[0].loginName
    $script:planFile = Join-Path $PlanDirectory "$id.json"
    $script:journalFile = Join-Path $JournalDirectory "$id.json"
    Write-SafeFixture $planFile $memoryPlan
    $applyApprovalPath = Join-Path $ApprovalDirectory "$id.apply.json"
    $rollbackApprovalPath = Join-Path $ApprovalDirectory "$id.rollback.json"

    $output = @(Invoke-TestApproval) -join "`n"
    Assert-Condition 'apply approval needs no provisioning guard because it has no guarded dry run' (
        $approvalExit -eq 0 -and [IO.File]::Exists($applyApprovalPath) -and
        @($transport | Where-Object { $_ -like '*-Rollback*' -or $_ -like '*-OpenProvisioningGuard*' }).Count -eq 0
    )
    Assert-Safe 'apply approval output omits runtime values' $output
    $applyJson = Invoke-TestApplyCommand -PlanId $id -Apply -ApprovalFile $applyApprovalPath -OpenProvisioningGuard
    $applyResult = $applyJson | ConvertFrom-Json -AsHashtable
    Assert-Condition 'real apply engine produces the journal from the real-planner plan' (
        $applyResult.ok -and $memoryJournal.entries.Count -eq 2 -and $applyResult.provisioning.writtenCount -eq 2
    )
    Assert-Safe 'apply JSON omits runtime values' $applyJson
    $originalJournal = Copy-TestValue $memoryJournal
    $originalState = Copy-TestValue $state
    $originalBytes = [IO.File]::ReadAllBytes($journalFile)
    $evidencePath = [string]$memoryJournal.evidencePath
    $beforeEvidence = [IO.File]::ReadAllBytes($evidencePath)

    $script:transport.Clear()
    $output = @(Invoke-TestApproval -ForRollback) -join "`n"
    Assert-Condition 'missing switch refuses early with the named error' (
        $approvalExit -eq 1 -and $output.Contains('E_PROVISIONING_GUARD_REQUIRED') -and
        $output.Contains('-OpenProvisioningGuard') -and $transport.Count -eq 0 -and
        -not [IO.File]::Exists($rollbackApprovalPath)
    )
    $closed = Invoke-TestApplyCommand -Rollback $id | ConvertFrom-Json -AsHashtable
    Assert-Condition 'direct rollback still refuses without opening the shared guard' (
        -not $closed.ok -and @($closed.errors.code) -contains 'E_USER_PROVISIONING_ROLLBACK_GUARD_CLOSED'
    )
    $script:interactive = $false
    $output = @(Invoke-TestApproval -ForRollback -Open) -join "`n"
    Assert-Condition 'approval still requires an interactive console' (
        $approvalExit -eq 1 -and $output.Contains('E_NOT_APPROVED') -and -not [IO.File]::Exists($rollbackApprovalPath)
    )
    $script:interactive = $true
    $script:guardText = 'ZZ_SPIKE_wrong'
    $output = @(Invoke-TestApproval -ForRollback -Open) -join "`n"
    Assert-Condition 'wrong typed guard answer refuses approval without a file' (
        $approvalExit -eq 1 -and $output.Contains('E_VAULT_NOT_ALLOWED') -and -not [IO.File]::Exists($rollbackApprovalPath)
    )
    $script:guardText = 'testVault'
    $script:approvalText = 'ZZ_SPIKE_wrong'
    $output = @(Invoke-TestApproval -ForRollback -Open) -join "`n"
    Assert-Condition 'separate typed approval answer remains required' (
        $approvalExit -eq 1 -and $output.Contains('Typed text did not match') -and -not [IO.File]::Exists($rollbackApprovalPath)
    )
    $script:approvalText = 'testVault'
    $output = @(New-RollbackApproval) -join "`n"
    Assert-Condition 'listing includes both provisioning kinds and rollback ownership' (
        $output -match 'login: 1; rollbackOwned=True' -and
        $output -match 'vaultUser: 1; rollbackOwned=True' -and $output.Contains('would remove: 2')
    )
    $approval = [IO.File]::ReadAllText($rollbackApprovalPath) | ConvertFrom-Json -AsHashtable
    Assert-Condition 'real approval binds the journal and keeps the 15 minute lifetime' (
        $approval.journalSha256 -ceq (Get-JournalSha256 $id) -and $approval.used -eq $false -and
        ((Get-ApprovalTime $approval.expiresAt) - (Get-ApprovalTime $approval.approvedAt)).TotalMinutes -eq 15
    )
    Assert-Condition 'one rollback approval file is written' (
        @(Get-ChildItem -LiteralPath $ApprovalDirectory -Filter "$id.rollback.json" -File).Count -eq 1
    )
    $rollbackJson = Invoke-TestApplyCommand -Rollback $id -Apply -ApprovalFile $rollbackApprovalPath -OpenProvisioningGuard
    $rollbackResult = $rollbackJson | ConvertFrom-Json -AsHashtable
    Assert-Condition 'approved rollback removes vault user before login' (
        $rollbackResult.ok -and ($removals -join ',') -ceq 'vaultUser,login' -and $memoryJournal.status -ceq 'rolledBack'
    )
    Assert-Condition 'journal records removed entries and their removal times' (
        @($memoryJournal.entries | Where-Object { $_.status -ceq 'removed' -and $_.removedAt -and $_.rollbackStatus -ceq 'removed' }).Count -eq 2
    )
    $document = [IO.File]::ReadAllText($evidencePath) | ConvertFrom-Json -AsHashtable
    Assert-Condition 'rollback writes before and after counts, users and logins plus the comparison' (
        $null -ne $document.after -and $document.comparison.different -eq 0 -and
        $document.before.users.Count -eq 0 -and $document.after.users.Count -eq 0 -and
        $document.before.loginAccounts.Count -eq 0 -and $document.after.loginAccounts.Count -eq 0 -and
        $document.before.counts.properties -eq $document.after.counts.properties
    )
    Assert-Safe 'rollback JSON omits runtime values' $rollbackJson
    $status = Invoke-TestApplyCommand -Status | ConvertFrom-Json -AsHashtable
    Assert-Condition 'final status matches the original mock metadata counts' (
        $status.ok -and $status.counts.now.properties -eq 95 -and $state.users.Count -eq 0 -and $state.loginAccounts.Count -eq 0
    )
    $output = @(Invoke-TestApproval -ForRollback -Open) -join "`n"
    Assert-Condition 'removed entries are not listed or counted as pending' (
        $approvalExit -eq 0 -and $output.Contains('would remove: 0') -and $output -notmatch '  (login|vaultUser):'
    )

    foreach ($case in @('single use', 'expired', 'checksum', 'in use', 'not owned', 'already absent', 'snapshot missing')) {
        $script:memoryJournal = Copy-TestValue $originalJournal
        $script:state = Copy-TestValue $originalState
        [IO.File]::WriteAllBytes($journalFile, $originalBytes)
        [IO.File]::WriteAllBytes($evidencePath, $beforeEvidence)
        $script:removals.Clear()
        $script:inUse = $case -ceq 'in use'
        $script:missingSnapshot = $false
        if ($case -ceq 'not owned') {
            $memoryJournal.entries[1].rollbackOwned = $false
            Write-SafeFixture $journalFile $memoryJournal
        }
        $approvalOutput = @(New-RollbackApproval) -join "`n"
        if ($case -ceq 'not owned') {
            Assert-Condition 'listing reports false ownership and the dry run counts only owned entries' (
                $approvalOutput.Contains('vaultUser: 1; rollbackOwned=False') -and $approvalOutput.Contains('would remove: 1')
            )
        }
        if ($case -ceq 'expired') {
            $approval = [IO.File]::ReadAllText($rollbackApprovalPath) | ConvertFrom-Json -AsHashtable
            $approval.approvedAt = [DateTime]::UtcNow.AddMinutes(-20).ToString('o')
            $approval.expiresAt = [DateTime]::UtcNow.AddMinutes(-5).ToString('o')
            Write-JsonAtomic $rollbackApprovalPath $approval
        }
        if ($case -ceq 'checksum') { [IO.File]::AppendAllText($journalFile, "`n") }
        if ($case -ceq 'already absent') { $script:state = @{ loginAccounts = @(); users = @(); userGroups = @() } }
        if ($case -ceq 'snapshot missing') { $script:missingSnapshot = $true }
        $json = Invoke-TestApplyCommand -Rollback $id -Apply -ApprovalFile $rollbackApprovalPath -OpenProvisioningGuard
        $check = $json | ConvertFrom-Json -AsHashtable
        switch -CaseSensitive ($case) {
            'single use' {
                $script:memoryJournal = Copy-TestValue $originalJournal
                [IO.File]::WriteAllBytes($journalFile, $originalBytes)
                $script:removals.Clear()
                $second = Invoke-TestApplyCommand -Rollback $id -Apply -ApprovalFile $rollbackApprovalPath -OpenProvisioningGuard |
                    ConvertFrom-Json -AsHashtable
                Assert-Condition 'second use refuses the consumed approval without removal' (
                    -not $second.ok -and @($second.errors.code) -contains 'E_NOT_APPROVED' -and
                    ($second.errors.message -join ' ').Contains('already used') -and $removals.Count -eq 0
                )
            }
            'expired' {
                Assert-Condition 'expired approval is refused before removal' (
                    -not $check.ok -and @($check.errors.code) -contains 'E_NOT_APPROVED' -and
                    ($check.errors.message -join ' ').Contains('expired') -and $removals.Count -eq 0
                )
            }
            'checksum' {
                Assert-Condition 'changed journal checksum refuses before removal' (
                    -not $check.ok -and @($check.errors.code) -contains 'E_NOT_APPROVED' -and $removals.Count -eq 0
                )
            }
            'in use' {
                $comparison = [IO.File]::ReadAllText($evidencePath) | ConvertFrom-Json -AsHashtable
                Assert-Condition 'unknown dependencies keep both objects with E_IN_USE and record the difference' (
                    -not $check.ok -and @($check.errors.code) -contains 'E_IN_USE' -and $removals.Count -eq 0 -and
                    @($memoryJournal.entries | Where-Object { $_.Contains('removedAt') }).Count -eq 0 -and
                    $comparison.after.users.Count -eq 1 -and $comparison.after.loginAccounts.Count -eq 1 -and
                    $comparison.comparison.different -gt 0
                )
            }
            'not owned' {
                Assert-Condition 'rollback still preserves an entry it does not own' (
                    -not $check.ok -and @($check.errors.code) -contains 'E_IN_USE' -and
                    $removals.Count -eq 0 -and $state.users.Count -eq 1
                )
            }
            'already absent' {
                Assert-Condition 'already absent entries return warnings and are marked removed' (
                    $check.ok -and @($check.warnings.code) -contains 'W_ALREADY_ABSENT' -and $removals.Count -eq 0 -and
                    @($memoryJournal.entries | Where-Object { $_.removedAt -and $_.rollbackStatus -ceq 'alreadyAbsent' }).Count -eq 2
                )
            }
            'snapshot missing' {
                Assert-Condition 'missing final snapshot reports evidence failure instead of a false comparison' (
                    -not $check.ok -and @($check.errors.code) -contains 'E_EVIDENCE_WRITE'
                )
            }
        }
        Assert-Safe "$case output omits runtime values" $json
    }
    foreach ($file in Get-ChildItem -LiteralPath $tempRoot -File -Recurse) {
        Assert-Safe 'temporary storage contains no runtime identifier or temporary value' ([IO.File]::ReadAllText($file.FullName))
    }
    Assert-Condition 'production guard ends closed' (-not (Test-ProvisioningGuardOpen))
    Write-Output "PASS: D58 step 9b completed offline ($checks checks; real control flow; temporary approvals; mock console, storage and vault)."
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}
