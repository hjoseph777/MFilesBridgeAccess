<#
.SYNOPSIS
    READ-ONLY probe of the Property Calculator v2 configuration on testVault (PRD D6a).
    Same pattern as probe-sql-vaultapp-config-readonly.ps1.

.DESCRIPTION
    - Reads only. The only vault calls are NamedValueStorageOperations.GetNamedValues and
      ExtensionMethodOperations.ExecuteVaultExtensionMethod with GetDomain and the Get* read operations
      named below. No Set, Remove, Save, Validate or command execution exists in this script.
    - Storage search: the add-in namespace (taken from its Domains entry method name) and
      "ConsultingPropertyCalculator", named-value types 3 to 9. Access denied is recorded, not retried.
    - Values are never printed. Saved: redacted shapes (path and type; strings as "<string len=N>",
      secret-like keys flagged), byte lengths and SHA-256. Full text is saved only for the domain
      descriptor and the schema (names and types, no values), under local\discovery\ (git-ignored).
    - Refuses to run unless the vault GUID is the bridge test vault.
    - Confirm M-Files Admin is online before running (CLAUDE.md hard rule 13).

.EXAMPLE
    pwsh -NoProfile -File .\scripts\spikes\probe-propcalc-config-readonly.ps1 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InteropDll,
    [string]$VaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}',
    [string]$ServerHost = 'localhost',
    [string]$Port = '2266'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$ExpectedVaultGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'
$parsed = [guid]::Empty
if (-not [guid]::TryParse($VaultGuid, [ref]$parsed) -or $parsed -ne $ExpectedVaultGuid) {
    Write-Output 'refused: E_TARGET; this probe runs only against testVault.'
    exit 1
}

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$OutDir = Join-Path $RepoRoot "local\discovery\propcalc-$Stamp"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$Utf8NoBom = [Text.UTF8Encoding]::new($false)
$SecretPattern = '(?i)password|passwd|pwd|secret|token|apikey|api_key|connection|connstr|credential|user ?id|uid'
$ReadOperations = @('GetConfiguration', 'GetSchema', 'GetStatus', 'GetDashboard', 'GetCommands')

function Get-Shape($Node, [string]$Path, [System.Collections.Generic.List[object]]$Rows) {
    if ($Node -is [System.Collections.IDictionary]) {
        if ($Node.Count -eq 0) { $Rows.Add([ordered]@{ path = $Path; type = 'object'; value = '{}'; secretLike = $false }) }
        foreach ($k in $Node.Keys) { Get-Shape $Node[$k] ("$Path.$k") $Rows }
    } elseif ($Node -is [System.Collections.IList] -and $Node -isnot [string]) {
        $Rows.Add([ordered]@{ path = $Path; type = 'array'; value = "<array count=$($Node.Count)>"; secretLike = $false })
        for ($i = 0; $i -lt $Node.Count; $i++) { Get-Shape $Node[$i] ("$Path[$i]") $Rows }
    } else {
        $leaf = ($Path -split '\.')[-1]
        $secret = [bool]($leaf -match $SecretPattern)
        if ($null -eq $Node) { $t = 'null'; $v = '<null>' }
        elseif ($Node -is [string]) { $t = 'string'; $v = "<string len=$($Node.Length)>" }
        elseif ($Node -is [bool]) { $t = 'bool'; $v = '<bool>' }
        else { $t = 'number'; $v = '<number>' }
        $Rows.Add([ordered]@{ path = $Path; type = $t; value = $v; secretLike = $secret })
    }
}
function Get-Sha([byte[]]$Bytes) {
    return [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($Bytes)).Replace('-', '').ToLower()
}
function Get-ShortError($ErrorRecord) {
    $m = [regex]::Replace([string]$ErrorRecord.Exception.Message, '(?is)<bin\b[^>]*>.*?(?:</bin\s*>|$)', '<binary removed>')
    $m = [regex]::Replace($m, '\s+', ' ').Trim()
    return $m.Substring(0, [Math]::Min(160, $m.Length))
}
function Get-ByKey($Map, [string]$Key) {
    if ($Map -is [System.Collections.IDictionary] -and $Map.Contains($Key)) { return $Map[$Key] }
    return $null
}

Add-Type -Path (Resolve-Path $InteropDll).Path
$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($VaultGuid)

$summary = [ordered]@{
    probe = 'propcalc-config-readonly'; startedUtc = (Get-Date).ToUniversalTime().ToString('o'); vaultGuid = $VaultGuid
    domainEntry = $null; namespaces = @(); storage = [System.Collections.Generic.List[object]]::new()
    domainRoute = [ordered]@{}
}

# 1. Domains entry of the add-in (same registry as the SQL probe).
$domains = $vault.NamedValueStorageOperations.GetNamedValues(3, 'M-Files.Configuration.Domains')
$entry = $null
$entryKey = ''
foreach ($dk in @($domains.Names)) {
    $candidate = $null
    try { $candidate = ([string]$domains.Value($dk)) | ConvertFrom-Json -AsHashtable } catch { continue }
    $method = [string](Get-ByKey (Get-ByKey (Get-ByKey $candidate 'source') 'read') 'method')
    if ($method -match 'PropertyCalculator') { $entry = $candidate; $entryKey = [string]$dk; break }
}
if ($null -eq $entry) {
    Write-Output 'refused: E_NOT_FOUND; no Domains entry whose read method names PropertyCalculator.'
    exit 1
}
$readMethod = [string]$entry['source']['read']['method']
$namespace = $readMethod.Substring(0, [Math]::Max(0, $readMethod.LastIndexOf('.')))
$summary.domainEntry = [ordered]@{ key = $entryKey; readMethod = $readMethod; sourceType = [string](Get-ByKey $entry 'sourceType') }
Write-Output ("domains entry: key={0} readMethod={1}" -f $entryKey, $readMethod)

# 2. Named Value Storage search (read only).
$namespaces = @($namespace, 'ConsultingPropertyCalculator') | Where-Object { $_ } | Select-Object -Unique
$summary.namespaces = @($namespaces)
foreach ($ns in $namespaces) {
    foreach ($type in 3..9) {
        $row = [ordered]@{ namespace = $ns; type = $type; ok = $true; keys = @(); values = @(); error = '' }
        try {
            $nv = $vault.NamedValueStorageOperations.GetNamedValues($type, $ns)
            $row.keys = @($nv.Names | ForEach-Object { [string]$_ })
            foreach ($k in $row.keys) {
                $raw = [string]$nv.Value($k)
                $bytes = $Utf8NoBom.GetBytes($raw)
                $rows = [System.Collections.Generic.List[object]]::new()
                $parses = $true
                try { Get-Shape ($raw | ConvertFrom-Json -AsHashtable) '$' $rows } catch { $parses = $false }
                $raw = $null
                $row.values += [ordered]@{ key = $k; byteLength = $bytes.Length; sha256 = (Get-Sha $bytes); parses = $parses
                    leafCount = $rows.Count; secretLikeCount = @($rows | Where-Object { $_.secretLike }).Count; shape = $rows }
            }
        } catch { $row.ok = $false; $row.error = Get-ShortError $_ }
        $summary.storage.Add($row)
        $detail = if ($row.ok) { "keys=$(@($row.keys).Count) [$(@($row.keys) -join ', ')]" } else { "error=$($row.error)" }
        Write-Output ("storage {0} type {1}: {2}" -f $ns, $type, $detail)
        foreach ($v in $row.values) {
            Write-Output ("  key {0}: bytes={1} parses={2} leaves={3} secretLike={4} sha256={5}" -f $v.key, $v.byteLength, $v.parses, $v.leafCount, $v.secretLikeCount, $v.sha256.Substring(0, 12))
        }
    }
}

# 3. Domain route: GetDomain, then the Get* read operations only.
$readParams = @($entry['source']['read']['params'])
$descriptorRaw = [string]$vault.ExtensionMethodOperations.ExecuteVaultExtensionMethod($readMethod, (ConvertTo-Json -InputObject $readParams -Compress -Depth 5))
[IO.File]::WriteAllText((Join-Path $OutDir 'propcalc-domain.json'), $descriptorRaw, $Utf8NoBom)
$descriptor = $descriptorRaw | ConvertFrom-Json -AsHashtable
$declared = [regex]::Matches($descriptorRaw, '"(Get|Save|Validate|Execute|Run|Set|Delete|Remove)[A-Za-z]*"') | ForEach-Object { $_.Value.Trim('"') } | Sort-Object -Unique
$summary.domainRoute.declaredOperationNames = @($declared)
Write-Output ("domain descriptor: bytes={0}; operation names found: {1}" -f $Utf8NoBom.GetBytes($descriptorRaw).Length, ($declared -join ', '))
$cfg = Get-ByKey $descriptor 'configuration'
$cfgSrc = Get-ByKey $cfg 'source'
$cfgRead = Get-ByKey $cfgSrc 'read'
$cfgWrite = Get-ByKey $cfgSrc 'write'
$summary.domainRoute.configurationReadMethod = [string](Get-ByKey $cfgRead 'method')
$summary.domainRoute.configurationWriteOperation = if ($null -ne $cfgWrite) { [string]@(Get-ByKey $cfgWrite 'params')[2] } else { '' }
Write-Output ("configuration route: read method={0}; declared write operation={1}" -f $summary.domainRoute.configurationReadMethod, $summary.domainRoute.configurationWriteOperation)
if ($null -eq $cfgRead) {
    Write-Output 'domain route: no configuration read source declared; Get* operations not called.'
} else {
    $method = [string]$cfgRead['method']
    $rp = @($cfgRead['params'])
    foreach ($op in $ReadOperations) {
        $opRow = [ordered]@{ ok = $true; byteLength = 0; sha256 = ''; parses = $false; leafCount = 0; error = '' }
        try {
            $raw2 = [string]$vault.ExtensionMethodOperations.ExecuteVaultExtensionMethod($method, (ConvertTo-Json -InputObject @($rp[0], $rp[1], $op) -Compress -Depth 5))
            $b2 = $Utf8NoBom.GetBytes($raw2)
            $rows2 = [System.Collections.Generic.List[object]]::new()
            try { Get-Shape ($raw2 | ConvertFrom-Json -AsHashtable) '$' $rows2; $opRow.parses = $true } catch { $opRow.parses = $false }
            if ($op -eq 'GetSchema') { [IO.File]::WriteAllText((Join-Path $OutDir 'propcalc-schema.json'), $raw2, $Utf8NoBom) }
            $raw2 = $null
            $opRow.byteLength = $b2.Length; $opRow.sha256 = Get-Sha $b2; $opRow.leafCount = $rows2.Count
            if ($op -in @('GetConfiguration', 'GetStatus', 'GetCommands')) { $opRow.shape = $rows2 }
        } catch { $opRow.ok = $false; $opRow.error = Get-ShortError $_ }
        $summary.domainRoute[$op] = $opRow
        if ($opRow.ok) {
            Write-Output ("{0}: bytes={1} parses={2} leaves={3} sha256={4}" -f $op, $opRow.byteLength, $opRow.parses, $opRow.leafCount, $opRow.sha256.Substring(0, 12))
            if ($op -in @('GetConfiguration', 'GetStatus', 'GetCommands')) {
                foreach ($r in @($opRow.shape) | Select-Object -First 40) { Write-Output ("  {0} : {1} {2}{3}" -f $r.path, $r.type, $r.value, $(if ($r.secretLike) { ' [secret-like]' } else { '' })) }
            }
        } else { Write-Output ("{0}: error={1}" -f $op, $opRow.error) }
    }
}

$summary.finishedUtc = (Get-Date).ToUniversalTime().ToString('o')
$path = Join-Path $OutDir 'propcalc-shape.json'
[IO.File]::WriteAllText($path, ($summary | ConvertTo-Json -Depth 10), $Utf8NoBom)
Write-Output "output folder: $OutDir (raw configuration values not saved)"
exit 0
