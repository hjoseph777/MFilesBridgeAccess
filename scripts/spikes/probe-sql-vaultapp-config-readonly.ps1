<#
.SYNOPSIS
    READ-ONLY probe of the SQL Query Vault Application configuration on testVault.
    Source: Named Value Storage, type 8 (MFSystemAdminConfiguration), namespace Docned.SQL.VaultApplication,
    key "configuration" (path from docs/reference/discovering.md section 3.4).

.DESCRIPTION
    - Reads only. No Set or Remove call exists in this script.
    - The configuration can hold a SQL connection string (CLAUDE.md hard rule 6). The raw value is NEVER
      printed and NEVER saved. The script saves only:
        * a redacted shape: every JSON path with its value type; strings become "<string len=N>",
          and keys that look secret are marked "secretLike": true;
        * the byte length and SHA-256 of the raw value (used later as the live-hash check before any write).
    - Output folder: local\discovery\sql-vaultapp-<timestamp>\ (git-ignored).
    - Refuses to run unless the vault GUID is the bridge test vault.
    - Confirm M-Files Admin is online before running (hard rule 13).

.EXAMPLE
    pwsh -NoProfile -File .\scripts\spikes\probe-sql-vaultapp-config-readonly.ps1 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InteropDll,
    [string]$VaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}',
    [string]$ServerHost = 'localhost',
    [string]$Port = '2266',
    [string]$Namespace = 'Docned.SQL.VaultApplication',
    [int]$ValueType = 8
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
$OutDir = Join-Path $RepoRoot "local\discovery\sql-vaultapp-$Stamp"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$Utf8NoBom = [Text.UTF8Encoding]::new($false)

$SecretPattern = '(?i)password|passwd|pwd|secret|token|apikey|api_key|connection|connstr|credential|user ?id|uid'

# Walks parsed JSON and returns one row per leaf: path, type, and a redacted marker. No value text is kept.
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

Add-Type -Path (Resolve-Path $InteropDll).Path
$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($VaultGuid)

$nv = $vault.NamedValueStorageOperations.GetNamedValues($ValueType, $Namespace)
$keys = @($nv.Names)
Write-Output ("namespace {0}, type {1}: keys={2} names=[{3}]" -f $Namespace, $ValueType, $keys.Count, ($keys -join ', '))

$summary = [ordered]@{
    probe = 'sql-vaultapp-config-readonly'; startedUtc = (Get-Date).ToUniversalTime().ToString('o')
    vaultGuid = $VaultGuid; valueType = $ValueType; namespace = $Namespace; keys = $keys; values = @()
}

foreach ($k in $keys) {
    $raw = [string]$nv.Value($k)
    $bytes = $Utf8NoBom.GetBytes($raw)
    $sha = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-', '').ToLower()
    $rows = [System.Collections.Generic.List[object]]::new()
    $parses = $true
    try { Get-Shape ($raw | ConvertFrom-Json -AsHashtable) '$' $rows } catch { $parses = $false }
    $raw = $null
    $secretCount = @($rows | Where-Object { $_.secretLike }).Count
    $summary.values += [ordered]@{ key = [string]$k; byteLength = $bytes.Length; sha256 = $sha; parses = $parses; leafCount = $rows.Count; secretLikeCount = $secretCount; shape = $rows }
    Write-Output ("key {0}: bytes={1} parses={2} leaves={3} secretLike={4} sha256={5}" -f $k, $bytes.Length, $parses, $rows.Count, $secretCount, $sha.Substring(0, 12))
    foreach ($r in $rows) {
        $flag = ''
        if ($r.secretLike) { $flag = ' [secret-like]' }
        Write-Output ("  {0} : {1} {2}{3}" -f $r.path, $r.type, $r.value, $flag)
    }
}

# Domain route: the add-in's own read operations through its Domains entry (GetConfiguration, GetSchema).
# Only operations named "Get*" are called. SaveConfiguration is never called.
$domains = $vault.NamedValueStorageOperations.GetNamedValues(3, 'M-Files.Configuration.Domains')
$summary.domainRoute = [ordered]@{}
foreach ($dk in @($domains.Names)) {
    $entry = $null
    try { $entry = ([string]$domains.Value($dk)) | ConvertFrom-Json -AsHashtable } catch { continue }
    $method = [string]$entry['source']['read']['method']
    if (-not $method.StartsWith('Docned.SQL.VaultApplication.', [StringComparison]::Ordinal)) { continue }
    $p = @($entry['source']['read']['params'])
    $domainRaw = [string]$vault.ExtensionMethodOperations.ExecuteVaultExtensionMethod($method, (ConvertTo-Json -InputObject $p -Compress -Depth 5))
    $domainObj = $domainRaw | ConvertFrom-Json -AsHashtable
    $cfgSrc = $domainObj['configuration']['source']
    $summary.domainRoute.readMethod = [string]$cfgSrc['read']['method']
    $summary.domainRoute.writeOperation = if ($cfgSrc.Contains('write')) { [string]@($cfgSrc['write']['params'])[2] } else { '' }
    Write-Output ("domain route: write operation declared = {0}" -f $summary.domainRoute.writeOperation)

    foreach ($op in 'GetConfiguration', 'GetSchema') {
        $rp = @($cfgSrc['read']['params'])
        $opParams = @($rp[0], $rp[1], $op)
        $raw2 = [string]$vault.ExtensionMethodOperations.ExecuteVaultExtensionMethod($method, (ConvertTo-Json -InputObject $opParams -Compress -Depth 5))
        $b2 = $Utf8NoBom.GetBytes($raw2)
        $sha2 = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($b2)).Replace('-', '').ToLower()
        $rows2 = [System.Collections.Generic.List[object]]::new()
        $ok2 = $true
        try { Get-Shape ($raw2 | ConvertFrom-Json -AsHashtable) '$' $rows2 } catch { $ok2 = $false }
        if ($op -eq 'GetSchema') {
            # A schema holds names and types, not values. It is saved locally for the write design.
            [IO.File]::WriteAllText((Join-Path $OutDir 'sql-vaultapp-schema.json'), $raw2, $Utf8NoBom)
        }
        $raw2 = $null
        $summary.domainRoute[$op] = [ordered]@{ byteLength = $b2.Length; sha256 = $sha2; parses = $ok2; leafCount = $rows2.Count }
        Write-Output ("{0}: bytes={1} parses={2} leaves={3} sha256={4}" -f $op, $b2.Length, $ok2, $rows2.Count, $sha2.Substring(0, 12))
        if ($op -eq 'GetConfiguration') {
            foreach ($r in $rows2) { Write-Output ("  {0} : {1} {2}" -f $r.path, $r.type, $r.value) }
        }
    }
}

$summary.finishedUtc = (Get-Date).ToUniversalTime().ToString('o')
$path = Join-Path $OutDir 'sql-vaultapp-shape.json'
[IO.File]::WriteAllText($path, ($summary | ConvertTo-Json -Depth 8), $Utf8NoBom)
Write-Output "redacted shape: $path (raw value not saved)"
exit 0
