<#
.SYNOPSIS
    Offline test for spike-config-sqlapp-save.ps1 (PRD D64). No vault connection.
    Loads the helper functions only (dot-source) and checks the candidate builder, the D64 client check,
    the rule 6 secret scan, the readback comparison and the definition guard. Also checks the Metadata Card
    group change file against the D63 client check.
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'spike-config-sqlapp-save.ps1')

$script:fail = 0; $script:pass = 0
function Assert-Condition([string]$Name, [bool]$Condition) {
    if ($Condition) { $script:pass++; Write-Output "PASS $Name" } else { $script:fail++; Write-Output "FAIL $Name" }
}
function Get-Findings($Before, $Cand) { return , @(Test-SqlCandidate $Before $Cand) }
function New-Obj([string]$Json) { return (ConvertFrom-MdcJson $Json) }

$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$change = New-Obj ([IO.File]::ReadAllText((Join-Path $repo 'blueprints\spikes\config-sqlapp-change.json')))
$empty = New-Obj '{}'

$cand = New-SqlCandidate $empty $change
$candText = ConvertTo-MdcText $cand
$cand = New-Obj $candText
Assert-Condition 'candidate from {} has one ZZ_SPIKE_SQL entry' ((@(Get-WfcList $cand).Count -eq 1) -and $cand['WorkflowConfigurations'][0]['Name'] -ceq 'ZZ_SPIKE_SQL')
Assert-Condition 'repository change file passes the D64 client check' ((Get-Findings $empty $cand).Count -eq 0)
Assert-Condition 'before-image {} not changed by candidate build' ((Get-CanonicalJson $empty) -ceq '{}')
Assert-Condition 'serialized candidate is CRLF, 4-space indented' ($candText.Contains("`r`n    `"WorkflowConfigurations`""))
$threw = $false; try { [void](New-SqlCandidate $empty (New-Obj '{"removeAll":true}')) } catch { $threw = $true }
Assert-Condition 'unknown change key is refused' $threw

function Test-Bad([string]$Name, [scriptblock]$Mutation) {
    $c = New-Obj $candText
    & $Mutation $c
    Assert-Condition "refused: $Name" ((Get-Findings $empty $c).Count -gt 0)
}
function Get-Call($c) { return $c['WorkflowConfigurations'][0]['SQLCalls'][0] }
function Get-Wfc($c) { return $c['WorkflowConfigurations'][0] }
Test-Bad 'Enabled True'              { param($c) (Get-Wfc $c)['Enabled'] = '1' }
Test-Bad 'Enabled missing'           { param($c) (Get-Wfc $c).Remove('Enabled') }
Test-Bad 'Enabled as number 2'       { param($c) (Get-Wfc $c)['Enabled'] = 2 }
Test-Bad 'name without prefix'       { param($c) (Get-Wfc $c)['Name'] = 'Invoices' }
Test-Bad 'UpdateOnSuccess present'   { param($c) (Get-Wfc $c)['UpdateOnSuccess'] = @{ Property = 'PD.X'; Value = '1' } }
Test-Bad 'SQL authentication'        { param($c) (Get-Call $c)['ConnectionConfig']['AuthenticationMethod'] = '2' }
Test-Bad 'Login present'             { param($c) (Get-Call $c)['ConnectionConfig']['Login'] = 'x' }
Test-Bad 'Password present'          { param($c) (Get-Call $c)['ConnectionConfig']['Password'] = 'x' }
Test-Bad 'real server name'          { param($c) (Get-Call $c)['ConnectionConfig']['ServerName'] = 'SQL01' }
Test-Bad 'write task type'           { param($c) (Get-Call $c)['TaskType'] = '2' }
Test-Bad 'non-SELECT command'        { param($c) (Get-Call $c)['CommandText'] = 'DELETE FROM T' }
Test-Bad 'two statements'            { param($c) (Get-Call $c)['CommandText'] = 'SELECT 1; DROP TABLE T' }
Test-Bad 'Result present'            { param($c) (Get-Call $c)['Result'] = @{ ReturnedRows = '1' } }
Test-Bad 'workflow ID reference'     { param($c) (Get-Wfc $c)['MF_WF_SQL'] = '101'; (Get-Wfc $c)['State'] = 'WFS.ZZ_SPIKE_WF.Draft' }
Test-Bad 'non-spike workflow alias'  { param($c) (Get-Wfc $c)['MF_WF_SQL'] = 'WF.Conformity'; (Get-Wfc $c)['State'] = 'WFS.Conformity.Draft' }
Test-Bad 'workflow without state'    { param($c) (Get-Wfc $c)['MF_WF_SQL'] = 'WF.ZZ_SPIKE_WF' }
Test-Bad 'CancelAllOperations added' { param($c) $c['CancelAllOperations'] = '1' }
Test-Bad 'unknown root member'       { param($c) $c['Extra'] = 1 }

$ok = New-Obj $candText
(Get-Wfc $ok)['MF_WF_SQL'] = 'WF.ZZ_SPIKE_WF'; (Get-Wfc $ok)['State'] = 'WFS.ZZ_SPIKE_WF.Draft'
Assert-Condition 'ZZ_SPIKE_ workflow and state aliases are accepted' ((Get-Findings $empty $ok).Count -eq 0)

$existing = New-Obj '{"CancelAllOperations":"2","WorkflowConfigurations":[{"Name":"Prod","Enabled":"1"}]}'
$add = New-SqlCandidate $existing $change
Assert-Condition 'existing entry kept first; additive passes' (($add['WorkflowConfigurations'][0]['Name'] -ceq 'Prod') -and ((Get-Findings $existing $add).Count -eq 0))
$mod = New-Obj (Get-CanonicalJson $add); $mod['WorkflowConfigurations'][0]['Enabled'] = '2'
Assert-Condition 'refused: existing entry changed' ((Get-Findings $existing $mod).Count -gt 0)
$dupBefore = New-Obj '{"WorkflowConfigurations":[{"Name":"ZZ_SPIKE_SQL","Enabled":"2"}]}'
$dup = New-SqlCandidate $dupBefore $change
Assert-Condition 'refused: duplicate entry name' ((Get-Findings $dupBefore $dup).Count -gt 0)

$secretLive = New-Obj '{"WorkflowConfigurations":[{"SQLCalls":[{"ConnectionConfig":{"Login":"","Password":"FAKE"}}]}]}'
$hits = @(Find-SqlSecrets $secretLive)
Assert-Condition 'secret scan finds a non-empty Password and ignores an empty Login' (($hits.Count -eq 1) -and ($hits[0] -like '*.Password'))
Assert-Condition 'secret scan returns paths, not values' (-not (($hits -join '') -match 'FAKE'))

Assert-Condition 'compare: identical text is bytes-equal' ((Compare-SqlLive $candText $candText) -eq 'bytes-equal')
Assert-Condition 'compare: compact form is content-equal' ((Compare-SqlLive (Get-CanonicalJson $cand) $candText) -eq 'content-equal')
$withDefaults = New-Obj $candText; $withDefaults['CancelAllOperations'] = '2'
Assert-Condition 'compare: add-in defaults added is contains-expected' ((Compare-SqlLive (Get-CanonicalJson $withDefaults) $candText) -eq 'contains-expected')
Assert-Condition 'compare: {} against candidate is different' ((Compare-SqlLive '{}' $candText) -eq 'different')

$id = 'cfe275493d3645548154f58568753440'
$read = @{ method = $SqlMethod; params = @($RequestTag, $id, 'GetConfiguration') }
$write = @{ method = $SqlMethod; params = @($RequestTag, $id, 'SaveConfiguration'); map = @{ text = 3 } }
$p = ConvertFrom-Json (Get-SqlDefinitionParams $write $id 'TEXT' $true)
Assert-Condition 'guard: armed write puts the text at index 3' (($p.Count -eq 4) -and $p[3] -ceq 'TEXT' -and $p[2] -ceq 'SaveConfiguration')
function Test-Throws([string]$Name, [scriptblock]$Block) { $t = $false; try { [void](& $Block) } catch { $t = $true }; Assert-Condition "guard: $Name" $t }
Test-Throws 'unarmed write refused'     { Get-SqlDefinitionParams $write $id 'T' $false }
Test-Throws 'other domain id refused'   { Get-SqlDefinitionParams $read 'other' $null $false }
Test-Throws 'other method refused'      { Get-SqlDefinitionParams @{ method = 'X.Method'; params = @($RequestTag, $id, 'GetConfiguration') } $id $null $false }
Test-Throws 'command operation refused' { Get-SqlDefinitionParams @{ method = $SqlMethod; params = @($RequestTag, $id, 'Docned.SQL.VaultApplication.VaultApplication.ClearActiveTasks') } $id $null $false }

$card = New-Obj ([IO.File]::ReadAllText((Join-Path $repo 'blueprints\spikes\config-mdcard-group-sql.json')))
$cardBefore = New-Obj '{"Version":"1"}'
$cardCand = New-Obj (ConvertTo-MdcText (New-MdcCandidate $cardBefore $card))
Assert-Condition 'card group change passes the D63 client check' (@(Test-MdcCandidate $cardBefore $cardCand).Count -eq 0)
Assert-Condition 'card group change adds ZZ_SPIKE_SQL_PG with a Title' ((@($cardCand['PropertyGroups']) -contains 'ZZ_SPIKE_SQL_PG') -and $cardCand['Rules'][0]['Behavior']['Groups'][0]['Title'] -ceq 'ZZ_SPIKE_SQL_PG')

Write-Output ("RESULT: {0} passed, {1} failed" -f $script:pass, $script:fail)
if ($script:fail) { exit 1 }
exit 0
