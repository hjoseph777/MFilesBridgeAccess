<#
.SYNOPSIS
    Config control Phase 2B spike (PRD D63): write Metadata Card Configuration through the server's
    built-in configuration domain, with before-image, readback and rollback. testVault only.

.DESCRIPTION
    Plan: docs/programmatic_Config_controlPhase2B-WritePlan.md. Same server calls as M-Files Admin:
    ExecuteVaultExtensionMethod("MFiles.VaultSettings.BuiltInVaultExtensionMethod", ["MetadataCard", <op>, ...]).

    Modes:
      Plan     (default, dry run) GetDomain, GetConfiguration (before-image), build the candidate
               (identity when no -ChangeFile), client check, structural diff. No save.
               Creates the journal folder local\config-journal\mdcard-<timestamp>\.
      Apply    Interactive console and typed testVault only. Live hash must equal the plan's
               before-image hash (else E_STALE_PLAN). SaveConfiguration(candidate), then readback.
      Readback GetConfiguration and compare with the journal (candidate and before-image). No save.
      Rollback Interactive console and typed testVault only. Live hash must equal the apply readback
               hash (else E_STALE_PLAN). SaveConfiguration(before-image), then readback.

    Guards: vault name testVault and GUID {A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}; only the server-named
    definitions with method MFiles.VaultSettings.BuiltInVaultExtensionMethod and domain MetadataCard;
    SaveConfiguration only after the typed confirmation; additive changes with ZZ_SPIKE_ names only;
    alias-only references. Configuration text is never printed: console shows sizes, hashes and key names.

    Change file (JSON): { "addPropertyGroups": ["ZZ_SPIKE_PG"], "addRules": [ { "Name": "ZZ_SPIKE_Rule", ... } ] }
    A rule without "Guid" gets a new lower-case GUID (the Admin editor format).

.EXAMPLE
    pwsh -NoProfile -File .\scripts\spikes\spike-config-mdcard-save.ps1 -Mode Plan
    pwsh -NoProfile -File .\scripts\spikes\spike-config-mdcard-save.ps1 -Mode Apply -JournalDir .\local\config-journal\mdcard-<timestamp>
    pwsh -NoProfile -File .\scripts\spikes\spike-config-mdcard-save.ps1 -Mode Rollback -JournalDir .\local\config-journal\mdcard-<timestamp>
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

$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'   # testVault, per docs/PROGRESS.md
$BuiltInMethod = 'MFiles.VaultSettings.BuiltInVaultExtensionMethod'
$Domain = 'MetadataCard'
$ReadOps = @('GetDomain', 'GetConfiguration')
$WriteOp = 'SaveConfiguration'
$SpikePrefix = 'ZZ_SPIKE_'
$NvsNamespaces = @('M-Files.Core.MetadataCard.Configuration', 'M-Files.Core.MetadataCard.Configuration.RuleSets')
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# ---------- Pure helpers (also used by the offline test) ----------

function Get-TextHash([string]$Text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return (($sha.ComputeHash($Utf8NoBom.GetBytes([string]$Text)) | ForEach-Object { $_.ToString('X2') }) -join '') }
    finally { $sha.Dispose() }
}

function ConvertFrom-MdcJson([string]$Text) {
    return (ConvertFrom-Json -InputObject $Text -AsHashtable -Depth 200 -NoEnumerate)
}

function Test-IsList($Value) {
    return ($null -ne $Value -and $Value -is [System.Collections.IList] -and $Value -isnot [string])
}

# String escaping as JavaScript JSON.stringify does it (no escaping of '/' or non-ASCII).
function ConvertTo-JsString([string]$Text) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    foreach ($ch in $Text.ToCharArray()) {
        $c = [int]$ch
        switch ($c) {
            0x22 { [void]$sb.Append('\"'); continue }
            0x5C { [void]$sb.Append('\\'); continue }
            0x08 { [void]$sb.Append('\b'); continue }
            0x0C { [void]$sb.Append('\f'); continue }
            0x0A { [void]$sb.Append('\n'); continue }
            0x0D { [void]$sb.Append('\r'); continue }
            0x09 { [void]$sb.Append('\t'); continue }
            default {
                if ($c -lt 0x20) { [void]$sb.Append(('\u{0:x4}' -f $c)) } else { [void]$sb.Append($ch) }
            }
        }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}

# Serializer matching the Admin editor: JSON.stringify(conf, null, 4) with CRLF line endings.
function ConvertTo-MdcText($Value) {
    $nl = "`r`n"
    function Write-Node($Node, [int]$Depth) {
        $pad = ' ' * (4 * ($Depth + 1)); $padEnd = ' ' * (4 * $Depth)
        if ($null -eq $Node) { return 'null' }
        if ($Node -is [bool]) { if ($Node) { return 'true' } else { return 'false' } }
        if ($Node -is [string]) { return (ConvertTo-JsString $Node) }
        if ($Node -is [System.Collections.IDictionary]) {
            if ($Node.Count -eq 0) { return '{}' }
            $parts = foreach ($k in $Node.Keys) { $pad + (ConvertTo-JsString ([string]$k)) + ': ' + (Write-Node $Node[$k] ($Depth + 1)) }
            return '{' + $nl + (@($parts) -join (',' + $nl)) + $nl + $padEnd + '}'
        }
        if (Test-IsList $Node) {
            if ($Node.Count -eq 0) { return '[]' }
            $parts = foreach ($i in $Node) { $pad + (Write-Node $i ($Depth + 1)) }
            return '[' + $nl + (@($parts) -join (',' + $nl)) + $nl + $padEnd + ']'
        }
        if ($Node -is [double] -or $Node -is [single] -or $Node -is [decimal]) {
            return ([double]$Node).ToString('R', [Globalization.CultureInfo]::InvariantCulture)
        }
        if ($Node -is [ValueType]) { return ([string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0}', $Node)) }
        throw "serializer: unsupported value type $($Node.GetType().FullName)"
    }
    return (Write-Node $Value 0)
}

# Canonical compact form for content comparison (key order kept, whitespace removed).
function Get-CanonicalJson($Value) {
    return (ConvertTo-Json -InputObject $Value -Depth 100 -Compress)
}

function Get-RuleList($Conf) {
    if ($Conf -is [System.Collections.IDictionary] -and $Conf.Contains('Rules') -and (Test-IsList $Conf['Rules'])) { return $Conf['Rules'] }
    return @()
}

function Get-AllRules($Rules) {
    $out = New-Object System.Collections.ArrayList
    foreach ($r in @($Rules)) {
        [void]$out.Add($r)
        if ($r -is [System.Collections.IDictionary] -and $r.Contains('SubRules') -and (Test-IsList $r['SubRules'])) {
            foreach ($s in @(Get-AllRules $r['SubRules'])) { [void]$out.Add($s) }
        }
    }
    return $out
}

function Test-Unique($Items) {
    $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($i in @($Items)) { if (-not $set.Add([string]$i)) { return $false } }
    return $true
}

# Alias-only reference (Hard rule 11): a non-empty string that is not a number and not a GUID.
function Test-AliasReference($Ref) {
    if ($Ref -isnot [string] -or [string]::IsNullOrWhiteSpace($Ref)) { return $false }
    $n = 0L; $g = [guid]::Empty
    if ([long]::TryParse($Ref.Trim(), [ref]$n)) { return $false }
    if ([guid]::TryParse($Ref.Trim(), [ref]$g)) { return $false }
    return $true
}

# Build the candidate from the before-image and a change object. Returns the candidate object.
function New-MdcCandidate($Before, $Change) {
    $cand = ConvertFrom-MdcJson (ConvertTo-Json -InputObject $Before -Depth 100 -Compress)
    if ($null -eq $Change) { return $cand }
    foreach ($k in @($Change.Keys)) {
        if (@('addPropertyGroups', 'addRules') -notcontains $k) { throw "E_INPUT: change file key '$k' not supported" }
    }
    if ($Change.Contains('addPropertyGroups')) {
        if (-not $cand.Contains('PropertyGroups')) { $cand['PropertyGroups'] = New-Object System.Collections.ArrayList }
        $list = New-Object System.Collections.ArrayList
        foreach ($x in @($cand['PropertyGroups'])) { [void]$list.Add($x) }
        foreach ($x in @($Change['addPropertyGroups'])) { [void]$list.Add($x) }
        $cand['PropertyGroups'] = $list
    }
    if ($Change.Contains('addRules')) {
        $list = New-Object System.Collections.ArrayList
        foreach ($x in @(Get-RuleList $cand)) { [void]$list.Add($x) }
        foreach ($r in @($Change['addRules'])) {
            if ($r -is [System.Collections.IDictionary] -and -not $r.Contains('Guid')) { $r['Guid'] = [guid]::NewGuid().ToString('D') }
            [void]$list.Add($r)
        }
        $cand['Rules'] = $list
    }
    return $cand
}

# Client check (replaces the server Validate, which returns [] for any input). Returns findings; empty = pass.
function Test-MdcCandidate($Before, $Candidate) {
    $f = New-Object System.Collections.ArrayList
    if ($Candidate -isnot [System.Collections.IDictionary]) { [void]$f.Add('root: not a JSON object'); return $f }
    foreach ($k in $Candidate.Keys) {
        if (@('Version', 'PropertyGroups', 'Rules', 'Debug') -notcontains $k) { [void]$f.Add("root: unknown member '$k'") }
    }
    if ($Candidate.Contains('Debug') -and $Candidate['Debug'] -eq $true) { [void]$f.Add('root: Debug true is not allowed') }
    if ($Candidate.Contains('Version') -and $Candidate['Version'] -isnot [string]) { [void]$f.Add('root: Version is not a string') }

    $groups = @()
    if ($Candidate.Contains('PropertyGroups')) {
        if (-not (Test-IsList $Candidate['PropertyGroups'])) { [void]$f.Add('PropertyGroups: not an array') }
        else {
            $groups = @($Candidate['PropertyGroups'])
            foreach ($g in $groups) { if ($g -isnot [string] -or [string]::IsNullOrWhiteSpace($g)) { [void]$f.Add('PropertyGroups: item is not a non-empty string') } }
            if (-not (Test-Unique $groups)) { [void]$f.Add('PropertyGroups: names are not unique') }
        }
    }
    if ($Candidate.Contains('Rules') -and -not (Test-IsList $Candidate['Rules'])) { [void]$f.Add('Rules: not an array'); return $f }

    $allRules = @(Get-AllRules @(Get-RuleList $Candidate))
    $guids = @()
    foreach ($r in $allRules) {
        if ($r -isnot [System.Collections.IDictionary]) { [void]$f.Add('Rules: item is not an object'); continue }
        $name = if ($r.Contains('Name')) { $r['Name'] } else { $null }
        if ($name -isnot [string] -or [string]::IsNullOrWhiteSpace($name)) { [void]$f.Add('rule: Name missing or empty'); $name = '(no name)' }
        $g = [guid]::Empty
        if (-not $r.Contains('Guid') -or $r['Guid'] -isnot [string] -or -not [guid]::TryParse($r['Guid'], [ref]$g)) { [void]$f.Add("rule '$name': Guid missing or not a GUID") }
        else { $guids += $g }
        if ($r.Contains('Filter') -and $null -ne $r['Filter']) {
            $flt = $r['Filter']
            if ($flt -isnot [System.Collections.IDictionary]) { [void]$f.Add("rule '$name': Filter is not an object") }
            else {
                foreach ($op in @('ObjectTypeOperator', 'ClassOperator')) {
                    if ($flt.Contains($op) -and @('IsAnyOf', 'IsNoneOf') -cnotcontains $flt[$op]) { [void]$f.Add("rule '$name': $op not IsAnyOf or IsNoneOf") }
                }
                foreach ($refKey in @('ObjectType', 'Class')) {
                    if ($flt.Contains($refKey) -and $null -ne $flt[$refKey]) {
                        if (-not (Test-IsList $flt[$refKey])) { [void]$f.Add("rule '$name': Filter.$refKey is not an array") }
                        else { foreach ($x in @($flt[$refKey])) { if (-not (Test-AliasReference $x)) { [void]$f.Add("rule '$name': Filter.$refKey reference is not an alias") } } }
                    }
                }
            }
        }
        if ($r.Contains('Behavior') -and $null -ne $r['Behavior']) {
            $b = $r['Behavior']
            if ($b -isnot [System.Collections.IDictionary]) { [void]$f.Add("rule '$name': Behavior is not an object") }
            else {
                if ($b.Contains('Groups') -and $null -ne $b['Groups']) {
                    foreach ($bg in @($b['Groups'])) {
                        if ($bg -isnot [System.Collections.IDictionary] -or -not $bg.Contains('GroupName') -or $groups -cnotcontains $bg['GroupName']) { [void]$f.Add("rule '$name': Behavior.Groups item names a group not in PropertyGroups") }
                    }
                }
                if ($b.Contains('Properties') -and $null -ne $b['Properties']) {
                    foreach ($bp in @($b['Properties'])) {
                        if ($bp -isnot [System.Collections.IDictionary] -or -not $bp.Contains('Property') -or -not (Test-AliasReference $bp['Property'])) { [void]$f.Add("rule '$name': Behavior.Properties item has no alias Property") }
                        elseif ($bp.Contains('Group') -and $null -ne $bp['Group'] -and $groups -cnotcontains $bp['Group']) { [void]$f.Add("rule '$name': Behavior.Properties item names a group not in PropertyGroups") }
                    }
                }
            }
        }
    }
    if (-not (Test-Unique $guids)) { [void]$f.Add('Rules: Guid values are not unique') }

    # Additive only: everything in the before-image stays, unchanged; new names carry the ZZ_SPIKE_ prefix.
    if ($Before -is [System.Collections.IDictionary]) {
        foreach ($k in $Before.Keys) {
            if (@('PropertyGroups', 'Rules') -contains $k) { continue }
            if (-not $Candidate.Contains($k) -or (Get-CanonicalJson $Before[$k]) -cne (Get-CanonicalJson $Candidate[$k])) { [void]$f.Add("additive: root member '$k' changed or removed") }
        }
        $bg = @(if ($Before.Contains('PropertyGroups')) { $Before['PropertyGroups'] })
        for ($i = 0; $i -lt $bg.Count; $i++) {
            if ($i -ge $groups.Count -or $groups[$i] -cne $bg[$i]) { [void]$f.Add('additive: existing PropertyGroups changed, removed or reordered'); break }
        }
        for ($i = $bg.Count; $i -lt $groups.Count; $i++) {
            if (-not ([string]$groups[$i]).StartsWith($SpikePrefix, [StringComparison]::Ordinal)) { [void]$f.Add('additive: new property group name lacks the ZZ_SPIKE_ prefix') }
        }
        $br = @(Get-RuleList $Before); $cr = @(Get-RuleList $Candidate)
        for ($i = 0; $i -lt $br.Count; $i++) {
            if ($i -ge $cr.Count -or (Get-CanonicalJson $br[$i]) -cne (Get-CanonicalJson $cr[$i])) { [void]$f.Add('additive: existing rule changed, removed or reordered'); break }
        }
        for ($i = $br.Count; $i -lt $cr.Count; $i++) {
            foreach ($nr in @(Get-AllRules @(, $cr[$i]))) {
                if ($nr -isnot [System.Collections.IDictionary] -or -not ([string]$nr['Name']).StartsWith($SpikePrefix, [StringComparison]::Ordinal)) { [void]$f.Add('additive: new rule name lacks the ZZ_SPIKE_ prefix') }
            }
        }
    }
    return $f
}

# Structural diff without values: counts and names of added items only.
function Get-MdcDiff($Before, $Candidate) {
    $bg = @(if ($Before.Contains('PropertyGroups')) { $Before['PropertyGroups'] })
    $cg = @(if ($Candidate.Contains('PropertyGroups')) { $Candidate['PropertyGroups'] })
    $br = @(Get-RuleList $Before); $cr = @(Get-RuleList $Candidate)
    return [ordered]@{
        propertyGroupsBefore = $bg.Count
        propertyGroupsAfter  = $cg.Count
        propertyGroupsAdded  = @($cg | Select-Object -Skip $bg.Count)
        rulesBefore          = $br.Count
        rulesAfter           = $cr.Count
        rulesAdded           = @($cr | Select-Object -Skip $br.Count | ForEach-Object { [string]$_['Name'] })
        rootKeysBefore       = @($Before.Keys)
        rootKeysAfter        = @($Candidate.Keys)
    }
}

function Test-VaultIdentity([string]$Name, [string]$Guid) {
    $g = [guid]::Empty
    if (-not [guid]::TryParse($Guid, [ref]$g)) { return $false }
    return ([string]::Equals($Name, $ExpectedVaultName, [StringComparison]::Ordinal) -and $g -eq $ExpectedVaultGuid)
}

function Test-TypedConfirmation([string]$Typed) {
    return [string]::Equals($Typed, $ExpectedVaultName, [StringComparison]::Ordinal)
}

function Test-InteractiveConsole {
    if ([Console]::IsInputRedirected -or -not [Environment]::UserInteractive) { return $false }
    if ($Host.Name -cne 'ConsoleHost') { return $false }
    return (@([Environment]::GetCommandLineArgs() | Where-Object { $_ -ieq '-NonInteractive' -or $_ -ieq '-noni' }).Count -eq 0)
}

# Checks a server-named definition and builds the JSON params string. $AllowWrite arms SaveConfiguration.
function Get-DefinitionParams($Def, [string]$Text, [bool]$AllowWrite) {
    if ($null -eq $Def -or $Def -isnot [System.Collections.IDictionary]) { throw 'guard: missing definition' }
    if ($Def['method'] -cne $BuiltInMethod) { throw "guard: method not allowed" }
    $params = New-Object System.Collections.ArrayList
    foreach ($p in @($Def['params'])) { [void]$params.Add($p) }
    if ($params.Count -lt 2 -or $params[0] -cne $Domain) { throw 'guard: domain not MetadataCard' }
    $op = [string]$params[1]
    $isWrite = ($op -ceq $WriteOp)
    if (-not $isWrite -and $ReadOps -cnotcontains $op) { throw "guard: operation '$op' not allowed" }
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

# Dot-sourcing (offline test) loads the helpers only.
if ($MyInvocation.InvocationName -eq '.') { return }

# ---------- Main ----------

function Stop-Run([string]$Code, [string]$Message) {
    Write-Output ("refused: {0}; {1}" -f $Code, $Message)
    exit 1
}
function Save-JournalText([string]$Dir, [string]$Name, [string]$Text) {
    [IO.File]::WriteAllBytes((Join-Path $Dir $Name), $Utf8NoBom.GetBytes($Text))
    Write-Output ("saved {0}: {1} bytes, sha256 {2}" -f $Name, $Utf8NoBom.GetByteCount($Text), (Get-TextHash $Text))
}
function Read-JournalText([string]$Dir, [string]$Name) {
    $p = Join-Path $Dir $Name
    if (-not (Test-Path -LiteralPath $p)) { Stop-Run 'E_JOURNAL' "journal file $Name not found." }
    return [IO.File]::ReadAllText($p, $Utf8NoBom)
}
function Save-JournalJson([string]$Dir, [string]$Name, $Obj) {
    [IO.File]::WriteAllText((Join-Path $Dir $Name), (ConvertTo-Json -InputObject $Obj -Depth 20), $Utf8NoBom)
}

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
if (-not $InteropDll) { $InteropDll = Join-Path $RepoRoot 'IngestionPropertiesMfiles\Interop.MFilesAPI.dll' }

if ($Mode -ne 'Plan') {
    if (-not $JournalDir) { Stop-Run 'E_INPUT' "-Mode $Mode needs -JournalDir." }
    $JournalDir = (Resolve-Path -LiteralPath $JournalDir).Path
    $journalRoot = [IO.Path]::GetFullPath((Join-Path $RepoRoot 'local\config-journal'))
    if (-not $JournalDir.StartsWith($journalRoot, [StringComparison]::OrdinalIgnoreCase)) { Stop-Run 'E_JOURNAL' 'journal must be under local\config-journal.' }
} elseif ($JournalDir) { Stop-Run 'E_INPUT' '-Mode Plan creates its own journal; do not pass -JournalDir.' }

$writeMode = @('Apply', 'Rollback') -contains $Mode
if ($writeMode -and -not (Test-InteractiveConsole)) {
    Stop-Run 'E_NOT_APPROVED' "-Mode $Mode needs an interactive console for the typed testVault confirmation. Nothing was saved."
}

# Offline preparation before any connection.
$change = $null
if ($Mode -eq 'Plan' -and $ChangeFile) {
    try { $change = ConvertFrom-MdcJson ([IO.File]::ReadAllText((Resolve-Path -LiteralPath $ChangeFile).Path, $Utf8NoBom)) }
    catch { Stop-Run 'E_INPUT' 'change file is not valid JSON.' }
    if ($change -isnot [System.Collections.IDictionary]) { Stop-Run 'E_INPUT' 'change file root must be an object.' }
}
$plan = $null
if ($Mode -ne 'Plan') {
    $plan = ConvertFrom-MdcJson (Read-JournalText $JournalDir 'plan.json')
    if ($plan['vaultGuid'] -ne $ExpectedVaultGuid.ToString('B').ToUpperInvariant()) { Stop-Run 'E_TARGET' 'journal is not for testVault.' }
}

# Connect (administrative session, same pattern as the read probes).
Add-Type -Path (Resolve-Path -LiteralPath $InteropDll).Path
$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($ExpectedVaultGuid.ToString('B').ToUpperInvariant())
try {
    if (-not (Test-VaultIdentity ([string]$vault.Name) ([string]$vault.GetGUID()))) { Stop-Run 'E_TARGET' 'connected vault is not testVault by name and GUID. Nothing was saved.' }
    $ops = $vault.ExtensionMethodOperations
    $nvs = $vault.NamedValueStorageOperations

    function Invoke-Def($Def, [string]$Text, [bool]$AllowWrite) {
        $p = Get-DefinitionParams $Def $Text $AllowWrite
        return [string]$ops.ExecuteVaultExtensionMethod($BuiltInMethod, $p)
    }
    function Get-Src($D) { if ($D -is [System.Collections.IDictionary] -and $D.Contains('source') -and $D['source']) { return $D['source'] } return $D }
    # NVS markers and converted copies, as hashes only (the marker text holds a user ID).
    function Get-NvsState {
        $state = [ordered]@{}
        foreach ($ns in $NvsNamespaces) {
            $nv = $nvs.GetNamedValues(3, $ns)   # 3 = MFConfigurationValue (Confirmed, P1-1 enum read)
            foreach ($k in @($nv.Names)) { $state["$ns|$k"] = Get-TextHash ([string]$nv.Value($k)) }
        }
        return $state
    }

    $domainJson = Invoke-Def @{ method = $BuiltInMethod; params = @($Domain, 'GetDomain') } $null $false
    $domainDef = ConvertFrom-MdcJson $domainJson
    $confSrc = Get-Src $domainDef['configuration']
    $readDef = $confSrc['read']; $writeDef = $confSrc['write']
    if ($null -eq $writeDef -or @($writeDef['params'])[1] -cne $WriteOp) { Stop-Run 'E_DOMAIN' 'server write definition is not SaveConfiguration. Nothing was saved.' }
    $live = Invoke-Def $readDef $null $false
    $liveHash = Get-TextHash $live

    if ($Mode -eq 'Plan') {
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $JournalDir = Join-Path $RepoRoot "local\config-journal\mdcard-$stamp"
        New-Item -ItemType Directory -Path $JournalDir -Force | Out-Null
        Save-JournalText $JournalDir 'getdomain.json' $domainJson
        Save-JournalText $JournalDir 'before.json' $live
        $beforeObj = ConvertFrom-MdcJson $live
        if ($null -eq $change) { $candText = $live; $identity = $true }
        else {
            $candObj = New-MdcCandidate $beforeObj $change
            $candText = ConvertTo-MdcText $candObj; $identity = $false
        }
        $candObj = ConvertFrom-MdcJson $candText
        $findings = @(Test-MdcCandidate $beforeObj $candObj)
        Save-JournalText $JournalDir 'candidate.json' $candText
        $diff = Get-MdcDiff $beforeObj $candObj
        $nvsState = Get-NvsState
        $planRec = [ordered]@{
            step = 'Config control Phase 2B (PRD D63)'; mode = 'Plan'; vaultName = $ExpectedVaultName
            vaultGuid = $ExpectedVaultGuid.ToString('B').ToUpperInvariant(); createdUtc = (Get-Date).ToUniversalTime().ToString('o')
            identity = $identity; beforeSha256 = $liveHash; candidateSha256 = (Get-TextHash $candText)
            changeFileSha256 = $(if ($ChangeFile) { Get-TextHash ([IO.File]::ReadAllText((Resolve-Path -LiteralPath $ChangeFile).Path, $Utf8NoBom)) } else { $null })
            clientCheck = $(if ($findings.Count -eq 0) { 'PASS' } else { 'FAIL' }); findings = $findings
            diff = $diff; nvsBefore = $nvsState; writeDefinitionParams = @($writeDef['params']); writeMap = $writeDef['map']
        }
        Save-JournalJson $JournalDir 'plan.json' $planRec
        Write-Output ("identity save: {0}" -f $identity)
        Write-Output ("property groups: {0} -> {1}; rules: {2} -> {3}" -f $diff.propertyGroupsBefore, $diff.propertyGroupsAfter, $diff.rulesBefore, $diff.rulesAfter)
        if ($diff.propertyGroupsAdded.Count) { Write-Output ("added groups: {0}" -f ($diff.propertyGroupsAdded -join ', ')) }
        if ($diff.rulesAdded.Count) { Write-Output ("added rules: {0}" -f ($diff.rulesAdded -join ', ')) }
        Write-Output ("client check: {0}" -f $planRec.clientCheck)
        foreach ($x in $findings) { Write-Output "  finding: $x" }
        Write-Output "journal: $JournalDir"
        if ($findings.Count) { exit 3 }
        exit 0
    }

    $beforeText = Read-JournalText $JournalDir 'before.json'
    $candText = Read-JournalText $JournalDir 'candidate.json'
    if ((Get-TextHash $beforeText) -ne $plan['beforeSha256'] -or (Get-TextHash $candText) -ne $plan['candidateSha256']) { Stop-Run 'E_JOURNAL' 'journal files do not match plan.json hashes.' }
    if ($plan['clientCheck'] -ne 'PASS') { Stop-Run 'E_PLAN' 'plan client check did not pass.' }

    function Compare-Live([string]$Text, [string]$Expected) {
        if ((Get-TextHash $Text) -eq (Get-TextHash $Expected)) { return 'bytes-equal' }
        try { if ((Get-CanonicalJson (ConvertFrom-MdcJson $Text)) -ceq (Get-CanonicalJson (ConvertFrom-MdcJson $Expected))) { return 'content-equal' } } catch { }
        return 'different'
    }

    if ($Mode -eq 'Readback') {
        $nvsNow = Get-NvsState
        $rec = [ordered]@{
            mode = 'Readback'; atUtc = (Get-Date).ToUniversalTime().ToString('o'); liveSha256 = $liveHash
            vsCandidate = (Compare-Live $live $candText); vsBefore = (Compare-Live $live $beforeText)
            nvsCopyDefaultEqualsLive = ($nvsNow["$($NvsNamespaces[0])|default"] -eq $liveHash)
            nvsChangedVsPlan = @($nvsNow.Keys | Where-Object { $plan['nvsBefore'][$_] -ne $nvsNow[$_] })
        }
        Save-JournalJson $JournalDir ("readback-{0}.json" -f (Get-Date -Format 'yyyyMMdd-HHmmss')) $rec
        $rec.GetEnumerator() | ForEach-Object { Write-Output ("{0}: {1}" -f $_.Key, (@($_.Value) -join ', ')) }
        exit 0
    }

    # Apply or Rollback.
    if ($Mode -eq 'Apply') {
        if (Test-Path -LiteralPath (Join-Path $JournalDir 'apply.json')) { Stop-Run 'E_JOURNAL' 'this plan was already applied; make a new plan.' }
        if ($liveHash -ne $plan['beforeSha256']) { Stop-Run 'E_STALE_PLAN' 'live configuration differs from the plan before-image. Nothing was saved.' }
        $textToSave = $candText; $expected = $candText
    } else {
        $applyRec = ConvertFrom-MdcJson (Read-JournalText $JournalDir 'apply.json')
        if (Test-Path -LiteralPath (Join-Path $JournalDir 'rollback.json')) { Stop-Run 'E_JOURNAL' 'this plan was already rolled back.' }
        if ($liveHash -ne $applyRec['readbackSha256']) { Stop-Run 'E_STALE_PLAN' 'live configuration differs from the apply readback. Nothing was saved.' }
        $textToSave = $beforeText; $expected = $beforeText
    }

    Write-Output ("{0}: save {1} bytes (sha256 {2}) to testVault Metadata Card configuration." -f $Mode, $Utf8NoBom.GetByteCount($textToSave), (Get-TextHash $textToSave))
    Write-Output 'Keep the Admin Configurations node closed until this run ends.'
    $typed = Read-Host "Type $ExpectedVaultName to $Mode"
    if (-not (Test-TypedConfirmation $typed)) { Stop-Run 'E_NOT_APPROVED' 'confirmation not typed. Nothing was saved.' }

    $nvsPre = Get-NvsState
    $startUtc = (Get-Date).ToUniversalTime().ToString('o')
    $response = $null; $saveError = $null
    try { $response = Invoke-Def $writeDef $textToSave $true } catch { $saveError = $_.Exception.Message }
    if ($null -ne $response) { Save-JournalText $JournalDir ("{0}-response.txt" -f $Mode.ToLowerInvariant()) $response }
    $after = Invoke-Def $readDef $null $false
    Save-JournalText $JournalDir ("{0}-readback.json" -f $Mode.ToLowerInvariant()) $after
    $nvsPost = Get-NvsState
    $cmp = Compare-Live $after $expected
    $rec = [ordered]@{
        mode = $Mode; startedUtc = $startUtc; finishedUtc = (Get-Date).ToUniversalTime().ToString('o')
        savedSha256 = (Get-TextHash $textToSave); saveError = $saveError
        responseBytes = $(if ($null -ne $response) { $Utf8NoBom.GetByteCount($response) } else { $null })
        readbackSha256 = (Get-TextHash $after); readbackVsExpected = $cmp
        nvsChanged = @($nvsPost.Keys | Where-Object { $nvsPre[$_] -ne $nvsPost[$_] })
        nvsCopyDefaultEqualsReadback = ($nvsPost["$($NvsNamespaces[0])|default"] -eq (Get-TextHash $after))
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
