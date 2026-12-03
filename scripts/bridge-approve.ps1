param(
    [Parameter(Mandatory = $true)][string]$PlanId,
    [switch]$Rollback,
    [switch]$OpenProvisioningGuard,
    [ValidateSet('FirstPass', 'PersonGroup')][string]$ProvisioningProfile = 'FirstPass',
    [switch]$DeleteOwnedAccounts
)

# Human approval for one apply or rollback of one plan on testVault.
# Run by a person in an interactive pwsh 7 console; an AI or a redirected process cannot pass the console check.
# Writes local\approvals\<planId>.<apply|rollback>.json (single use, 15 minutes). No secrets are written.

$ErrorActionPreference = 'Stop'
$ExpectedVaultName = 'testVault'
# The vault is found by name; the approval names the GUID recorded in the plan or journal,
# and bridge-apply.ps1 requires that GUID to be the connected vault.
$ApprovalMinutes = 15
$Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$PlanDirectory = Join-Path $Root 'local\plans'
$JournalDirectory = Join-Path $Root 'local\applied'
$ApprovalDirectory = Join-Path $Root 'local\approvals'
$Pwsh = Join-Path $PSHOME 'pwsh.exe'

function Stop-Approval([string]$Code, [string]$Message) {
    Write-Output "refused: $Code; $Message"
    Write-Output 'No approval file was written.'
    exit 1
}

function Invoke-BridgeJson([string]$Script, [string[]]$Arguments) {
    if ($Script -ceq 'bridge-apply.ps1' -and $Arguments -contains '-OpenProvisioningGuard') {
        # Keep the guard prompt in this console, without redirecting a child process's stdout.
        $deleteArgument = $Arguments.Count -gt 0 -and $Arguments[$Arguments.Count - 1] -ceq '-DeleteOwnedAccounts'
        $baseCount = if ($deleteArgument) { $Arguments.Count - 1 } else { $Arguments.Count }
        $personGroupArguments = $baseCount -eq 5 -and $Arguments[3] -ceq '-ProvisioningProfile' -and
            $Arguments[4] -ceq 'PersonGroup'
        if (($baseCount -ne 3 -and -not $personGroupArguments) -or $Arguments[0] -cne '-Rollback' -or
            $Arguments[2] -cne '-OpenProvisioningGuard') {
            Stop-Approval 'E_SCHEMA' 'Guarded approval requires -Rollback <planId> -OpenProvisioningGuard.'
        }
        $guardedParameters = @{
            Rollback = $Arguments[1]
            OpenProvisioningGuard = $true
            Json = $true
        }
        if ($personGroupArguments) { $guardedParameters.ProvisioningProfile = 'PersonGroup' }
        if ($deleteArgument) { $guardedParameters.DeleteOwnedAccounts = $true }
        $output = & (Join-Path $PSScriptRoot $Script) @guardedParameters
    } else {
        $output = & $Pwsh -NoProfile -File (Join-Path $PSScriptRoot $Script) @Arguments -Json
    }
    try { return (($output -join "`n") | ConvertFrom-Json -AsHashtable) }
    catch { Stop-Approval 'E_API' "$Script returned no valid JSON." }
}

function Test-Target([string]$Name, [string]$Guid) {
    $parsed = [guid]::Empty
    if (-not ($Name -ceq $ExpectedVaultName -and [guid]::TryParse($Guid, [ref]$parsed) -and $parsed -ne [guid]::Empty)) { return $false }
    $script:TargetVaultGuid = $parsed
    return $true
}

function Write-Counts([string]$Label, $Counts) {
    if ($null -eq $Counts) { return }
    Write-Output ("{0}: value lists={1}, object types={2}, properties={3}, classes={4}, workflows={5}, metadata version={6}" -f
        $Label, $Counts.valueLists, $Counts.objectTypes, $Counts.properties, $Counts.classes, $Counts.workflows, $Counts.metadataVersion)
}

if ($PSVersionTable.PSVersion.Major -lt 7) { Stop-Approval 'E_API' 'PowerShell 7 is required.' }
if ($ProvisioningProfile -ceq 'PersonGroup' -and -not $OpenProvisioningGuard) {
    Stop-Approval 'E_PROVISIONING_GUARD_REQUIRED' 'PersonGroup requires -OpenProvisioningGuard.'
}
if ($DeleteOwnedAccounts -and (-not $Rollback -or -not $OpenProvisioningGuard)) {
    Stop-Approval 'E_SCHEMA' '-DeleteOwnedAccounts is used only with -Rollback and -OpenProvisioningGuard (PRD D62).'
}
$nonInteractive = @([Environment]::GetCommandLineArgs() | Where-Object { $_ -ieq '-NonInteractive' -or $_ -ieq '-noni' }).Count -gt 0
if ([Console]::IsInputRedirected -or -not [Environment]::UserInteractive -or $nonInteractive) {
    Stop-Approval 'E_NOT_APPROVED' 'bridge-approve.ps1 must be run by a person in an interactive console.'
}
$planGuid = [guid]::Empty
if (-not [guid]::TryParse($PlanId, [ref]$planGuid)) { Stop-Approval 'E_SCHEMA' 'PlanId must be a GUID.' }
$id = $planGuid.ToString()
$action = if ($Rollback) { 'rollback' } else { 'apply' }
$planPath = Join-Path $PlanDirectory "$id.json"
$journalPath = Join-Path $JournalDirectory "$id.json"

$approval = [ordered]@{
    approvalId = [guid]::NewGuid().ToString(); planId = $id; action = $action
    vaultName = $ExpectedVaultName; vaultGuid = ''
}
if ($ProvisioningProfile -ceq 'PersonGroup') { $approval.provisioningProfile = 'PersonGroup' }
if ($DeleteOwnedAccounts) { $approval.rollbackOperation = 'deleteFirst' }

Write-Output "Approval request: $action of plan $id"
if ($DeleteOwnedAccounts) {
    Write-Output 'PRD D62 delete-first rollback: remove owned memberships, delete the owned vault user, then the owned login, validating after each step. Any failed condition or step disables that account instead.'
}
if ($ProvisioningProfile -ceq 'PersonGroup' -and -not $DeleteOwnedAccounts) {
    Write-Output 'PersonGroup profile: remove only the owned membership on rollback; retain the empty group; disable owned accounts. Never delete an account.'
} elseif ($ProvisioningProfile -ceq 'PersonGroup') {
    Write-Output 'PersonGroup profile: remove only the owned membership on rollback; retain the empty group; then delete-first for owned accounts.'
}
if ($action -ceq 'apply') {
    if (-not (Test-Path -LiteralPath $planPath -PathType Leaf)) { Stop-Approval 'E_PLAN_STALE' "Plan $id was not found in local\plans." }
    if (Test-Path -LiteralPath $journalPath) { Stop-Approval 'E_PLAN_STALE' 'This plan was already applied (journal exists). Make a fresh plan.' }
    $plan = Get-Content -LiteralPath $planPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    if ([string]$plan.planId -ine $id) { Stop-Approval 'E_PLAN_STALE' 'Plan ID does not match its filename.' }
    if (-not (Test-Target ([string]$plan.target.vaultName) ([string]$plan.target.vaultGuid))) { Stop-Approval 'E_VAULT_NOT_ALLOWED' "The plan target must be $ExpectedVaultName with its GUID." }
    if (-not [bool]$plan.designApproved) { Stop-Approval 'E_NOT_APPROVED' 'The blueprint design approval is not true.' }
    if ([int]$plan.summary.conflict -gt 0) { Stop-Approval 'E_DIFFERS' 'The plan has conflicts.' }
    Write-Output 'Checking that the plan still matches the vault (read-only)...'
    $verify = Invoke-BridgeJson 'bridge-plan.ps1' @('-Verify', $id)
    if (-not $verify.ok) {
        foreach ($e in @($verify.errors)) { Write-Output ("error: {0}; {1}" -f $e.code, $e.message) }
        Stop-Approval 'E_PLAN_STALE' 'The plan no longer matches the vault. Make a fresh plan.'
    }
    $approval.planFingerprint = [string]$plan.fingerprint
    Write-Output "blueprint: $($plan.blueprintPath)"
    Write-Output "plan created: $($plan.createdAt)"
    Write-Output ("summary: create={0}, reuse={1}, implicit={2}, conflict={3}" -f $plan.summary.create, $plan.summary.reuse, $plan.summary.implicit, $plan.summary.conflict)
    Write-Output 'items by kind and action:'
    @($plan.items) | Group-Object { "$($_.kind) $($_.action)" } | Sort-Object Name | ForEach-Object { Write-Output ("  {0}: {1}" -f $_.Name, $_.Count) }
    Write-Output "plan fingerprint: $($plan.fingerprint)"
    Write-Output "metadata version at plan time: $($plan.metadataVersion)"
} else {
    if (-not (Test-Path -LiteralPath $journalPath -PathType Leaf)) { Stop-Approval 'E_NOT_OURS' 'No journal for this plan; nothing to roll back.' }
    $journal = Get-Content -LiteralPath $journalPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    if ($journal.provisioningProfile -ceq 'PersonGroup' -and $ProvisioningProfile -cne 'PersonGroup') {
        Stop-Approval 'E_PROVISIONING_PROFILE_REQUIRED' 'This journal requires -ProvisioningProfile PersonGroup.'
    }
    if (-not (Test-Target ([string]$journal.vaultName) ([string]$journal.vaultGuid))) { Stop-Approval 'E_VAULT_NOT_ALLOWED' "The journal target must be $ExpectedVaultName with its GUID." }
    if (-not $OpenProvisioningGuard -and @($journal.entries | Where-Object { $_.kind -in @('login', 'vaultUser') }).Count -gt 0) {
        Stop-Approval 'E_PROVISIONING_GUARD_REQUIRED' 'Provisioning rollback approval requires -OpenProvisioningGuard. Run again with that switch and type testVault at the guard prompt.'
    }
    $approval.journalId = $id
    $approval.journalSha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($journalPath))).ToLowerInvariant()
    Write-Output "journal status: $($journal.status)"
    Write-Output 'journal entries by kind and rollbackOwned (not yet removed):'
    $pendingEntries = @(
        foreach ($entry in @($journal.entries)) {
            if ($entry.Contains('removedAt') -and $entry.removedAt) { continue }
            if ($entry.rollbackStatus -in @('deleted', 'alreadyDeleted', 'removed', 'retained')) { continue }
            if ($entry.rollbackStatus -in @('disabled', 'alreadyDisabled', 'disabledFallback') -and -not $DeleteOwnedAccounts) { continue }
            if ($entry.kind -notin @('login', 'vaultUser') -and -not $entry.rollback -and
                -not ($ProvisioningProfile -ceq 'PersonGroup' -and $entry.rollbackOwned -eq $true)) { continue }
            [pscustomobject]@{
                kind = [string]$entry.kind
                rollbackOwned = if ($entry.Contains('rollbackOwned')) { [bool]$entry.rollbackOwned } else { [bool]$entry.rollback }
            }
        }
    )
    $pendingEntries | Group-Object kind, rollbackOwned | Sort-Object Name | ForEach-Object {
        Write-Output ("  {0}: {1}; rollbackOwned={2}" -f $_.Group[0].kind, $_.Count, $_.Group[0].rollbackOwned)
    }
    Write-Output 'Rollback dry run (read-only)...'
    $dryArguments = @('-Rollback', $id)
    if ($OpenProvisioningGuard) { $dryArguments += '-OpenProvisioningGuard' }
    if ($ProvisioningProfile -ceq 'PersonGroup') { $dryArguments += @('-ProvisioningProfile', 'PersonGroup') }
    if ($DeleteOwnedAccounts) { $dryArguments += '-DeleteOwnedAccounts' }
    $dry = Invoke-BridgeJson 'bridge-apply.ps1' $dryArguments
    if (-not $dry.ok) {
        foreach ($e in @($dry.errors)) { Write-Output ("error: {0}; {1}" -f $e.code, $e.message) }
        Stop-Approval 'E_NOT_APPROVED' 'The rollback dry run reported errors.'
    }
    $wouldRemove = if ($dry.Contains('provisioning')) { [int]$dry.provisioning.entries } else {
        @($dry.items | Where-Object { $_.action -ceq 'delete' }).Count
    }
    if ($DeleteOwnedAccounts -and (-not $dry.Contains('provisioning') -or $dry.provisioning.deleteFirst -ne $true)) {
        Stop-Approval 'E_NOT_APPROVED' 'The rollback dry run did not confirm the delete-first operation.'
    }
    if ($DeleteOwnedAccounts) {
        if ($dry.provisioning.operation -ceq 'personGroup') {
            Write-Output ("would remove owned memberships: {0}; retain groups: {1}" -f
                $dry.provisioning.membershipsToRemove, $dry.provisioning.groupsToRetain)
        }
        Write-Output ("would delete owned accounts when every D62 condition holds: {0}; fallback: disable" -f
            $dry.provisioning.accountsToDelete)
    } elseif ($dry.Contains('provisioning') -and $dry.provisioning.operation -ceq 'personGroup') {
        Write-Output ("would remove owned memberships: {0}; retain groups: {1}; disable accounts: {2}" -f
            $dry.provisioning.membershipsToRemove, $dry.provisioning.groupsToRetain, $dry.provisioning.accountsToDisable)
    } elseif ($dry.Contains('provisioning') -and $dry.provisioning.operation -ceq 'disable') {
        Write-Output ("would disable: {0}" -f $wouldRemove)
    } else { Write-Output ("would remove: {0}" -f $wouldRemove) }
    Write-Output "journal sha256: $($approval.journalSha256)"
}

$approval.vaultGuid = $script:TargetVaultGuid.ToString('B').ToUpperInvariant()
$status = Invoke-BridgeJson 'bridge-apply.ps1' @('-Status')
if (-not $status.ok) { Stop-Approval 'E_CONNECT' 'Could not read the vault status.' }
Write-Output "vault: $ExpectedVaultName $($approval.vaultGuid)"
Write-Counts 'counts now' $status.counts.now

$typed = Read-Host "Type $ExpectedVaultName to approve this $action (valid $ApprovalMinutes minutes, single use)"
if ([string]$typed -cne $ExpectedVaultName) { Stop-Approval 'E_NOT_APPROVED' "Typed text did not match $ExpectedVaultName exactly." }

$now = [DateTime]::UtcNow
$approval.approvedBy = "$([Environment]::UserDomainName)\$([Environment]::UserName)"
$approval.approvedAt = $now.ToString('o')
$approval.expiresAt = $now.AddMinutes($ApprovalMinutes).ToString('o')
$approval.used = $false
[void](New-Item -ItemType Directory -Path $ApprovalDirectory -Force)
$path = Join-Path $ApprovalDirectory "$id.$action.json"
$temporary = "$path.$([guid]::NewGuid().ToString('N')).tmp"
[IO.File]::WriteAllText($temporary, ($approval | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
[IO.File]::Move($temporary, $path, $true)
Write-Output "approved: $path"
Write-Output "expires: $($approval.expiresAt)"
exit 0
