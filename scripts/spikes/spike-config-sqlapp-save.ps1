<#
.SYNOPSIS
    PRD D64 spike: write the SQL Query Vault Application configuration through the add-in's own configuration
    domain, with before-image, readback and rollback. testVault only.

.DESCRIPTION
    Same pattern as spike-config-mdcard-save.ps1 (D63). Route: the add-in's Domains entry in NVS type 3
    namespace M-Files.Configuration.Domains, method Docned.SQL.VaultApplication.MFEventHandlerVaultExtensionMethod,
    params ["AdminConfigurationRequest", <domain id>, <operation>, <text>]. Operations named by GetDomain.

    Modes:
      Plan     (default, dry run) GetDomain, GetConfiguration (before-image), candidate from -ChangeFile,
               client check, add-in Validate (read operation), structural diff. No save.
               Creates the journal folder local\config-journal\sqlapp-<timestamp>\.
      Apply    Interactive console and typed testVault only. Live hash must equal the plan before-image hash
               (else E_STALE_PLAN). SaveConfiguration(candidate), then readback.
      Readback GetConfiguration and compare with the journal (candidate and before-image). No save.
      Rollback Interactive console and typed testVault only. Live hash must equal the apply readback hash
               (else E_STALE_PLAN). SaveConfiguration(before-image), then readback.

    D64 limits enforced by the client check: additive only; new WorkflowConfiguration names start with ZZ_SPIKE_;
    Enabled is "2" (False); no UpdateOnSuccess, UpdateOnFailure or Result (they write properties); every SQL call
    uses AuthenticationMethod "1" (Integrated Security), TaskType "1" (Get records), no Login, no Password,
    ZZ_SPIKE_ placeholder server and database, a SELECT command; workflow and state references, when present,
    are ZZ_SPIKE_ aliases. Rule 6: a before-image or candidate with a non-empty Login or Password stops the run.
    Configuration text is never printed: console shows sizes, hashes and names.

    Change file (JSON): { "addWorkflowConfigurations": [ { "Name": "ZZ_SPIKE_SQL", "Enabled": "2", ... } ] }

.EXAMPLE
    pwsh -NoProfile -File .\scripts\spikes\spike-config-sqlapp-save.ps1 -Mode Plan -ChangeFile .\blueprints\spikes\config-sqlapp-change.json
    pwsh -NoProfile -File .\scripts\spikes\spike-config-sqlapp-save.ps1 -Mode Apply -JournalDir .\local\config-journal\sqlapp-<timestamp>
    pwsh -NoProfile -File .\scripts\spikes\spike-config-sqlapp-save.ps1 -Mode Readback -JournalDir .\local\config-journal\sqlapp-<timestamp>
    pwsh -NoProfile -File .\scripts\spikes\spike-config-sqlapp-save.ps1 -Mode Rollback -JournalDir .\local\config-journal\sqlapp-<timestamp>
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
# The dot-sourced file has its own param block with the same names; save and restore this script's values.
$SqlArgs = @{ Mode = $Mode; ChangeFile = $ChangeFile; JournalDir = $JournalDir; InteropDll = $InteropDll; ServerHost = $ServerHost; Port = $Port }
. (Join-Path $PSScriptRoot 'spike-config-mdcard-save.ps1')
$Mode = $SqlArgs.Mode; $ChangeFile = $SqlArgs.ChangeFile; $JournalDir = $SqlArgs.JournalDir
$InteropDll = $SqlArgs.InteropDll; $ServerHost = $SqlArgs.ServerHost; $Port = $SqlArgs.Port

$SqlMethod = 'Docned.SQL.VaultApplication.MFEventHandlerVaultExtensionMethod'
$RequestTag = 'AdminConfigurationRequest'
$SqlReadOps = @('GetDomain', 'GetConfiguration', 'Validate')
$SqlWriteOp = 'SaveConfiguration'
$SqlNvsNamespace = 'Docned.SQL.VaultApplication'
$SqlNvsType = 8

$AllowedRoot = @('WorkflowConfigurations', 'CancelAllOperations')
$AllowedWfc = @('Name', 'MF_WF_SQL', 'Enabled', 'State', 'SQLCalls')
$AllowedCall = @('Name', 'ConnectionConfig', 'TaskType', 'CommandText', 'DebugMode')
$AllowedConn = @('ServerName', 'AuthenticationMethod', 'Database')
$SecretKeys = @('Login', 'Password')

# ---------- Pure helpers (also used by the offline test) ----------

# Rule 6: returns the paths of secret keys that hold a non-empty value. Values are never returned.
function Find-SqlSecrets($Node, [string]$Path = '$') {
    $hits = New-Object System.Collections.ArrayList
    if ($Node -is [System.Collections.IDictionary]) {
        foreach ($k in @($Node.Keys)) {
            $v = $Node[$k]
            if ($SecretKeys -contains [string]$k -and $null -ne $v -and -not ($v -is [string] -and $v.Length -eq 0)) { [void]$hits.Add("$Path.$k") }
            foreach ($h in @(Find-SqlSecrets $v "$Path.$k")) { [void]$hits.Add($h) }
        }
    } elseif (Test-IsList $Node) {
        for ($i = 0; $i -lt $Node.Count; $i++) { foreach ($h in @(Find-SqlSecrets $Node[$i] "$Path[$i]")) { [void]$hits.Add($h) } }
    }
    return $hits
}

function Get-WfcList($Conf) {
    if ($Conf -is [System.Collections.IDictionary] -and $Conf.Contains('WorkflowConfigurations') -and (Test-IsList $Conf['WorkflowConfigurations'])) { return $Conf['WorkflowConfigurations'] }
    return @()
}

function New-SqlCandidate($Before, $Change) {
    $cand = ConvertFrom-MdcJson (ConvertTo-Json -InputObject $Before -Depth 100 -Compress)
    if ($null -eq $Change) { return $cand }
    foreach ($k in @($Change.Keys)) { if ($k -cne 'addWorkflowConfigurations') { throw "E_INPUT: change file key '$k' not supported" } }
    $list = New-Object System.Collections.ArrayList
    foreach ($x in @(Get-WfcList $cand)) { [void]$list.Add($x) }
    foreach ($x in @($Change['addWorkflowConfigurations'])) { [void]$list.Add($x) }
    $cand['WorkflowConfigurations'] = $list
    return $cand
}

function Test-SpikeAlias($Ref, [string]$Prefix) {
    return ((Test-AliasReference $Ref) -and ([string]$Ref).StartsWith($Prefix, [StringComparison]::Ordinal))
}

# Client check for D64. Returns findings; empty = pass.
function Test-SqlCandidate($Before, $Candidate) {
    $f = New-Object System.Collections.ArrayList
    if ($Candidate -isnot [System.Collections.IDictionary]) { [void]$f.Add('root: not a JSON object'); return $f }
    foreach ($k in $Candidate.Keys) { if ($AllowedRoot -cnotcontains $k) { [void]$f.Add("root: unknown member '$k'") } }
    foreach ($s in @(Find-SqlSecrets $Candidate)) { [void]$f.Add("rule 6: secret value present at $s") }
    if ($Candidate.Contains('WorkflowConfigurations') -and -not (Test-IsList $Candidate['WorkflowConfigurations'])) { [void]$f.Add('WorkflowConfigurations: not an array'); return $f }

    # Additive: root members other than the list unchanged; existing entries unchanged and in order.
    if ($Before -is [System.Collections.IDictionary]) {
        foreach ($k in $Before.Keys) {
            if ($k -ceq 'WorkflowConfigurations') { continue }
            if (-not $Candidate.Contains($k) -or (Get-CanonicalJson $Before[$k]) -cne (Get-CanonicalJson $Candidate[$k])) { [void]$f.Add("additive: root member '$k' changed or removed") }
        }
        foreach ($k in $Candidate.Keys) {
            if ($k -cne 'WorkflowConfigurations' -and -not $Before.Contains($k)) { [void]$f.Add("additive: root member '$k' added") }
        }
    }
    $bw = @(Get-WfcList $Before); $cw = @(Get-WfcList $Candidate)
    for ($i = 0; $i -lt $bw.Count; $i++) {
        if ($i -ge $cw.Count -or (Get-CanonicalJson $bw[$i]) -cne (Get-CanonicalJson $cw[$i])) { [void]$f.Add('additive: existing WorkflowConfigurations entry changed, removed or reordered'); break }
    }

    $names = @()
    for ($i = $bw.Count; $i -lt $cw.Count; $i++) {
        $w = $cw[$i]
        if ($w -isnot [System.Collections.IDictionary]) { [void]$f.Add('entry: not an object'); continue }
        $n = if ($w.Contains('Name')) { $w['Name'] } else { $null }
        if ($n -isnot [string] -or -not $n.StartsWith($SpikePrefix, [StringComparison]::Ordinal)) { [void]$f.Add('entry: Name missing or lacks the ZZ_SPIKE_ prefix'); $n = '(no name)' }
        $names += $n
        foreach ($k in $w.Keys) { if ($AllowedWfc -cnotcontains $k) { [void]$f.Add("entry '$n': member '$k' not allowed by D64") } }
        if (-not $w.Contains('Enabled') -or $w['Enabled'] -isnot [string] -or $w['Enabled'] -cne '2') { [void]$f.Add("entry '$n': Enabled must be the string 2 (False); the add-in default is True") }
        if ($w.Contains('MF_WF_SQL') -and -not (Test-SpikeAlias $w['MF_WF_SQL'] 'WF.ZZ_SPIKE')) { [void]$f.Add("entry '$n': MF_WF_SQL is not a ZZ_SPIKE_ workflow alias") }
        if ($w.Contains('State') -and -not (Test-SpikeAlias $w['State'] 'WFS.ZZ_SPIKE')) { [void]$f.Add("entry '$n': State is not a ZZ_SPIKE_ state alias") }
        if ($w.Contains('MF_WF_SQL') -ne $w.Contains('State')) { [void]$f.Add("entry '$n': MF_WF_SQL and State must be both present or both absent") }
        $calls = @()
        if ($w.Contains('SQLCalls')) {
            if (-not (Test-IsList $w['SQLCalls'])) { [void]$f.Add("entry '$n': SQLCalls is not an array") } else { $calls = @($w['SQLCalls']) }
        }
        foreach ($c in $calls) {
            if ($c -isnot [System.Collections.IDictionary]) { [void]$f.Add("entry '$n': SQL call is not an object"); continue }
            $cn = if ($c.Contains('Name') -and $c['Name'] -is [string]) { $c['Name'] } else { '(no name)' }
            if (-not $cn.StartsWith($SpikePrefix, [StringComparison]::Ordinal)) { [void]$f.Add("entry '$n': SQL call name lacks the ZZ_SPIKE_ prefix") }
            foreach ($k in $c.Keys) { if ($AllowedCall -cnotcontains $k) { [void]$f.Add("call '$cn': member '$k' not allowed by D64") } }
            if (-not $c.Contains('TaskType') -or $c['TaskType'] -isnot [string] -or $c['TaskType'] -cne '1') { [void]$f.Add("call '$cn': TaskType must be the string 1 (Get records)") }
            $cmd = if ($c.Contains('CommandText')) { $c['CommandText'] } else { $null }
            if ($cmd -isnot [string] -or $cmd -notmatch '^\s*SELECT\s' -or $cmd -match ';') { [void]$f.Add("call '$cn': CommandText must be one SELECT statement") }
            $conn = if ($c.Contains('ConnectionConfig')) { $c['ConnectionConfig'] } else { $null }
            if ($conn -isnot [System.Collections.IDictionary]) { [void]$f.Add("call '$cn': ConnectionConfig missing"); continue }
            foreach ($k in $conn.Keys) { if ($AllowedConn -cnotcontains $k) { [void]$f.Add("call '$cn': ConnectionConfig member '$k' not allowed by D64") } }
            if (-not $conn.Contains('AuthenticationMethod') -or $conn['AuthenticationMethod'] -isnot [string] -or $conn['AuthenticationMethod'] -cne '1') { [void]$f.Add("call '$cn': AuthenticationMethod must be the string 1 (Integrated Security)") }
            foreach ($k in 'ServerName', 'Database') {
                if (-not $conn.Contains($k) -or $conn[$k] -isnot [string] -or -not $conn[$k].StartsWith($SpikePrefix, [StringComparison]::Ordinal)) { [void]$f.Add("call '$cn': $k must be a ZZ_SPIKE_ placeholder") }
            }
        }
    }
    if (-not (Test-Unique (@($bw | ForEach-Object { if ($_ -is [System.Collections.IDictionary] -and $_.Contains('Name')) { [string]$_['Name'] } }) + $names))) { [void]$f.Add('WorkflowConfigurations: Name values are not unique') }
    return $f
}

function Get-SqlDiff($Before, $Candidate) {
    $bw = @(Get-WfcList $Before); $cw = @(Get-WfcList $Candidate)
    return [ordered]@{
        entriesBefore = $bw.Count; entriesAfter = $cw.Count
        entriesAdded = @($cw | Select-Object -Skip $bw.Count | ForEach-Object { [string]$_['Name'] })
        rootKeysBefore = @($Before.Keys); rootKeysAfter = @($Candidate.Keys)
    }
}

# True when every member of $Expected is present in $Actual with an equal value (the add-in may add defaults).
function Test-ContainsJson($Expected, $Actual) {
    if ($Expected -is [System.Collections.IDictionary]) {
        if ($Actual -isnot [System.Collections.IDictionary]) { return $false }
        foreach ($k in $Expected.Keys) { if (-not $Actual.Contains($k) -or -not (Test-ContainsJson $Expected[$k] $Actual[$k])) { return $false } }
        return $true
    }
    if (Test-IsList $Expected) {
        if (-not (Test-IsList $Actual) -or $Actual.Count -ne $Expected.Count) { return $false }
        for ($i = 0; $i -lt $Expected.Count; $i++) { if (-not (Test-ContainsJson $Expected[$i] $Actual[$i])) { return $false } }
        return $true
    }
    return ((Get-CanonicalJson $Expected) -ceq (Get-CanonicalJson $Actual))
}

function Compare-SqlLive([string]$Text, [string]$Expected) {
    if ((Get-TextHash $Text) -eq (Get-TextHash $Expected)) { return 'bytes-equal' }
    try {
        $a = ConvertFrom-MdcJson $Text; $e = ConvertFrom-MdcJson $Expected
        if ((Get-CanonicalJson $a) -ceq (Get-CanonicalJson $e)) { return 'content-equal' }
        if (Test-ContainsJson $e $a) { return 'contains-expected' }
    } catch { }
    return 'different'
}

# Checks a server-named definition and builds the JSON params string. $AllowWrite arms SaveConfiguration.
function Get-SqlDefinitionParams($Def, [string]$DomainId, [string]$Text, [bool]$AllowWrite) {
    if ($null -eq $Def -or $Def -isnot [System.Collections.IDictionary]) { throw 'guard: missing definition' }
    if ($Def['method'] -cne $SqlMethod) { throw 'guard: method not allowed' }
    $params = New-Object System.Collections.ArrayList
    foreach ($p in @($Def['params'])) { [void]$params.Add($p) }
    if ($params.Count -lt 3 -or $params[0] -cne $RequestTag -or $params[1] -cne $DomainId) { throw 'guard: not the SQL Query Vault Application configuration domain' }
    $op = [string]$params[2]
    $isWrite = ($op -ceq $SqlWriteOp)
    if (-not $isWrite -and $SqlReadOps -cnotcontains $op) { throw "guard: operation '$op' not allowed" }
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
    if (-not $JournalDir.StartsWith($journalRoot, [StringComparison]::OrdinalIgnoreCase) -or (Split-Path -Leaf $JournalDir) -notlike 'sqlapp-*') { Stop-Run 'E_JOURNAL' 'journal must be local\config-journal\sqlapp-*.' }
} elseif ($JournalDir) { Stop-Run 'E_INPUT' '-Mode Plan creates its own journal; do not pass -JournalDir.' }

$writeMode = @('Apply', 'Rollback') -contains $Mode
if ($writeMode -and -not (Test-InteractiveConsole)) { Stop-Run 'E_NOT_APPROVED' "-Mode $Mode needs an interactive console for the typed testVault confirmation. Nothing was saved." }

$change = $null
if ($Mode -eq 'Plan') {
    if (-not $ChangeFile) { Stop-Run 'E_INPUT' '-Mode Plan needs -ChangeFile.' }
    try { $change = ConvertFrom-MdcJson ([IO.File]::ReadAllText((Resolve-Path -LiteralPath $ChangeFile).Path, $Utf8NoBom)) } catch { Stop-Run 'E_INPUT' 'change file is not valid JSON.' }
    if ($change -isnot [System.Collections.IDictionary]) { Stop-Run 'E_INPUT' 'change file root must be an object.' }
    if (@(Find-SqlSecrets $change).Count) { Stop-Run 'E_SECRET' 'change file holds a Login or Password value (rule 6).' }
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

    # Find the add-in's Domains entry by its read method.
    $entryParams = $null
    $domains = $nvs.GetNamedValues(3, 'M-Files.Configuration.Domains')
    foreach ($dk in @($domains.Names)) {
        try { $e = ([string]$domains.Value($dk)) | ConvertFrom-Json -AsHashtable } catch { continue }
        if ($e -is [System.Collections.IDictionary] -and $e.Contains('source') -and [string]$e['source']['read']['method'] -ceq $SqlMethod) {
            if ($null -ne $entryParams) { Stop-Run 'E_DOMAIN' 'more than one SQL Query Vault Application Domains entry.' }
            $entryParams = @($e['source']['read']['params'])
        }
    }
    if ($null -eq $entryParams -or $entryParams.Count -lt 3 -or $entryParams[0] -cne $RequestTag -or $entryParams[2] -cne 'GetDomain') { Stop-Run 'E_DOMAIN' 'SQL Query Vault Application Domains entry not found or not a GetDomain request.' }
    $DomainId = [string]$entryParams[1]

    function Invoke-SqlDef($Def, [string]$Text, [bool]$AllowWrite) { return [string]$ops.ExecuteVaultExtensionMethod($SqlMethod, (Get-SqlDefinitionParams $Def $DomainId $Text $AllowWrite)) }
    function Get-SqlNvsState {
        $state = [ordered]@{}
        $nv = $nvs.GetNamedValues($SqlNvsType, $SqlNvsNamespace)
        foreach ($k in @($nv.Names)) { $state["$SqlNvsNamespace|$k"] = Get-TextHash ([string]$nv.Value($k)) }
        return $state
    }

    $domainJson = Invoke-SqlDef @{ method = $SqlMethod; params = $entryParams } $null $false
    $domainDef = ConvertFrom-MdcJson $domainJson
    $confSrc = $domainDef['configuration']['source']
    $readDef = $confSrc['read']; $writeDef = $confSrc['write']
    if ($null -eq $writeDef -or @($writeDef['params'])[2] -cne $SqlWriteOp) { Stop-Run 'E_DOMAIN' 'server write definition is not SaveConfiguration. Nothing was saved.' }
    $live = Invoke-SqlDef $readDef $null $false
    $liveHash = Get-TextHash $live
    $liveObj = ConvertFrom-MdcJson $live
    if (@(Find-SqlSecrets $liveObj).Count) { Stop-Run 'E_SECRET' 'live configuration holds a Login or Password value; no before-image is stored (rule 6). Nothing was saved.' }

    if ($Mode -eq 'Plan') {
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $JournalDir = Join-Path $RepoRoot "local\config-journal\sqlapp-$stamp"
        New-Item -ItemType Directory -Path $JournalDir -Force | Out-Null
        Save-JournalText $JournalDir 'getdomain.json' $domainJson
        Save-JournalText $JournalDir 'before.json' $live
        $candObj = New-SqlCandidate $liveObj $change
        $candText = ConvertTo-MdcText $candObj
        $candObj = ConvertFrom-MdcJson $candText
        $findings = @(Test-SqlCandidate $liveObj $candObj)
        Save-JournalText $JournalDir 'candidate.json' $candText
        # The add-in's own Validate (a read operation). Result recorded, not trusted as a gate.
        $validate = [ordered]@{ called = $false }
        if ($domainDef.Contains('validation')) {
            $vText = Invoke-SqlDef $domainDef['validation']['source']['read'] $candText $false
            Save-JournalText $JournalDir 'validate-response.json' $vText
            $validate.called = $true; $validate.bytes = $Utf8NoBom.GetByteCount($vText)
            try { $vObj = ConvertFrom-MdcJson $vText; $validate.items = $(if (Test-IsList $vObj) { $vObj.Count } else { -1 }) } catch { $validate.items = -1 }
        }
        $diff = Get-SqlDiff $liveObj $candObj
        $planRec = [ordered]@{
            step = 'Config control, SQL Query Vault Application (PRD D64)'; mode = 'Plan'; vaultName = $ExpectedVaultName
            vaultGuid = $ExpectedVaultGuid.ToString('B').ToUpperInvariant(); createdUtc = (Get-Date).ToUniversalTime().ToString('o')
            domainId = $DomainId; beforeSha256 = $liveHash; candidateSha256 = (Get-TextHash $candText)
            changeFileSha256 = (Get-TextHash ([IO.File]::ReadAllText((Resolve-Path -LiteralPath $ChangeFile).Path, $Utf8NoBom)))
            clientCheck = $(if ($findings.Count -eq 0) { 'PASS' } else { 'FAIL' }); findings = $findings
            addinValidate = $validate; diff = $diff; nvsBefore = (Get-SqlNvsState); writeDefinitionParams = @($writeDef['params'] | Select-Object -First 3); writeMap = $writeDef['map']
        }
        Save-JournalJson $JournalDir 'plan.json' $planRec
        Write-Output ("WorkflowConfigurations: {0} -> {1}; added: {2}" -f $diff.entriesBefore, $diff.entriesAfter, ($diff.entriesAdded -join ', '))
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
            vsCandidate = (Compare-SqlLive $live $candText); vsBefore = (Compare-SqlLive $live $beforeText)
            nvsChangedVsPlan = @((Get-SqlNvsState).GetEnumerator() | Where-Object { $plan['nvsBefore'][$_.Key] -ne $_.Value } | ForEach-Object { $_.Key })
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

    Write-Output ("{0}: save {1} bytes (sha256 {2}) to testVault SQL Query Vault Application configuration." -f $Mode, $Utf8NoBom.GetByteCount($textToSave), (Get-TextHash $textToSave))
    Write-Output 'Keep the Admin Other Applications node closed until this run ends.'
    $typed = Read-Host "Type $ExpectedVaultName to $Mode"
    if (-not (Test-TypedConfirmation $typed)) { Stop-Run 'E_NOT_APPROVED' 'confirmation not typed. Nothing was saved.' }

    $nvsPre = Get-SqlNvsState
    $startUtc = (Get-Date).ToUniversalTime().ToString('o')
    $response = $null; $saveError = $null
    try { $response = Invoke-SqlDef $writeDef $textToSave $true } catch { $saveError = ($_.Exception.Message -split "`n")[0] }
    if ($null -ne $response) { Save-JournalText $JournalDir ("{0}-response.txt" -f $Mode.ToLowerInvariant()) $response }
    $after = Invoke-SqlDef $readDef $null $false
    Save-JournalText $JournalDir ("{0}-readback.json" -f $Mode.ToLowerInvariant()) $after
    $nvsPost = Get-SqlNvsState
    $cmp = Compare-SqlLive $after $textToSave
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
