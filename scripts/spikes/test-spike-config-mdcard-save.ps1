<#
 Offline test for spike-config-mdcard-save.ps1 (PRD D63). No vault or server connection.
 Loads the helper functions only (dot-source) and checks the serializer, candidate builder,
 client check, definition guard, vault guard and typed confirmation.
 Usage: pwsh -NoProfile -File .\scripts\spikes\test-spike-config-mdcard-save.ps1
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'spike-config-mdcard-save.ps1')

$script:failed = 0
function Assert-Condition([string]$Name, [bool]$Condition) {
    if ($Condition) { Write-Output "PASS $Name" } else { Write-Output "FAIL $Name"; $script:failed++ }
}
function Get-Findings($Before, $Cand) { return , @(Test-MdcCandidate $Before $Cand) }

$crlf = "`r`n"
$beforeText = '{' + $crlf + '    "PropertyGroups": [' + $crlf + '        "General"' + $crlf + '    ]' + $crlf + '}'
$before = ConvertFrom-MdcJson $beforeText

# Serializer (JSON.stringify(x, null, 4) with CRLF).
Assert-Condition 'serializer reproduces Admin format byte for byte' ((ConvertTo-MdcText $before) -ceq $beforeText)
$mixed = ConvertFrom-MdcJson '{"a":[],"b":{},"c":true,"d":null,"e":1000,"f":1.5,"g":""}'
$mixed['g'] = 'q"' + [char]92 + '/' + [char]0xE9 + [char]10
$expectedMixed = '{' + $crlf + '    "a": [],' + $crlf + '    "b": {},' + $crlf + '    "c": true,' + $crlf + '    "d": null,' + $crlf + '    "e": 1000,' + $crlf + '    "f": 1.5,' + $crlf + '    "g": "q\"\\/' + [char]0xE9 + '\n"' + $crlf + '}'
Assert-Condition 'serializer: empty containers, bool, null, numbers, JS string escaping' ((ConvertTo-MdcText $mixed) -ceq $expectedMixed)
Assert-Condition 'serializer output parses back to the same content' ((Get-CanonicalJson (ConvertFrom-MdcJson (ConvertTo-MdcText $mixed))) -ceq (Get-CanonicalJson $mixed))

# Candidate builder.
$ident = New-MdcCandidate $before $null
Assert-Condition 'identity candidate equals before-image' ((Get-CanonicalJson $ident) -ceq (Get-CanonicalJson $before))
Assert-Condition 'identity candidate passes client check' ((Get-Findings $before $ident).Count -eq 0)

$changeW2 = ConvertFrom-MdcJson '{"addPropertyGroups":["ZZ_SPIKE_PG"],"addRules":[{"Name":"ZZ_SPIKE_Rule","Filter":{"Class":["ZZ.Spike.Class"],"ClassOperator":"IsAnyOf"},"Behavior":{"Groups":[{"GroupName":"ZZ_SPIKE_PG","HasHeader":true,"IsCollapsible":true}],"Properties":[{"Property":"ZZ.Spike.Prop","Group":"ZZ_SPIKE_PG","Label":"ZZ_SPIKE_Label"}]}}]}'
$w2 = New-MdcCandidate $before $changeW2
$g = [guid]::Empty
Assert-Condition 'W2 candidate keeps existing group first and adds ZZ_SPIKE_PG' ((@($w2['PropertyGroups']) -join '|') -ceq 'General|ZZ_SPIKE_PG')
Assert-Condition 'W2 candidate rule gets a lower-case GUID without braces' ([guid]::TryParse($w2['Rules'][0]['Guid'], [ref]$g) -and $w2['Rules'][0]['Guid'] -cmatch '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
Assert-Condition 'W2 candidate passes client check' ((Get-Findings $before $w2).Count -eq 0)
Assert-Condition 'before-image object not changed by candidate build' ((Get-CanonicalJson $before) -ceq (Get-CanonicalJson (ConvertFrom-MdcJson $beforeText)))
$threw = $false; try { $null = New-MdcCandidate $before (ConvertFrom-MdcJson '{"removeRules":[]}') } catch { $threw = $true }
Assert-Condition 'unknown change key is refused' $threw

# Client check: bad candidates.
function New-Bad([string]$Json) { return (ConvertFrom-MdcJson $Json) }
$rule = '{"Name":"ZZ_SPIKE_Rule","Guid":"6f1c1a52-2b0e-4b8e-9a43-0d6c0b6c1a11"'
Assert-Condition 'root array refused' ((Get-Findings $before (New-Bad '[1]')).Count -gt 0)
Assert-Condition 'PropertyGroups as number refused' ((Get-Findings $before (New-Bad '{"PropertyGroups":5}')).Count -gt 0)
Assert-Condition 'Rules as string refused' ((Get-Findings $before (New-Bad '{"PropertyGroups":["General"],"Rules":"x"}')).Count -gt 0)
Assert-Condition 'unknown root member refused' ((Get-Findings $before (New-Bad '{"PropertyGroups":["General"],"Behaviors":[]}')).Count -gt 0)
Assert-Condition 'Debug true refused' ((Get-Findings $before (New-Bad '{"PropertyGroups":["General"],"Debug":true}')).Count -gt 0)
Assert-Condition 'removed existing group refused (additive)' ((Get-Findings $before (New-Bad '{"PropertyGroups":["ZZ_SPIKE_PG"]}')).Count -gt 0)
Assert-Condition 'reordered groups refused (additive)' ((Get-Findings $before (New-Bad '{"PropertyGroups":["ZZ_SPIKE_PG","General"]}')).Count -gt 0)
Assert-Condition 'new group without ZZ_SPIKE_ refused' ((Get-Findings $before (New-Bad '{"PropertyGroups":["General","Contract"]}')).Count -gt 0)
Assert-Condition 'duplicate group names refused (case-sensitive set)' ((Get-Findings $before (New-Bad '{"PropertyGroups":["General","ZZ_SPIKE_PG","ZZ_SPIKE_PG"]}')).Count -gt 0)
Assert-Condition 'rule without Name refused' ((Get-Findings $before (New-Bad '{"PropertyGroups":["General"],"Rules":[{"Guid":"6f1c1a52-2b0e-4b8e-9a43-0d6c0b6c1a11"}]}')).Count -gt 0)
Assert-Condition 'rule without Guid refused' ((Get-Findings $before (New-Bad '{"PropertyGroups":["General"],"Rules":[{"Name":"ZZ_SPIKE_Rule"}]}')).Count -gt 0)
Assert-Condition 'rule name without ZZ_SPIKE_ refused' ((Get-Findings $before (New-Bad '{"PropertyGroups":["General"],"Rules":[{"Name":"Contracts","Guid":"6f1c1a52-2b0e-4b8e-9a43-0d6c0b6c1a11"}]}')).Count -gt 0)
Assert-Condition 'invalid ClassOperator refused' ((Get-Findings $before (New-Bad ('{"PropertyGroups":["General"],"Rules":[' + $rule + ',"Filter":{"ClassOperator":"Maybe"}}]}'))).Count -gt 0)
Assert-Condition 'class reference by ID refused' ((Get-Findings $before (New-Bad ('{"PropertyGroups":["General"],"Rules":[' + $rule + ',"Filter":{"Class":["101"]}}]}'))).Count -gt 0)
Assert-Condition 'class reference as number refused' ((Get-Findings $before (New-Bad ('{"PropertyGroups":["General"],"Rules":[' + $rule + ',"Filter":{"Class":[101]}}]}'))).Count -gt 0)
Assert-Condition 'class reference by GUID refused' ((Get-Findings $before (New-Bad ('{"PropertyGroups":["General"],"Rules":[' + $rule + ',"Filter":{"Class":["{6F1C1A52-2B0E-4B8E-9A43-0D6C0B6C1A11}"]}}]}'))).Count -gt 0)
Assert-Condition 'behavior group not in PropertyGroups refused' ((Get-Findings $before (New-Bad ('{"PropertyGroups":["General"],"Rules":[' + $rule + ',"Behavior":{"Groups":[{"GroupName":"Missing"}]}}]}'))).Count -gt 0)
Assert-Condition 'behavior property by ID refused' ((Get-Findings $before (New-Bad ('{"PropertyGroups":["General"],"Rules":[' + $rule + ',"Behavior":{"Properties":[{"Property":"1020"}]}}]}'))).Count -gt 0)
Assert-Condition 'subrule without ZZ_SPIKE_ refused' ((Get-Findings $before (New-Bad ('{"PropertyGroups":["General"],"Rules":[' + $rule + ',"SubRules":[{"Name":"Other","Guid":"7f1c1a52-2b0e-4b8e-9a43-0d6c0b6c1a11"}]}]}'))).Count -gt 0)
Assert-Condition 'duplicate rule Guid refused' ((Get-Findings $before (New-Bad ('{"PropertyGroups":["General"],"Rules":[' + $rule + '},' + $rule + '}]}'))).Count -gt 0)

# Existing rule must stay unchanged.
$withRule = New-Bad ('{"PropertyGroups":["General"],"Rules":[' + $rule.Replace('ZZ_SPIKE_Rule', 'Existing') + '}]}')
$changedRule = New-Bad ('{"PropertyGroups":["General"],"Rules":[' + $rule.Replace('ZZ_SPIKE_Rule', 'Existing2') + '}]}')
Assert-Condition 'existing non-spike rule kept as is passes' ((Get-Findings $withRule $withRule).Count -eq 0)
Assert-Condition 'changed existing rule refused (additive)' ((Get-Findings $withRule $changedRule).Count -gt 0)

# Diff holds names and counts only.
$d = Get-MdcDiff $before $w2
Assert-Condition 'diff counts groups and rules' ($d.propertyGroupsBefore -eq 1 -and $d.propertyGroupsAfter -eq 2 -and $d.rulesBefore -eq 0 -and $d.rulesAfter -eq 1 -and ($d.rulesAdded -join '') -ceq 'ZZ_SPIKE_Rule')

# Definition guard.
$readDef = @{ method = 'MFiles.VaultSettings.BuiltInVaultExtensionMethod'; params = @('MetadataCard', 'GetConfiguration') }
$writeDef = @{ method = 'MFiles.VaultSettings.BuiltInVaultExtensionMethod'; params = @('MetadataCard', 'SaveConfiguration'); map = @{ text = 2 } }
Assert-Condition 'read definition builds params' ((Get-DefinitionParams $readDef $null $false) -ceq '["MetadataCard","GetConfiguration"]')
$threw = $false; try { $null = Get-DefinitionParams $writeDef 'x' $false } catch { $threw = $true }
Assert-Condition 'SaveConfiguration refused when not armed' $threw
Assert-Condition 'armed SaveConfiguration puts text at map index 2' ((Get-DefinitionParams $writeDef '{"a":1}' $true) -ceq '["MetadataCard","SaveConfiguration","{\"a\":1}"]')
foreach ($bad in @(
        @{ method = 'Other.Method'; params = @('MetadataCard', 'GetConfiguration') },
        @{ method = 'MFiles.VaultSettings.BuiltInVaultExtensionMethod'; params = @('Authentication', 'GetConfiguration') },
        @{ method = 'MFiles.VaultSettings.BuiltInVaultExtensionMethod'; params = @('MetadataCard', 'Validate'); map = @{ text = 2 } },
        @{ method = 'MFiles.VaultSettings.BuiltInVaultExtensionMethod'; params = @('MetadataCard', 'SaveConfiguration') },
        @{ method = 'MFiles.VaultSettings.BuiltInVaultExtensionMethod'; params = @('MetadataCard', 'SaveConfiguration'); map = @{ __headers = 3 } })) {
    $threw = $false; try { $null = Get-DefinitionParams $bad 'x' $true } catch { $threw = $true }
    Assert-Condition ("definition refused: {0} / {1}" -f $bad.method, ($bad.params -join ',')) $threw
}

# Vault guard and confirmation.
Assert-Condition 'vault guard accepts testVault name and GUID' (Test-VaultIdentity 'testVault' '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}')
Assert-Condition 'vault guard refuses another GUID' (-not (Test-VaultIdentity 'testVault' ([guid]::NewGuid().ToString())))
Assert-Condition 'vault guard refuses another name' (-not (Test-VaultIdentity 'CONFORMITY_3.05' '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'))
Assert-Condition 'typed confirmation accepts testVault' (Test-TypedConfirmation 'testVault')
Assert-Condition 'typed confirmation refuses other case' (-not (Test-TypedConfirmation 'testvault'))
Assert-Condition 'typed confirmation refuses empty' (-not (Test-TypedConfirmation ''))
Assert-Condition 'alias check accepts an alias' (Test-AliasReference 'ZZ.Spike.Class')

Write-Output ''
if ($script:failed) { Write-Output "FAILED: $script:failed"; exit 1 }
Write-Output 'ALL PASS'
exit 0
