<#
.SYNOPSIS
    PRD D65 spike: write the Property Calculator v2 configuration through the add-in's own configuration
    domain, with before-image, readback and rollback. testVault only.

.DESCRIPTION
    Same pattern as spike-config-sqlapp-save.ps1 (D64). Route: the add-in's Domains entry in NVS type 3
    namespace M-Files.Configuration.Domains, method ConsultingPropertyCalculator.MFEventHandlerVaultExtensionMethod,
    params ["AdminConfigurationRequest", <domain id>, <operation>, <text>]. Operations named by GetDomain.

    Modes:
      Plan     (default, dry run) GetDomain, GetConfiguration (before-image), candidate from -ChangeFile,
               client check, add-in Validate (read operation), structural diff. No save.
               Creates the journal folder local\config-journal\propcalc-<timestamp>\.
      Apply    Interactive console and typed testVault only. Live hash must equal the plan before-image hash
               (else E_STALE_PLAN). SaveConfiguration(candidate), then readback.
      Readback GetConfiguration and compare with the journal (candidate and before-image). No save.
      Rollback Interactive console and typed testVault only. Live hash must equal the apply readback hash
               (else E_STALE_PLAN). SaveConfiguration(before-image), then readback.

    D65 limits enforced by the client check: the before-image is {}; exactly one new class rule named ZZ_SPIKE_*,
    bound to a ZZ_SPIKE class alias; exactly one automatic value property named ZZ_SPIKE_* in mode
    "Calculate Expression", writing into a ZZ_SPIKE property alias, with a fixed text Expression (no placeholder,
    not evaluated, previous content not kept); members limited to an allowlist (no conditions, e-mail, state
    transitions, object updates, commands). The rule is inert: its class holds no objects and the spike creates none.
    Rule 6: a secret-like key with a value stops the run. Configuration text is never printed.

    Change file (JSON): { "addClassRules": [ { "Name": "ZZ_SPIKE_PC", "Class": "<alias>", "Properties": [ {...} ] } ] }

.EXAMPLE
    pwsh -NoProfile -File .\scripts\spikes\spike-config-propcalc-save.ps1 -Mode Plan -ChangeFile .\blueprints\spikes\config-propcalc-change.json
    pwsh -NoProfile -File .\scripts\spikes\spike-config-propcalc-save.ps1 -Mode Apply -JournalDir .\local\config-journal\propcalc-<timestamp>
    pwsh -NoProfile -File .\scripts\spikes\spike-config-propcalc-save.ps1 -Mode Readback -JournalDir .\local\config-journal\propcalc-<timestamp>
    pwsh -NoProfile -File .\scripts\spikes\spike-config-propcalc-save.ps1 -Mode Rollback -JournalDir .\local\config-journal\propcalc-<timestamp>
#>
[CmdletBinding()]
param(
    [ValidateSet('Plan', 'Apply', 'Readback', 'Rollback')][string]$Mode = 'Plan',
    [string]$ChangeFile,
    [string]$JournalDir,
    [string]$InteropDll,
    [string]$ServerHost = 'localhost',
    [string]$Port = '2266'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Shared helpers (hash, serializer, vault identity, typed confirmation, console check) from the D63 spike.
# Dot-sourcing that file loads its helpers only; it returns before its main block.
$PcArgs = @{ Mode = $Mode; ChangeFile = $ChangeFile; JournalDir = $JournalDir; InteropDll = $InteropDll; ServerHost = $ServerHost; Port = $Port }
. (Join-Path $PSScriptRoot 'spike-config-mdcard-save.ps1')
$Mode = $PcArgs.Mode; $ChangeFile = $PcArgs.ChangeFile; $JournalDir = $PcArgs.JournalDir
$InteropDll = $PcArgs.InteropDll; $ServerHost = $PcArgs.ServerHost; $Port = $PcArgs.Port

$PcMethod = 'ConsultingPropertyCalculator.MFEventHandlerVaultExtensionMethod'
$RequestTag = 'AdminConfigurationRequest'
$PcReadOps = @('GetDomain', 'GetConfiguration', 'Validate')
$PcWriteOp = 'SaveConfiguration'
$PcNvsNamespace = 'ConsultingPropertyCalculator'
$PcNvsTypes = 3..9

$AllowedRoot = @('Classes')
$PcDefaultRoot = @('Settings', 'Logging')
$AllowedRule = @('Name', 'Class', 'EventHandlerForPropertyCalculation', 'Properties', 'arrayElementGuid')
$AllowedValue = @('Name', 'DataType', 'SetValueTo', 'Expression', 'EvaluateAsExpression', 'KeepPreviousContent', 'arrayElementGuid')
$SecretKeyPattern = '(?i)password|passwd|login|token|secret|apikey|api_key|connectionstring|credential'

# ---------- Pure helpers (also used by the offline test) ----------

# Rule 6: paths of secret-like keys that hold a non-empty value. Values are never returned.
function Find-PcSecrets($Node, [string]$Path = '$') {
    $hits = New-Object System.Collections.ArrayList
    if ($Node -is [System.Collections.IDictionary]) {
        foreach ($k in @($Node.Keys)) {
            $v = $Node[$k]
            if ([string]$k -match $SecretKeyPattern -and $null -ne $v -and -not ($v -is [string] -and $v.Length -eq 0)) { [void]$hits.Add("$Path.$k") }
            foreach ($h in @(Find-PcSecrets $v "$Path.$k")) { [void]$hits.Add($h) }
        }
    } elseif (Test-IsList $Node) {
        for ($i = 0; $i -lt $Node.Count; $i++) { foreach ($h in @(Find-PcSecrets $Node[$i] "$Path[$i]")) { [void]$hits.Add($h) } }
    }
    return $hits
}

function Get-PcRuleList($Conf) {
    if ($Conf -is [System.Collections.IDictionary] -and $Conf.Contains('Classes') -and (Test-IsList $Conf['Classes'])) { return $Conf['Classes'] }
    return @()
}

# Candidate = before-image plus the new rules. A missing arrayElementGuid (hidden, not empty in the schema) is generated.
function New-PcCandidate($Before, $Change) {
    $cand = ConvertFrom-MdcJson (ConvertTo-Json -InputObject $Before -Depth 100 -Compress)
    if ($null -eq $Change) { return $cand }
    foreach ($k in @($Change.Keys)) { if ($k -cne 'addClassRules') { throw "E_INPUT: change file key '$k' not supported" } }
    $list = New-Object System.Collections.ArrayList
    foreach ($x in @(Get-PcRuleList $cand)) { [void]$list.Add($x) }
    foreach ($rule in @($Change['addClassRules'])) {
        $copy = ConvertFrom-MdcJson (ConvertTo-Json -InputObject $rule -Depth 100 -Compress)
        if ($copy -is [System.Collections.IDictionary]) {
            if (-not $copy.Contains('arrayElementGuid')) { $copy['arrayElementGuid'] = [guid]::NewGuid().ToString() }
            if ($copy.Contains('Properties') -and (Test-IsList $copy['Properties'])) {
                foreach ($p in $copy['Properties']) {
                    if ($p -is [System.Collections.IDictionary] -and -not $p.Contains('arrayElementGuid')) { $p['arrayElementGuid'] = [guid]::NewGuid().ToString() }
                }
            }
        }
        [void]$list.Add($copy)
    }
    $cand['Classes'] = $list
    return $cand
}

function Test-SpikeRef($Ref) {
    return ((Test-AliasReference $Ref) -and ([string]$Ref).StartsWith('ZZ_SPIKE', [StringComparison]::Ordinal))
}
function Test-GuidText($Value) {
    $g = [guid]::Empty
    return ($Value -is [string] -and [guid]::TryParse($Value, [ref]$g) -and $g -ne [guid]::Empty)
}
function Test-FalseOrAbsent($Map, [string]$Key) {
    return (-not $Map.Contains($Key) -or ($Map[$Key] -is [bool] -and -not $Map[$Key]))
}

# Client check for D65. Returns findings; empty = pass.
function Test-PcCandidate($Before, $Candidate) {
    $f = New-Object System.Collections.ArrayList
    # D65 amendment 2026-11-22: the before-image is {} or holds only the add-in defaults Settings and Logging.
    $beforeOk = $Before -is [System.Collections.IDictionary]
    if ($beforeOk) { foreach ($k in @($Before.Keys)) { if ($PcDefaultRoot -cnotcontains $k) { $beforeOk = $false } } }
    if (-not $beforeOk) { [void]$f.Add('before-image: D65 expects {} or only the add-in defaults Settings and Logging') }
    if ($Candidate -isnot [System.Collections.IDictionary]) { [void]$f.Add('root: not a JSON object'); return $f }
    foreach ($k in $Candidate.Keys) {
        if ($PcDefaultRoot -ccontains $k -and $Before -is [System.Collections.IDictionary] -and $Before.Contains($k)) {
            if ((Get-CanonicalJson $Before[$k]) -cne (Get-CanonicalJson $Candidate[$k])) { [void]$f.Add("root: default member '$k' changed; D65 carries it unchanged") }
        } elseif ($AllowedRoot -cnotcontains $k) { [void]$f.Add("root: member '$k' not allowed by D65") }
    }
    if ($Before -is [System.Collections.IDictionary]) {
        foreach ($k in @($Before.Keys)) { if ($PcDefaultRoot -ccontains $k -and -not $Candidate.Contains($k)) { [void]$f.Add("root: default member '$k' removed; D65 carries it unchanged") } }
    }
    foreach ($s in @(Find-PcSecrets $Candidate)) { [void]$f.Add("rule 6: secret-like value present at $s") }
    if (-not $Candidate.Contains('Classes') -or -not (Test-IsList $Candidate['Classes'])) { [void]$f.Add('Classes: missing or not an array'); return $f }
    $before = @(Get-PcRuleList $Before)
    $rules = @(Get-PcRuleList $Candidate)
    for ($i = 0; $i -lt $before.Count; $i++) {
        if ($i -ge $rules.Count -or (Get-CanonicalJson $before[$i]) -cne (Get-CanonicalJson $rules[$i])) { [void]$f.Add('additive: existing class rule changed, removed or reordered'); break }
    }
    $added = @($rules | Select-Object -Skip $before.Count)
    if ($added.Count -ne 1) { [void]$f.Add("Classes: D65 allows exactly one new class rule, found $($added.Count)") }
    $names = @()
    foreach ($r in $added) {
        if ($r -isnot [System.Collections.IDictionary]) { [void]$f.Add('rule: not an object'); continue }
        $n = if ($r.Contains('Name') -and $r['Name'] -is [string]) { $r['Name'] } else { $null }
        if ($null -eq $n -or -not $n.StartsWith($SpikePrefix, [StringComparison]::Ordinal)) { [void]$f.Add('rule: Name missing or lacks the ZZ_SPIKE_ prefix'); $n = '(no name)' }
        $names += $n
        foreach ($k in $r.Keys) { if ($AllowedRule -cnotcontains $k) { [void]$f.Add("rule '$n': member '$k' not allowed by D65") } }
        if (-not $r.Contains('Class') -or -not (Test-SpikeRef $r['Class'])) { [void]$f.Add("rule '$n': Class must be a ZZ_SPIKE class alias") }
        if ($r.Contains('EventHandlerForPropertyCalculation') -and $r['EventHandlerForPropertyCalculation'] -cne 'BeforeCheckInChangesFinalize') { [void]$f.Add("rule '$n': event handler must stay the default BeforeCheckInChangesFinalize") }
        if (-not $r.Contains('arrayElementGuid') -or -not (Test-GuidText $r['arrayElementGuid'])) { [void]$f.Add("rule '$n': arrayElementGuid must be a non-empty GUID") }
        # @() around the if-expression: a one-element or empty list must not unroll (the Step 17e-fix lesson).
        $props = @(if ($r.Contains('Properties') -and (Test-IsList $r['Properties'])) { $r['Properties'] })
        if ($props.Count -ne 1) { [void]$f.Add("rule '$n': D65 allows exactly one automatic value property, found $($props.Count)"); continue }
        $p = $props[0]
        if ($p -isnot [System.Collections.IDictionary]) { [void]$f.Add("rule '$n': property is not an object"); continue }
        $pn = if ($p.Contains('Name') -and $p['Name'] -is [string]) { $p['Name'] } else { '(no name)' }
        if (-not $pn.StartsWith($SpikePrefix, [StringComparison]::Ordinal)) { [void]$f.Add("rule '$n': property Name lacks the ZZ_SPIKE_ prefix") }
        foreach ($k in $p.Keys) { if ($AllowedValue -cnotcontains $k) { [void]$f.Add("property '$pn': member '$k' not allowed by D65") } }
        if (-not $p.Contains('DataType') -or $p['DataType'] -cne 'Calculate Expression') { [void]$f.Add("property '$pn': DataType must be Calculate Expression") }
        if (-not $p.Contains('SetValueTo') -or -not (Test-SpikeRef $p['SetValueTo'])) { [void]$f.Add("property '$pn': SetValueTo must be a ZZ_SPIKE property alias") }
        $expr = if ($p.Contains('Expression')) { $p['Expression'] } else { $null }
        if ($expr -isnot [string] -or [string]::IsNullOrWhiteSpace($expr) -or $expr.Length -gt 100 -or $expr.Contains('%') -or $expr.Contains('{') -or -not $expr.StartsWith($SpikePrefix, [StringComparison]::Ordinal)) {
            [void]$f.Add("property '$pn': Expression must be fixed ZZ_SPIKE_ text without placeholders, at most 100 characters")
        }
        if (-not (Test-FalseOrAbsent $p 'EvaluateAsExpression')) { [void]$f.Add("property '$pn': EvaluateAsExpression must be false or absent") }
        if (-not (Test-FalseOrAbsent $p 'KeepPreviousContent')) { [void]$f.Add("property '$pn': KeepPreviousContent must be false or absent") }
        if (-not $p.Contains('arrayElementGuid') -or -not (Test-GuidText $p['arrayElementGuid'])) { [void]$f.Add("property '$pn': arrayElementGuid must be a non-empty GUID") }
    }
    if (-not (Test-Unique (@($before | ForEach-Object { if ($_ -is [System.Collections.IDictionary] -and $_.Contains('Name')) { [string]$_['Name'] } }) + $names))) { [void]$f.Add('Classes: rule names are not unique') }
    return $f
}

function Get-PcDiff($Before, $Candidate) {
    $b = @(Get-PcRuleList $Before); $c = @(Get-PcRuleList $Candidate)
    return [ordered]@{
        rulesBefore = $b.Count; rulesAfter = $c.Count
        rulesAdded = @($c | Select-Object -Skip $b.Count | ForEach-Object { [string]$_['Name'] })
        rootKeysBefore = @($Before.Keys); rootKeysAfter = @($Candidate.Keys)
    }
}

# True when every member of $Expected is present in $Actual with an equal value (the add-in may add defaults).
function Test-PcContainsJson($Expected, $Actual) {
    if ($Expected -is [System.Collections.IDictionary]) {
        if ($Actual -isnot [System.Collections.IDictionary]) { return $false }
        foreach ($k in $Expected.Keys) { if (-not $Actual.Contains($k) -or -not (Test-PcContainsJson $Expected[$k] $Actual[$k])) { return $false } }
        return $true
    }
    if (Test-IsList $Expected) {
        if (-not (Test-IsList $Actual) -or $Actual.Count -ne $Expected.Count) { return $false }
        for ($i = 0; $i -lt $Expected.Count; $i++) { if (-not (Test-PcContainsJson $Expected[$i] $Actual[$i])) { return $false } }
        return $true
    }
    return ((Get-CanonicalJson $Expected) -ceq (Get-CanonicalJson $Actual))
}

function Compare-PcLive([string]$Text, [string]$Expected) {
    if ((Get-TextHash $Text) -eq (Get-TextHash $Expected)) { return 'bytes-equal' }
    try {
        $a = ConvertFrom-MdcJson $Text; $e = ConvertFrom-MdcJson $Expected
        if ((Get-CanonicalJson $a) -ceq (Get-CanonicalJson $e)) { return 'content-equal' }
        if (Test-PcContainsJson $e $a) { return 'contains-expected' }
    } catch { }
    return 'different'
}

# Checks a server-named definition and builds the JSON params string. $AllowWrite arms SaveConfiguration.
function Get-PcDefinitionParams($Def, [string]$DomainId, [string]$Text, [bool]$AllowWrite) {
    if ($null -eq $Def -or $Def -isnot [System.Collections.IDictionary]) { throw 'guard: missing definition' }
    if ($Def['method'] -cne $PcMethod) { throw 'guard: method not allowed' }
    $params = New-Object System.Collections.ArrayList
    foreach ($p in @($Def['params'])) { [void]$params.Add($p) }
    if ($params.Count -lt 3 -or $params[0] -cne $RequestTag -or $params[1] -cne $DomainId) { throw 'guard: not the Property Calculator configuration domain' }
    $op = [string]$params[2]
    $isWrite = ($op -ceq $PcWriteOp)
    if (-not $isWrite -and $PcReadOps -cnotcontains $op) { throw "guard: operation '$op' not allowed" }
    if ($isWrite -and -not $AllowWrite) { throw 'guard: SaveConfiguration is not armed' }
    $map = if ($Def.Contains('map')) { $Def['map'] } else { $null }
    if ($map) {
        foreach ($k in @($map.Keys)) {
            if ($k -cne 'text') { throw "guard: map key '$k' not supported" }
            $idx = [int]$map['text']
            while ($params.Count -le $idx) { [void]$params.Add($null) }
            $params[$idx] = $Text
        }
    } elseif ($isWrite) { throw 'guard: write definition has no map.text' }
    return (ConvertTo-Json -InputObject @($params) -Compress -Depth 5)
}

if ($MyInvocation.InvocationName -eq '.') { return }

# ---------- Main ----------

function Stop-Run([string]$Code, [string]$Message) { Write-Output ("refused: {0}; {1}" -f $Code, $Message); exit 1 }
function Save-JournalText([string]$Dir, [string]$Name, [string]$Text) {
    [IO.File]::WriteAllBytes((Join-Path $Dir $Name), $Utf8NoBom.GetBytes($Text))
    Write-Output ("saved {0}: {1} bytes, sha256 {2}" -f $Name, $Utf8NoBom.GetByteCount($Text), (Get-TextHash $Text))
}
function Read-JournalText([string]$Dir, [string]$Name) {
    $p = Join-Path $Dir $Name
    if (-not (Test-Path -LiteralPath $p)) { Stop-Run 'E_JOURNAL' "journal file $Name not found." }
    return [IO.File]::ReadAllText($p, $Utf8NoBom)
}
function Save-JournalJson([string]$Dir, [string]$Name, $Obj) { [IO.File]::WriteAllText((Join-Path $Dir $Name), (ConvertTo-Json -InputObject $Obj -Depth 20), $Utf8NoBom) }

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
if (-not $InteropDll) { $InteropDll = Join-Path $RepoRoot 'IngestionPropertiesMfiles\Interop.MFilesAPI.dll' }

if ($Mode -ne 'Plan') {
    if (-not $JournalDir) { Stop-Run 'E_INPUT' "-Mode $Mode needs -JournalDir." }
    $JournalDir = (Resolve-Path -LiteralPath $JournalDir).Path
    $journalRoot = [IO.Path]::GetFullPath((Join-Path $RepoRoot 'local\config-journal'))
    if (-not $JournalDir.StartsWith($journalRoot, [StringComparison]::OrdinalIgnoreCase) -or (Split-Path -Leaf $JournalDir) -notlike 'propcalc-*') { Stop-Run 'E_JOURNAL' 'journal must be local\config-journal\propcalc-*.' }
} elseif ($JournalDir) { Stop-Run 'E_INPUT' '-Mode Plan creates its own journal; do not pass -JournalDir.' }

$writeMode = @('Apply', 'Rollback') -contains $Mode
if ($writeMode -and -not (Test-InteractiveConsole)) { Stop-Run 'E_NOT_APPROVED' "-Mode $Mode needs an interactive console for the typed testVault confirmation. Nothing was saved." }

$change = $null
if ($Mode -eq 'Plan') {
    if (-not $ChangeFile) { Stop-Run 'E_INPUT' '-Mode Plan needs -ChangeFile.' }
    try { $change = ConvertFrom-MdcJson ([IO.File]::ReadAllText((Resolve-Path -LiteralPath $ChangeFile).Path, $Utf8NoBom)) } catch { Stop-Run 'E_INPUT' 'change file is not valid JSON.' }
    if ($change -isnot [System.Collections.IDictionary]) { Stop-Run 'E_INPUT' 'change file root must be an object.' }
    if (@(Find-PcSecrets $change).Count) { Stop-Run 'E_SECRET' 'change file holds a secret-like value (rule 6).' }
}
$plan = $null
if ($Mode -ne 'Plan') {
    $plan = ConvertFrom-MdcJson (Read-JournalText $JournalDir 'plan.json')
    if ($plan['vaultGuid'] -ne $ExpectedVaultGuid.ToString('B').ToUpperInvariant()) { Stop-Run 'E_TARGET' 'journal is not for testVault.' }
}

Add-Type -Path (Resolve-Path -LiteralPath $InteropDll).Path
$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($ExpectedVaultGuid.ToString('B').ToUpperInvariant())
try {
    if (-not (Test-VaultIdentity ([string]$vault.Name) ([string]$vault.GetGUID()))) { Stop-Run 'E_TARGET' 'connected vault is not testVault by name and GUID. Nothing was saved.' }
    $ops = $vault.ExtensionMethodOperations
    $nvs = $vault.NamedValueStorageOperations

    $entryParams = $null
    $domains = $nvs.GetNamedValues(3, 'M-Files.Configuration.Domains')
    foreach ($dk in @($domains.Names)) {
        try { $e = ([string]$domains.Value($dk)) | ConvertFrom-Json -AsHashtable } catch { continue }
        if ($e -is [System.Collections.IDictionary] -and $e.Contains('source') -and [string]$e['source']['read']['method'] -ceq $PcMethod) {
            if ($null -ne $entryParams) { Stop-Run 'E_DOMAIN' 'more than one Property Calculator Domains entry.' }
            $entryParams = @($e['source']['read']['params'])
        }
    }
    if ($null -eq $entryParams -or $entryParams.Count -lt 3 -or $entryParams[0] -cne $RequestTag -or $entryParams[2] -cne 'GetDomain') { Stop-Run 'E_DOMAIN' 'Property Calculator Domains entry not found or not a GetDomain request.' }
    $DomainId = [string]$entryParams[1]

    function Invoke-PcDef($Def, [string]$Text, [bool]$AllowWrite) { return [string]$ops.ExecuteVaultExtensionMethod($PcMethod, (Get-PcDefinitionParams $Def $DomainId $Text $AllowWrite)) }
    # Hashes of every value in the add-in namespace, types 3 to 9: shows where a saved configuration lands.
    function Get-PcNvsState {
        $state = [ordered]@{}
        foreach ($t in $PcNvsTypes) {
            $nv = $nvs.GetNamedValues($t, $PcNvsNamespace)
            foreach ($k in @($nv.Names)) { $state["$t|$PcNvsNamespace|$k"] = Get-TextHash ([string]$nv.Value($k)) }
        }
        return $state
    }

    $domainJson = Invoke-PcDef @{ method = $PcMethod; params = $entryParams } $null $false
    $domainDef = ConvertFrom-MdcJson $domainJson
    $confSrc = $domainDef['configuration']['source']
    $readDef = $confSrc['read']; $writeDef = $confSrc['write']
    if ($null -eq $writeDef -or @($writeDef['params'])[2] -cne $PcWriteOp) { Stop-Run 'E_DOMAIN' 'server write definition is not SaveConfiguration. Nothing was saved.' }
    $live = Invoke-PcDef $readDef $null $false
    $liveHash = Get-TextHash $live
    $liveObj = ConvertFrom-MdcJson $live
    if (@(Find-PcSecrets $liveObj).Count) { Stop-Run 'E_SECRET' 'live configuration holds a secret-like value; no before-image is stored (rule 6). Nothing was saved.' }

    if ($Mode -eq 'Plan') {
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $JournalDir = Join-Path $RepoRoot "local\config-journal\propcalc-$stamp"
        New-Item -ItemType Directory -Path $JournalDir -Force | Out-Null
        Save-JournalText $JournalDir 'getdomain.json' $domainJson
        Save-JournalText $JournalDir 'before.json' $live
        $candObj = New-PcCandidate $liveObj $change
        $candText = ConvertTo-MdcText $candObj
        $candObj = ConvertFrom-MdcJson $candText
        $findings = @(Test-PcCandidate $liveObj $candObj)
        Save-JournalText $JournalDir 'candidate.json' $candText
        # The add-in's own Validate (a read operation). Result recorded, not trusted as a gate.
        $validate = [ordered]@{ called = $false }
        if ($domainDef.Contains('validation')) {
            $vText = Invoke-PcDef $domainDef['validation']['source']['read'] $candText $false
            Save-JournalText $JournalDir 'validate-response.json' $vText
            $validate.called = $true; $validate.bytes = $Utf8NoBom.GetByteCount($vText)
            try { $vObj = ConvertFrom-MdcJson $vText; $validate.items = $(if (Test-IsList $vObj) { $vObj.Count } else { -1 }) } catch { $validate.items = -1 }
        }
        $diff = Get-PcDiff $liveObj $candObj
        $planRec = [ordered]@{
            step = 'Config control, Property Calculator v2 (PRD D65)'; mode = 'Plan'; vaultName = $ExpectedVaultName
            vaultGuid = $ExpectedVaultGuid.ToString('B').ToUpperInvariant(); createdUtc = (Get-Date).ToUniversalTime().ToString('o')
            domainId = $DomainId; beforeSha256 = $liveHash; candidateSha256 = (Get-TextHash $candText)
            changeFileSha256 = (Get-TextHash ([IO.File]::ReadAllText((Resolve-Path -LiteralPath $ChangeFile).Path, $Utf8NoBom)))
            clientCheck = $(if ($findings.Count -eq 0) { 'PASS' } else { 'FAIL' }); findings = $findings
            addinValidate = $validate; diff = $diff; nvsBefore = (Get-PcNvsState); writeDefinitionParams = @($writeDef['params'] | Select-Object -First 3); writeMap = $writeDef['map']
        }
        Save-JournalJson $JournalDir 'plan.json' $planRec
        Write-Output ("Classes: {0} -> {1}; added: {2}" -f $diff.rulesBefore, $diff.rulesAfter, ($diff.rulesAdded -join ', '))
        Write-Output ("add-in Validate: called={0} items={1}" -f $validate.called, $(if ($validate.called) { $validate.items } else { '' }))
        Write-Output ("client check: {0}" -f $planRec.clientCheck)
        foreach ($x in $findings) { Write-Output "  finding: $x" }
        Write-Output 'DRY RUN: nothing was saved.'
        Write-Output "journal: $JournalDir"
        if ($findings.Count) { exit 3 }
        exit 0
    }

    $beforeText = Read-JournalText $JournalDir 'before.json'
    $candText = Read-JournalText $JournalDir 'candidate.json'
    if ((Get-TextHash $beforeText) -ne $plan['beforeSha256'] -or (Get-TextHash $candText) -ne $plan['candidateSha256']) { Stop-Run 'E_JOURNAL' 'journal files do not match plan.json hashes.' }
    if ($plan['clientCheck'] -ne 'PASS') { Stop-Run 'E_PLAN' 'plan client check did not pass.' }
    if ($plan['domainId'] -cne $DomainId) { Stop-Run 'E_DOMAIN' 'domain id differs from the plan.' }

    if ($Mode -eq 'Readback') {
        $rec = [ordered]@{
            mode = 'Readback'; atUtc = (Get-Date).ToUniversalTime().ToString('o'); liveSha256 = $liveHash
            vsCandidate = (Compare-PcLive $live $candText); vsBefore = (Compare-PcLive $live $beforeText)
            nvsChangedVsPlan = @((Get-PcNvsState).GetEnumerator() | Where-Object { -not $plan['nvsBefore'].Contains($_.Key) -or $plan['nvsBefore'][$_.Key] -ne $_.Value } | ForEach-Object { $_.Key })
        }
        Save-JournalJson $JournalDir ("readback-{0}.json" -f (Get-Date -Format 'yyyyMMdd-HHmmss')) $rec
        $rec.GetEnumerator() | ForEach-Object { Write-Output ("{0}: {1}" -f $_.Key, (@($_.Value) -join ', ')) }
        exit 0
    }

    if ($Mode -eq 'Apply') {
        if (Test-Path -LiteralPath (Join-Path $JournalDir 'apply.json')) { Stop-Run 'E_JOURNAL' 'this plan was already applied; make a new plan.' }
        if ($liveHash -ne $plan['beforeSha256']) { Stop-Run 'E_STALE_PLAN' 'live configuration differs from the plan before-image. Nothing was saved.' }
        $textToSave = $candText
    } else {
        $applyRec = ConvertFrom-MdcJson (Read-JournalText $JournalDir 'apply.json')
        if (Test-Path -LiteralPath (Join-Path $JournalDir 'rollback.json')) { Stop-Run 'E_JOURNAL' 'this plan was already rolled back.' }
        if ($liveHash -ne $applyRec['readbackSha256']) { Stop-Run 'E_STALE_PLAN' 'live configuration differs from the apply readback. Nothing was saved.' }
        $textToSave = $beforeText
    }

    Write-Output ("{0}: save {1} bytes (sha256 {2}) to testVault Property Calculator v2 configuration." -f $Mode, $Utf8NoBom.GetByteCount($textToSave), (Get-TextHash $textToSave))
    Write-Output 'Keep the Admin Other Applications node closed until this run ends.'
    $typed = Read-Host "Type $ExpectedVaultName to $Mode"
    if (-not (Test-TypedConfirmation $typed)) { Stop-Run 'E_NOT_APPROVED' 'confirmation not typed. Nothing was saved.' }

    $nvsPre = Get-PcNvsState
    $startUtc = (Get-Date).ToUniversalTime().ToString('o')
    $response = $null; $saveError = $null
    try { $response = Invoke-PcDef $writeDef $textToSave $true } catch { $saveError = ($_.Exception.Message -split "`n")[0] }
    if ($null -ne $response) { Save-JournalText $JournalDir ("{0}-response.txt" -f $Mode.ToLowerInvariant()) $response }
    $after = Invoke-PcDef $readDef $null $false
    Save-JournalText $JournalDir ("{0}-readback.json" -f $Mode.ToLowerInvariant()) $after
    $nvsPost = Get-PcNvsState
    $cmp = Compare-PcLive $after $textToSave
    $rec = [ordered]@{
        mode = $Mode; startedUtc = $startUtc; finishedUtc = (Get-Date).ToUniversalTime().ToString('o')
        savedSha256 = (Get-TextHash $textToSave); saveError = $saveError
        responseBytes = $(if ($null -ne $response) { $Utf8NoBom.GetByteCount($response) } else { $null })
        readbackSha256 = (Get-TextHash $after); readbackVsExpected = $cmp
        nvsKeysBefore = @($nvsPre.Keys); nvsKeysAfter = @($nvsPost.Keys)
        nvsChanged = @(@($nvsPost.Keys) + @($nvsPre.Keys) | Sort-Object -Unique | Where-Object { $nvsPre[$_] -ne $nvsPost[$_] })
    }
    Save-JournalJson $JournalDir ("{0}.json" -f $Mode.ToLowerInvariant()) $rec
    $rec.GetEnumerator() | ForEach-Object { Write-Output ("{0}: {1}" -f $_.Key, (@($_.Value) -join ', ')) }
    if ($saveError) { exit 5 }
    if ($cmp -eq 'different') { exit 4 }
    exit 0
} finally {
    try { $vault.LogOutSilent() } catch { }
    try { $server.Disconnect() } catch { }
}
