<#
.SYNOPSIS
    Offline test for spike-config-propcalc-save.ps1 (PRD D65). No vault connection.
    Loads the helper functions only (dot-source) and checks the candidate builder, the D65 client check,
    the rule 6 secret scan, the readback comparison and the definition guard, plus the class blueprint.
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'spike-config-propcalc-save.ps1')

$script:fail = 0; $script:pass = 0
function Assert-Condition([string]$Name, [bool]$Condition) {
    if ($Condition) { $script:pass++; Write-Output "PASS $Name" } else { $script:fail++; Write-Output "FAIL $Name" }
}
function Get-Findings($Before, $Cand) { return , @(Test-PcCandidate $Before $Cand) }
function New-Obj([string]$Json) { return (ConvertFrom-MdcJson $Json) }

$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$changeText = [IO.File]::ReadAllText((Join-Path $repo 'blueprints\spikes\config-propcalc-change.json'))
$change = New-Obj $changeText
$empty = New-Obj '{}'

# 1. Candidate and the repository change file.
$cand = New-PcCandidate $empty $change
$candText = ConvertTo-MdcText $cand
$cand = New-Obj $candText
$rule = $cand['Classes'][0]
$value = $rule['Properties'][0]
Assert-Condition 'candidate from {} has one ZZ_SPIKE_PC rule with one value property' ((@(Get-PcRuleList $cand).Count -eq 1) -and $rule['Name'] -ceq 'ZZ_SPIKE_PC' -and @($rule['Properties']).Count -eq 1)
Assert-Condition 'missing arrayElementGuid values are generated for the rule and the property' ((Test-GuidText $rule['arrayElementGuid']) -and (Test-GuidText $value['arrayElementGuid']))
Assert-Condition 'repository change file passes the D65 client check' ((Get-Findings $empty $cand).Count -eq 0)
Assert-Condition 'before-image {} not changed by candidate build' ((Get-CanonicalJson $empty) -ceq '{}')
Assert-Condition 'change file itself is not changed by candidate build' (-not $change['addClassRules'][0].Contains('arrayElementGuid'))
$threw = $false; try { [void](New-PcCandidate $empty (New-Obj '{"removeAll":true}')) } catch { $threw = $true }
Assert-Condition 'unknown change key is refused' $threw
Assert-Condition 'a before-image other than {} is refused' ((Get-Findings (New-Obj '{"Classes":[]}') $cand).Count -gt 0)

# 2. Client check refusals.
function Test-Bad([string]$Name, [scriptblock]$Mutation) {
    $c = New-Obj $candText
    & $Mutation $c
    Assert-Condition "refused: $Name" ((Get-Findings $empty $c).Count -gt 0)
}
function Get-Rule($c) { return $c['Classes'][0] }
function Get-Value($c) { return $c['Classes'][0]['Properties'][0] }
Test-Bad 'rule name without prefix'          { param($c) (Get-Rule $c)['Name'] = 'Contracts' }
Test-Bad 'class alias not ZZ_SPIKE'          { param($c) (Get-Rule $c)['Class'] = 'CL.ServiceAgreement' }
Test-Bad 'class given as an ID'              { param($c) (Get-Rule $c)['Class'] = '12' }
Test-Bad 'class missing'                     { param($c) (Get-Rule $c).Remove('Class') }
Test-Bad 'custom group rule'                 { param($c) (Get-Rule $c)['CustomGroup'] = $true }
Test-Bad 'group conditions'                  { param($c) (Get-Rule $c)['GroupConditions'] = @{} }
Test-Bad 'objects to update'                 { param($c) (Get-Rule $c)['ObjectsToUpdate'] = @() }
Test-Bad 'other event handler'               { param($c) (Get-Rule $c)['EventHandlerForPropertyCalculation'] = 'BeforeCheckInChanges' }
Test-Bad 'empty rule GUID'                   { param($c) (Get-Rule $c)['arrayElementGuid'] = '00000000-0000-0000-0000-000000000000' }
Test-Bad 'two value properties'              { param($c) $r = Get-Rule $c; $r['Properties'] = @($r['Properties'][0], $r['Properties'][0]) }
Test-Bad 'no value property'                 { param($c) (Get-Rule $c)['Properties'] = @() }
Test-Bad 'two rules'                         { param($c) $c['Classes'] = @($c['Classes'][0], $c['Classes'][0]) }
Test-Bad 'root member other than Classes'    { param($c) $c['BgOperations'] = @{} }
Test-Bad 'value name without prefix'         { param($c) (Get-Value $c)['Name'] = 'Title' }
Test-Bad 'send e-mail mode'                  { param($c) (Get-Value $c)['DataType'] = 'Send Email' }
Test-Bad 'e-mail member'                     { param($c) (Get-Value $c)['Email'] = @{} }
Test-Bad 'condition member'                  { param($c) (Get-Value $c)['Condition'] = @() }
Test-Bad 'create object member'              { param($c) (Get-Value $c)['CreateObject'] = @{} }
Test-Bad 'target property not ZZ_SPIKE'      { param($c) (Get-Value $c)['SetValueTo'] = 'PD.ContractTitle' }
Test-Bad 'placeholder in expression'         { param($c) (Get-Value $c)['Expression'] = 'ZZ_SPIKE_PC %PROPERTY_0%' }
Test-Bad 'expression without prefix'         { param($c) (Get-Value $c)['Expression'] = 'fixed value' }
Test-Bad 'expression too long'               { param($c) (Get-Value $c)['Expression'] = 'ZZ_SPIKE_' + ('x' * 100) }
Test-Bad 'evaluate as expression'            { param($c) (Get-Value $c)['EvaluateAsExpression'] = $true }
Test-Bad 'keep previous content'             { param($c) (Get-Value $c)['KeepPreviousContent'] = $true }
Test-Bad 'secret-like value'                 { param($c) (Get-Value $c)['Password'] = 'x' }
Assert-Condition 'secret scan reports the path, not the value' (@(Find-PcSecrets (New-Obj '{"a":{"Password":"s3"}}')) -join ',' -ceq '$.a.Password')
Assert-Condition 'empty secret-like value is not reported' (@(Find-PcSecrets (New-Obj '{"Password":""}')).Count -eq 0)

# 3. Readback comparison.
Assert-Condition 'compare: identical text is bytes-equal' ((Compare-PcLive $candText $candText) -ceq 'bytes-equal')
Assert-Condition 'compare: reformatted JSON is content-equal' ((Compare-PcLive (ConvertTo-Json -InputObject $cand -Depth 50 -Compress) $candText) -ceq 'content-equal')
$withDefaults = New-Obj $candText; $withDefaults['Classes'][0]['CustomGroup'] = $false
Assert-Condition 'compare: added defaults are contains-expected' ((Compare-PcLive (ConvertTo-MdcText $withDefaults) $candText) -ceq 'contains-expected')
Assert-Condition 'compare: {} against the candidate is different' ((Compare-PcLive '{}' $candText) -ceq 'different')

# 4. Definition guard.
$domainId = 'domain-1'
$readDef = @{ method = $PcMethod; params = @($RequestTag, $domainId, 'GetConfiguration') }
$writeDef = @{ method = $PcMethod; params = @($RequestTag, $domainId, 'SaveConfiguration'); map = @{ text = 3 } }
Assert-Condition 'guard: read definition builds params' ((Get-PcDefinitionParams $readDef $domainId $null $false) -ceq '["AdminConfigurationRequest","domain-1","GetConfiguration"]')
function Test-Throws([string]$Name, [scriptblock]$Block) { $t = $false; try { & $Block | Out-Null } catch { $t = $true }; Assert-Condition $Name $t }
Test-Throws 'guard: SaveConfiguration refused when not armed' { Get-PcDefinitionParams $writeDef $domainId '{}' $false }
Test-Throws 'guard: other method refused' { Get-PcDefinitionParams @{ method = 'Docned.SQL.VaultApplication.MFEventHandlerVaultExtensionMethod'; params = @($RequestTag, $domainId, 'GetConfiguration') } $domainId $null $false }
Test-Throws 'guard: other domain refused' { Get-PcDefinitionParams @{ method = $PcMethod; params = @($RequestTag, 'other', 'GetConfiguration') } $domainId $null $false }
Test-Throws 'guard: command operation refused' { Get-PcDefinitionParams @{ method = $PcMethod; params = @($RequestTag, $domainId, 'ExecuteCommand') } $domainId $null $false }
Test-Throws 'guard: write without map refused' { Get-PcDefinitionParams @{ method = $PcMethod; params = @($RequestTag, $domainId, 'SaveConfiguration') } $domainId '{}' $true }
$armed = Get-PcDefinitionParams $writeDef $domainId '{"Classes":[]}' $true
Assert-Condition 'guard: armed write places the text at map.text' (($armed | ConvertFrom-Json)[3] -ceq '{"Classes":[]}')

# 5. Class blueprint for the bridge plan.
$bpPath = Join-Path $repo 'blueprints\spikes\config-propcalc-class.json'
$bpText = [IO.File]::ReadAllText($bpPath)
$bp = $bpText | ConvertFrom-Json -AsHashtable
Assert-Condition 'class blueprint satisfies the schema' (Test-Json -Json $bpText -SchemaFile (Join-Path $repo 'schema\blueprint-1.0.schema.json'))
Assert-Condition 'class blueprint aliases match the change file references' (
    $bp.classes[0].alias -ceq $change['addClassRules'][0]['Class'] -and $bp.propertyDefs[0].alias -ceq $change['addClassRules'][0]['Properties'][0]['SetValueTo'])
Assert-Condition 'class blueprint names carry the ZZ_SPIKE_ prefix' ($bp.classes[0].name.StartsWith('ZZ_SPIKE_') -and $bp.propertyDefs[0].name.StartsWith('ZZ_SPIKE_'))

# 6. D65 amendment (2026-11-22): a before-image with only the add-in defaults Settings and Logging.
$defText = '{"Settings":{"RelobjSettings":{"Frequency":{"RecurrenceType":0,"Interval":{"Hours":1,"Minutes":0,"Seconds":0,"RunOnVaultStartup":false}}},"LoopDetection":{},"StatusReport":{}},"Logging":{"Enabled":false,"FileTargetConfigurations":[{"Name":"ZZ_FIXTURE","Enabled":false}]}}'
$defBefore = New-Obj $defText
$defCand = New-Obj (ConvertTo-MdcText (New-PcCandidate $defBefore $change))
Assert-Condition 'defaults: candidate keeps Settings and Logging content-equal and adds one rule' (
    (Get-CanonicalJson $defCand['Settings']) -ceq (Get-CanonicalJson $defBefore['Settings']) -and
    (Get-CanonicalJson $defCand['Logging']) -ceq (Get-CanonicalJson $defBefore['Logging']) -and @(Get-PcRuleList $defCand).Count -eq 1)
Assert-Condition 'defaults: candidate on Settings and Logging passes the D65 client check' ((Get-Findings $defBefore $defCand).Count -eq 0)
Assert-Condition 'defaults: only Settings in the before-image passes' ((Get-Findings (New-Obj '{"Settings":{}}') (New-Obj (ConvertTo-MdcText (New-PcCandidate (New-Obj '{"Settings":{}}') $change)))).Count -eq 0)
Assert-Condition 'defaults: before-image with another member is refused' ((Get-Findings (New-Obj '{"Settings":{},"BgOperations":{}}') $defCand).Count -gt 0)
Assert-Condition 'defaults: before-image with existing Classes is still refused' ((Get-Findings (New-Obj '{"Settings":{},"Classes":[]}') $defCand).Count -gt 0)
function Test-BadDef([string]$Name, [scriptblock]$Mutation) {
    $c = New-Obj (ConvertTo-MdcText $defCand)
    & $Mutation $c
    Assert-Condition "defaults refused: $Name" ((Get-Findings $defBefore $c).Count -gt 0)
}
Test-BadDef 'Settings value changed'   { param($c) $c['Settings']['RelobjSettings']['Frequency']['Interval']['Hours'] = 2 }
Test-BadDef 'Logging turned on'        { param($c) $c['Logging']['Enabled'] = $true }
Test-BadDef 'Settings removed'         { param($c) $c.Remove('Settings') }
Test-BadDef 'Logging removed'          { param($c) $c.Remove('Logging') }
Test-BadDef 'other root member added'  { param($c) $c['BgOperations'] = @{} }
Assert-Condition 'defaults: Settings added to a {} before-image is refused' ((Get-Findings $empty $defCand).Count -gt 0)
Assert-Condition 'defaults: findings name members, never values' (-not ((@(Test-PcCandidate $defBefore (New-Obj '{"Settings":{"X":"ZZ_VALUE_MARKER"},"Logging":{},"Classes":[]}')) -join ' ').Contains('ZZ_VALUE_MARKER')))

Write-Output ("Summary: {0} passed, {1} failed" -f $script:pass, $script:fail)
if ($script:fail) { exit 1 }
exit 0
