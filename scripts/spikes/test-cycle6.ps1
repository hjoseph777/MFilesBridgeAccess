<#
 test-cycle6.ps1 - offline tests for cycle6.ps1 (no vault access, no writes outside a temp folder).
 Copies cycle6.ps1 into a temp repo layout next to a mock scripts\bridge-apply.ps1 that prints the
 real -Status -Json shape and returns scripted exit codes.

   pwsh -NoProfile -File scripts\spikes\test-cycle6.ps1
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$cycleSource = Join-Path $repoRoot 'cycle6.ps1'
if (-not (Test-Path -LiteralPath $cycleSource)) { $cycleSource = Join-Path $repoRoot 'scripts\cycle6.ps1' }
$pwshPath = [Environment]::ProcessPath
$planId = '2f7bf060-e055-40dd-9ca3-c7f01d7ef065'

$script:passCount = 0
$script:failCount = 0
function Assert-True([bool]$Condition, [string]$Name) {
    if ($Condition) { $script:passCount++; Write-Output "PASS $Name" }
    else { $script:failCount++; Write-Output "FAIL $Name" }
}

$mockScript = @'
param(
    [string]$PlanId,
    [string]$Rollback,
    [string]$Readback,
    [switch]$Status,
    [switch]$Apply,
    [string]$ApprovalFile,
    [switch]$Json
)
$root = Split-Path -Parent $PSScriptRoot
$statePath = Join-Path $root 'mock-state.json'
$state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
$logPath = Join-Path $root 'mock-calls.log'
$id = if ($PlanId) { $PlanId } elseif ($Rollback) { $Rollback } else { $Readback }
$journalPath = Join-Path $root ("local\applied\{0}.json" -f $id)
function Save-State { $state | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $statePath -Encoding ascii }
function Set-Journal([string]$Value) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $journalPath) | Out-Null
    (@{ planId = $id; status = $Value } | ConvertTo-Json) | Set-Content -LiteralPath $journalPath -Encoding ascii
}
if ($Status) {
    Add-Content -LiteralPath $logPath -Value 'status'
    if ($state.statusShape -eq 'flat') {
        $out = @{ command = 'status'; ok = $true; counts = @{ valueLists = 18 } }
    } else {
        $c = $state.counts
        $out = [ordered]@{ command = 'status'; ok = $true; bridgeVersion = '0.1.0'; vault = 'testVault'; dryRun = $true
            counts = @{ now = [ordered]@{ valueLists = $c[0]; objectTypes = $c[1]; properties = $c[2]; classes = $c[3]; workflows = $c[4]; metadataVersion = 212 } }
            countsCheck = $null; errors = @(); warnings = @() }
    }
    $out | ConvertTo-Json -Depth 10 -Compress
    exit 0
}
if ($PlanId -and -not $Apply) { Add-Content -LiteralPath $logPath -Value 'dry'; Write-Output 'mock: apply dry run'; exit [int]$state.exits.dry }
if ($PlanId -and $Apply) {
    Add-Content -LiteralPath $logPath -Value 'apply'
    Write-Output 'mock: apply'
    if ([int]$state.exits.apply -eq 0) { $state.counts = $state.afterApply; Save-State; Set-Journal 'complete' }
    exit [int]$state.exits.apply
}
if ($Readback) { Add-Content -LiteralPath $logPath -Value 'readback'; Write-Output 'mock: readback'; exit [int]$state.exits.readback }
if ($Rollback -and -not $Apply) {
    $journal = Get-Content -LiteralPath $journalPath -Raw | ConvertFrom-Json
    if ($journal.status -eq 'rolledBack') { Add-Content -LiteralPath $logPath -Value 'final'; Write-Output 'mock: final dry run'; exit [int]$state.exits.final }
    Add-Content -LiteralPath $logPath -Value 'rbdry'; Write-Output 'mock: rollback dry run'; exit [int]$state.exits.rbdry
}
if ($Rollback -and $Apply) {
    Add-Content -LiteralPath $logPath -Value 'rbapply'
    Write-Output 'mock: rollback'
    if ([int]$state.exits.rbapply -eq 0) { $state.counts = $state.afterRollback; Save-State; Set-Journal 'rolledBack' }
    exit [int]$state.exits.rbapply
}
exit 2
'@

function New-MockRepo([hashtable]$Options = @{}, [switch]$CycleInScripts) {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ('cycle6 test ' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path (Join-Path $dir 'scripts') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $dir 'local\plans') | Out-Null
    Set-Content -LiteralPath (Join-Path $dir 'scripts\bridge-apply.ps1') -Value $mockScript -Encoding ascii
    Set-Content -LiteralPath (Join-Path $dir "local\plans\$planId.json") -Value '{}' -Encoding ascii
    $state = [ordered]@{
        counts        = @(18, 7, 95, 7, 0)
        afterApply    = @(25, 12, 127, 12, 0)
        afterRollback = @(18, 7, 95, 7, 0)
        statusShape   = 'real'
        exits         = [ordered]@{ dry = 0; apply = 0; readback = 0; rbdry = 0; rbapply = 0; final = 0 }
    }
    foreach ($key in $Options.Keys) {
        if ($key -like 'exit.*') { $state.exits[$key.Substring(5)] = $Options[$key] } else { $state[$key] = $Options[$key] }
    }
    $state | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $dir 'mock-state.json') -Encoding ascii
    $cycleTarget = if ($CycleInScripts) { Join-Path $dir 'scripts\cycle6.ps1' } else { Join-Path $dir 'cycle6.ps1' }
    Copy-Item -LiteralPath $cycleSource -Destination $cycleTarget
    return [pscustomobject]@{ Dir = $dir; Cycle = $cycleTarget }
}

function Invoke-Cycle6($Repo, [string[]]$CycleArgs) {
    $output = & $pwshPath -NoProfile -File $Repo.Cycle @CycleArgs *>&1 | ForEach-Object { [string]$_ }
    $code = $LASTEXITCODE
    $logFile = Join-Path $Repo.Dir 'mock-calls.log'
    $calls = if (Test-Path -LiteralPath $logFile) { @(Get-Content -LiteralPath $logFile) } else { @() }
    return [pscustomobject]@{ Code = $code; Text = ($output -join "`n"); Calls = ($calls -join ',') }
}

$repos = [System.Collections.Generic.List[string]]::new()
try {
    # Status shape parse (function loaded from cycle6.ps1 by AST, nothing executed)
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($cycleSource, [ref]$null, [ref]$null)
    foreach ($name in @('Get-KeyList', 'ConvertFrom-StatusJson')) {
        $fn = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
        . ([scriptblock]::Create($fn.Extent.Text))
    }
    $real = '{"command":"status","ok":true,"bridgeVersion":"0.1.0","blueprintVersion":"","vault":"testVault","startedAt":"2026-11-13T13:43:38.1466245Z","planId":"","dryRun":true,"items":[],"readback":[],"observations":[],"counts":{"now":{"valueLists":18,"objectTypes":7,"properties":95,"classes":7,"workflows":0,"metadataVersion":212}},"rollbackRemoved":[],"rollbackRemaining":[],"countsCheck":null,"errors":[],"warnings":[],"auditFolder":""}'
    $parsed = ConvertFrom-StatusJson $real
    Assert-True ((($parsed.Counts -join '/') -eq '18/7/95/7/0') -and $parsed.Meta -eq 212) '1a status parse: real shape gives 18/7/95/7/0, metadata 212'
    $msg = ''; try { ConvertFrom-StatusJson '{"command":"status","ok":true,"counts":{"valueLists":18}}' | Out-Null } catch { $msg = $_.Exception.Message }
    Assert-True ($msg -like "*'counts.now' missing*Keys found under counts: valueLists*") '1b status parse: flat counts refused, keys listed'
    $msg = ''; try { ConvertFrom-StatusJson '{"command":"status","ok":true,"counts":{"now":{"valueLists":18,"objectTypes":7,"properties":95,"classes":7,"metadataVersion":212}}}' | Out-Null } catch { $msg = $_.Exception.Message }
    Assert-True ($msg -like "*'counts.now.workflows' missing*Keys found under counts.now: valueLists, objectTypes, properties, classes, metadataVersion*") '1c status parse: missing field named, keys listed'
    $msg = ''; try { ConvertFrom-StatusJson '{"command":"status","ok":true,"counts":{"now":{"ValueLists":18,"objectTypes":7,"properties":95,"classes":7,"workflows":0,"metadataVersion":212}}}' | Out-Null } catch { $msg = $_.Exception.Message }
    Assert-True ($msg -like "*'counts.now.valueLists' missing*") '1d status parse: no loose name matching (case differs)'
    $msg = ''; try { ConvertFrom-StatusJson '{"command":"status","ok":false,"counts":{"now":{}}}' | Out-Null } catch { $msg = $_.Exception.Message }
    Assert-True ($msg -like '*ok is not true*') '1e status parse: ok false refused'
    $msg = ''; try { ConvertFrom-StatusJson 'counts now: value lists=18' | Out-Null } catch { $msg = $_.Exception.Message }
    Assert-True ($msg -like '*not JSON*') '1f status parse: text output refused'
    $msg = ''; try { ConvertFrom-StatusJson '{"command":"status","ok":true,"counts":{"now":{"valueLists":"18","objectTypes":7,"properties":95,"classes":7,"workflows":0,"metadataVersion":212}}}' | Out-Null } catch { $msg = $_.Exception.Message }
    Assert-True ($msg -like '*not an integer*') '1g status parse: string count refused'

    # Plan ID validation
    $repo = New-MockRepo; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-PlanId', 'not-a-guid', '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 1 -and $r.Calls -eq '' -and $r.Text -like '*PlanId is not a GUID*') '2a plan ID not a GUID: exit 1, nothing run'
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-PlanId', '11111111-2222-3333-4444-555555555555', '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 1 -and $r.Calls -eq '' -and $r.Text -like '*Plan file not found*') '2b plan file missing: exit 1, nothing run'

    # Baseline mismatch
    $repo = New-MockRepo @{ counts = @(19, 7, 95, 7, 0) }; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 1 -and $r.Calls -eq 'status' -and $r.Text -like '*not at the baseline*') '3 baseline mismatch: stops, only status read'

    # Wrong status shape from the child
    $repo = New-MockRepo @{ statusShape = 'flat' }; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 1 -and $r.Calls -eq 'status' -and $r.Text -like '*Keys found under counts: valueLists*') '4 wrong status shape: stops with keys found'

    # Existing journal
    $repo = New-MockRepo; $repos.Add($repo.Dir)
    New-Item -ItemType Directory -Force -Path (Join-Path $repo.Dir 'local\applied') | Out-Null
    Set-Content -LiteralPath (Join-Path $repo.Dir "local\applied\$planId.json") -Value '{"status":"complete"}' -Encoding ascii
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 1 -and $r.Calls -eq '' -and $r.Text -like '*journal already exists*') '5 existing journal: stops, nothing run'

    # Dry run failure
    $repo = New-MockRepo @{ 'exit.dry' = 1 }; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 1 -and $r.Calls -eq 'status,dry' -and $r.Text -like '*Dry run failed*') '6 dry run failure: stops before apply'

    # Apply failure
    $repo = New-MockRepo @{ 'exit.apply' = 1 }; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 1 -and $r.Calls -eq 'status,dry,apply,status' -and $r.Text -like "*bridge-apply.ps1 -Rollback $planId*" -and $r.Text -like '*Apply did not finish cleanly*') '7 apply failure: stops, prints rollback dry run command'

    # Counts after apply differ
    $repo = New-MockRepo @{ afterApply = @(25, 12, 126, 12, 0) }; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 1 -and $r.Calls -eq 'status,dry,apply,status' -and $r.Text -like '*differ from the expected counts*') '8 counts after apply differ: stops before readback'

    # Readback failure
    $repo = New-MockRepo @{ 'exit.readback' = 1 }; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 1 -and $r.Calls -eq 'status,dry,apply,status,readback' -and $r.Text -like '*Readback reported a problem*') '9 readback failure: stops before rollback'

    # Rollback failure
    $repo = New-MockRepo @{ 'exit.rbapply' = 1 }; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 1 -and $r.Calls -eq 'status,dry,apply,status,readback,rbdry,rbapply,status' -and $r.Text -like '*Rollback did not finish cleanly*') '10 rollback failure: stops before final dry run'

    # Full pass
    $repo = New-MockRepo; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 0 -and $r.Calls -eq 'status,dry,apply,status,readback,rbdry,rbapply,status,final' -and $r.Text -like '*CYCLE PASSED*') '11 full pass: CYCLE PASSED, exit 0, seven steps in order'
    Assert-True ($r.Text -like '*mock: readback*' -and $r.Text -like '*mock: apply*') '11b child output reaches the console (captured and console steps)'
    $logs = @(Get-ChildItem -LiteralPath (Join-Path $repo.Dir 'local\cycle-logs') -File)
    $logText = if ($logs.Count -eq 1) { Get-Content -LiteralPath $logs[0].FullName -Raw } else { '' }
    Assert-True ($logText -like '*mock: readback*' -and $logText -like '*journal status: complete*' -and $logText -like '*CYCLE PASSED*') '11c transcript holds captured child output, journal status and summary'

    # Full pass with 8c expected counts
    $repo = New-MockRepo @{ afterApply = @(18, 7, 95, 7, 2) }; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8c', '-PlanId', $planId, '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 0 -and $r.Text -like '*CYCLE PASSED*') '12 full pass with 8c counts'

    # DryRunOnly
    $repo = New-MockRepo; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-DryRunOnly')
    Assert-True ($r.Code -eq 0 -and $r.Calls -eq 'status,dry' -and $r.Text -like '*DRY RUN ONLY PASSED*' -and $r.Text -notlike '*Pause*') '13 -DryRunOnly: status and dry run only, exit 0, no pause'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $repo.Dir 'local\applied'))) '13b -DryRunOnly: no journal written'
    $repo = New-MockRepo @{ 'exit.dry' = 1 }; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-DryRunOnly')
    Assert-True ($r.Code -eq 1 -and $r.Calls -eq 'status,dry') '13c -DryRunOnly with failing dry run: exit 1'

    # cycle6.ps1 placed in scripts\
    $repo = New-MockRepo -CycleInScripts; $repos.Add($repo.Dir)
    $r = Invoke-Cycle6 $repo @('-Cycle', '8bH', '-PauseSeconds', '0')
    Assert-True ($r.Code -eq 0 -and $r.Text -like '*CYCLE PASSED*') '14 cycle6.ps1 in scripts\ finds the repo root'
}
finally {
    foreach ($dir in $repos) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Output ("Totals: {0} passed, {1} failed" -f $script:passCount, $script:failCount)
if ($script:failCount -gt 0) { exit 1 }
Write-Output 'All cycle6 tests passed'
exit 0
