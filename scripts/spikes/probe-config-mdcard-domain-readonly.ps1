<#
.SYNOPSIS
    READ-ONLY probe: read Metadata Card Configuration the way M-Files Admin does, through the built-in
    vault settings extension method. Part of programmatic_Config_controlPhase2Scoping.md, P2-1 follow-up.

.DESCRIPTION
    Source of the call pattern (installed vendor code, read 2026-11-19):
    Bin\ext\Configurator\lib\json-conf-editor\domains\MetadataCardDomainOnServer.js and
    Bin\ext\Configurator\lib\mfiles\helpers\VaultExtensionMethodCaller.js.

    1. Calls ExecuteVaultExtensionMethod("MFiles.VaultSettings.BuiltInVaultExtensionMethod", ["MetadataCard","GetDomain"]).
    2. Takes configuration.read from the response and calls it, only if:
       - sourceType is VaultExtensionMethod,
       - the method is MFiles.VaultSettings.BuiltInVaultExtensionMethod,
       - no param starts with a write verb (Set, Save, Write, Update, Remove, Delete, Add, Reset),
       - map is empty (no dynamic values or Admin headers are needed).
       Otherwise it stops and reports. configuration.write is recorded and never called.
    3. Saves both responses under local\discovery\config-mdcard-domain-<timestamp>\ with byte counts and SHA-256.
    Console output shows definitions (method names, params, map keys) and the structure of the configuration
    (key paths, array lengths), not configuration values.
    Refuses to run unless the vault GUID is the bridge test vault.

.EXAMPLE
    pwsh -NoProfile -File .\scripts\spikes\probe-config-mdcard-domain-readonly.ps1 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InteropDll,
    [string]$VaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}',
    [string]$ServerHost = 'localhost',
    [string]$Port = '2266'
)

$ErrorActionPreference = 'Stop'
$ExpectedVaultGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'   # testVault, per bridge-approve.ps1
$parsed = [guid]::Empty
if (-not [guid]::TryParse($VaultGuid, [ref]$parsed) -or $parsed -ne $ExpectedVaultGuid) {
    Write-Output 'refused: E_TARGET; this probe runs only against testVault.'
    exit 1
}

$BuiltInMethod = 'MFiles.VaultSettings.BuiltInVaultExtensionMethod'
$WriteVerb = '(?i)^(set|save|write|update|remove|delete|add|reset)'

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$OutDir = Join-Path $RepoRoot "local\discovery\config-mdcard-domain-$Stamp"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Sha = [System.Security.Cryptography.SHA256]::Create()

function Save-Text([string]$Name, [string]$Text) {
    $bytes = $Utf8NoBom.GetBytes($Text)
    [IO.File]::WriteAllBytes((Join-Path $OutDir $Name), $bytes)
    $hash = (($Sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('X2') }) -join '')
    Write-Output ("saved {0}: {1} bytes, sha256 {2}" -f $Name, $bytes.Length, $hash)
}

function Write-Structure($Node, [string]$Path, [int]$Depth) {
    if ($Depth -gt 6 -or $null -eq $Node) { return }
    if ($Node -is [System.Collections.IDictionary]) {
        foreach ($k in $Node.Keys) {
            $v = $Node[$k]
            $kind = if ($v -is [System.Collections.IDictionary]) { 'object' }
                    elseif ($v -is [System.Collections.IList]) { "array[$($v.Count)]" }
                    elseif ($null -eq $v) { 'null' }
                    else { $v.GetType().Name }
            Write-Output ("  {0}.{1} : {2}" -f $Path, $k, $kind)
            Write-Structure $v "$Path.$k" ($Depth + 1)
        }
    } elseif ($Node -is [System.Collections.IList] -and $Node.Count -gt 0) {
        Write-Structure $Node[0] "$Path[0]" ($Depth + 1)
    }
}

function Write-Definition([string]$Label, $Def) {
    if ($null -eq $Def) { Write-Output "$Label : (none)"; return }
    $mapKeys = if ($Def['map']) { @($Def['map'].Keys) -join ',' } else { '' }
    Write-Output ("{0} : method={1} | params={2} | map keys={3}" -f $Label, $Def['method'], (ConvertTo-Json @($Def['params']) -Compress), $mapKeys)
}

# 1. Load the interop assembly and connect (read-only admin session, same pattern as the NVS probes).
Add-Type -Path (Resolve-Path $InteropDll).Path
$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($VaultGuid)
$ops = $vault.ExtensionMethodOperations

# 2. GetDomain, exactly as MetadataCardDomainOnServer.js does.
$domainJson = $ops.ExecuteVaultExtensionMethod($BuiltInMethod, '["MetadataCard","GetDomain"]')
Save-Text 'getdomain.json' $domainJson
$domain = $domainJson | ConvertFrom-Json -AsHashtable -Depth 200
Write-Output ("GetDomain top-level keys: {0}" -f (@($domain.Keys) -join ', '))

$conf = $domain['configuration']
if ($null -eq $conf) { Write-Output 'stopped: GetDomain returned no configuration definition.'; exit 2 }
# Definitions sit under 'source' (seen on 26.10); fall back to the top level.
function Get-Src($Def) { if ($Def -is [System.Collections.IDictionary] -and $Def['source']) { return $Def['source'] } return $Def }
$confSrc = Get-Src $conf
Write-Output ("configuration.sourceType: {0}" -f $conf['sourceType'])
Write-Definition 'configuration.read ' $confSrc['read']
Write-Definition 'configuration.write' $confSrc['write']
foreach ($k in 'schema', 'validation', 'commands', 'statusDashboard') {
    if ($domain[$k]) {
        $s = Get-Src $domain[$k]
        if ($s -is [System.Collections.IDictionary] -and $s['read']) { Write-Definition "$k.read" $s['read'] }
        else { Write-Output ("{0} : present" -f $k) }
    }
}

# 3. Guard checks on configuration.read.
$read = $confSrc['read']
$reasons = @()
if ($conf['sourceType'] -ne 'VaultExtensionMethod') { $reasons += "sourceType is '$($conf['sourceType'])'" }
if ($null -eq $read) { $reasons += 'no read definition' }
else {
    if ($read['method'] -ne $BuiltInMethod) { $reasons += "read method is '$($read['method'])'" }
    foreach ($p in @($read['params'])) { if ($p -is [string] -and $p -match $WriteVerb) { $reasons += "param '$p' starts with a write verb" } }
    if ($read['map'] -and @($read['map'].Keys).Count -gt 0) { $reasons += "map not empty ($(@($read['map'].Keys) -join ','))" }
}
if ($reasons.Count -gt 0) {
    Write-Output ("stopped before the read call: {0}" -f ($reasons -join '; '))
    Write-Output "output: $OutDir"
    exit 3
}

# 4. Call configuration.read exactly as defined (params only, no dynamic values).
$readInput = ConvertTo-Json @($read['params']) -Compress
$confText = $ops.ExecuteVaultExtensionMethod($read['method'], $readInput)
Save-Text 'configuration.json' $confText

try {
    $confObj = $confText | ConvertFrom-Json -AsHashtable -Depth 200
    Write-Output 'configuration parses as JSON: yes'
    Write-Output 'configuration structure:'
    Write-Structure $confObj '$' 0
} catch {
    Write-Output "configuration parses as JSON: no ($($_.Exception.Message))"
}

Write-Output "output: $OutDir"
exit 0
