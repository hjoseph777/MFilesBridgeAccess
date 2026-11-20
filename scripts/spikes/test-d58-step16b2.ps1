$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
# D58 step 16b2: completed evidence is never rewritten; legacy detached records without an ID are accepted
# only in their saved form. Offline only; synthetic records; temporary files outside the repository.
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-apply.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-recovery.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-disable.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-live.ps1')
$script:checks = 0
function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}
function Test-Throws([scriptblock]$Body) { try { & $Body; return $false } catch { return $true } }

$planId = '00000000-0000-0000-0000-0000000016b2'
$person = 'ZZ_SPIKE_Synthetic Person'
$legacyDetached = [ordered]@{ name = 'zq'; disabled = $true; association = $null; detached = $true }
$before = [ordered]@{
    vaultName = 'testVault'; vaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'
    counts = [ordered]@{ classes = 7 }; metadataVersion = 500
    users = @([ordered]@{ name = 'Existing Person'; disabled = $false }, $legacyDetached)
    loginAccounts = @([ordered]@{ fullName = 'Existing Person'; emailAddress = ''; licenseType = 'Named'; disabled = $false })
    userGroups = @()
}

# 1. Legacy acceptance is limited to the saved form.
$evidence = New-ProvisioningEvidence $before
$detached = @($evidence.users | Where-Object { $_['detached'] -eq $true })
Assert-Test 'saved detached record without id key is accepted and redacted' (
    $detached.Count -eq 1 -and $detached[0].name -ceq 'a detached vault user' -and -not $detached[0].Contains('id') -and
    -not ($evidence | ConvertTo-Json -Depth 20 -Compress).Contains('"zq"')
)
Assert-Test 'detached record with an invalid id is still refused' (
    Test-Throws { New-ProvisioningEvidence @{ users = @(@{ name = 'x'; detached = $true; association = $null; id = 0 }) } }
)
Assert-Test 'detached record without id and without association is still refused' (
    Test-Throws { New-ProvisioningEvidence @{ users = @(@{ name = 'x'; detached = $true }) } }
)
Assert-Test 'detached record without id and with a non-null association is still refused' (
    Test-Throws { New-ProvisioningEvidence @{ users = @(@{ name = 'x'; detached = $true; association = 'y' }) } }
)

# 2. Comparison of a legacy before with a live after (detached record now has an id).
$liveAfter = [ordered]@{} + $before
$liveAfter.users = @([ordered]@{ name = 'Existing Person'; disabled = $false },
    [ordered]@{ id = 4; name = 'zq'; disabled = $true; association = $null; detached = $true })
$comparison = Compare-ProvisioningEvidence $before $liveAfter
Assert-Test 'legacy before and live after with the same detached user match' ($comparison.different -eq 0)
$changed = [ordered]@{} + $liveAfter
$changed.users = @($liveAfter.users[0], ([ordered]@{} + $liveAfter.users[1]))
$changed.users[1].disabled = $false
Assert-Test 'a changed detached state is still reported as different' ((Compare-ProvisioningEvidence $before $changed).different -gt 0)
$extra = [ordered]@{} + $liveAfter
$extra.users = @($liveAfter.users) + @([ordered]@{ id = 9; name = 'other'; disabled = $true; association = $null; detached = $true })
Assert-Test 'an extra detached user is still reported as different' ((Compare-ProvisioningEvidence $before $extra).different -gt 0)

# 3. Completed evidence is never rewritten.
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('bridge-16b2-' + [guid]::NewGuid().ToString('N'))
if ($tempRoot.StartsWith($repoRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'Temporary folder must be outside the repository.' }
[void](New-Item -ItemType Directory -Path $tempRoot)
try {
    $first = (New-ProvisioningAttemptPaths $tempRoot $planId).evidence
    [void](Write-ProvisioningEvidenceFile $first $before)
    $applied = [ordered]@{} + $before
    $applied.users = @($before.users) + @([ordered]@{ name = $person; disabled = $false })
    $applied.loginAccounts = @($before.loginAccounts) + @([ordered]@{ fullName = $person; emailAddress = ''; licenseType = 'Named'; disabled = $false })
    $firstWrite = Write-ProvisioningEvidenceFile $first $null $applied
    Assert-Test 'first after-write still completes the same file in place' (
        $firstWrite.evidenceFile -ceq [IO.Path]::GetFileName($first) -and (Get-ChildItem $tempRoot).Count -eq 1
    )
    $hash = (Get-FileHash -LiteralPath $first).Hash
    $journal = @{ entries = @(
        @{ sequence = 1; kind = 'login'; action = 'create'; name = 'sp'; bridgeCreated = $true; priorAbsence = $true; rollbackOwned = $true
            rollbackStatus = 'deleted'; afterState = @{ fullName = $person } },
        @{ sequence = 2; kind = 'vaultUser'; action = 'create'; name = $person; bridgeCreated = $true; priorAbsence = $true; rollbackOwned = $true
            rollbackStatus = 'deleted'; afterState = @{ id = 701; loginName = 'sp' } }
    ) }
    Start-Sleep -Milliseconds 20
    $second = Write-ProvisioningEvidenceFile $first $null $liveAfter $journal
    Assert-Test 'completed evidence file is left byte-identical' ((Get-FileHash -LiteralPath $first).Hash -ceq $hash)
    Assert-Test 'a later rollback writes a new linked file with the original before' (
        $second.evidenceFile -cne [IO.Path]::GetFileName($first) -and
        $second.previousEvidenceFile -ceq [IO.Path]::GetFileName($first) -and (Get-ChildItem $tempRoot).Count -eq 2
    )
    Assert-Test 'the new file compares deleted owned accounts against the original baseline' (
        $second.comparison.different -eq 0 -and @($second.comparison.items | Where-Object status -CEQ 'deletedByBridge').Count -eq 2
    )
    Assert-Test 'the latest-evidence lookup now returns the new file' (
        [IO.Path]::GetFileName((Get-ProvisioningLatestEvidencePath $tempRoot $planId)) -ceq $second.evidenceFile
    )
    $saved = [IO.File]::ReadAllText((Join-Path $tempRoot $second.evidenceFile)) | ConvertFrom-Json -AsHashtable
    $original = [IO.File]::ReadAllText($first) | ConvertFrom-Json -AsHashtable
    $savedBefore = $saved.before | ConvertTo-Json -Depth 20 -Compress
    $originalBefore = $original.before | ConvertTo-Json -Depth 20 -Compress
    Assert-Test 'the new file keeps the before section unchanged' ($savedBefore -ceq $originalBefore)
    Assert-Test 'no ID is invented for the legacy detached record' (
        @($saved.before.users | Where-Object { $_.detached -eq $true -and $_.Contains('id') }).Count -eq 0 -and
        -not ([IO.File]::ReadAllText((Join-Path $tempRoot $second.evidenceFile))).Contains('"zq"')
    )
    $odd = Join-Path $tempRoot 'unexpected-name.json'
    [IO.File]::WriteAllText($odd, ('{"before":{},"after":{},"comparison":null}'))
    Assert-Test 'a completed file with an unexpected name is refused' (Test-Throws { Write-ProvisioningEvidenceFile $odd $null $liveAfter })
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}

Write-Output "D58 step 16b2: $checks checks passed. Offline only; synthetic records; temporary files outside the repository."
