<#
 Offline test for spike-d58-step15b-stageA-send.ps1. No vault or server connection.
 Loads the helper functions only (dot-source) and checks recipient resolution, vault guard,
 typed confirmation and the run record fields.
 Usage: pwsh -NoProfile -File .\scripts\spikes\test-d58-step15b-stageA.ps1
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'spike-d58-step15b-stageA-send.ps1')

$script:failed = 0
function Assert-Condition([string]$Name, [bool]$Condition) {
    if ($Condition) { Write-Output "PASS $Name" } else { Write-Output "FAIL $Name"; $script:failed++ }
}
function New-Pair([int]$Key, [string]$Name) { [pscustomobject]@{ Key = $Key; Name = $Name } }

$users = @((New-Pair 16 'ZZ_SPIKE_Alpha'), (New-Pair 17 'ZZ_SPIKE_Beta'), (New-Pair 18 'zz_spike_twin'), (New-Pair 19 'ZZ_SPIKE_Twin'))

$r = Resolve-StageARecipient $users 'ZZ_SPIKE_Alpha'
Assert-Condition 'exact name resolves to one user ID' ($r.ok -and $r.userId -eq 16)
$r = Resolve-StageARecipient $users '  zz_spike_beta '
Assert-Condition 'name match ignores case and outer spaces' ($r.ok -and $r.userId -eq 17)
$r = Resolve-StageARecipient $users 'ZZ_SPIKE_Missing'
Assert-Condition 'unknown name is refused (E_MEMBER_NOT_FOUND)' (-not $r.ok -and $r.code -ceq 'E_MEMBER_NOT_FOUND')
$r = Resolve-StageARecipient $users 'ZZ_SPIKE_Twin'
Assert-Condition 'ambiguous name is refused (E_USER_AMBIGUOUS)' (-not $r.ok -and $r.code -ceq 'E_USER_AMBIGUOUS')
$r = Resolve-StageARecipient $users '   '
Assert-Condition 'empty name is refused (E_INPUT)' (-not $r.ok -and $r.code -ceq 'E_INPUT')
$r = Resolve-StageARecipient $users '16'
Assert-Condition 'an ID typed as the name does not resolve' (-not $r.ok)
$r = Resolve-StageARecipient @((New-Pair 0 'ZZ_SPIKE_Zero')) 'ZZ_SPIKE_Zero'
Assert-Condition 'user ID 0 is refused' (-not $r.ok)

Assert-Condition 'vault guard accepts testVault name and GUID' (Test-StageAVault 'testVault' '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}')
Assert-Condition 'vault guard accepts GUID without braces, lower case' (Test-StageAVault 'testVault' 'a7b85b37-4f4f-4047-9d9d-b16ec1a4b9f2')
Assert-Condition 'vault guard refuses another GUID' (-not (Test-StageAVault 'testVault' ([guid]::NewGuid().ToString())))
Assert-Condition 'vault guard refuses another name' (-not (Test-StageAVault 'CONFORMITY_3.05' '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'))
Assert-Condition 'vault guard refuses a name with other case' (-not (Test-StageAVault 'TESTVAULT' '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'))

Assert-Condition 'typed confirmation accepts testVault' (Test-StageAConfirmation 'testVault')
Assert-Condition 'typed confirmation refuses other case' (-not (Test-StageAConfirmation 'testvault'))
Assert-Condition 'typed confirmation refuses trailing space' (-not (Test-StageAConfirmation 'testVault '))
Assert-Condition 'typed confirmation refuses empty input' (-not (Test-StageAConfirmation ''))

$record = New-StageARecord 'dryRun' 16
$json = $record | ConvertTo-Json -Depth 5
Assert-Condition 'run record has one recipient, no external recipients, no substitutes' (
    $record.recipientCount -eq 1 -and $record.externalRecipients -eq 0 -and $record.includeSubstituteUsers -eq $false)
Assert-Condition 'run record holds no name, body or address' (
    -not $record.Contains('recipientName') -and -not $record.Contains('body') -and $json -notmatch '@')
Assert-Condition 'subject and body are fixed ZZ_SPIKE_ text' ($Subject.StartsWith('ZZ_SPIKE_') -and $Body.StartsWith('ZZ_SPIKE_'))

if ($script:failed -gt 0) { Write-Output "FAILED: $script:failed"; exit 1 }
Write-Output 'ALL PASS'
exit 0
