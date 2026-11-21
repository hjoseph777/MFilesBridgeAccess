<#
.SYNOPSIS
    READ-ONLY probe: reads the values of the named value candidates found in F6 and checks whether they hold
    Metadata Card Configuration (Property Groups and Rules). Part of programmatic_Config_controlScoping.md, Phase 1 (P1-2 and P1-3).

.DESCRIPTION
    - Reads the values for type 3 (MFConfigurationValue) in namespace M-Files.Configuration.Domains. No writes.
    - Saves each raw value as a file under local\discovery\config-values-<timestamp>\ (never printed to the console).
    - Parses each value as JSON and reports structure only: top-level property names, element counts, and whether
      Property Group and Rule nodes exist.
    - Computes SHA-256 and byte length of each raw value.
    - Refuses to run unless the vault GUID is the bridge test vault.

    Run in an interactive pwsh 7 terminal. No console approval is needed: nothing is written to the vault.

.EXAMPLE
    pwsh -File .\scripts\spikes\probe-config-values-readonly.ps1 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InteropDll,
    [string]$VaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}',
    [string]$ServerHost = 'localhost',
    [string]$Port = '2266',
    [string]$Namespace = 'M-Files.Configuration.Domains',
    [int]$ValueType = 3
)

$ErrorActionPreference = 'Stop'
$ExpectedVaultGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'   # testVault, per bridge-approve.ps1
$parsed = [guid]::Empty
if (-not [guid]::TryParse($VaultGuid, [ref]$parsed) -or $parsed -ne $ExpectedVaultGuid) {
    Write-Output 'refused: E_TARGET; this probe runs only against testVault.'
    exit 1
}

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$OutDir = Join-Path $RepoRoot "local\discovery\config-values-$Stamp"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

Add-Type -Path (Resolve-Path $InteropDll).Path

$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($VaultGuid)

$nv = $vault.NamedValueStorageOperations.GetNamedValues($ValueType, $Namespace)
$keys = @($nv.Names)

$summary = [ordered]@{
    probe      = 'config-values-readonly'
    startedUtc = (Get-Date).ToUniversalTime().ToString('o')
    vaultGuid  = $VaultGuid
    valueType  = $ValueType
    namespace  = $Namespace
    keyCount   = $keys.Count
    values     = @()
}

foreach ($k in $keys) {
    $raw = [string]$nv.Value($k)
    $bytes = [Text.Encoding]::UTF8.GetBytes($raw)
    $sha = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-', '').ToLower()

    $safeKey = ($k -replace '[^A-Za-z0-9_-]', '_')
    $rawPath = Join-Path $OutDir "value-$safeKey.json"
    [IO.File]::WriteAllText($rawPath, $raw, [Text.UTF8Encoding]::new($false))

    $row = [ordered]@{
        key        = [string]$k
        byteLength = $bytes.Length
        sha256     = $sha
        parses     = $false
        topLevel   = @()
        hasPropertyGroupNodes = $false
        hasRuleNodes          = $false
        notes      = ''
    }

    try {
        $obj = $raw | ConvertFrom-Json -AsHashtable
        $row.parses = $true
        if ($obj -is [System.Collections.IDictionary]) {
            $row.topLevel = @($obj.Keys | ForEach-Object { [string]$_ })
        } elseif ($obj -is [System.Collections.IList]) {
            $row.topLevel = @("(array of $($obj.Count))")
        }
        $flat = $raw
        $row.hasPropertyGroupNodes = ($flat -match '(?i)property ?group|propertygroup')
        $row.hasRuleNodes          = ($flat -match '(?i)"rules?"|rulename|rule ?name')
        $row.notes = if ($row.hasPropertyGroupNodes -or $row.hasRuleNodes) {
            'Metadata-card-like nodes found. Compare with the Advanced tab (scoping doc section 4, step 2).'
        } else {
            'No Property Group or Rule markers found in this value.'
        }
    } catch {
        $row.notes = "Not valid JSON: $($_.Exception.Message)"
    }

    $summary.values += $row
}

$summaryPath = Join-Path $OutDir 'config-values-summary.json'
$summary.finishedUtc = (Get-Date).ToUniversalTime().ToString('o')
$summary | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $summaryPath -Encoding utf8

Write-Output "keys read: $($keys.Count)"
$summary.values | ForEach-Object {
    Write-Output ("key {0}: bytes={1} parses={2} propertyGroups={3} rules={4}" -f $_.key.Substring(0, [Math]::Min(8, $_.key.Length)), $_.byteLength, $_.parses, $_.hasPropertyGroupNodes, $_.hasRuleNodes)
}
Write-Output "summary: $summaryPath"
Write-Output "raw values saved locally only, in: $OutDir"
exit 0
