param(
    [Parameter(Mandatory = $true)][string]$PlanId,
    [switch]$Rollback
)

# Human approval for one apply or rollback of one plan on testVault.
# Run by a person in an interactive pwsh 7 console; an AI or a redirected process cannot pass the console check.
# Writes local\approvals\<planId>.<apply|rollback>.json (single use, 15 minutes). No secrets are written.

$ErrorActionPreference = 'Stop'
$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'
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
    $output = & $Pwsh -NoProfile -File (Join-Path $PSScriptRoot $Script) @Arguments -Json
    try { return (($output -join "`n") | ConvertFrom-Json -AsHashtable) }
    catch { Stop-Approval 'E_API' "$Script returned no valid JSON." }
}

function Test-Target([string]$Name, [string]$Guid) {
    $parsed = [guid]::Empty
    return ($Name -ceq $ExpectedVaultName -and [guid]::TryParse($Guid, [ref]$parsed) -and $parsed -eq $ExpectedVaultGuid)
}

function Write-Counts([string]$Label, $Counts) {
    if ($null -eq $Counts) { return }
    Write-Output ("{0}: value lists={1}, object types={2}, properties={3}, classes={4}, workflows={5}, metadata version={6}" -f
        $Label, $Counts.valueLists, $Counts.objectTypes, $Counts.properties, $Counts.classes, $Counts.workflows, $Counts.metadataVersion)
}

if ($PSVersionTable.PSVersion.Major -lt 7) { Stop-Approval 'E_API' 'PowerShell 7 is required.' }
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
    vaultName = $ExpectedVaultName; vaultGuid = $ExpectedVaultGuid.ToString('B').ToUpperInvariant()
}

Write-Output "Approval request: $action of plan $id"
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
    if (-not (Test-Target ([string]$journal.vaultName) ([string]$journal.vaultGuid))) { Stop-Approval 'E_VAULT_NOT_ALLOWED' "The journal target must be $ExpectedVaultName with its GUID." }
    $approval.journalId = $id
    $approval.journalSha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($journalPath))).ToLowerInvariant()
    Write-Output "journal status: $($journal.status)"
    Write-Output 'journal entries by kind (rollback true, not yet removed):'
    @($journal.entries | Where-Object { $_.rollback -and -not ($_.Contains('removedAt') -and $_.removedAt) }) |
        Group-Object { [string]$_.kind } | Sort-Object Name | ForEach-Object { Write-Output ("  {0}: {1}" -f $_.Name, $_.Count) }
    Write-Output 'Rollback dry run (read-only)...'
    $dry = Invoke-BridgeJson 'bridge-apply.ps1' @('-Rollback', $id)
    if (-not $dry.ok) {
        foreach ($e in @($dry.errors)) { Write-Output ("error: {0}; {1}" -f $e.code, $e.message) }
        Stop-Approval 'E_NOT_APPROVED' 'The rollback dry run reported errors.'
    }
    Write-Output ("would remove: {0}" -f @($dry.items | Where-Object { $_.action -ceq 'delete' }).Count)
    Write-Output "journal sha256: $($approval.journalSha256)"
}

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
