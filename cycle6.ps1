<#
 cycle6.ps1 - runs one live lifecycle cycle for a saved plan, in one call.
 Target: testVault only (the bridge enforces it). Nothing is automated away:
 bridge-apply.ps1 itself asks you to type testVault for the apply and for the rollback.

 Usage (pwsh 7, from the repo root; the file may sit in the repo root or in scripts\):
   pwsh -NoProfile -File .\cycle6.ps1 -Cycle 8bH -DryRunOnly   (first: read-only preview)
   pwsh -NoProfile -File .\cycle6.ps1 -Cycle 8bH               (full cycle)
 Cycles: 8bH, 8c, 8d. Optional: -PlanId <guid> to use a newer plan (for example after
 E_PLAN_STALE), -PauseSeconds <n> pause between steps (default 5).

 Full cycle: baseline check, 1 apply dry run, 2 apply, 3 readback, 4 rollback dry run,
 5 rollback apply, 6 final rollback dry run. It stops at the first failure and never
 rolls back by itself. -DryRunOnly runs only the baseline check and step 1 (no prompt,
 no write). A transcript is saved under local\cycle-logs\ (git-ignored).

 Steps 2 and 5 run with the console handed to bridge-apply.ps1 so its prompt is visible;
 their text is not in the transcript, but the counts and the journal status read after
 them are.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateSet('8bH', '8c', '8d')][string]$Cycle,
    [string]$PlanId,
    [ValidateRange(0, 120)][int]$PauseSeconds = 5,
    [switch]$DryRunOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    Write-Host 'cycle6.ps1 needs pwsh 7.' -ForegroundColor Red
    exit 1
}

$plans = @{
    '8bH' = '2f7bf060-e055-40dd-9ca3-c7f01d7ef065'
    '8c'  = 'a21895c2-c1e2-4e19-94fb-8241209695a9'
    '8d'  = 'a8070f77-048c-462a-ad1e-6881618d04df'
}
if (-not $PlanId) { $PlanId = $plans[$Cycle] }
if ($PlanId -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') {
    Write-Host "STOP: PlanId is not a GUID: $PlanId. Nothing was run." -ForegroundColor Red
    exit 1
}

# Works from the repo root or from scripts\ (finds scripts\bridge-apply.ps1 either way).
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'scripts\bridge-apply.ps1')) {
    $script:Root = $PSScriptRoot
} else {
    $script:Root = Split-Path -Parent $PSScriptRoot
}
$script:ApplyScript = Join-Path $script:Root 'scripts\bridge-apply.ps1'
$script:Pwsh = [Environment]::ProcessPath
if (-not (Test-Path -LiteralPath $script:ApplyScript)) {
    Write-Host "STOP: cannot find scripts\bridge-apply.ps1 under $script:Root. Nothing was run." -ForegroundColor Red
    exit 1
}
Set-Location -LiteralPath $script:Root

# Order: value lists, object types, properties, classes, workflows
$baseline = @(18, 7, 95, 7, 0)
$expectedAfterApply = @{
    '8bH' = @(25, 12, 127, 12, 0)
    '8c'  = @(18, 7, 95, 7, 2)
    '8d'  = @(25, 12, 127, 15, 2)
}
$fullRows = @('Baseline', '1 dry run', '2 apply', '3 readback', '4 rollback dry run', '5 rollback', '6 final dry run')
$dryRows = @('Baseline', '1 dry run')
$rollbackDryCommand = 'pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -Rollback ' + $PlanId
$planPath = Join-Path $script:Root ("local\plans\{0}.json" -f $PlanId)
$journalPath = Join-Path $script:Root ("local\applied\{0}.json" -f $PlanId)

$logDir = Join-Path $script:Root 'local\cycle-logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$mode = if ($DryRunOnly) { 'dryrun' } else { 'full' }
$logPath = Join-Path $logDir ("cycle-{0}-{1}-{2}.log" -f $Cycle, $mode, (Get-Date -Format 'yyyyMMdd-HHmmss'))

$summary = [System.Collections.Generic.List[object]]::new()
$script:failed = $false

function Add-Summary([string]$Step, [string]$Result, [string]$Detail) {
    $summary.Add([pscustomobject]@{ Step = $Step; Result = $Result; Detail = $Detail })
}

function Wait-Between([string]$Next) {
    if ($PauseSeconds -le 0) { return }
    Write-Host ''
    Write-Host ("Pause {0} s before: {1}" -f $PauseSeconds, $Next) -ForegroundColor DarkGray
    Start-Sleep -Seconds $PauseSeconds
}

function Get-KeyList($Object) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return '(not an object)' }
    $names = @($Object.PSObject.Properties.Name)
    if ($names.Count -eq 0) { return '(none)' }
    return ($names -join ', ')
}

# Reads exactly the shape printed by bridge-apply.ps1 -Status -Json:
# { command: "status", ok: true, counts: { now: { valueLists, objectTypes, properties, classes, workflows, metadataVersion } } }
function ConvertFrom-StatusJson([string]$Text) {
    try { $obj = $Text | ConvertFrom-Json -ErrorAction Stop }
    catch {
        $head = if ($Text.Length -gt 200) { $Text.Substring(0, 200) } else { $Text }
        throw "Status output is not JSON: $head"
    }
    if ($obj -isnot [System.Management.Automation.PSCustomObject]) { throw 'Status output is not a JSON object.' }
    $top = @($obj.PSObject.Properties.Name)
    foreach ($field in @('command', 'ok', 'counts')) {
        if ($top -cnotcontains $field) { throw ("Status JSON: field '$field' missing. Keys found: " + (Get-KeyList $obj)) }
    }
    if ($obj.command -cne 'status') { throw "Status JSON: command is '$($obj.command)', expected 'status'." }
    if ($obj.ok -ne $true) { throw 'Status JSON: ok is not true.' }
    $counts = $obj.counts
    if ($counts -isnot [System.Management.Automation.PSCustomObject] -or @($counts.PSObject.Properties.Name) -cnotcontains 'now') {
        throw ("Status JSON: field 'counts.now' missing. Keys found under counts: " + (Get-KeyList $counts))
    }
    $now = $counts.now
    $nowNames = @()
    if ($now -is [System.Management.Automation.PSCustomObject]) { $nowNames = @($now.PSObject.Properties.Name) }
    $values = @{}
    foreach ($field in @('valueLists', 'objectTypes', 'properties', 'classes', 'workflows', 'metadataVersion')) {
        if ($nowNames -cnotcontains $field) { throw ("Status JSON: field 'counts.now.$field' missing. Keys found under counts.now: " + (Get-KeyList $now)) }
        $value = $now.$field
        if ($value -isnot [long] -and $value -isnot [int]) { throw "Status JSON: counts.now.$field is not an integer: '$value'." }
        $values[$field] = [int]$value
    }
    return [pscustomobject]@{
        Counts = @($values['valueLists'], $values['objectTypes'], $values['properties'], $values['classes'], $values['workflows'])
        Meta   = $values['metadataVersion']
    }
}

function Get-VaultCounts {
    $raw = & $script:Pwsh -NoProfile -File $script:ApplyScript -Status -Json
    $code = $LASTEXITCODE
    $text = (@($raw) -join "`n").Trim()
    if ($code -ne 0) { throw "Status failed (exit $code): $text" }
    return (ConvertFrom-StatusJson $text)
}

function Format-Counts($Counts) {
    return ('{0} / {1} / {2} / {3} / {4}' -f $Counts[0], $Counts[1], $Counts[2], $Counts[3], $Counts[4])
}

function Test-Same($A, $B) {
    for ($i = 0; $i -lt 5; $i++) { if ([int]$A[$i] -ne [int]$B[$i]) { return $false } }
    return $true
}

function Get-JournalStatus {
    if (-not (Test-Path -LiteralPath $journalPath)) { return '(no journal)' }
    $journal = Get-Content -LiteralPath $journalPath -Raw | ConvertFrom-Json
    if (@($journal.PSObject.Properties.Name) -cnotcontains 'status') { return '(no status field)' }
    return [string]$journal.status
}

# Read-only steps: output streamed through the host so the transcript records it.
function Invoke-CapturedStep([string]$Title, [string[]]$StepArgs) {
    Write-Host ''
    Write-Host "=== $Title ===" -ForegroundColor Cyan
    & $script:Pwsh -NoProfile -File $script:ApplyScript @StepArgs 2>&1 | ForEach-Object { Write-Host ([string]$_) }
    return [int]$LASTEXITCODE
}

# Write steps: the child gets the console itself, so the Read-Host prompt is visible and
# typed input goes straight to bridge-apply.ps1. Nothing is typed for you.
function Invoke-ConsoleStep([string]$Title, [string[]]$StepArgs) {
    Write-Host ''
    Write-Host "=== $Title ===" -ForegroundColor Cyan
    Write-Host 'bridge-apply.ps1 will ask: Type testVault to confirm. Type testVault exactly and press Enter; anything else cancels with nothing written.' -ForegroundColor Yellow
    $argList = @('-NoProfile', '-File', ('"{0}"' -f $script:ApplyScript)) + $StepArgs
    $process = Start-Process -FilePath $script:Pwsh -ArgumentList $argList -NoNewWindow -Wait -PassThru
    return [int]$process.ExitCode
}

function Stop-Cycle([string]$Reason, [string]$Next) {
    Write-Host ''
    Write-Host "STOP: $Reason" -ForegroundColor Red
    if ($Next) { Write-Host $Next -ForegroundColor Yellow }
    Write-Host 'Do not run the same apply again. Send the console text and the log below to Claude.' -ForegroundColor Yellow
    Write-Host "Log: $logPath"
    $script:failed = $true
}

function Test-CyclePassed {
    $wanted = if ($DryRunOnly) { $dryRows } else { $fullRows }
    if ($script:failed -or $summary.Count -ne $wanted.Count) { return $false }
    for ($i = 0; $i -lt $wanted.Count; $i++) {
        if ($summary[$i].Step -cne $wanted[$i] -or $summary[$i].Result -cne 'PASS') { return $false }
    }
    return $true
}

function Invoke-Cycle {
    $modeText = if ($DryRunOnly) { 'DRY RUN ONLY (baseline and step 1; no prompt, no write)' } else { 'FULL CYCLE' }
    Write-Host "Cycle $Cycle, plan $PlanId, testVault, $modeText"

    # Preconditions: nothing has been run yet.
    if (-not (Test-Path -LiteralPath $planPath)) {
        Add-Summary 'Baseline' 'FAIL' 'plan file missing'
        Stop-Cycle "Plan file not found: local\plans\$PlanId.json." 'Nothing was run. Plan again and pass the new plan with -PlanId.'
        return
    }
    if (Test-Path -LiteralPath $journalPath) {
        Add-Summary 'Baseline' 'FAIL' ('journal exists, status ' + (Get-JournalStatus))
        Stop-Cycle "A journal already exists for this plan: local\applied\$PlanId.json." ("Nothing was run. Show Claude the rollback dry run first:`n$rollbackDryCommand")
        return
    }

    $start = Get-VaultCounts
    Write-Host ('Counts now: {0} (metadata version {1})' -f (Format-Counts $start.Counts), $start.Meta)
    if (-not (Test-Same $start.Counts $baseline)) {
        Add-Summary 'Baseline' 'FAIL' ((Format-Counts $start.Counts) + ' expected ' + (Format-Counts $baseline))
        Stop-Cycle ('Vault is not at the baseline ' + (Format-Counts $baseline) + '.') 'Nothing was run. Tell Claude before anything else.'
        return
    }
    Add-Summary 'Baseline' 'PASS' ('{0}, metadata {1}' -f (Format-Counts $start.Counts), $start.Meta)

    # 1 apply dry run
    $code = Invoke-CapturedStep '1 of 6: apply dry run' @('-PlanId', $PlanId)
    if ($code -ne 0) {
        Add-Summary '1 dry run' 'FAIL' "exit $code"
        Stop-Cycle 'Dry run failed.' 'Nothing was written. If it says E_PLAN_STALE, plan again and pass the new plan with -PlanId.'
        return
    }
    Add-Summary '1 dry run' 'PASS' 'exit 0'
    if ($DryRunOnly) { return }
    Wait-Between '2 of 6: apply (you will type testVault)'

    # 2 apply (typed confirmation inside bridge-apply.ps1)
    $code = Invoke-ConsoleStep '2 of 6: apply (type testVault when asked)' @('-PlanId', $PlanId, '-Apply')
    $afterApply = $null
    $statusError = ''
    try { $afterApply = Get-VaultCounts } catch { $statusError = $_.Exception.Message }
    $journalStatus = Get-JournalStatus
    $countsText = if ($null -ne $afterApply) { (Format-Counts $afterApply.Counts) + ', metadata ' + $afterApply.Meta } else { 'unavailable: ' + $statusError }
    Write-Host "Apply exit $code; counts after apply: $countsText; journal status: $journalStatus"
    if ($code -ne 0) {
        Add-Summary '2 apply' 'FAIL' "exit $code; counts $countsText; journal $journalStatus"
        Stop-Cycle 'Apply did not finish cleanly.' ("If local\applied\$PlanId.json exists, run the rollback dry run and show Claude the output first:`n$rollbackDryCommand")
        return
    }
    if ($null -eq $afterApply) {
        Add-Summary '2 apply' 'FAIL' "exit 0; counts $countsText"
        Stop-Cycle 'Apply returned exit 0 but the status call failed.' ("Run the rollback dry run and show Claude the output:`n$rollbackDryCommand")
        return
    }
    $expected = $expectedAfterApply[$Cycle]
    if (-not (Test-Same $afterApply.Counts $expected) -or $journalStatus -cne 'complete') {
        Add-Summary '2 apply' 'FAIL' ('counts ' + (Format-Counts $afterApply.Counts) + ' expected ' + (Format-Counts $expected) + "; journal $journalStatus")
        Stop-Cycle 'Counts after apply differ from the expected counts, or the journal is not complete.' ("Run the rollback dry run and show Claude the output:`n$rollbackDryCommand")
        return
    }
    Add-Summary '2 apply' 'PASS' ('counts ' + (Format-Counts $afterApply.Counts) + '; journal complete')
    Wait-Between '3 of 6: readback'

    # 3 readback
    $code = Invoke-CapturedStep '3 of 6: readback' @('-Readback', $PlanId)
    if ($code -ne 0) {
        Add-Summary '3 readback' 'FAIL' "exit $code"
        Stop-Cycle 'Readback reported a problem.' ("Run the rollback dry run and show Claude the output:`n$rollbackDryCommand")
        return
    }
    Add-Summary '3 readback' 'PASS' 'exit 0'
    Wait-Between '4 of 6: rollback dry run'

    # 4 rollback dry run
    $code = Invoke-CapturedStep '4 of 6: rollback dry run' @('-Rollback', $PlanId)
    if ($code -ne 0) {
        Add-Summary '4 rollback dry run' 'FAIL' "exit $code"
        Stop-Cycle 'Rollback dry run failed.' 'Nothing was removed.'
        return
    }
    Add-Summary '4 rollback dry run' 'PASS' 'exit 0'
    Wait-Between '5 of 6: rollback (you will type testVault)'

    # 5 rollback apply (typed confirmation inside bridge-apply.ps1)
    $code = Invoke-ConsoleStep '5 of 6: rollback (type testVault when asked)' @('-Rollback', $PlanId, '-Apply')
    $afterRollback = $null
    $statusError = ''
    try { $afterRollback = Get-VaultCounts } catch { $statusError = $_.Exception.Message }
    $journalStatus = Get-JournalStatus
    $countsText = if ($null -ne $afterRollback) { (Format-Counts $afterRollback.Counts) + ', metadata ' + $afterRollback.Meta } else { 'unavailable: ' + $statusError }
    Write-Host "Rollback exit $code; counts after rollback: $countsText; journal status: $journalStatus"
    if ($code -ne 0 -or $null -eq $afterRollback) {
        Add-Summary '5 rollback' 'FAIL' "exit $code; counts $countsText; journal $journalStatus"
        Stop-Cycle 'Rollback did not finish cleanly.' ("It continues from its journal. Show Claude the rollback dry run first:`n$rollbackDryCommand")
        return
    }
    if (-not (Test-Same $afterRollback.Counts $baseline) -or $journalStatus -cne 'rolledBack') {
        Add-Summary '5 rollback' 'FAIL' ('counts ' + (Format-Counts $afterRollback.Counts) + ' expected ' + (Format-Counts $baseline) + "; journal $journalStatus")
        Stop-Cycle 'Counts after rollback differ from the baseline, or the journal is not rolledBack.' ("Show Claude the rollback dry run:`n$rollbackDryCommand")
        return
    }
    Add-Summary '5 rollback' 'PASS' ('counts ' + (Format-Counts $afterRollback.Counts) + '; journal rolledBack')
    Wait-Between '6 of 6: final rollback dry run'

    # 6 final rollback dry run
    $code = Invoke-CapturedStep '6 of 6: final rollback dry run (nothing to remove)' @('-Rollback', $PlanId)
    if ($code -ne 0) {
        Add-Summary '6 final dry run' 'FAIL' "exit $code"
        Stop-Cycle 'Final dry run failed.' ''
        return
    }
    Add-Summary '6 final dry run' 'PASS' 'exit 0'
}

Start-Transcript -LiteralPath $logPath | Out-Null
try {
    Invoke-Cycle
}
catch {
    Write-Host ('ERROR: ' + $_.Exception.Message) -ForegroundColor Red
    Add-Summary 'Script' 'FAIL' $_.Exception.Message
    $script:failed = $true
}
finally {
    $passed = Test-CyclePassed
    Write-Host ''
    Write-Host "=== Summary: cycle $Cycle, plan $PlanId ===" -ForegroundColor Cyan
    $summary | Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Host
    if ($passed -and $DryRunOnly) {
        Write-Host 'DRY RUN ONLY PASSED. Nothing was written. Run the same command without -DryRunOnly for the full cycle.' -ForegroundColor Green
    } elseif ($passed) {
        Write-Host 'CYCLE PASSED. Vault is back at the baseline.' -ForegroundColor Green
    } else {
        Write-Host 'CYCLE DID NOT COMPLETE. See the STOP message above.' -ForegroundColor Red
    }
    Write-Host "Log: $logPath"
    try { Stop-Transcript | Out-Null } catch { }
}
if ($passed) { exit 0 }
exit 1
